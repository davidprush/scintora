// The other end of a holder: a live copy of its screen, kept exact by numbered output.
import Foundation
import ScintoraCore
import ScintoraEngine

public final class SessionMirror: @unchecked Sendable {
    public enum Event: Sendable { case changed, status(SessionStatus), bell, closed, draft(Draft) }
    public let id: String
    private let queue: DispatchQueue, wire: Wire, view: Bool, scrollback: Int, onEvent: @Sendable (Event) -> Void
    private var engine: GhosttyEngine?, colors: TerminalColors, next: UInt64 = 0, current: SessionStatus?, held = false
    private var alive = true, isMute = false, look: Look?
    private let modeLock = NSLock()
    private var _modes: (onAlternateScreen: Bool, bracketedPaste: Bool)?
    /// Non-blocking snapshot of alternate-screen and bracketed-paste modes, updated on the mirror queue.
    public var cachedModes: (onAlternateScreen: Bool, bracketedPaste: Bool)? { modeLock.withLock { _modes } }
    private func syncModes() { let m = engine.map { ($0.onAlternateScreen, $0.mode(.bracketedPaste)) }; modeLock.withLock { _modes = m } }
    /// How this window shows the session. It is given again to every new copy of the screen.
    public struct Look: Equatable, Sendable { public var engine = EngineLook(), cursor = CursorChoice.block, blinks = false, scrollback: Int? = 100_000; public init() {} }

    /// onEvent is called on the mirror's own queue.
    /// With a Mac the session is one of that Mac's, and the helper carries everything there and back.
    public init(id: String, on mac: String? = nil, places: Places, app: String, view: Bool = true, colors: TerminalColors = Theme.dark.terminal, scrollback: Int = 100_000, readsCopies: Bool = true, onEvent: @escaping @Sendable (Event) -> Void) throws {
        self.id = id; self.view = view; self.colors = colors; self.scrollback = scrollback; self.onEvent = onEvent
        queue = DispatchQueue(label: "scintora.mirror.\(id)", qos: .userInteractive)
        wire = Wire(try Socket.connect(mac == nil ? places.socket(id).path : places.agentSocket.path), queue)
        queue.sync {
            wire.onPacket = { [weak self] in self?.hear($0, $1) }
            wire.onClose = { [weak self] in self?.alive = false; self?.onEvent(.closed) }
            wire.start(); if let mac { wire.send(.through, json: Through(mac: mac, session: id)) }; wire.send(.hello, json: Hello(app: app, view: view, engine: readsCopies ? GhosttyEngine.library : "")); if view, mac == nil { wire.send(.colors, json: colors) }
        }
    }
    public func close() { queue.async { self.wire.close() } }
    private func hear(_ k: Kind, _ d: Data) {
        switch k {
        case .welcome, .status: if let s = try? JSONDecoder().decode(SessionStatus.self, from: d) { current = s; onEvent(.status(s)) }
        case .screen:
            guard let at = d.number(at: 0), d.count > 8 else { return }; let body = Data(d.dropFirst(9))
            do {
                if d[d.startIndex + 8] == 0 { engine = try GhosttyEngine(snapshot: body, scrollback: scrollback, colors: colors) }
                else {
                    guard let n = body.number(at: 0), body.count >= 8 + Int(n) else { return }; let s = try JSONDecoder().decode(GridSize.self, from: Data(body.dropFirst(8).prefix(Int(n))))
                    let e = try GhosttyEngine(columns: s.columns, rows: s.rows, scrollback: scrollback, colors: colors); e.write(Data(body.dropFirst(8 + Int(n)))); engine = e
                }
                dress(); syncModes(); next = at; onEvent(.changed)
            } catch { engine = nil; onEvent(.closed); wire.close() }
        case .output:
            guard let at = d.number(at: 0), let e = engine else { return }
            guard at == next else { engine = nil; wire.send(.again); return } // something was missed, so ask for the whole screen
            e.write(Data(d.dropFirst(8))); syncModes(); next = at + UInt64(d.count - 8); if !e.mode(.synchronized) { onEvent(.changed) } else if !held { held = true; queue.asyncAfter(deadline: .now() + 0.15) { self.held = false; self.onEvent(.changed) } }
        case .resized: if let s = try? JSONDecoder().decode(GridSize.self, from: d) { engine?.resize(columns: s.columns, rows: s.rows, cellWidth: s.cellWidth, cellHeight: s.cellHeight); syncModes(); onEvent(.changed) }
        case .bell: onEvent(.bell)
        case .drafted: if let x = try? JSONDecoder().decode(Draft.self, from: d) { onEvent(.draft(x)) }
        default: break
        }
    }
    /// Uses the terminal on its own queue. Nil until the first screen has arrived.
    public func use<T>(_ f: (any TerminalEngine) -> T) -> T? { queue.sync { engine.map(f) } }
    public var status: SessionStatus? { queue.sync { current } }
    public var isAlive: Bool { queue.sync { alive } }
    public var position: UInt64 { queue.sync { next } }

    public func send(_ d: Data) { guard !d.isEmpty else { return }; queue.async { if self.isMute { self.onEvent(.bell) } else { self.wire.send(.keys, d) } } }
    /// While the other Mac can't be reached nothing is typed there, so that no key arrives much later than it was meant.
    public func mute(_ on: Bool) { queue.async { self.isMute = on } }
    public func draft(_ d: Draft) { queue.async { if !self.isMute { self.wire.send(.draft, json: d) } } }
    public func resize(_ s: GridSize) { queue.async { self.wire.send(.size, json: s) } }
    public func setColors(_ c: TerminalColors) { queue.async { self.colors = c; self.engine?.setColors(c); self.wire.send(.colors, json: c); self.onEvent(.changed) } }
    public func setLook(_ l: Look) { queue.async { guard l != self.look else { return }; self.look = l; self.dress(); self.onEvent(.changed) } }
    private func dress() { guard let e = engine, let l = look else { return }; e.look = l.engine; e.setCursor(l.cursor, blinks: l.blinks); e.limitScrollback(l.scrollback) }
    public func restart() { queue.async { self.wire.send(.restart) } }
    public func end() { queue.async { self.wire.send(.end) } }
    public func clear() { queue.async { self.wire.send(.clear) } }
    public func resetDisplay() { queue.async { self.wire.send(.resetDisplay) } }
}
