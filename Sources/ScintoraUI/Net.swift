// The app's side of other Macs: what the helper says about them, their sessions in the list, and pairing. The links themselves are the helper's.
import AppKit
import ScintoraCore
import ScintoraHolder
import ScintoraNet

extension AppModel {
    public enum Reach: Equatable, Sendable { case here, coming, away }

    // MARK: Names

    /// One of another Mac's sessions carries that Mac's name in front of its own.
    nonisolated static func far(_ s: SessionStatus, _ mac: String?) -> SessionStatus { guard let mac else { return s }; var s = s; s.info.id = mac + "/" + s.info.id; return s }
    /// Asks the helper here or the one on another Mac.
    nonisolated static func ask(_ p: Places, _ mac: String?, _ a: AgentAsk) throws -> AgentAnswer {
        var a = a; a.id = a.id.map { SessionBook.parts($0).id }; if let s = a.session { a.session?.id = SessionBook.parts(s.id).id }
        var r = try AgentClient(p, on: mac).ask(a); r.sessions = r.sessions.map { far($0, mac) }; return r
    }
    public func mac(_ id: String?) -> MacState? { id.flatMap { i in net.macs.first { $0.id == i } } }
    public func mac(of session: String) -> MacState? { mac(SessionBook.parts(session).mac) }
    public func name(of mac: String) -> String { self.mac(mac)?.name ?? book.groups.first { $0.id == mac }?.name ?? "the other Mac" }
    func isHere(_ mac: String) -> Bool { self.mac(mac)?.presence == .here }
    func isQuiet(_ id: String) -> Bool { SessionBook.parts(id).mac.map { quiet.contains($0) || far[$0] == .watches } ?? false }
    /// What may be done in a session. Everything, when it runs here.
    public func access(to id: String) -> Access { SessionBook.parts(id).mac.flatMap { far[$0] } ?? .types }
    public func reach(_ id: String) -> Reach { guard let m = SessionBook.parts(id).mac else { return .here }; return switch mac(m)?.presence { case .here: .here; case .coming: .coming; default: .away } }
    public var macs: Int { net.macs.filter { $0.presence == .here }.count }
    /// A Mac that tried to type here and has to be allowed first.
    public var asking: MacState? { net.macs.first(where: \.wantsToType) }

    // MARK: The helper's news

    func joinNet() {
        guard !still else { return }; let p = places, me = Weakly(self); line = nil
        Task {
            let c = try? await Task.detached { try NetClient(p, onState: { s in DispatchQueue.main.async { me.model?.hear(s) } }, onClose: { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { me.model?.lostNet() } }) }.value
            if let c { line = c; if pairing { c.send(.init(.openPairing)) } } else { try? await Task.sleep(for: .seconds(2)); if case .failed = helper { return }; joinNet() }
        }
        if lister == nil { lister = Task { [weak self] in while !Task.isCancelled { try? await Task.sleep(for: .seconds(NSApp?.isActive == true ? 3 : 10)); guard let self else { return }; for m in self.net.macs where m.presence == .here { self.list(m.id) } } } }
    }
    private func lostNet() { guard line != nil else { return }; line = nil; for m in net.macs { hush(m.id) }; joinNet() }
    func hear(_ s: NetState) {
        let old = net; if s != net { net = s }; let known = Set(s.macs.map(\.id))
        for g in Set(book.groups.map(\.host)) where g != SessionBook.here && !known.contains(g) { let gone = book.sessions(on: g); gone.forEach(forget); book.forget(mac: g); far[g] = nil; quiet.remove(g) }
        for m in s.macs {
            if !book.groups.contains(where: { $0.id == m.id }) { book.addGroup(MacGroup(id: m.id, name: m.name)) } else if book.groups.first(where: { $0.id == m.id })?.name != m.name { book.follow(macName: m.name, of: m.id) }
            let was = old.macs.first { $0.id == m.id }?.presence
            if m.presence == .here { if was != .here { if quiet.contains(m.id) { quiet.remove(m.id) }; wake(m.id); list(m.id) } } else if was == .here || was == nil { hush(m.id) }
        }
        if let a = asking, old.macs.first(where: { $0.id == a.id })?.wantsToType != true { NSApp?.requestUserAttention(.criticalRequest) }
        if pairing, let done = s.pairing, done.stage == .done, old.pairing?.stage != .done { list(done.id) }
    }
    private func wake(_ mac: String) { for (id, m) in allMirrors where SessionBook.parts(id).mac == mac { m.mute(isQuiet(id)); follow(id) } }
    /// A change of link takes less than a second. After three without any link, typing stops until the Mac is back.
    private func hush(_ mac: String) { Task { try? await Task.sleep(for: .seconds(3)); guard !isHere(mac) || line == nil, self.mac(mac) != nil else { return }; quiet.insert(mac); wake(mac) } }
    /// Reads which sessions the other Mac has, and connects those that are not connected.
    func list(_ mac: String) {
        guard isHere(mac), listing.insert(mac).inserted else { return }; let p = places, from = Date.now
        Task {
            let r = try? await Task.detached(priority: .utility) { try AppModel.ask(p, mac, .init(.list)) }.value; listing.remove(mac); guard let r, isHere(mac) else { return }
            if let a = r.access, far[mac] != a { far[mac] = a; wake(mac) }; take(r.sessions, of: mac, asked: from)
            for s in r.sessions where s.state != .gone && book.group(of: s.id) != nil { watch(s.id) }; if page == .terminal { connectShown() }
        }
    }
    /// Puts another Mac's sessions into the list as they are there now. What was opened or deleted here a moment ago is left alone.
    func take(_ all: [SessionStatus], of mac: String, asked: Date = .now) {
        touched = touched.filter { asked.timeIntervalSince($0.value) < 6 }; let ids = all.map(\.id), now = book.sessions(on: mac)
        for id in now where !ids.contains(id) && touched[id] == nil { forget(id) }
        var b = book; for s in all where touched[s.id] == nil || now.contains(s.id) { b.add(s.id, to: mac); if status[s.id] == nil || status[s.id]?.state == .gone { status[s.id] = s; again(s.id) } }; if b != book { book = b }; all.forEach(remember)
    }
    /// Its name is kept, so the list can still show it while that Mac is away.
    func remember(_ s: SessionStatus) { guard isElsewhere(s.id), book.group(of: s.id) != nil, book.far?[s.id]?.name != s.info.name else { return }; var f = book.far ?? [:]; f[s.id] = FarNote(name: s.info.name, profile: f[s.id]?.profile); book.far = f }

    // MARK: What the buttons do

    /// The line goes away with the window, and then the helper lets nobody pair any more.
    public func openPairing() { pairing = true; line?.send(.init(.openPairing)) }
    public func closePairing() { pairing = false; line?.send(.init(.closePairing)) }
    public func pair(_ to: String) { line?.send(.init(.pair, address: to)) }
    public func confirm(_ a: Access) { line?.send(.init(.confirm, access: a)) }
    public func deny() { line?.send(.init(.deny)) }
    public func allow(_ mac: String, _ a: Access) { line?.send(.init(.access, mac: mac, access: a)); if let i = net.macs.firstIndex(where: { $0.id == mac }) { net.macs[i].access = a; net.macs[i].wantsToType = false } }
    public func connect(_ mac: String) { line?.send(.init(.connect, mac: mac)) }
    public func newSession(on mac: String) { new(group: mac) }
}
private final class Weakly: @unchecked Sendable { @MainActor weak var model: AppModel?; @MainActor init(_ m: AppModel) { model = m } }
