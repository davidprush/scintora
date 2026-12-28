// What the window shows and what its buttons do. Everything that waits for the helper happens away from the main thread.
import AppKit
import Observation
import SystemConfiguration
import ScintoraAI
import ScintoraBridge
import ScintoraCore
import ScintoraHolder
import ScintoraNet
import ScintoraRender

@MainActor @Observable public final class AppModel {
    public enum Page: String, CaseIterable, Sendable { case terminal = "Terminal", macs = "Macs", settings = "Settings" }
    public enum Question: Equatable, Sendable { case restart(String), delete(String), deleteGroup(String), deleteProfile(String), revoke(String), uninstall }
    public enum HelperState: Equatable, Sendable { case starting, loginItem, direct, failed(String) }

    public var page = Page.terminal
    public var chrome = ChromeState() { didSet { if chrome != oldValue, settings.general.chrome != chrome { settings.general.chrome = chrome } } }
    public var liveSidebarWidth: Double?
    public var sidebarWidth: Double { liveSidebarWidth ?? settings.general.sidebarWidth }
    public func previewSidebarWidth(_ w: Double) { liveSidebarWidth = GeneralSettings.clampSidebarWidth(w) }
    public func commitSidebarWidth(_ w: Double) { let clamped = GeneralSettings.clampSidebarWidth(w); liveSidebarWidth = nil; if settings.general.sidebarWidth != clamped { settings.general.sidebarWidth = clamped } }
    public func resetSidebarWidth() { liveSidebarWidth = nil; if settings.general.sidebarWidth != GeneralSettings.defaultSidebarWidth { settings.general.sidebarWidth = GeneralSettings.defaultSidebarWidth } }
    public func toggleSidebar() { chrome.toggleSidebar() }
    public func toggleTopBar() { chrome.toggleTopBar() }
    public func toggleExpandTerminal() { chrome.toggleExpand() }
    public func recordWindowFrame(_ frame: WindowFrame) {
        guard frame.isValid, settings.general.windowFrame != frame else { return }
        settings.general.windowFrame = frame
    }
    public func menuTitle(for c: AppCommand) -> String {
        switch c {
        case .toggleSidebar: chrome.showsSidebar ? "Hide Sessions Sidebar" : "Show Sessions Sidebar"
        case .toggleTopBar: chrome.showsTopBar ? "Hide Top Bar" : "Show Top Bar"
        case .toggleExpand: chrome.isExpanded ? "Restore Panes" : "Expand Terminal"
        default: c.title
        }
    }
    public var section = SettingsSection.profiles
    public var profileTab = ProfileTab.text
    public var sought = ""
    public var editing = "standard"
    public var settings: ScintoraSettings { didSet { if settings != oldValue { saveSoon(); if settings.ai != oldValue.ai { modelsChanged(oldValue.ai) }; if settings.shortcuts != oldValue.shortcuts || settings.general.numberKeys != oldValue.general.numberKeys { keysChanged?() }; if settings.network != oldValue.network { netChanged = true }; if settings.bridge != oldValue.bridge { syncBridge() }; pass(from: oldValue) } } }
    public var book: SessionBook { didSet { if book != oldValue { saveSoon() } } }
    /// Which sessions are on screen, and how they share the window. Nil shows none.
    public var layout: Pane? { didSet { if layout != oldValue { saveSoon() } } }
    public var status: [String: SessionStatus] = [:]
    public var helper = HelperState.starting
    public var question: Question?
    public var problem: String?
    public var renaming: String?
    public var finding = false
    public var notice: String?
    /// Sessions that rang or wrote something while nobody looked at them.
    public var rang: Set<String> = []
    public var news: Set<String> = []
    public var macIsDark: Bool { didSet { if macIsDark != oldValue { pass(from: settings) } } }
    /// Whether the window is in front. Pictures always draw it as the front window.
    public var inFront = true
    public var feeds: [String: any TerminalFeed] = [:]
    /// Everything the helper knows about other Macs.
    public var net = NetState()
    /// What this Mac may do on each of them.
    public var far: [String: Access] = [:]
    /// The sheet that pairs two Macs is open.
    public var pairing = false
    /// Macs that have been out of reach for a moment, so nothing is typed there.
    public var quiet: Set<String> = []
    @ObservationIgnored var line: NetClient?
    @ObservationIgnored var listing: Set<String> = []
    @ObservationIgnored var touched: [String: Date] = [:]
    @ObservationIgnored var lister: Task<Void, Never>?
    @ObservationIgnored private var netChanged = false
    public let macName: String
    public let still: Bool
    /// A picture taken of a real window draws the terminal as the app does.
    public var live = false
    /// What the search for models found, runner by runner.
    public var reports: [RunnerReport] = []
    public var isLooking = false
    public var lookedAt: Date?
    public var index = CommandIndex()
    public var prompts: [String: PromptModel] = [:]
    @ObservationIgnored public var pastLines: [PastCommand] = []
    @ObservationIgnored var pastRead = 0
    @ObservationIgnored var learnedAt: Date?
    @ObservationIgnored var lookAgain: Task<Void, Never>?
    @ObservationIgnored let host = ModelHost()
    /// Tests answer here instead of a model.
    @ObservationIgnored var adapter: ((FoundModel) throws -> any Adapter)?
    @ObservationIgnored var editors = NSMapTable<NSString, PromptEditor>.strongToWeakObjects()
    @ObservationIgnored var terminals = NSMapTable<NSString, TerminalView>.strongToWeakObjects()
    @ObservationIgnored var keysChanged: (() -> Void)?
    @ObservationIgnored var onBringToFront: (() -> Void)?
    @ObservationIgnored var bridgeServer: BridgeServer?
    @ObservationIgnored private var mirrors: [String: SessionMirror] = [:]
    @ObservationIgnored private var watchers: [String: SessionMirror] = [:]
    @ObservationIgnored private var connecting: Set<String> = []
    @ObservationIgnored private var tries: [String: Int] = [:]
    private var fontsFound = 0
    @ObservationIgnored private var fonts: [String: TerminalFont] = [:]
    @ObservationIgnored private var looked: [String: UInt64] = [:]
    @ObservationIgnored private var writtenBytes: [String: UInt64] = [:]
    @ObservationIgnored private var bgImages: [String: NSImage] = [:]
    @ObservationIgnored private let saveQueue = DispatchQueue(label: "app.scintora.settings.save", qos: .utility)
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var unsaved = false
    private let store: SettingsStore, bundled: URL?
    let places: Places

    public init(places: Places = .standard, bundled: URL? = nil, macName: String = AppModel.thisMac, still: Bool = false, settings given: ScintoraSettings? = nil) {
        self.places = places; self.bundled = bundled; self.macName = macName; self.still = still; store = SettingsStore(folder: places.root)
        var s = given ?? ScintoraSettings(), note: String?
        if given == nil, !still { let (r, how) = store.load(); s = r; switch how { case .damaged(let f): note = "The settings could not be read, so the usual ones are used. The old file was kept as \(f)."; case .newer(let f): note = "The settings were made by a newer Scintora. What this version knows was taken over, and the file was kept as \(f)."; default: break } }
        settings = s; chrome = s.general.chrome; macIsDark = true; editing = s.defaultProfile; layout = s.layout; notice = note
        var b = s.book ?? SessionBook(macName: macName); b.addGroup(MacGroup(id: SessionBook.here, name: macName)); b.follow(macName: macName); book = b
    }
    public nonisolated static var thisMac: String { (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "This Mac" }
    public var theme: Theme { settings.general.theme.theme(macIsDark: macIsDark) }
    public var chosen: SessionStatus? { book.chosen.flatMap { status[$0] } }
    public var running: Int { status.values.filter { $0.state == .running }.count }
    public var terminal: TerminalView? { book.chosen.flatMap { terminals.object(forKey: $0 as NSString) } }
    public var feed: (any TerminalFeed)? { book.chosen.flatMap { feeds[$0] } }

    // MARK: Settings

    public func profile(of id: String?) -> Profile { settings.profile(id.flatMap { book.far?[$0]?.profile ?? status[$0]?.info.profile }) }
    public func colors(of p: Profile) -> TerminalColors { p.colors(p.theme(settings.general.theme, macIsDark: macIsDark)) }
    public func font(of p: Profile) -> TerminalFont {
        _ = fontsFound; let k = "\(p.fontFamily)|\(p.fontSize)|\(p.lineHeight)|\(p.letterSpacing)|\(p.smooth)"; if let f = fonts[k] { return f }; if fonts.count > 12 { fonts = [:] }
        let f = TerminalFont(family: p.fontFamily, size: p.fontSize, lineHeight: p.lineHeight, letterSpacing: p.letterSpacing, smooth: p.smooth); fonts[k] = f; if f.isStandIn, !still { fontAgain(k, p) }; return f
    }
    /// The font service did not answer in time, which happens on a busy Mac. The terminal is open already, and gets its own font as soon as there is one.
    private func fontAgain(_ k: String, _ p: Profile) {
        Task { for wait in [2, 5, 15, 60, 300] { try? await Task.sleep(for: .seconds(wait)); let f = await TerminalFont.away { TerminalFont(family: p.fontFamily, size: p.fontSize, lineHeight: p.lineHeight, letterSpacing: p.letterSpacing, smooth: p.smooth) }; if !f.isStandIn { fonts[k] = f; fontsFound += 1; return } } }
    }
    /// The profile that the Settings page shows.
    public var edited: Profile { get { settings.profile(editing) } set { if let i = settings.profiles.firstIndex(where: { $0.id == newValue.id }) { settings.profiles[i] = newValue } } }
    func look(of p: Profile) -> SessionMirror.Look { var l = SessionMirror.Look(); l.engine.brightBold = p.brightBold; l.engine.ansiColors = p.ansiColors; l.engine.optionIsMeta = p.optionIsMeta; l.engine.keypadMode = p.keypadMode; l.cursor = p.cursor; l.blinks = p.cursorBlinks; l.scrollback = p.scrollback; return l }
    private func start(for p: Profile) -> StartInfo { StartInfo(p, shell: settings.general.shell) }
    /// Hands changed choices to what is running. Nothing has to be restarted, except that a shell reads its own environment only when it starts.
    private func pass(from old: ScintoraSettings) {
        for (id, m) in mirrors { let p = profile(of: id); m.setColors(colors(of: p)); m.setLook(look(of: p)) }
        guard !still else { return }; var changed: [SessionInfo] = []
        for (id, s) in status where s.state != .gone && !isElsewhere(id) { let now = start(for: profile(of: id)); if s.info.start != now, start(for: old.profile(s.info.profile)) != now || old.general.shell != settings.general.shell { status[id]?.info.start = now; changed.append(status[id]!.info) } }
        guard !changed.isEmpty else { return }; let p = places, all = changed; away({ for s in all { _ = try AgentClient(p).ask(.init(.change, session: s)) } }) { _ in }
    }
    public func setProfile(_ p: String, for id: String) {
        if isElsewhere(id) { book.far?[id]?.profile = p; mirrors[id]?.setLook(look(of: settings.profile(p))); mirrors[id]?.setColors(colors(of: settings.profile(p))); return }
        guard var s = status[id]?.info else { return }; s.profile = p; s.start = start(for: settings.profile(p)); status[id]?.info = s; let at = places, info = s; if let m = mirrors[id] { m.setColors(colors(of: settings.profile(p))); m.setLook(look(of: settings.profile(p))) }; if !still { away({ try AgentClient(at).ask(.init(.change, session: info)) }) { _ in } } }

    private var whole: ScintoraSettings { var s = settings; s.book = book; s.layout = layout; return s }
    /// Many changes in a row, such as from a slider, are written once.
    private func saveSoon() { guard !still else { return }; unsaved = true; saving?.cancel(); saving = Task { try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { saveNow() } } }
    /// Writes settings off the main thread on a serial background queue so UI never stalls on fsync.
    public func saveNow() {
        guard unsaved, !still else { return }; unsaved = false
        let snap = whole, p = places, st = store, tellNet = netChanged; netChanged = false
        if tellNet { line?.send(.init(.settings)) }
        saveQueue.async { [weak self] in
            do { try p.prepare(); try st.save(snap) }
            catch { Task { @MainActor [weak self] in self?.problem = "The settings could not be saved. \(error)" } }
        }
    }
    /// Immediately cancels any pending debounce and synchronously flushes settings + layout to disk.
    /// Called on windowWillClose and applicationWillTerminate so rapid ⌘Q never loses state.
    public func flushPendingSaves() {
        saving?.cancel()
        saving = nil
        if unsaved, !still {
            unsaved = false
            let snap = whole, p = places, st = store, tellNet = netChanged; netChanged = false
            if tellNet { line?.send(.init(.settings)) }
            saveQueue.sync { do { try p.prepare(); try st.save(snap) } catch {} }
        } else {
            saveQueue.sync {}
        }
    }
    public func saveSynchronously() { flushPendingSaves() }
    func backgroundImage(at path: String) -> NSImage? {
        guard !path.isEmpty else { return nil }
        if let cached = bgImages[path] { return cached }
        guard let img = NSImage(contentsOfFile: path) else { return nil }
        if bgImages.count > 8 { bgImages.removeAll() }
        bgImages[path] = img
        return img
    }
    public func backup() throws -> Data { var s = settings; s.book = nil; s.layout = nil; return try SettingsStore.data(s) }
    public func restore(_ d: Data) -> Bool { guard let s = SettingsStore.restore(d, over: whole) else { return false }; settings = s; if !settings.profiles.contains(where: { $0.id == editing }) { editing = settings.defaultProfile }; return true }

    var anyTerminal: TerminalView? { terminals.objectEnumerator()?.allObjects.first as? TerminalView }
    func keepPicture(_ u: URL) throws -> String { try places.prepare(); let f = places.root.appending(path: "pictures", directoryHint: .isDirectory); try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); let to = f.appending(path: SessionInfo.newID() + "." + u.pathExtension); try FileManager.default.copyItem(at: u, to: to); chmod(to.path, 0o600); return to.path }
    /// Says what went wrong instead of hiding it, and leaves the main thread free meanwhile.
    func away<T: Sendable>(_ f: @escaping @Sendable () throws -> T, _ then: @escaping @MainActor (T) -> Void) { Task { do { then(try await Task.detached(priority: .userInitiated) { try f() }.value) } catch { problem = "\(error)" } } }

    // MARK: Start

    public func begin() {
        guard !still else { return }; helper = .starting; let p = places, b = bundled; syncBridge(); lookForModels(); learnCommands()
        Task {
            do {
                let (way, all) = try await Task.detached(priority: .userInitiated) { () -> (Bool, [SessionStatus]) in
                    if let b { try Helper.ensure(bundled: b, places: p) }; let launchd = try AgentClient(p).ask(.init(.hello)).launchd; return (launchd, try AgentClient(p).ask(.init(.list)).sessions)
                }.value
                helper = way ? .loginItem : .direct; status = Dictionary(all.map { ($0.id, $0) }) { a, _ in a }; book.match(all.map(\.id)); layout = layout?.tidy(Set(book.order)); joinNet()
                for s in all where s.state != .gone { watch(s.id) }
                let g = book.groups.first { $0.id == settings.general.startGroup } ?? book.groups[0]
                if all.isEmpty || settings.general.start == .new { new() }
                else if settings.general.start == .group, let f = g.sessions.first { let some = g.sessions.prefix(4); layout = some.count == 1 ? .one(f) : .split(down: false, parts: some.map(Pane.one), shares: some.map { _ in 1 / Double(some.count) }); choose(f) }
                else if let c = book.chosen { choose(c) }
            } catch { helper = .failed("\(error)") }
        }
    }
    public func restartHelper() { guard !still else { return }; helper = .starting; let p = places, b = bundled; Task { do { try await Task.detached(priority: .userInitiated) { try Helper.restart(bundled: b, places: p) }.value; let r = try await Task.detached { try AgentClient(p).ask(.init(.hello)).launchd }.value; helper = r ? .loginItem : .direct; joinNet() } catch { helper = .failed("\(error)") } } }

    // MARK: Sessions

    public func new(command: [String] = [], isPrivate: Bool = false, group: String? = nil, split: Bool? = nil, folderOverride: String? = nil, profileOverride: String? = nil) {
        let into = group ?? book.chosen.flatMap { book.group(of: $0)?.id } ?? SessionBook.here, mac = book.groups.first { $0.id == into }.flatMap { $0.host == SessionBook.here ? nil : $0.host }
        if let mac, net.macs.first(where: { $0.id == mac })?.presence != .here { problem = "\(name(of: mac)) can't be reached just now."; return }
        page = .terminal; let g = settings.general, picked = profileOverride.flatMap { q in settings.profiles.first { $0.id == q || $0.name.caseInsensitiveCompare(q) == .orderedSame } }, p = picked ?? (g.sameProfile ? profile(of: book.chosen) : settings.profile(nil)), here = chosen.flatMap { $0.folder.isEmpty ? nil : $0.folder }
        let baseFolder = switch p.folder { case .home: NSHomeDirectory(); case .previous: here ?? NSHomeDirectory(); case .custom: p.customFolder.isEmpty ? NSHomeDirectory() : (p.customFolder as NSString).expandingTildeInPath }
        let folder = folderOverride.map { ($0 as NSString).expandingTildeInPath } ?? baseFolder
        // A folder of this Mac means nothing on another one, unless the session beside it is there already.
        let there = mac == nil ? folder : p.folder == .previous && book.chosen.map { SessionBook.parts($0).mac == mac } == true ? here ?? "" : p.folder == .custom && !folder.hasPrefix(NSHomeDirectory()) ? folder : ""
        let s = SessionInfo(name: nextName(on: mac), command: command, folder: there, profile: p.id, start: start(for: p), isPrivate: isPrivate && mac == nil ? true : nil), size = terminal?.grid, at = places, by = book.chosen
        away({ try AppModel.ask(at, mac, .init(.open, session: s, size: size)).sessions[0] }) { r in
            self.touched[r.id] = .now; self.status[r.id] = r; self.book.add(r.id, to: into); self.remember(r); self.watch(r.id); if let down = split, let by, let l = self.layout { self.layout = l.splitting(by, with: r.id, down: down) }; self.choose(r.id)
        }
    }
    func nextName(on mac: String? = nil) -> String { let have = Set(status.values.filter { SessionBook.parts($0.id).mac == mac }.map(\.info.name)); return (1...).lazy.map { $0 == 1 ? "Shell" : "Shell \($0)" }.first { !have.contains($0) }! }
    public func choose(_ id: String) {
        guard book.group(of: id) != nil else { return }; let before = book.chosen
        if layout?.sessions.contains(id) != true { layout = before.flatMap { b in layout.flatMap { $0.sessions.contains(b) ? $0.replacing(b, with: id) : nil } } ?? .one(id) }
        book.chosen = id; page = .terminal; seen(id); if still { return }
        connectShown(); focusInput(id); learnCommands()
    }
    /// A click in a pane chooses its session.
    func focused(_ id: String) { if book.chosen != id, layout?.sessions.contains(id) == true { book.chosen = id }; seen(id) }
    private func seen(_ id: String) { rang.remove(id); news.remove(id); looked[id] = writtenBytes[id] ?? status[id]?.written; badge() }
    /// Keeps a live copy of exactly those sessions that are on screen.
    func connectShown() {
        let shown = Set(layout?.sessions ?? []); for (id, m) in mirrors where !shown.contains(id) { m.close(); mirrors[id] = nil; feeds[id] = nil }
        for id in shown where mirrors[id]?.isAlive != true && status[id]?.state != .gone { connect(id, view: true) }
    }
    public var order: [String] { book.groups.flatMap(\.sessions) }
    public func choose(number n: Int) { if order.indices.contains(n) { choose(order[n]) } }
    public func step(_ by: Int) { if let c = book.chosen, let i = order.firstIndex(of: c) { choose(order[(i + by + order.count) % order.count]) } }
    public func split(down: Bool) { guard feed != nil || still else { return }; new(split: down) }
    public func closePane() { guard let c = book.chosen, let l = layout, l.sessions.count > 1, let i = l.sessions.firstIndex(of: c), let left = l.removing(c) else { NSSound.beep(); return }; layout = left; choose(left.sessions[min(i, left.sessions.count - 1)]) }
    public func stepPane(_ by: Int) { guard let c = book.chosen, let a = layout?.sessions, a.count > 1, let i = a.firstIndex(of: c) else { return }; choose(a[(i + by + a.count) % a.count]) }
    public func newGroup(on mac: String = SessionBook.here) { let id = book.newGroup(on: mac); renaming = id }

    func mirror(_ id: String) -> SessionMirror? { mirrors[id] }
    var allMirrors: [String: SessionMirror] { mirrors }
    func again(_ id: String) { tries[id] = nil }
    func watch(_ id: String) { if watchers[id] == nil { connect(id, view: false) } }
    private func connect(_ id: String, view: Bool) {
        let key = (view ? "v" : "w") + id, (mac, real) = SessionBook.parts(id); if let mac, !isHere(mac) { return }; guard connecting.insert(key).inserted else { return }
        let p = places, c = colors(of: profile(of: id)), l = look(of: profile(of: id)), news = News(), me = Me(self)
        Task {
            let m = try? await Task.detached(priority: .userInitiated) { try SessionMirror(id: real, on: mac, places: p, app: "Scintora", view: view, colors: c, scrollback: l.scrollback ?? .max) { e in news.take(e) { e in me.model?.hear(id, view, e) } } }.value
            connecting.remove(key)
            guard let m else { again(id, view); return }
            guard book.group(of: id) != nil, !view || layout?.sessions.contains(id) == true else { m.close(); return }
            if view { m.setLook(l); mirrors[id]?.close(); mirrors[id] = m; feeds[id] = m; m.mute(isQuiet(id)); follow(id) } else { watchers[id]?.close(); watchers[id] = m }
            if !m.isAlive { hear(id, view, .closed) } // it closed before it was kept
        }
    }
    /// A holder is missing when its session was ended, here or in another window, or closed itself.
    private func again(_ id: String, _ view: Bool) {
        if let mac = SessionBook.parts(id).mac, !isHere(mac) { return } // it is connected again when that Mac is
        let n = tries[id, default: 0]; guard book.group(of: id) != nil, !view || layout?.sessions.contains(id) == true else { return }
        guard n < 6 else { tries[id] = nil; if view { feeds[id] = nil }; if let mac = SessionBook.parts(id).mac { list(mac); return }; let p = places
            away({ try AgentClient(p).ask(.init(.list)).sessions }) { all in guard self.book.group(of: id) != nil else { return }; if let s = all.first(where: { $0.id == id }) { self.status[id] = s } else { self.forget(id) } }; return }
        tries[id] = n + 1; Task { try? await Task.sleep(for: .milliseconds(60 << n)); connect(id, view: view) }
    }
    func forget(_ id: String) {
        mirrors.removeValue(forKey: id)?.close(); feeds[id] = nil; watchers.removeValue(forKey: id)?.close(); layout = layout?.removing(id); let was = book.chosen == id; book.remove(id); status[id] = nil; prompts.removeValue(forKey: id)?.task?.cancel(); rang.remove(id); news.remove(id); badge()
        if was, let c = layout?.sessions.first ?? book.chosen { let now = page; choose(c); page = now }
    }
    private func hear(_ id: String, _ view: Bool, _ e: SessionMirror.Event) {
        switch e {
        case .changed: if view { tries[id] = nil; terminals.object(forKey: id as NSString)?.refresh(); follow(id) }
        case .status(let plain):
            let s = AppModel.far(plain, SessionBook.parts(id).mac)
            if !view, book.group(of: id) != nil {
                tries[id] = nil
                writtenBytes[id] = s.written
                let on = isSeen(id)
                if !on, let w = looked[id], s.written > w, profile(of: id).showActivity { news.insert(id) }
                if on || looked[id] == nil { looked[id] = s.written }
                let was = status[id]
                // Only mutate @Observable status[id] when UI-visible metadata changed (ignores high-frequency written byte counter).
                if was == nil || !s.sameDisplay(as: was!) {
                    status[id] = s; remember(s); follow(id)
                    if was?.placed != s.placed || was?.folder != s.folder { prompts[id]?.again() }
                }
            }
        case .bell: if !view { ring(id) }
        case .draft(let d): if view { take(d, id) }
        case .closed: if view, mirrors[id]?.isAlive == false { mirrors[id] = nil; feeds[id] = nil; again(id, true) } else if !view, watchers[id]?.isAlive == false { watchers[id] = nil; again(id, false) }
        }
    }
    private func take(_ d: Draft, _ id: String) { guard showsPrompt(id) else { return }; prompt(for: id).hear(d.text, d.caret, from: d.mac ?? SessionBook.parts(id).mac.map(name)) }
    private func isSeen(_ id: String) -> Bool { NSApp?.isActive == true && page == .terminal && layout?.sessions.contains(id) == true }
    private func ring(_ id: String) {
        let p = profile(of: id); if p.bellSound { NSSound.beep() }
        if p.bellFlash, !p.flashOnlyWhenMuted || Volume.isMuted { terminals.object(forKey: id as NSString)?.flash() }
        guard !isSeen(id) else { return }; rang.insert(id); badge(); if p.bellBounce, NSApp?.isActive == false { NSApp?.requestUserAttention(p.bounceUntilSeen ? .criticalRequest : .informationalRequest) }
    }
    private func badge() { guard !still else { return }; let n = rang.filter { profile(of: $0).bellBadge }.count; NSApp?.dockTile.badgeLabel = n > 0 ? "\(n)" : nil }
    func cameToFront() { if let c = book.chosen, page == .terminal { layout?.sessions.forEach { seen($0) }; seen(c) } }
    /// Starts a session again whose holder is gone.
    public func reopen(_ id: String) { guard let s = status[id]?.info else { return }; let p = places; away({ try AppModel.ask(p, SessionBook.parts(id).mac, .init(.open, session: s)).sessions[0] }) { r in self.status[id] = r; self.tries[id] = nil; self.watch(id); if self.book.chosen == id { self.choose(id) } } }
    public func rename(_ id: String, _ name: String) {
        renaming = nil; let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)), p = places; guard !n.isEmpty else { return }
        if book.groups.contains(where: { $0.id == id }) { book.rename(group: id, n); return }
        guard n != status[id]?.info.name else { return }; status[id]?.info.name = n; if !still { away({ try AppModel.ask(p, SessionBook.parts(id).mac, .init(.rename, id: id, name: n)) }) { _ in } }
    }
    /// The text of a title or a row, from the parts the person picked.
    public func title(_ parts: [TitlePart], _ id: String) -> String {
        guard let s = status[id] else { return "" }; let words = s.info.command.isEmpty ? (s.info.start?.line ?? "") : s.info.command.joined(separator: " ")
        return parts.compactMap { (p: TitlePart) -> String? in switch p {
            case .name: s.info.name; case .folder: (s.folder as NSString).lastPathComponent; case .path: (s.folder as NSString).abbreviatingWithTildeInPath; case .program: s.program; case .command: words; case .title: s.title
            case .profile: settings.profile(s.info.profile).name; case .size: "\(s.size.columns) × \(s.size.rows)"; case .shortcut: settings.general.numberKeys ? order.firstIndex(of: id).flatMap { $0 < 9 ? "⌘\($0 + 1)" : nil } : nil } }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: Controls

    public func interrupt() { terminal?.interrupt() }
    public func clear() { book.chosen.flatMap { mirrors[$0] }?.clear() }
    public func resetDisplay() { book.chosen.flatMap { mirrors[$0] }?.resetDisplay() }
    public func resize(_ s: Double) { guard let c = book.chosen else { return }; let id = profile(of: c).id; if let i = settings.profiles.firstIndex(where: { $0.id == id }) { settings.profiles[i].fontSize = min(48, max(8, s == 0 ? Profile().fontSize : settings.profiles[i].fontSize + s)) } }
    /// Asks first, unless the person's choice for this session says that there is no need.
    public func propose(_ q: Question) {
        if case .restart(let id) = q, !needsAsking(id) { answer(q) } else if case .delete(let id) = q, !needsAsking(id) { answer(q) } else if case .deleteGroup(let id) = q, book.groups.first(where: { $0.id == id })?.sessions.isEmpty == true { answer(q) } else { question = q }
    }
    func needsAsking(_ id: String) -> Bool { let p = profile(of: id); guard let s = status[id], s.state == .running else { return p.ask == .always }; return switch p.ask { case .always: true; case .never: false; case .unlessListed: !p.quietPrograms.contains(s.program) } }
    public func answer(_ q: Question) {
        question = nil; let p = places
        switch q {
        case .restart(let id): if status[id]?.state == .gone { reopen(id) } else { watchers[id]?.restart() }
        case .delete(let id): touched[id] = .now; forget(id); if !still { away({ try AppModel.ask(p, SessionBook.parts(id).mac, .init(.remove, id: id)) }) { _ in } }
        case .deleteGroup(let id): book.deleteGroup(id)
        case .deleteProfile(let id): if settings.deleteProfile(id) { editing = settings.defaultProfile }
        case .revoke(let id): line?.send(.init(.revoke, mac: id))
        case .uninstall: let macs = net.macs.map(\.id), l = line; line = nil; lister?.cancel(); macs.forEach { l?.send(.init(.revoke, mac: $0)); book.forget(mac: $0) }; mirrors.values.forEach { $0.close() }; watchers.values.forEach { $0.close() }; mirrors = [:]; watchers = [:]; feeds = [:]; layout = nil; book.match([]); status = [:]; saveNow(); away({ if !macs.isEmpty { usleep(400_000) }; Helper.remove(p); withExtendedLifetime(l) {} }) { NSApp.terminate(nil) }
        }
    }
    public func words(_ q: Question) -> (title: String, text: String, button: String) {
        func program(_ id: String) -> String { let s = status[id]; guard s?.state == .running else { return "Nothing is running in it." }; return "\((s?.program).flatMap { $0.isEmpty ? nil : $0 } ?? "Its program") is running and will be ended." }
        func name(_ id: String) -> String { status[id]?.info.name ?? "this session" }
        switch q {
        case .restart(let id): return ("Restart “\(name(id))”?", program(id) + " A new shell starts in the same place, and the text above stays.", "Restart")
        case .delete(let id): return ("Delete “\(name(id))”?", program(id) + " Its output is removed as well.", "Delete")
        case .deleteGroup(let id): return ("Delete the group “\(book.groups.first { $0.id == id }?.name ?? "")”?", "Its sessions move to \(book.groups.first { $0.id == id }?.host == SessionBook.here ? "this Mac's" : "that Mac's") own group and keep running.", "Delete Group")
        case .deleteProfile(let id): return ("Delete the profile “\(settings.profile(id).name)”?", "Sessions that use it take the default profile. They keep running.", "Delete Profile")
        case .revoke(let id): return ("Remove “\(self.name(of: id))”?", "It loses its access at once, on every link, and can only come back with new digits. Its own sessions go on there, and yours go on here.", "Remove")
        case .uninstall: return ("End every session and remove the helper?", "\(running) running \(running == 1 ? "session" : "sessions") will be ended, and saved text is removed. Scintora then quits, and you can put it in the Trash. Opening it again installs the helper again.", "End and Remove")
        }
    }

    // MARK: Commands

    public func can(_ c: AppCommand) -> Bool {
        switch c { case .rename, .restart, .delete: chosen != nil; case .interrupt, .clear, .resetDisplay, .find, .previousBlock, .nextBlock: feed != nil; case .ask: book.chosen.map { showsPrompt($0) && prompt(for: $0).isReady } ?? false; case .splitRight, .splitDown: page == .terminal && feed != nil; case .closePane, .nextPane, .previousPane: (layout?.sessions.count ?? 0) > 1; case .findNext, .findPrevious: finding; default: true }
    }
    public func run(_ c: AppCommand) {
        guard can(c) else { return }
        switch c {
        case .newSession: new(); case .newPrivate: new(isPrivate: true); case .newGroup: page = .terminal; newGroup(); case .rename: page = .terminal; renaming = book.chosen
        case .ask: page = .terminal; if let c = book.chosen { focusInput(c); prompt(for: c).press(.ask) }
        case .interrupt: interrupt(); case .clear: clear(); case .resetDisplay: resetDisplay(); case .restart: book.chosen.map { propose(.restart($0)) }; case .delete: book.chosen.map { propose(.delete($0)) }
        case .find: page = .terminal; finding = true; case .findNext: findAgain(back: false); case .findPrevious: findAgain(back: true)
        case .splitRight: split(down: false); case .splitDown: split(down: true); case .closePane: closePane(); case .nextPane: stepPane(1); case .previousPane: stepPane(-1)
        case .nextSession: step(1); case .previousSession: step(-1); case .previousBlock: terminal?.jumpBlock(previous: true); case .nextBlock: terminal?.jumpBlock(previous: false); case .toggleSidebar: toggleSidebar(); case .toggleTopBar: toggleTopBar(); case .toggleExpand: toggleExpandTerminal(); case .bigger: resize(1); case .smaller: resize(-1); case .usualSize: resize(0); case .settings: page = .settings
        case .copy, .paste, .selectAll, .closeWindow: break // AppKit sends these to whatever has the focus
        }
    }
    public var needle = ""
    public var found: (number: Int, of: Int)?
    public func findAgain(back: Bool) { found = feed?.use { $0.find(self.needle, back: back) } ?? nil; terminal?.refresh() }
    public func endFind() { finding = false; found = nil; _ = feed?.use { $0.endFind() }; terminal?.refresh(); if let c = book.chosen { focusInput(c) } }
}
/// Hands events to the main thread. Many screen changes in a row become one.
private final class News: @unchecked Sendable {
    private let lock = NSLock(); private var waiting = false
    func take(_ e: SessionMirror.Event, _ f: @escaping @MainActor @Sendable (SessionMirror.Event) -> Void) {
        if case .changed = e { guard lock.withLock({ defer { waiting = true }; return !waiting }) else { return }; DispatchQueue.main.async { self.lock.withLock { self.waiting = false }; f(e) } } else { DispatchQueue.main.async { f(e) } }
    }
}
private final class Me: @unchecked Sendable { @MainActor weak var model: AppModel?; @MainActor init(_ m: AppModel) { model = m } }

