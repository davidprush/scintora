// One process per session. It owns the shell, the screen and the scrollback, so closing, crashing or updating the app ends nothing.
import Foundation
import ScintoraCore
import ScintoraEngine

public final class SessionHolder: @unchecked Sendable {
    private final class Guest { let wire: Wire; var hello: Hello?, stale = false; init(_ w: Wire) { wire = w } }
    /// A window that has this much unread is given a whole new screen when it catches up.
    static let tooMuch = 8 << 20
    private let queue = DispatchQueue(label: "scintora.holder", qos: .userInteractive)
    private let places: Places, helper: String
    private var info: SessionInfo, size: GridSize, engine: GhosttyEngine, pty: PTY?, state = SessionStatus.State.running
    private var guests: [Guest] = [], listener: Listener?, ticker: (any DispatchSourceTimer)?, written: UInt64 = 0, restarts = 0, last: SessionStatus?, colors = Theme.dark.terminal, startAgain = false, leaving = false
    private let onLeave: () -> Void

    public init(id: String, places: Places, scrollback: Int = 100_000, onLeave: @escaping () -> Void) throws {
        guard SessionInfo.isID(id) else { throw HolderError("That is not a session.") }
        let r = try JSONDecoder().decode(Record.self, from: Data(contentsOf: places.record(id)))
        self.places = places; info = r.info; size = r.size ?? GridSize(columns: 80, rows: 24); self.onLeave = onLeave
        helper = Helper.identity(of: Helper.executable) ?? ""
        engine = try GhosttyEngine(columns: size.columns, rows: size.rows, scrollback: scrollback)
        engine.resize(columns: size.columns, rows: size.rows, cellWidth: size.cellWidth, cellHeight: size.cellHeight)
        engine.onReply = { [weak self] d in self?.pty?.write(d) }
        engine.onBell = { [weak self] in self?.guests.forEach { if $0.hello?.view == true { $0.wire.send(.bell) } } }
        listener = try Listener(places.socket(id).path, queue) { [weak self] fd in self?.admit(fd) }
        let t = DispatchSource.makeTimerSource(queue: queue); t.schedule(deadline: .now() + 0.25, repeating: 0.5, leeway: .milliseconds(100)); t.setEventHandler { [weak self] in self?.tell() }; t.resume(); ticker = t
        queue.async { self.start() }
    }

    // MARK: The program

    private func start() {
        do {
            let l = Launch(command: info.command); state = .running
            pty = try PTY(path: l.path, arguments: l.arguments, environment: l.environment, folder: info.folder, size: size, queue: queue, output: { [weak self] in self?.take($0) }, ended: { [weak self] in self?.ended($0) })
        } catch { state = .ended(127); take(Data("\r\n\(error)\r\n".utf8)) }
        tell(force: true)
    }
    private func take(_ d: Data) {
        engine.write(d); let at = Data(number: written); written += UInt64(d.count)
        for g in guests where g.hello?.view == true && !g.stale {
            if g.wire.pending > Self.tooMuch { g.wire.forget(); g.stale = true } else { g.wire.send(.output, at, d) }
        }
    }
    private func ended(_ code: Int32) {
        pty = nil; state = .ended(code)
        if leaving { leave(); return }
        if startAgain { startAgain = false; restarts += 1; settle(); note("Restarted"); start() } else { settle(); tell(force: true) }
    }
    /// Leaves whatever mode the last program was in, and keeps the text above.
    private func settle() { take(Data(((engine.onAlternateScreen ? "\u{1b}[?1049l" : "") + "\u{1b}[?1000l\u{1b}[?1002l\u{1b}[?1003l\u{1b}[?1004l\u{1b}[?1006l\u{1b}[?2004l\u{1b}[?2026l\u{1b}[?1l\u{1b}[<u\u{1b}[!p\u{1b}[?25h\u{1b}[0m").utf8)) }
    private func note(_ s: String) { take(Data("\r\n\u{1b}[2m── \(s) ──\u{1b}[0m\r\n".utf8)) }
    private func leave() { listener?.stop(); listener = nil; ticker?.cancel(); try? FileManager.default.removeItem(at: places.record(info.id)); guests.forEach { $0.wire.close() }; onLeave() }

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
            g.hello = h; g.wire.send(.welcome, json: status()); if h.view { show(g) }; tell(force: true); return
        }
        guard g.hello != nil else { g.wire.close(); return }
        switch k {
        case .keys: pty?.write(d)
        case .size: if let s = try? JSONDecoder().decode(GridSize.self, from: d) { resize(GridSize(columns: s.columns, rows: s.rows, cellWidth: s.cellWidth, cellHeight: s.cellHeight)) }
        case .colors: if let c = try? JSONDecoder().decode(TerminalColors.self, from: d), c.ansi.count == 16 { colors = c; engine.setColors(c) }
        case .restart: if let p = pty { startAgain = true; p.end() } else { restarts += 1; note("Restarted"); start() }
        case .end: leaving = true; if let p = pty { p.end() } else { leave() }
        // Clear tidies the picture only. At the prompt the shell is asked to draw its line again.
        case .clear: guard !engine.onAlternateScreen else { return }; take(Data("\u{1b}[H\u{1b}[2J\u{1b}[3J".utf8)); if let p = pty, p.front == p.pid { p.write(Data([12])) }
        case .resetDisplay: take(Data("\u{1b}c".utf8)); if let p = pty { if p.front == p.pid { p.write(Data([12])) } else { p.redraw() } }
        case .again: show(g)
        default: break
        }
    }
    private func show(_ g: Guest) {
        let at = Data(number: written)
        if g.hello?.engine == GhosttyEngine.library, let s = try? engine.snapshot() { g.wire.send(.screen, at, Data([0]), s) }
        else { g.wire.send(.screen, at, Data([1]), (try? JSONEncoder().encode(size)).map { Data(number: UInt64($0.count)) + $0 } ?? Data(), engine.replay()) }
    }
    private func resize(_ s: GridSize) {
        guard s != size else { return }; size = s
        engine.resize(columns: s.columns, rows: s.rows, cellWidth: s.cellWidth, cellHeight: s.cellHeight); pty?.resize(s)
        // Sent in line with the output, so every window changes at the same point.
        for g in guests where g.hello?.view == true && !g.stale { g.wire.send(.resized, json: s) }
        try? Places.write(JSONEncoder().encode(Record(info: info, size: s)), to: places.record(info.id))
    }
    private func status() -> SessionStatus {
        var s = SessionStatus(info: info, state: state); s.holderPID = getpid(); s.childPID = pty?.pid ?? 0
        if let p = pty { let f = p.front; s.program = PTY.name(of: f > 0 ? f : p.pid); if s.program.isEmpty { s.program = PTY.name(of: p.pid) }; s.folder = PTY.folder(of: p.pid) }
        s.title = engine.title; s.size = size; s.written = written; s.restarts = restarts; s.helper = helper
        s.viewers = guests.compactMap { g in g.hello.map { Viewer(app: $0.app, pid: $0.pid, view: $0.view) } }; return s
    }
    private func tell(force: Bool = false) {
        guard force || !guests.isEmpty else { return }
        if let r = try? JSONDecoder().decode(Record.self, from: Data(contentsOf: places.record(info.id))) { info.name = r.info.name } // the agent renames by writing the record
        let s = status(); var a = s, b = last; a.written = 0; b?.written = 0; guard force || a != b else { return }; last = s
        for g in guests where g.hello != nil { g.wire.send(.status, json: s) }
    }
}
