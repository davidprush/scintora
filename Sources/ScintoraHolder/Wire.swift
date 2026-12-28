// Packets on a private socket: four bytes of length, one of kind, then the body. Everything happens on the queue it is given.
import Foundation

public enum Kind: UInt8, Sendable {
    // To a holder
    case hello = 1, keys, size, colors, restart, end, clear, resetDisplay, again, draft
    // From a holder
    case welcome = 64, screen, output, status, refused, bell, resized, drafted, blocks
    // To and from the agent
    case ask = 128, answer
    // About other Macs: what the window wants, what it is told, and a stream to a session or the helper of another Mac
    case net = 160, netState, through
}
final class Wire: @unchecked Sendable {
    static let most = 512 << 20
    let queue: DispatchQueue
    private let fd: Int32, input: any DispatchSourceRead, output: any DispatchSourceWrite
    private let inbox = Packets()
    private var waiting: [Data] = [], sent = 0, writing = false, shut = false, started = false, resting = false, onBytes: ((Data) -> Void)?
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
    deinit { if !shut { if !started || resting { input.resume() }; if !writing { output.resume() }; input.cancel(); output.cancel() } }
    func close() {
        guard !shut else { return }; shut = true; if !started || resting { started = true; input.resume() }; input.cancel(); if !writing { output.resume() }; output.cancel()
        waiting = []; pending = 0; onPacket = nil; onBytes = nil; let c = onClose; onClose = nil; onDrained = nil; c?()
    }
    func send(_ k: Kind, _ parts: Data...) {
        guard !shut else { return }
        let d = Packets.pack(k, parts); waiting.append(d); pending += d.count; if !writing { flush() }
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
            if n > 0 { inbox.add(b[0..<n]); if n < b.count { break } } else if n < 0, errno == EINTR { continue } else if n < 0, errno == EAGAIN { break } else { parse(); close(); return }
        }
        parse()
    }
    private func parse() {
        if onBytes == nil { inbox.take { k, d in self.onPacket?(k, d); return !self.shut && self.onBytes == nil } }
        if inbox.isBroken { close() }; if shut { inbox.clear(); return }
        if let f = onBytes { let d = inbox.rest(); if !d.isEmpty { f(d) } }
    }

    // MARK: Passing on what is not for this process

    /// From here on nothing is read as packets any more. What came after the last packet is handed over first.
    func pass(_ f: @escaping (Data) -> Void) { onBytes = f }
    func put(_ d: Data) { guard !shut, !d.isEmpty else { return }; waiting.append(d); pending += d.count; if !writing { flush() } }
    /// Leaves everything where it is until there is room for it.
    func rest(_ on: Bool) { guard !shut, started, on != resting else { return }; resting = on; if on { input.suspend() } else { input.resume() } }
}
/// Finds the packets in a stream of bytes, however it was cut up.
final class Packets {
    private var inbox = Data(), most: Int
    private(set) var isBroken = false
    init(most: Int = Wire.most) { self.most = most }
    func add(_ d: some Sequence<UInt8>) { inbox.append(contentsOf: d) }
    func clear() { inbox = Data() }
    func rest() -> Data { defer { inbox = Data() }; return inbox }
    /// Goes on until there is no whole packet left or the caller says no.
    func take(_ f: (Kind, Data) -> Bool) {
        var at = inbox.startIndex, more = true
        while more, inbox.endIndex - at >= 5 {
            let n = inbox[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
            guard n >= 1, n <= most else { isBroken = true; return }
            guard inbox.endIndex - at >= 4 + n else { break }
            // A kind this version doesn't know is skipped, so a newer one can say more.
            if let k = Kind(rawValue: inbox[at + 4]) { more = f(k, Data(inbox[at + 5..<at + 4 + n])) }
            at += 4 + n
        }
        if at > inbox.startIndex { inbox = Data(inbox[at...]) }
    }
    static func pack(_ k: Kind, _ parts: Data...) -> Data { pack(k, parts) }
    static func pack(_ k: Kind, _ parts: [Data]) -> Data { var n = UInt32(1 + parts.reduce(0) { $0 + $1.count }).bigEndian; var d = Data(bytes: &n, count: 4); d.append(k.rawValue); for p in parts { d.append(p) }; return d }
    static func pack<T: Encodable>(_ k: Kind, json: T) -> Data { pack(k, (try? JSONEncoder().encode(json)) ?? Data()) }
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
