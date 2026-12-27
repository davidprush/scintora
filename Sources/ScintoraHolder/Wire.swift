// Packets on a private socket: four bytes of length, one of kind, then the body. Everything happens on the queue it is given.
import Foundation

public enum Kind: UInt8, Sendable {
    // To a holder
    case hello = 1, keys, size, colors, restart, end, clear, resetDisplay, again
    // From a holder
    case welcome = 64, screen, output, status, refused, bell, resized
    // To and from the agent
    case ask = 128, answer
}
final class Wire: @unchecked Sendable {
    static let most = 512 << 20
    let queue: DispatchQueue
    private let fd: Int32, input: any DispatchSourceRead, output: any DispatchSourceWrite
    private var inbox = Data(), waiting: [Data] = [], sent = 0, writing = false, shut = false, started = false
    private(set) var pending = 0
    var onPacket: ((Kind, Data) -> Void)?, onClose: (() -> Void)?, onDrained: (() -> Void)?

    init(_ fd: Int32, _ queue: DispatchQueue) {
        self.fd = fd; self.queue = queue
        input = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue); output = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: queue)
        let left = DispatchGroup(); left.enter(); left.enter()
        input.setCancelHandler { left.leave() }; output.setCancelHandler { left.leave() }; left.notify(queue: queue) { Darwin.close(fd) }
        input.setEventHandler { [weak self] in self?.read() }; output.setEventHandler { [weak self] in self?.flush() }
    }
    func start() { started = true; input.resume() }
    deinit { if !shut { if !started { input.resume() }; if !writing { output.resume() }; input.cancel(); output.cancel() } }
    func close() {
        guard !shut else { return }; shut = true; if !started { started = true; input.resume() }; input.cancel(); if !writing { output.resume() }; output.cancel()
        waiting = []; pending = 0; onPacket = nil; let c = onClose; onClose = nil; onDrained = nil; c?()
    }
    func send(_ k: Kind, _ parts: Data...) {
        guard !shut else { return }
        var n = UInt32(1 + parts.reduce(0) { $0 + $1.count }).bigEndian; var d = Data(bytes: &n, count: 4); d.append(k.rawValue); for p in parts { d.append(p) }
        waiting.append(d); pending += d.count; if !writing { flush() }
    }
    func send<T: Encodable>(_ k: Kind, json: T) { if let d = try? JSONEncoder().encode(json) { send(k, d) } }
    /// Forgets what has not begun to leave. Used when a window can't keep up and will get a whole new screen instead.
    func forget() { guard waiting.count > 1 || sent == 0 else { return }; waiting = sent > 0 ? [waiting[0]] : []; pending = waiting.reduce(0) { $0 + $1.count } - sent }
    private func flush() {
        while let d = waiting.first {
            let n = d.withUnsafeBytes { Darwin.write(fd, $0.baseAddress! + sent, d.count - sent) }
            if n < 0 { if errno == EINTR { continue }; if errno == EAGAIN { if !writing { writing = true; output.resume() }; return }; close(); return }
            sent += n; pending -= n; if sent == d.count { waiting.removeFirst(); sent = 0 }
        }
        if writing { writing = false; output.suspend() }
        onDrained?()
    }
    private func read() {
        var b = [UInt8](repeating: 0, count: 256 << 10), rounds = 0
        while rounds < 8 {
            rounds += 1; let n = Darwin.read(fd, &b, b.count)
            if n > 0 { inbox.append(contentsOf: b[0..<n]); if n < b.count { break } } else if n < 0, errno == EINTR { continue } else if n < 0, errno == EAGAIN { break } else { parse(); close(); return }
        }
        parse()
    }
    private func parse() {
        var at = inbox.startIndex
        while !shut, inbox.endIndex - at >= 5 {
            let n = inbox[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
            guard n >= 1, n <= Self.most else { close(); return }
            guard inbox.endIndex - at >= 4 + n else { break }
            // A kind this version doesn't know is skipped, so a newer one can say more.
            if let k = Kind(rawValue: inbox[at + 4]) { onPacket?(k, Data(inbox[at + 5..<at + 4 + n])) }
            at += 4 + n
        }
        if shut { inbox = Data() } else if at > inbox.startIndex { inbox = Data(inbox[at...]) }
    }
}
extension Data {
    init(number: UInt64) { var n = number.bigEndian; self.init(bytes: &n, count: 8) }
    func number(at i: Int) -> UInt64? { guard count >= i + 8 else { return nil }; return self[startIndex + i..<startIndex + i + 8].reduce(0) { $0 << 8 | UInt64($1) } }
}
final class Listener {
    private let fd: Int32, path: String, source: any DispatchSourceRead
    init(_ path: String, _ queue: DispatchQueue, _ accept: @escaping (Int32) -> Void) throws {
        let fd = try Socket.listen(path); self.fd = fd; self.path = path; source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { while let c = Socket.accept(fd) { accept(c) } }; source.setCancelHandler { Darwin.close(fd) }; source.resume()
    }
    func stop() { unlink(path); source.cancel() }
}
