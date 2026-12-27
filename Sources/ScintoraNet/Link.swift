// One encrypted connection to another Mac over one port. It knows how well that port answers, and nothing of sessions.
import CryptoKit
import Foundation

/// The plain bytes under a link: a TCP connection in the app, and one with a switch in it in tests.
public protocol Carrier: AnyObject, Sendable {
    /// News arrives on the queue. None comes after closed.
    func start(on q: DispatchQueue, _ hear: @escaping @Sendable (CarrierNews) -> Void)
    func send(_ d: Data)
    func close()
}
public enum CarrierNews: Sendable { case open(LinkKind, port: String, from: String), data(Data), works(Bool), closed(String?) }

enum Frame: UInt8 { case hello = 1, begin, data, got, check, reply, refuse, pair }
struct NetHello: Codable { var name: String, kind: LinkKind, port: UInt16, addresses: [String: [String]], life: UInt64, trunk: UInt64, got: UInt64 }
struct NetBegin: Codable { var trunk: UInt64, got: UInt64 }
enum Refusal: String, Codable { case unknown, removed, closed, busy, cancelled }

final class Link: @unchecked Sendable {
    enum Purpose: UInt8 { case join = 1, pair }
    static let most = 60_000
    let id: Int, starts: Bool, born = Date.now
    private(set) var purpose: Purpose, theirKey: Data?, hash = Data()
    /// The Mac this link belongs to, once that is known.
    var mac: String?, port: String, kind: LinkKind, from = ""
    /// Both ends have agreed where their numbered messages stand.
    var begun = false
    private(set) var isSecure = false, isShut = false, works = true
    var onSecure: ((Link) -> Void)?, onFrame: ((Link, Frame, Data) -> Void)?, onEnd: ((Link, String?) -> Void)?, onPause: ((Link) -> Void)?, onWorks: ((Link) -> Void)?
    private let carrier: any Carrier, queue: DispatchQueue, expected: Data?
    private var shake: Handshake, out = Cipher(), into = Cipher(), inbox = Data()

    init(id: Int, carrier: any Carrier, queue: DispatchQueue, key: Curve25519.KeyAgreement.PrivateKey, starts: Bool, purpose: Purpose = .join, expected: Data? = nil, port: String = "", kind: LinkKind = .other) {
        self.id = id; self.carrier = carrier; self.queue = queue; self.starts = starts; self.purpose = purpose; self.expected = expected; self.port = port; self.kind = kind
        shake = Handshake(starts: starts, mine: key, prologue: Data("scintora link 1".utf8))
    }
    func start() {
        carrier.start(on: queue) { [weak self] n in guard let self, !self.isShut else { return }
            switch n {
            case .open(let k, let p, let f): self.kind = k; if self.port.isEmpty { self.port = p }; self.from = f; if self.starts { self.speak(Data([1, self.purpose.rawValue])) }
            case .data(let d): self.inbox.append(d); self.parse()
            case .works(let w): if w != self.works { self.works = w; self.onWorks?(self) }
            case .closed(let why): self.end(why)
            }
        }
    }
    private func end(_ why: String?) { guard !isShut else { return }; isShut = true; carrier.close(); let f = onEnd; onSecure = nil; onFrame = nil; onEnd = nil; onPause = nil; onWorks = nil; f?(self, why) }
    func close(_ why: String? = nil) { end(why) }
    private func put(_ d: Data) { var n = UInt16(d.count).bigEndian; carrier.send(Data(bytes: &n, count: 2) + d) }
    private func speak(_ d: Data = Data()) { do { put(try shake.write(d)) } catch { end("\(error)") } }
    private func parse() {
        var at = inbox.startIndex
        while !isShut, inbox.endIndex - at >= 2 {
            let n = Int(inbox[at]) << 8 | Int(inbox[at + 1]); guard inbox.endIndex - at >= 2 + n else { break }
            let m = Data(inbox[at + 2..<at + 2 + n]); at += 2 + n
            do { try isSecure ? hear(m) : greet(m) } catch { end("The connection was changed on its way, or the other end isn't Scintora.") }
        }
        if isShut { inbox = Data(); return }; inbox = Data(inbox[at...]); if isSecure { onPause?(self) }
    }
    private func greet(_ m: Data) throws {
        let p = try shake.read(m)
        if !starts, !shake.isDone, theirKey == nil, shake.writes { guard p.count >= 2, p.first == 1, let w = Purpose(rawValue: p[p.startIndex + 1]) else { throw NoiseError("An unknown version.") }; purpose = w }
        // Nothing is said about this Mac before the other end has shown the right key.
        if let expected, let t = shake.theirs, t != expected { end("Another Mac answers at that address."); return }
        if shake.writes { speak() }
        guard shake.isDone, !isShut else { return }
        theirKey = shake.theirs; hash = shake.hash; (out, into) = shake.split(); isSecure = true; heard = .now; onSecure?(self)
    }
    private func hear(_ m: Data) throws {
        let p = try into.open(m); heard = .now; guard let k = p.first.flatMap(Frame.init) else { return } // a kind this version doesn't know
        let body = Data(p.dropFirst())
        switch k {
        case .check: guard body.count >= 8 else { return }; send(.reply, Data(body.prefix(8))); if body.count >= 16 { onFrame?(self, .got, Data(body.dropFirst(8))) }
        case .reply: replied(body.uint(at: 0) ?? 0)
        default: onFrame?(self, k, body)
        }
    }
    func send(_ k: Frame, _ body: Data = Data()) { guard isSecure, !isShut else { return }; do { put(try out.seal(Data([k.rawValue]) + body)) } catch { end("\(error)") } }
    func send<T: Encodable>(_ k: Frame, json: T) { if let d = try? JSONEncoder().encode(json) { send(k, d) } }

    // MARK: How well it answers

    private var asked: [(number: UInt64, at: Date, late: Bool)] = [], count: UInt64 = 0, history: [Bool] = []
    private(set) var heard = Date.now, checkedAt = Date.distantPast, good = 0, delay: TimeInterval?
    /// How many good checks in a row it owes before it may carry again.
    var needed = 2
    var loss: Double { history.isEmpty ? 0 : Double(history.filter { !$0 }.count) / Double(history.count) }
    func check(_ now: Date, got: UInt64) { count += 1; checkedAt = now; asked.append((count, now, false)); if asked.count > 200 { asked.removeFirst() }; send(.check, Data(uint: count) + Data(uint: got)) }
    func silent(_ now: Date) -> TimeInterval { asked.first.map { max(0, now.timeIntervalSince(max($0.at, heard))) } ?? 0 }
    private func note(_ ok: Bool) { history.append(ok); if history.count > 40 { history.removeFirst() }; good = ok ? good + 1 : 0 }
    func judge(_ now: Date) { for i in asked.indices where !asked[i].late && now.timeIntervalSince(max(asked[i].at, heard)) >= LinkPicker.silence { asked[i].late = true; note(false) } }
    private func replied(_ n: UInt64) {
        guard let a = asked.first(where: { $0.number == n }) else { return }; let took = Date.now.timeIntervalSince(a.at)
        if !a.late { note(true); delay = delay.map { $0 * 0.75 + took * 0.25 } ?? took }; asked.removeAll { $0.number <= n }
    }
    /// The Mac slept, so the time that passed says nothing about the link.
    func forgive() { asked = []; good = 0 }
}
extension Data {
    init(uint n: UInt64) { var b = n.bigEndian; self.init(bytes: &b, count: 8) }
    func uint(at i: Int) -> UInt64? { guard count >= i + 8 else { return nil }; return self[startIndex + i..<startIndex + i + 8].reduce(0) { $0 << 8 | UInt64($1) } }
}
