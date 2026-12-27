// Carries sessions between the network and the holders. For the window it opens streams to other Macs, and for other Macs it stands
// at the door: it reads every packet they send and lets through only what the person allowed. Everything happens on the hub's queue.
import Foundation
import ScintoraCore
import ScintoraNet

final class Relay: @unchecked Sendable {
    let hub: Hub, places: Places
    fileprivate let work: DispatchQueue, answer: @Sendable (AgentAsk) -> AgentAnswer
    private var windows: [Wire] = [], doors: [Door] = []
    /// The window with the pairing sheet. When it goes, nobody is there to compare the digits.
    private weak var pairing: Wire?

    init(_ hub: Hub, places: Places, work: DispatchQueue, answer: @escaping @Sendable (AgentAsk) -> AgentAnswer) {
        self.hub = hub; self.places = places; self.work = work; self.answer = answer
        hub.onState = { [weak self] s in self?.windows.forEach { $0.send(.netState, json: s) } }
        hub.onChannel = { [weak self] c, m, note in guard let self else { c.close(); return }; self.doors.append(Door(self, c, m, note)) }
        hub.onAccess = { [weak self] id, a in for d in self?.doors ?? [] where d.mac.id == id { d.allow(a) } }
    }

    // MARK: For the window

    func hear(_ a: NetAsk, _ w: Wire) {
        switch a.what {
        case .watch: windows.append(w); w.send(.netState, json: hub.state)
        case .openPairing: pairing = w; hub.openPairing()
        case .closePairing: pairing = nil; hub.closePairing()
        case .pair: if let t = a.address { hub.pair(with: t) }
        case .confirm: hub.confirm(a.access ?? .watches)
        case .deny: hub.deny()
        case .revoke: if let m = a.mac { hub.revoke(m) }
        case .access: if let m = a.mac, let x = a.access { hub.setAccess(m, x) }
        case .connect: if let m = a.mac { hub.connect(m) }
        case .settings: hub.settingsChanged()
        }
    }
    func left(_ w: Wire) { windows.removeAll { $0 === w }; if pairing === w { pairing = nil; hub.closePairing() } }
    /// Joins a window to a session or the helper of another Mac. From then on the bytes only pass by.
    func join(_ w: Wire, _ t: Through) {
        guard let c = hub.open(t.mac, (try? JSONEncoder().encode(t)) ?? Data()) else {
            if t.session == nil { var r = AgentAnswer(); r.problem = "That Mac can't be reached just now."; w.send(.answer, json: r) }; w.pass { _ in }; hub.queue.asyncAfter(deadline: .now() + 0.2) { w.close() }; return
        }
        let was = w.onClose; w.onClose = { was?(); c.close() }; Relay.fill(w, from: c); c.onClose = { w.close() }; c.onRoom = { w.rest(false) }
        w.pass { d in c.send(d); if c.isFull { w.rest(true) } }
    }
    /// The other end may send more only as fast as this one reads.
    static func fill(_ w: Wire, from c: Channel) {
        var owed = 0; c.onData = { d in owed += d.count; w.put(d); if w.pending < 4 << 20 { c.took(owed); owed = 0 } }; w.onDrained = { if owed > 0 { c.took(owed); owed = 0 } }
    }
    fileprivate func gone(_ d: Door) { doors.removeAll { $0 === d } }
    func close() { doors.forEach { $0.shut() }; windows = [] }

    /// Whether another Mac may know of this session at all.
    fileprivate func shows(_ id: String) -> Bool { guard SessionInfo.isID(id), let r = try? JSONDecoder().decode(Record.self, from: Data(contentsOf: places.record(id))) else { return false }; return r.info.isPrivate != true }
}

/// One stream from another Mac.
private final class Door: @unchecked Sendable {
    let mac: PairedMac
    private unowned let relay: Relay
    private let channel: Channel, packets = Packets(most: 16 << 20)
    private var access: Access, wire: Wire?, waiting: [(Kind, Data)] = [], size = 0

    init(_ r: Relay, _ c: Channel, _ m: PairedMac, _ note: Data) {
        relay = r; channel = c; mac = m; access = m.access; let t = try? JSONDecoder().decode(Through.self, from: note)
        c.onClose = { [weak self] in self?.shut() }
        c.onData = { [weak self] d in guard let self else { return }; c.took(d.count); self.packets.add(d); self.packets.take { self.hear($0, $1); return true }; if self.packets.isBroken { self.shut() } }
        guard let id = t?.session else { if t == nil { r.hub.queue.async { self.shut() } }; return }
        guard r.shows(id), let fd = try? Socket.connect(r.places.socket(id).path) else { r.hub.queue.async { self.shut() }; return }
        let w = Wire(fd, r.hub.queue); wire = w; w.onClose = { [weak self] in self?.shut() }; w.start(); c.onRoom = { [weak w] in w?.rest(false) }
        w.pass { [weak w] d in c.send(d); if c.isFull { w?.rest(true) } }
    }
    func shut() { let w = wire; wire = nil; w?.onClose = nil; w?.close(); channel.close(); waiting = []; relay.gone(self) }
    /// The person changed what this Mac may do. Nil means that it was removed.
    func allow(_ a: Access?) {
        guard let a else { shut(); return }; access = a; if a == .asks { return }
        let w = waiting; waiting = []; size = 0; if a == .types { w.forEach { hear($0, $1) } }
    }
    private func hear(_ k: Kind, _ d: Data) {
        if k == .ask { if wire == nil { ask(d) }; return }; guard let wire else { return }
        switch k {
        case .hello: guard var h = try? JSONDecoder().decode(Hello.self, from: d) else { shut(); return }; h.mac = mac.name; h.app = "Scintora"; wire.send(.hello, json: h)
        case .again: wire.send(.again)
        case .size, .draft: if access == .types { wire.send(k, d) }
        case .keys, .restart, .end, .clear, .resetDisplay:
            switch access {
            case .types: wire.send(k, d)
            // What was typed waits here for the answer, and is thrown away if it is no.
            case .asks: if size + d.count < 64 << 10 { waiting.append((k, d)); size += d.count + 16 }; relay.hub.beg(mac.id)
            case .watches: break
            }
        default: break // colors: programs are told the colors of the Mac they run on
        }
    }
    private func ask(_ d: Data) {
        guard var a = try? JSONDecoder().decode(AgentAsk.self, from: d) else { return }; let mine = access, c = channel, r = relay, q = relay.hub.queue
        @Sendable func say(_ x: AgentAnswer) { var x = x; x.access = mine; x.sessions.removeAll { $0.info.isPrivate == true }; c.send(Packets.pack(.answer, json: x)) }
        func no(_ why: String) { var x = AgentAnswer(); x.problem = why; say(x) }
        switch a.what {
        case .hello, .list: break
        case .stop: no("Another Mac can't stop the helper."); return
        case .open, .remove, .rename, .change:
            if access == .asks { r.hub.beg(mac.id); no("That Mac asks first. Allow typing there, then try again."); return }
            guard access == .types else { no("That Mac allows watching only."); return }
            if let id = a.session?.id ?? a.id, FileManager.default.fileExists(atPath: r.places.record(id).path), !r.shows(id) { no("That is not a session."); return }
            if a.what == .open, var s = a.session { // folders and shells are those of this Mac
                var isFolder: ObjCBool = false; if s.folder.isEmpty || !FileManager.default.fileExists(atPath: s.folder, isDirectory: &isFolder) || !isFolder.boolValue { s.folder = NSHomeDirectory() }
                if let x = s.start?.shell, !x.isEmpty, !FileManager.default.isExecutableFile(atPath: x) { s.start?.shell = "" }; s.isPrivate = nil; a.session = s
            }
        }
        let b = a; r.work.async { let x = r.answer(b); q.async { say(x) } }
    }
}

/// The window's line to the helper for everything about other Macs. News arrives on a queue of its own.
public final class NetClient: @unchecked Sendable {
    private let queue = DispatchQueue(label: "scintora.net.client"), wire: Wire
    public init(_ p: Places, onState: @escaping @Sendable (NetState) -> Void, onClose: @escaping @Sendable () -> Void) throws {
        wire = Wire(try Socket.connect(p.agentSocket.path), queue)
        queue.sync { wire.onPacket = { k, d in if k == .netState, let s = try? JSONDecoder().decode(NetState.self, from: d) { onState(s) } }; wire.onClose = onClose; wire.start(); wire.send(.net, json: NetAsk(.watch)) }
    }
    deinit { let w = wire; queue.async { w.onClose = nil; w.close() } }
    public func send(_ a: NetAsk) { queue.async { self.wire.send(.net, json: a) } }
}
