// What the window shows and what its buttons do. Everything that waits for the helper happens away from the main thread.
import AppKit
import Observation
import SystemConfiguration
import ScintoraCore
import ScintoraHolder
import ScintoraRender

@MainActor @Observable public final class AppModel {
    public enum Page: String, CaseIterable, Sendable { case terminal = "Terminal", macs = "Macs", settings = "Settings" }
    public enum Question: Equatable, Sendable { case restart(String), delete(String), uninstall }
    public enum HelperState: Equatable, Sendable { case starting, loginItem, direct, failed(String) }

    public var page = Page.terminal
    public var settings: AppSettings { didSet { guard settings != oldValue else { return }; if !still { store.settings = settings }; if settings.fontFamily != oldValue.fontFamily || settings.fontSize != oldValue.fontSize { font = TerminalFont(family: settings.fontFamily, size: settings.fontSize) }; paint() } }
    public var book: SessionBook { didSet { if !still, book != oldValue { store.set("book", book) } } }
    public var status: [String: SessionStatus] = [:]
    public var helper = HelperState.starting
    public var question: Question?
    public var problem: String?
    public var renaming: String?
    public var macIsDark: Bool { didSet { if macIsDark != oldValue { paint() } } }
    public private(set) var font: TerminalFont
    public var feed: (any TerminalFeed)?
    public let macName: String
    let still: Bool
    @ObservationIgnored weak var terminal: TerminalView?
    private let store: Preferences, places: Places, bundled: URL?
    @ObservationIgnored private var watchers: [String: SessionMirror] = [:]
    @ObservationIgnored private var shown: SessionMirror?
    @ObservationIgnored private var connecting: Set<String> = []
    @ObservationIgnored private var tries: [String: Int] = [:]

    public init(store: Preferences = Preferences(), places: Places = .standard, bundled: URL? = nil, macName: String = AppModel.thisMac, still: Bool = false) {
        self.store = store; self.places = places; self.bundled = bundled; self.macName = macName; self.still = still
        let s = store.settings; settings = s; font = TerminalFont(family: s.fontFamily, size: s.fontSize); macIsDark = true
        var b = store.value("book", SessionBook.self) ?? SessionBook(macName: macName); b.addGroup(MacGroup(id: SessionBook.here, name: macName)); b.rename(group: SessionBook.here, macName); book = b
    }
    public nonisolated static var thisMac: String { (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "This Mac" }
    public var theme: Theme { settings.theme.theme(macIsDark: macIsDark) }
    public var chosen: SessionStatus? { book.chosen.flatMap { status[$0] } }
    public var running: Int { status.values.filter { $0.state == .running }.count }
    private func paint() { let c = theme.terminal; shown?.setColors(c); terminal?.refresh() }
    /// Says what went wrong instead of hiding it, and leaves the main thread free meanwhile.
    private func away<T: Sendable>(_ f: @escaping @Sendable () throws -> T, _ then: @escaping @MainActor (T) -> Void) { Task { do { then(try await Task.detached(priority: .userInitiated) { try f() }.value) } catch { problem = "\(error)" } } }

    // MARK: Start

    public func begin() {
        guard !still else { return }; helper = .starting; let p = places, b = bundled
        Task {
            do {
                let (way, all) = try await Task.detached(priority: .userInitiated) { () -> (Bool, [SessionStatus]) in
                    if let b { try Helper.ensure(bundled: b, places: p) }; let launchd = try AgentClient(p).ask(.init(.hello)).launchd; return (launchd, try AgentClient(p).ask(.init(.list)).sessions)
                }.value
                helper = way ? .loginItem : .direct; status = Dictionary(all.map { ($0.id, $0) }) { a, _ in a }; book.match(all.map(\.id))
                for s in all where s.state != .gone { watch(s.id) }
                if all.isEmpty { new() } else if let c = book.chosen { choose(c) }
            } catch { helper = .failed("\(error)") }
        }
    }

    // MARK: Sessions

    public func new(name: String? = nil, command: [String] = []) {
        page = .terminal; let folder = chosen.flatMap { $0.folder.isEmpty ? nil : $0.folder } ?? NSHomeDirectory(), s = SessionInfo(name: name ?? nextName(), command: command, folder: folder), size = terminal?.grid, p = places
        away({ try AgentClient(p).ask(.init(.open, session: s, size: size)).sessions[0] }) { r in self.status[r.id] = r; self.book.add(r.id); self.watch(r.id); self.choose(r.id) }
    }
    func nextName() -> String { let have = Set(status.values.map(\.info.name)); return (1...).lazy.map { $0 == 1 ? "Shell" : "Shell \($0)" }.first { !have.contains($0) }! }
    public func choose(_ id: String) {
        guard book.group(of: id) != nil else { return }; book.chosen = id; page = .terminal; if still { return }
        guard shown?.id != id || shown?.isAlive == false else { return }
        shown?.close(); shown = nil; feed = nil; guard status[id]?.state != .gone else { return }; connect(id, view: true)
    }
    public func choose(number n: Int) { let all = book.groups.flatMap(\.sessions); if all.indices.contains(n) { choose(all[n]) } }
    public func step(_ by: Int) { let all = book.groups.flatMap(\.sessions); if let c = book.chosen, let i = all.firstIndex(of: c) { choose(all[(i + by + all.count) % all.count]) } }
    private func watch(_ id: String) { if watchers[id] == nil { connect(id, view: false) } }
    private func connect(_ id: String, view: Bool) {
        let key = (view ? "v" : "w") + id; guard connecting.insert(key).inserted else { return }
        let p = places, c = theme.terminal, news = News(), me = Me(self)
        Task {
            let m = try? await Task.detached(priority: .userInitiated) { try SessionMirror(id: id, places: p, app: "Scintora", view: view, colors: c) { e in news.take(e) { e in me.model?.hear(id, view, e) } } }.value
            connecting.remove(key)
            guard let m else { again(id, view); return }
            guard book.group(of: id) != nil, !view || book.chosen == id else { m.close(); return }
            if view { shown?.close(); shown = m; feed = m } else { watchers[id]?.close(); watchers[id] = m }
            if !m.isAlive { hear(id, view, .closed) } // it closed before it was kept
        }
    }
    /// A holder is missing only when it was ended, or when the Mac was restarted.
    private func again(_ id: String, _ view: Bool) {
        let n = tries[id, default: 0]; guard book.group(of: id) != nil, !view || book.chosen == id else { return }
        guard n < 6 else { tries[id] = nil; status[id]?.state = .gone; if book.chosen == id { feed = nil }; return }
        tries[id] = n + 1; Task { try? await Task.sleep(for: .milliseconds(150 << n)); connect(id, view: view) }
    }
    private func hear(_ id: String, _ view: Bool, _ e: SessionMirror.Event) {
        switch e {
        case .changed: if view, book.chosen == id { tries[id] = nil; terminal?.refresh() }
        case .status(let s): if !view, book.group(of: id) != nil, status[id] != s { tries[id] = nil; status[id] = s }
        case .bell: if view, book.chosen == id { NSSound.beep() }
        case .closed: if view, shown?.id == id { shown = nil; if book.chosen == id { feed = nil; again(id, true) } } else if !view, watchers.removeValue(forKey: id) != nil { again(id, false) }
        }
    }
    /// Starts a session again whose holder went away with the Mac's restart.
    public func reopen(_ id: String) { guard let s = status[id]?.info else { return }; let p = places; away({ try AgentClient(p).ask(.init(.open, session: s)).sessions[0] }) { r in self.status[id] = r; self.tries[id] = nil; self.watch(id); if self.book.chosen == id { self.shown = nil; self.choose(id) } } }
    public func rename(_ id: String, _ name: String) { renaming = nil; let n = name.trimmingCharacters(in: .whitespacesAndNewlines), p = places; guard !n.isEmpty, n != status[id]?.info.name else { return }; status[id]?.info.name = String(n.prefix(80)); away({ try AgentClient(p).ask(.init(.rename, id: id, name: String(n.prefix(80)))) }) { _ in } }

    // MARK: Controls

    public func interrupt() { terminal?.interrupt() }
    public func clear() { shown?.clear() }
    public func resetDisplay() { shown?.resetDisplay() }
    public func answer(_ q: Question) {
        question = nil
        switch q {
        case .restart(let id): if status[id]?.state == .gone { reopen(id) } else { watchers[id]?.restart() }
        case .delete(let id):
            let p = places; if shown?.id == id { shown?.close(); shown = nil; feed = nil }; watchers.removeValue(forKey: id)?.close(); book.remove(id); status[id] = nil; if let c = book.chosen { let page = page; choose(c); self.page = page }
            away({ try AgentClient(p).ask(.init(.remove, id: id)) }) { _ in }
        case .uninstall: shown?.close(); shown = nil; feed = nil; watchers.values.forEach { $0.close() }; watchers = [:]; book.match([]); status = [:]; let p = places; away({ Helper.remove(p) }) { NSApp.terminate(nil) }
        }
    }
    public func words(_ q: Question) -> (title: String, text: String, button: String) {
        func program(_ id: String) -> String { let s = status[id]; guard s?.state == .running else { return "Nothing is running in it." }; return "\((s?.program).flatMap { $0.isEmpty ? nil : $0 } ?? "Its program") is running and will be ended." }
        func name(_ id: String) -> String { status[id]?.info.name ?? "this session" }
        switch q {
        case .restart(let id): return ("Restart “\(name(id))”?", program(id) + " A new shell starts in the same place, and the text above stays.", "Restart")
        case .delete(let id): return ("Delete “\(name(id))”?", program(id) + " Its output is removed as well.", "Delete")
        case .uninstall: return ("End every session and remove the helper?", "\(running) running \(running == 1 ? "session" : "sessions") will be ended. Scintora then quits, and you can put it in the Trash. Opening it again installs the helper again.", "End and Remove")
        }
    }
}
/// Hands events to the main thread. Many screen changes in a row become one.
private final class News: @unchecked Sendable {
    private let lock = NSLock(); private var waiting = false
    func take(_ e: SessionMirror.Event, _ f: @escaping @MainActor @Sendable (SessionMirror.Event) -> Void) {
        if case .changed = e { guard lock.withLock({ defer { waiting = true }; return !waiting }) else { return }; DispatchQueue.main.async { self.lock.withLock { self.waiting = false }; f(e) } } else { DispatchQueue.main.async { f(e) } }
    }
}
private final class Me: @unchecked Sendable { @MainActor weak var model: AppModel?; @MainActor init(_ m: AppModel) { model = m } }
