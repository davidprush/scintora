// One process per session. It owns the shell, the screen and the scrollback, so closing, crashing or updating the app ends nothing.
import Foundation
import ScintoraCore
import ScintoraEngine

public final class SessionHolder: @unchecked Sendable {
    private final class Guest { let wire: Wire; var hello: Hello?, stale = false, size: GridSize?; init(_ w: Wire) { wire = w } }
    /// A window that has this much unread is given a whole new screen when it catches up.
    static let tooMuch = 8 << 20
    private let queue = DispatchQueue(label: "scintora.holder", qos: .userInteractive)
    private let places: Places, helper: String
    private var info: SessionInfo, size: GridSize, engine: GhosttyEngine, pty: PTY?, state = SessionStatus.State.running
    private var guests: [Guest] = [], listener: Listener?, ticker: (any DispatchSourceTimer)?, written: UInt64 = 0, restarts = 0, last: SessionStatus?, colors = Theme.dark.terminal, startAgain = false, leaving = false
    private var told: UInt64 = 0, toldAt = Date.distantPast
    /// What is on disk, what was seen since, and when that was first seen.
    private var kept = Kept(), seen = Kept(), seenAt = Date.now, keeper: (any DispatchSourceTimer)?, savedAt = Date.distantPast, savedTo: UInt64 = .max, savedSize = 0
    /// Waits for the prompt: a command that is run there, or one that is only put there.
    private var typing: (line: String, run: Bool, since: Date)?, spoke = Date.now, placed: String?, restored: Date?
    /// Whoever types decides how many columns and rows there are, because that is where somebody looks.
    private weak var typist: Guest?
    private var typedAt = Date.distantPast, draft: Draft?
    private let onLeave: () -> Void

    public init(id: String, places: Places, onLeave: @escaping () -> Void) throws {
        guard SessionInfo.isID(id) else { throw HolderError("That is not a session.") }
        let r = try JSONDecoder().decode(Record.self, from: Data(contentsOf: places.record(id)))
        self.places = places; info = r.info; size = r.size ?? GridSize(columns: 80, rows: 24); self.onLeave = onLeave
        let start = r.info.start ?? StartInfo(), lines = start.scrollback, before = Kept.read(id, places)
        helper = Helper.identity(of: Helper.executable) ?? ""
        if before != nil, let d = try? Data(contentsOf: places.screen(id)), let e = try? GhosttyEngine(snapshot: d, scrollback: lines ?? .max) { if let b = before?.blocks, !b.isEmpty { e.restoreBlocks(b) }; engine = e } else { engine = try GhosttyEngine(columns: size.columns, rows: size.rows, scrollback: lines ?? .max) }
        engine.resize(columns: size.columns, rows: size.rows, cellWidth: size.cellWidth, cellHeight: size.cellHeight)
        engine.setCursor(start.cursor, blinks: start.cursorBlinks)
        engine.onReply = { [weak self] d in self?.pty?.write(d) }
        engine.onBell = { [weak self] in self?.guests.forEach { if $0.hello != nil { $0.wire.send(.bell) } } }
        listener = try Listener(places.socket(id).path, queue) { [weak self] fd in self?.admit(fd) }
        let t = DispatchSource.makeTimerSource(queue: queue); t.schedule(deadline: .now() + 0.25, repeating: 0.5, leeway: .milliseconds(100)); t.setEventHandler { [weak self] in self?.tell() }; t.resume(); ticker = t
        let k = DispatchSource.makeTimerSource(queue: queue); k.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(300)); k.setEventHandler { [weak self] in self?.look() }; k.resume(); keeper = k
        queue.async { if let b = before { self.comeBack(b) } else { self.start(); self.typeWhenReady(start.insideShell && self.info.command.isEmpty ? start.line : "", run: true) } }
    }

    // MARK: After the Mac restarted

    /// The text is there already. What was running is started again only when the person's choice allows it.
    private func comeBack(_ b: Kept) {
        let choice = SettingsStore(folder: places.root).peek().recovery; restored = b.saved; kept = b; kept.saved = .now; settle()
        if let n = choice.rows { engine.limitScrollback(n); engine.limitScrollback((info.start ?? StartInfo()).scrollback) }
        if !b.folder.isEmpty { info.folder = b.folder }
        if choice.bookmark { note("Back after a restart · text from \(b.saved.formatted(date: .abbreviated, time: .shortened))") }
        if let c = b.ended { state = .ended(c); tell(force: true); return }
        // Its own startup command counts like any other, so the shell comes first and the command is judged.
        let given = info; info.command = []; if info.start?.insideShell == false { info.start?.line = "" }; start(); info = given; info.folder = b.folder.isEmpty ? given.folder : b.folder
        switch choice.plan(for: b.line) { case .run(let l): typeWhenReady(l, run: true); case .place(let l): typeWhenReady(l, run: false); case .nothing: kept.line = "" }
    }
    private func typeWhenReady(_ line: String, run: Bool) {
        let l = line.trimmingCharacters(in: .whitespacesAndNewlines); guard !l.isEmpty, !l.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { return }
        typing = (l, run, .now); spoke = .now; ready()
    }
    /// A prompt that is ready has been quiet for a moment, and nearly every shell then takes pastes as text.
    private func ready() {
        guard let t = typing, let p = pty else { typing = nil; return }; let waited = Date.now.timeIntervalSince(t.since), quiet = Date.now.timeIntervalSince(spoke), pastes = engine.mode(.bracketedPaste)
        guard p.front == p.pid, quiet > (pastes ? 0.25 : 1.5), waited > 0.4 else { if waited > 30 { typing = nil; note("Not started again: \(t.line)") } else { queue.asyncAfter(deadline: .now() + 0.1) { self.ready() } }; return }
        typing = nil
        if t.run { p.write(Data((t.line + "\r").utf8)) } else { p.write(Data((pastes ? "\u{1b}[200~\(t.line)\u{1b}[201~" : t.line).utf8)); placed = t.line }
        tell(force: true)
    }

    // MARK: Before the Mac restarts

    private var keeps: Bool { info.isPrivate != true && SettingsStore(folder: places.root).peek().recovery.saves }
    /// Notes what is in front. A new command counts after two seconds. That one has ended counts only after ten, because while the Mac shuts down programs end just before their holder does.
    private func look() {
        guard !leaving, typing == nil else { return }; var now = seen; now.size = size
        if let p = pty { now.ended = nil; now.folder = PTY.folder(of: p.pid); let f = p.front
            do { let own = info.command.isEmpty ? (info.start?.insideShell == false ? info.start?.line : nil) : info.command.map(Front.quoted).joined(separator: " "); now.line = f == p.pid ? (restored == nil ? own.flatMap { $0.isEmpty ? nil : $0 } ?? "" : "") : Front.line(group: f, shell: p.pid) ?? ""; if now.line.hasPrefix("-") { now.line = "" } } // a shell that has not become the program yet
        } else if case .ended(let c) = state { now.line = ""; now.ended = c }
        if now != seen { seen = now; seenAt = .now }
        let ends = (seen.line.isEmpty && !kept.line.isEmpty) || (seen.ended != nil && kept.ended == nil); var next = seen; next.saved = kept.saved
        // A command that waits at the prompt is still the one to bring back.
        if placed != nil, next.line.isEmpty { next.line = kept.line }
        let settled = Date.now.timeIntervalSince(seenAt) >= (ends ? 10 : 1.5) && next != kept
        let changed = written != savedTo, quiet = Date.now.timeIntervalSince(spoke) > 3, since = Date.now.timeIntervalSince(savedAt), pause = min(600, 60 + Double(savedSize) / 50_000)
        if settled || (changed && since > (quiet ? 5 : pause)) { save(settled ? next : kept) }
    }
    private func save(_ k: Kept) {
        guard keeps else { if savedTo != .max { savedTo = .max }; Kept.forget(info.id, places); kept = k; savedAt = .now; return }
        var k = k; k.size = size; k.saved = .now
        do {
            if written != savedTo { let s = try engine.snapshot(); try Places.write(s, to: places.screen(info.id)); savedSize = s.count; savedTo = written }
            var k = k; k.blocks = engine.blocks.isEmpty ? nil : engine.blocks; try Places.write(JSONEncoder().encode(k), to: places.last(info.id)); kept = k
        } catch {} // a full disk must not end a session; the next round tries again
        savedAt = .now
    }
    /// The Mac is shutting down or the account is logging out. What was in front before that began is what comes back.
    /// macOS sends SIGTERM before it restarts. This has to be here and not in the program's main file: what is written there belongs to the main thread, and Swift ends a program that runs it on another.
    public func savesWhenTheMacGoesDown() -> any DispatchSourceSignal { signal(SIGTERM, SIG_IGN); let s = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated)); s.setEventHandler { [self] in goDown(); exit(0) }; s.resume(); return s }
    public func goDown() { queue.sync { if !leaving, typing == nil || savedTo != .max { save(kept) } } }

    // MARK: The program

    private func start() {
        do {
            let l = Launch(command: info.command, start: info.start); state = .running
            pty = try PTY(path: l.path, arguments: l.arguments, environment: l.environment, folder: info.folder, size: size, queue: queue, output: { [weak self] in self?.take($0) }, ended: { [weak self] in self?.ended($0) })
        } catch { state = .ended(127); take(Data("\r\n\(error)\r\n".utf8)) }
        tell(force: true)
    }
    private func take(_ d: Data) {
        let was = engine.mode(.bracketedPaste), wasAlt = engine.onAlternateScreen; spoke = .now; engine.write(d); let at = Data(number: written); written += UInt64(d.count)
        for g in guests where g.hello?.view == true && !g.stale {
            if g.wire.pending > Self.tooMuch { g.wire.forget(); g.stale = true } else { g.wire.send(.output, at, d) }
        }
        if engine.mode(.bracketedPaste) != was || engine.onAlternateScreen != wasAlt { tell() } // the shell's prompt or alt-screen came or went, which the prompt bar wants to know at once
    }
    private func ended(_ code: Int32) {
        pty = nil; state = .ended(code); typing = nil; placed = nil
        if leaving { leave(); return }
        if startAgain { startAgain = false; restarts += 1; restored = nil; settle(); note("Restarted"); start() } else {
            settle(); tell(force: true); let e = info.start?.onExit ?? .keep
            // A shell that was ended from outside may be the first sign of a shutdown, and then the session must come back.
            if e == .close || (e == .closeIfClean && code == 0) { if code < 128 { leave() } else { queue.asyncAfter(deadline: .now() + 10) { if self.pty == nil { self.leave() } } } }
        }
    }
    /// Leaves whatever mode the last program was in, and keeps the text above.
    private func settle() { take(Data(((engine.onAlternateScreen ? "\u{1b}[?1049l" : "") + "\u{1b}[?1000l\u{1b}[?1002l\u{1b}[?1003l\u{1b}[?1004l\u{1b}[?1006l\u{1b}[?2004l\u{1b}[?2026l\u{1b}[?1l\u{1b}[<u\u{1b}[!p\u{1b}[?25h\u{1b}[0m").utf8)) }
    private func note(_ s: String) { take(Data("\r\n\u{1b}[2m── \(s) ──\u{1b}[0m\r\n".utf8)) }
    private func leave() { listener?.stop(); listener = nil; ticker?.cancel(); keeper?.cancel(); Kept.forget(info.id, places); try? FileManager.default.removeItem(at: places.record(info.id)); guests.forEach { $0.wire.close() }; onLeave() }

    // MARK: Guests

    private func admit(_ fd: Int32) {
        let g = Guest(Wire(fd, queue)); guests.append(g)
        g.wire.onPacket = { [weak self, unowned g] k, d in self?.hear(k, d, g) }
        g.wire.onClose = { [weak self, unowned g] in self?.guests.removeAll { $0 === g }; self?.tell(force: true) }
        g.wire.onDrained = { [weak self, unowned g] in if g.stale { g.stale = false; self?.show(g) } }
        g.wire.start()
    }
    private func hear(_ k: Kind, _ d: Data, _ g: Guest) {
        if k == .hello {
            guard let h = try? JSONDecoder().decode(Hello.self, from: d) else { g.wire.close(); return }
            g.hello = h; g.wire.send(.welcome, json: status()); if h.view { show(g); if let d = draft { g.wire.send(.drafted, json: d) } }; tell(force: true); return
        }
        guard g.hello != nil else { g.wire.close(); return }
        switch k {
        case .keys: typed(g); pty?.write(d); if placed != nil, d.contains(where: { $0 == 13 || $0 == 3 || $0 == 21 }) { placed = nil; kept.line = ""; tell(force: true) }
        case .size: if let x = try? JSONDecoder().decode(GridSize.self, from: d) { let s = GridSize(columns: x.columns, rows: x.rows, cellWidth: x.cellWidth, cellHeight: x.cellHeight); g.size = s; if typist == nil || typist === g || typist?.hello?.mac == g.hello?.mac || Date.now.timeIntervalSince(typedAt) > 10 { resize(s) } }
        case .draft: if var x = try? JSONDecoder().decode(Draft.self, from: d), x.text.utf8.count < 100_000 { typed(g); x.mac = g.hello?.mac; draft = x.text.isEmpty ? nil : x; for o in guests where o !== g && o.hello?.view == true { o.wire.send(.drafted, json: x) } }
        case .colors: if let c = try? JSONDecoder().decode(TerminalColors.self, from: d), c.ansi.count == 16 { colors = c; engine.setColors(c) }
        case .restart: if let p = pty { startAgain = true; p.end() } else { restarts += 1; restored = nil; note("Restarted"); start() }
        case .end: leaving = true; if let p = pty { p.end() } else { leave() }
        // Clear tidies the picture only. At the prompt the shell is asked to draw its line again.
        case .clear: guard !engine.onAlternateScreen else { return }; take(Data("\u{1b}[H\u{1b}[2J\u{1b}[3J".utf8)); broadcastBlocks(); if let p = pty, p.front == p.pid { p.write(Data([12])) }
        case .resetDisplay: take(Data("\u{1b}c".utf8)); broadcastBlocks(); if let p = pty { if p.front == p.pid { p.write(Data([12])) } else { p.redraw() } }
        case .again: show(g)
        default: break
        }
    }
    private func typed(_ g: Guest) { let at = Date.now; guard typist === g || at.timeIntervalSince(typedAt) > 1.5 else { return }; typist = g; typedAt = at; if let s = g.size { resize(s) } }
    private func show(_ g: Guest) {
        let at = Data(number: written)
        if g.hello?.engine == GhosttyEngine.library, let s = try? engine.snapshot() { g.wire.send(.screen, at, Data([0]), s) }
        else { g.wire.send(.screen, at, Data([1]), (try? JSONEncoder().encode(size)).map { Data(number: UInt64($0.count)) + $0 } ?? Data(), engine.replay()) }
        if !engine.blocks.isEmpty { g.wire.send(.blocks, json: engine.blocks) }
    }
    private func broadcastBlocks() {
        for g in guests where g.hello?.view == true && !g.stale { g.wire.send(.blocks, json: engine.blocks) }
    }
    private func resize(_ s: GridSize) {
        guard s != size else { return }; size = s
        engine.resize(columns: s.columns, rows: s.rows, cellWidth: s.cellWidth, cellHeight: s.cellHeight); pty?.resize(s)
        // Sent in line with the output, so every window changes at the same point.
        for g in guests where g.hello?.view == true && !g.stale { g.wire.send(.resized, json: s); g.wire.send(.blocks, json: engine.blocks) }
        try? Places.write(JSONEncoder().encode(Record(info: info, size: s)), to: places.record(info.id))
    }
    private func status() -> SessionStatus {
        var s = SessionStatus(info: info, state: state); s.holderPID = getpid(); s.childPID = pty?.pid ?? 0
        if let p = pty { let f = p.front; s.atPrompt = f == p.pid; s.program = PTY.name(of: f > 0 ? f : p.pid); if s.program.isEmpty { s.program = PTY.name(of: p.pid) }; s.folder = PTY.folder(of: p.pid) }
        s.title = engine.title; s.size = size; s.written = written; s.restarts = restarts; s.helper = helper
        s.viewers = guests.compactMap { g in g.hello.map { Viewer(app: $0.app, pid: $0.pid, view: $0.view, mac: $0.mac) } }; s.restored = restored; s.placed = placed; return s
    }
    private func tell(force: Bool = false) {
        guard force || !guests.isEmpty else { return }
        if let r = try? JSONDecoder().decode(Record.self, from: Data(contentsOf: places.record(info.id))) { // the agent renames and changes by writing the record
            info.name = r.info.name; info.profile = r.info.profile
            if let n = r.info.start, n != info.start { info.start = n; engine.limitScrollback(n.scrollback); engine.setCursor(n.cursor, blinks: n.cursorBlinks) }
        }
        let s = status(); var a = s, b = last; a.written = 0; b?.written = 0; guard force || a != b || (written != told && Date.now.timeIntervalSince(toldAt) > 2) else { return }; last = s; told = written; toldAt = .now
        for g in guests where g.hello != nil { g.wire.send(.status, json: s) }
    }
}
