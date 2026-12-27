// Everything two Macs say to each other, over whichever of their links is best just now. Each message has a number and is kept until the other
// Mac has it, so when a link goes the rest is sent again over the next one, and nothing is lost, repeated or out of order.
import Foundation

/// A stream of bytes between the two Macs, such as one window onto one session.
public final class Channel: @unchecked Sendable {
    enum Step: UInt8 { case open, bytes, close, room }
    /// How much may be under way that the other end has not used yet.
    static let room = 2 << 20
    public let id: UInt32
    /// Called on the hub's queue.
    public var onData: ((Data) -> Void)?, onClose: (() -> Void)?, onRoom: (() -> Void)?
    fileprivate var line: [(Step, Data)] = [], queued = 0, credit = Channel.room, used = 0, wasFull = false, isShut = false
    fileprivate weak var trunk: Trunk?
    fileprivate init(_ id: UInt32, _ t: Trunk) { self.id = id; trunk = t }
    /// Whoever fills this channel should wait until onRoom.
    public var isFull: Bool { let f = queued > 1 << 20; if f { wasFull = true }; return f }
    public func send(_ d: Data) { guard !isShut, !d.isEmpty else { return }; var d = d; while !d.isEmpty { let p = Data(d.prefix(32 << 10)); d = Data(d.dropFirst(p.count)); line.append((.bytes, p)); queued += p.count }; trunk?.pump() }
    /// Says that so many bytes were passed on, so the other end may send as many more.
    public func took(_ n: Int) { guard !isShut else { return }; used += n; if used >= Channel.room / 8 { line.append((.room, Data(uint: UInt64(used)))); used = 0; trunk?.pump() } }
    public func close() { guard !isShut else { return }; isShut = true; onData = nil; onClose = nil; onRoom = nil; line.append((.close, Data())); trunk?.pump() }
    fileprivate func end() { guard !isShut else { return }; isShut = true; let f = onClose; onData = nil; onClose = nil; onRoom = nil; f?() }
}

final class Trunk: @unchecked Sendable {
    /// How much is sent before the other Mac has confirmed any of it.
    static let window = 1 << 20
    let lead: Bool
    private(set) var id: UInt64, life = UInt64.random(in: 1...(.max)), theirLife: UInt64?
    private var next: UInt64 = 1, unconfirmed: [(number: UInt64, body: Data)] = [], waiting = 0
    private(set) var got: UInt64 = 0
    private var owesGot = false, channels: [UInt32: Channel] = [:], turn: [UInt32] = [], nextChannel: UInt32
    private(set) var links: [Link] = [], active: Link?
    /// When the last link went, or nil while there is one.
    private(set) var lostAt: Date?, busyAt = Date.distantPast
    private var owed: [LinkKind: Int] = [:], movedAt = Date.distantPast
    var order = LinkOrder()
    var onChannel: ((Channel, Data) -> Void)?, onChange: ((_ from: LinkKind?, _ to: LinkKind?, _ stopped: Bool, _ gap: TimeInterval) -> Void)?, onBusy: (() -> Void)?

    init(lead: Bool) { self.lead = lead; id = lead ? .random(in: 1...(.max)) : 0; nextChannel = lead ? 1 : 2 }
    var isBusy: Bool { Date.now.timeIntervalSince(busyAt) < 10 }
    private func busy() { let was = isBusy; busyAt = .now; if !was { onBusy?() } }

    // MARK: Channels

    func open(_ note: Data) -> Channel? {
        guard active != nil else { return nil }; let c = Channel(nextChannel, self); nextChannel += 2; channels[c.id] = c; c.line.append((.open, note)); pump(); return c
    }
    /// Channels take turns, so a long listing in one session does not hold up a key in another.
    func pump() {
        while waiting < Self.window {
            for c in channels.values where !c.line.isEmpty && !turn.contains(c.id) { turn.append(c.id) }
            guard let i = turn.firstIndex(where: { id in channels[id].map { c in c.line.first.map { $0.0 != .bytes || c.credit > 0 } ?? false } ?? false }) else { turn.removeAll { channels[$0]?.line.isEmpty != false }; return }
            let c = channels[turn.remove(at: i)]!, (step, d) = c.line.removeFirst()
            if step == .bytes { c.credit -= d.count; c.queued -= d.count; busy() }
            var b = Data(uint: next); withUnsafeBytes(of: c.id.bigEndian) { b.append(contentsOf: $0) }; b.append(step.rawValue); b.append(d)
            unconfirmed.append((next, b)); waiting += b.count; next += 1; active?.send(.data, b)
            if step == .close { channels[c.id] = nil } else if c.wasFull, c.queued < 256 << 10 { c.wasFull = false; c.onRoom?() }
        }
    }
    func hear(_ l: Link, _ b: Data) {
        guard l.begun, let n = b.uint(at: 0), b.count >= 13 else { return }; owesGot = true
        guard n <= got + 1 else { l.close("A message is missing."); return }; guard n == got + 1 else { return } // it came over another link already
        got = n; let id = b[b.startIndex + 8..<b.startIndex + 12].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }, d = Data(b.dropFirst(13))
        guard let step = Channel.Step(rawValue: b[b.startIndex + 12]) else { return }
        switch step {
        case .open: guard channels[id] == nil, (id % 2 == 1) != lead else { return }; let c = Channel(id, self); channels[id] = c; onChannel?(c, d)
        case .bytes: busy(); if let c = channels[id] { if let f = c.onData { f(d) } else { c.took(d.count) } }
        case .close: channels.removeValue(forKey: id)?.end()
        case .room: if let c = channels[id], let n = d.uint(at: 0), n <= UInt64(Channel.room) { c.credit = min(Channel.room, c.credit + Int(n)); pump() }
        }
    }
    /// Confirms once for everything that came in together.
    func confirm(on l: Link) { guard owesGot, l.begun else { return }; owesGot = false; l.send(.got, Data(uint: got)) }
    func confirmed(_ n: UInt64) {
        guard n < next, let first = unconfirmed.first, n >= first.number else { return }
        let k = min(unconfirmed.count, Int(n - first.number) + 1); waiting -= unconfirmed[..<k].reduce(0) { $0 + $1.body.count }; unconfirmed.removeFirst(k); pump()
    }

    // MARK: Agreeing where things stand

    /// The lead's side: the other Mac has said where it stands on a new link.
    func meet(_ l: Link, _ h: NetHello) {
        if h.life != theirLife { if theirLife != nil { reset(except: l) }; theirLife = h.life }
        if h.trunk == id { confirmed(h.got) }
        l.send(.begin, json: NetBegin(trunk: id, got: got)); join(l)
    }
    /// The other side: the lead has said how it goes on.
    func follow(_ l: Link, _ b: NetBegin) { if b.trunk != id { if id != 0 { reset(except: l, sameLife: true) }; id = b.trunk }; confirmed(b.got); join(l) }
    private func join(_ l: Link) { guard !l.isShut else { return }; l.begun = true; l.needed = max(2, owed[l.kind] ?? 2); links.append(l); lostAt = nil; choose() }
    /// Starts from nothing. Every channel ends, and whoever used it opens a new one, which begins with a whole screen.
    private func reset(except l: Link? = nil, sameLife: Bool = false) {
        let c = channels.values, old = links; channels = [:]; turn = []; unconfirmed = []; waiting = 0; next = 1; got = 0; owesGot = false; active = nil; links = []
        if lead { id = .random(in: 1...(.max)) } else { if !sameLife { life = .random(in: 1...(.max)) }; id = 0 }
        for x in old where x !== l { x.close() }; c.forEach { $0.end() }
    }
    /// Keys that wait for too long are thrown away rather than typed much later.
    func expire(_ now: Date, after s: TimeInterval) -> Bool { guard let t = lostAt, now.timeIntervalSince(t) > s else { return false }; lostAt = nil; let had = theirLife != nil || id != 0; if had { reset(); theirLife = nil }; return had }
    func end() { reset(); lostAt = nil; theirLife = nil }

    // MARK: Which link carries

    func left(_ l: Link) { guard links.contains(where: { $0 === l }) else { return }; links.removeAll { $0 === l }; if links.isEmpty { lostAt = .now }; if active === l { choose(gone: l) } }
    func choose(gone: Link? = nil) {
        let now = Date.now, was = gone ?? active
        let checks = links.map { LinkPicker.Check(id: $0.id, kind: $0.kind, good: $0.good, needed: $0.needed, silent: $0.silent(now), works: $0.works) }
        let to = LinkPicker.pick(now: active?.id, checks, order).flatMap { i in links.first { $0.id == i } }; guard to !== active || gone != nil else { return }
        let stopped = was.map { $0.isShut || !$0.works || $0.silent(now) >= LinkPicker.silence } ?? false, gap = was.map { now.timeIntervalSince($0.heard) } ?? 0
        // A link that keeps stopping has to prove itself for longer each time.
        if let w = was, stopped, !w.isShut, w.works { owed[w.kind] = min(64, max(2, owed[w.kind] ?? 2) * 2); w.needed = owed[w.kind]! } else if now.timeIntervalSince(movedAt) > 60 { owed = [:] }
        active = to; movedAt = now; if let to { for m in unconfirmed { to.send(.data, m.body) } }
        onChange?(was?.kind, to?.kind, stopped, gap)
    }
}
