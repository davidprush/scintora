// The login item: it starts holders, knows which exist, and keeps the links to other Macs. If it stops, every session goes on without it.
import Foundation
import ScintoraCore
import ScintoraNet
import SystemConfiguration

public final class Agent: @unchecked Sendable {
    private let places: Places, launchd: Bool, identity: String, helper: URL
    private let queue: DispatchQueue, work = DispatchQueue(label: "scintora.agent.work", attributes: .concurrent), ready = DispatchGroup()
    private var listener: Listener?, wires: [Wire] = [], relay: Relay?, trouble = ""
    private let onStop: () -> Void
    public init(places: Places, launchd: Bool, name: String? = nil, wiring: any Wiring = RealWiring(), helper: URL = Helper.executable, onStop: @escaping () -> Void) throws {
        self.places = places; self.launchd = launchd; self.onStop = onStop; self.helper = helper; identity = Helper.identity(of: helper) ?? ""
        try places.prepare(); signal(SIGCHLD, SIG_IGN); var why = "", hub: Hub?
        do { let s = SettingsStore(folder: places.root); hub = try Hub(folder: places.network, name: name ?? Self.macName, wiring: wiring) { s.peek().network } } catch { why = "\(error)" }
        // One queue for both, so that a stream passes from the network to a session without waiting for another.
        queue = hub?.queue ?? DispatchQueue(label: "scintora.agent"); trouble = why
        if let hub { relay = Relay(hub, places: places, work: work) { [weak self] in self?.answer($0) ?? AgentAnswer() } }
        listener = try Listener(places.agentSocket.path, queue) { [weak self] fd in self?.admit(fd) }
        hub?.start(); ready.enter(); work.async { [weak self] in guard let self else { return }; self.bringBack(); self.ready.leave(); self.tidy() }
    }
    static var macName: String { ProcessInfo.processInfo.environment["SCINTORA_MAC_NAME"] ?? (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac" }
    private func admit(_ fd: Int32) {
        let w = Wire(fd, queue); wires.append(w)
        w.onClose = { [weak self, unowned w] in self?.wires.removeAll { $0 === w }; self?.relay?.left(w) }
        w.onPacket = { [weak self, unowned w] k, d in
            guard let self else { return }
            if k == .net, let a = try? JSONDecoder().decode(NetAsk.self, from: d) { if let r = self.relay { r.hear(a, w) } else { var s = NetState(); s.problem = self.trouble; w.send(.netState, json: s) }; return }
            if k == .through, let t = try? JSONDecoder().decode(Through.self, from: d) { if let r = self.relay { r.join(w, t) } else { w.close() }; return }
            guard k == .ask, let a = try? JSONDecoder().decode(AgentAsk.self, from: d) else { return }
            let to = w; self.work.async { let r = self.answer(a); self.queue.async { to.send(.answer, json: r); if a.what == .stop { self.listener?.stop(); self.listener = nil; self.relay?.close(); self.relay?.hub.quit(); self.queue.asyncAfter(deadline: .now() + 0.1) { self.onStop() } } } }
        }
        w.start()
    }
    private func answer(_ a: AgentAsk) -> AgentAnswer {
        var r = AgentAnswer(); r.pid = getpid(); r.helper = identity; r.launchd = launchd
        do {
            switch a.what {
            case .hello, .stop: break
            case .list: _ = ready.wait(timeout: .now() + 9); r.sessions = list()
            case .open:
                guard let s = a.session, SessionInfo.isID(s.id) else { throw HolderError("That session has no valid name.") }
                if !FileManager.default.fileExists(atPath: places.record(s.id).path) { try Places.write(JSONEncoder().encode(Record(info: s, size: a.size)), to: places.record(s.id)) }
                try startHolder(s.id); r.sessions = [try wait(s.id)]
            case .remove:
                guard let id = a.id, SessionInfo.isID(id) else { throw HolderError("That is not a session.") }
                if let m = try? SessionMirror(id: id, places: places, app: "agent", view: false, onEvent: { _ in }) { m.end(); let until = Date.now + 4; while m.isAlive, .now < until { usleep(20_000) }; m.close() }
                try? FileManager.default.removeItem(at: places.record(id)); unlink(places.socket(id).path); Kept.forget(id, places)
            case .rename:
                guard let id = a.id, SessionInfo.isID(id), let n = a.name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty, n.count <= 80 else { throw HolderError("A name needs 1 to 80 letters.") }
                var x = try JSONDecoder().decode(Record.self, from: Data(contentsOf: places.record(id))); x.info.name = n; try Places.write(JSONEncoder().encode(x), to: places.record(id))
            case .change: // its holder reads the record again within a second
                guard let s = a.session, SessionInfo.isID(s.id) else { throw HolderError("That is not a session.") }
                var x = try JSONDecoder().decode(Record.self, from: Data(contentsOf: places.record(s.id))); x.info.profile = s.profile; x.info.start = s.start; try Places.write(JSONEncoder().encode(x), to: places.record(s.id))
            }
        } catch { r.problem = "\(error)" }
        return r
    }
    /// A record without a holder is a session that went down with the Mac. Each gets a holder again, and that one decides what may run.
    private func bringBack() {
        let gone = records().filter { (try? wait($0.info.id, for: 0.5)) == nil }
        for r in gone { if r.info.isPrivate == true { try? FileManager.default.removeItem(at: places.record(r.info.id)); Kept.forget(r.info.id, places) } else { try? Helper.spawn(["hold", r.info.id], path: helper, places: places) } }
        let until = Date.now + 8; for r in gone where r.info.isPrivate != true { while .now < until, (try? wait(r.info.id, for: 0.5)) == nil { usleep(40_000) } }
    }
    private func records() -> [Record] {
        let f = (try? FileManager.default.contentsOfDirectory(at: places.sessions, includingPropertiesForKeys: nil)) ?? []
        return f.filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasPrefix(".") }.compactMap { try? JSONDecoder().decode(Record.self, from: Data(contentsOf: $0)) }.sorted { ($0.info.created, $0.info.id) < ($1.info.created, $1.info.id) }
    }
    private func list() -> [SessionStatus] {
        let r = records(), box = Box([Int: SessionStatus]())
        DispatchQueue.concurrentPerform(iterations: r.count) { i in let s = (try? self.wait(r[i].info.id, for: 1)) ?? SessionStatus(info: r[i].info, state: .gone); box.change { $0[i] = s } }
        return r.indices.compactMap { box.value[$0] }
    }
    private func wait(_ id: String, for limit: TimeInterval = 8) throws -> SessionStatus {
        let until = Date.now + limit
        repeat {
            if let m = try? SessionMirror(id: id, places: places, app: "agent", view: false, onEvent: { _ in }) { defer { m.close() }; while .now < until { if let s = m.status { return s }; usleep(4_000) } }
            else if limit <= 1 { break } else { usleep(20_000) }
        } while .now < until
        throw HolderError("The session did not start.")
    }
    private func startHolder(_ id: String) throws {
        if (try? wait(id, for: 1)) != nil { return }
        try Helper.spawn(["hold", id], path: helper, places: places)
    }
    /// Removes copies of the helper that no session uses any more.
    private func tidy() {
        let used = Set(list().map(\.helper) + [identity])
        for u in (try? FileManager.default.contentsOfDirectory(at: places.helpers, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent.count == Helper.length && !used.contains(u.lastPathComponent) { try? FileManager.default.removeItem(at: u) }
    }
}
final class Box<T>: @unchecked Sendable { private let l = NSLock(); private var v: T; init(_ v: T) { self.v = v }; var value: T { l.withLock { v } }; func change(_ f: (inout T) -> Void) { l.withLock { f(&v) } } }
