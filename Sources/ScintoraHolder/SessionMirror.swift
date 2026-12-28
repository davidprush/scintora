// The other end of a holder: a live copy of its screen, kept exact by numbered output.
import Foundation
import os
import ScintoraCore
import ScintoraEngine

public final class SessionMirror: @unchecked Sendable {
    public enum Event: Sendable { case changed, status(SessionStatus), bell, closed, draft(Draft) }
    public struct CachedModes: Equatable, Sendable {
        public var onAlternateScreen: Bool
        public var bracketedPaste: Bool
        public var wantsMouse: Bool
        public var alternateScroll: Bool
    }
    public let id: String
    private let queue: DispatchQueue, wire: Wire, view: Bool, scrollback: Int, onEvent: @Sendable (Event) -> Void
    /// Lightweight unfair lock protecting `engine` so 120 Hz scroll/render hot paths never stall behind queued I/O packets.
    private let engineLock = OSAllocatedUnfairLock()
    private var engine: GhosttyEngine?
    private let modeLock = OSAllocatedUnfairLock<CachedModes?>(initialState: nil)
    private var colors: TerminalColors, next: UInt64 = 0, current: SessionStatus?, held = false
    private var alive = true, isMute = false, look: Look?

    /// Non-blocking snapshot of alternate-screen and bracketed-paste modes.
    public var cachedModes: (onAlternateScreen: Bool, bracketedPaste: Bool)? {
        modeLock.withLock { $0.map { ($0.onAlternateScreen, $0.bracketedPaste) } }
    }
    /// Full non-blocking snapshot of TUI input modes for hot-path scroll and right-click checks.
    public var cachedInputModes: CachedModes? {
        modeLock.withLock { $0 }
    }
    private func syncModes(_ e: GhosttyEngine?) {
        let m = e.map { CachedModes(onAlternateScreen: $0.onAlternateScreen, bracketedPaste: $0.mode(.bracketedPaste), wantsMouse: $0.wantsMouse, alternateScroll: $0.mode(.alternateScroll)) }
        modeLock.withLock { $0 = m }
    }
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
                let built: GhosttyEngine
                if d[d.startIndex + 8] == 0 { built = try GhosttyEngine(snapshot: body, scrollback: scrollback, colors: colors) }
                else {
                    guard let n = body.number(at: 0), body.count >= 8 + Int(n) else { return }; let s = try JSONDecoder().decode(GridSize.self, from: Data(body.dropFirst(8).prefix(Int(n))))
                    let e = try GhosttyEngine(columns: s.columns, rows: s.rows, scrollback: scrollback, colors: colors); e.write(Data(body.dropFirst(8 + Int(n)))); built = e
                }
                if let l = look { built.look = l.engine; built.setCursor(l.cursor, blinks: l.blinks); built.limitScrollback(l.scrollback) }
                engineLock.lock(); engine = built; engineLock.unlock()
                syncModes(built); next = at; onEvent(.changed)
            } catch {
                engineLock.lock(); engine = nil; engineLock.unlock()
                syncModes(nil); onEvent(.closed); wire.close()
            }
        case .blocks:
            guard let list = try? JSONDecoder().decode([CommandBlock].self, from: d), !list.isEmpty else { return }
            engineLock.lock(); engine?.restoreBlocks(list); engineLock.unlock()
            onEvent(.changed)
        case .output:
            guard let at = d.number(at: 0) else { return }
            let payload = Data(d.dropFirst(8))
            enum OutputResult { case none, missed, changed, syncHold }
            engineLock.lock()
            let res: OutputResult
            if let e = engine {
                if at != next { res = .missed }
                else {
                    e.write(payload)
                    syncModes(e)
                    next = at + UInt64(payload.count)
                    res = e.mode(.synchronized) ? .syncHold : .changed
                }
            } else { res = .none }
            engineLock.unlock()
            switch res {
            case .none: break
            case .missed: engineLock.lock(); engine = nil; engineLock.unlock(); wire.send(.again)
            case .changed: onEvent(.changed)
            case .syncHold: if !held { held = true; queue.asyncAfter(deadline: .now() + 0.15) { self.held = false; self.onEvent(.changed) } }
            }
        case .resized:
            if let s = try? JSONDecoder().decode(GridSize.self, from: d) {
                engineLock.lock()
                engine?.resize(columns: s.columns, rows: s.rows, cellWidth: s.cellWidth, cellHeight: s.cellHeight)
                syncModes(engine)
                engineLock.unlock()
                onEvent(.changed)
            }
        case .bell: onEvent(.bell)
        case .drafted: if let x = try? JSONDecoder().decode(Draft.self, from: d) { onEvent(.draft(x)) }
        default: break
        }
    }
    /// Uses the terminal under a lightweight unfair lock (never blocks behind queued socket I/O on `queue`).
    public func use<T>(_ f: (any TerminalEngine) -> T) -> T? {
        engineLock.lock(); defer { engineLock.unlock() }
        return engine.map(f)
    }
    /// Non-blocking try-lock variant for the 120 Hz display-link render thread. Returns nil if an output burst is writing right now.
    public func tryUse<T>(_ f: (any TerminalEngine) -> T) -> T? {
        guard engineLock.lockIfAvailable() else { return nil }
        defer { engineLock.unlock() }
        return engine.map(f)
    }
    public var status: SessionStatus? { queue.sync { current } }
    public var isAlive: Bool { queue.sync { alive } }
    public var position: UInt64 { queue.sync { next } }

    public func send(_ d: Data) { guard !d.isEmpty else { return }; queue.async { if self.isMute { self.onEvent(.bell) } else { self.wire.send(.keys, d) } } }
    /// While the other Mac can't be reached nothing is typed there, so that no key arrives much later than it was meant.
    public func mute(_ on: Bool) { queue.async { self.isMute = on } }
    public func draft(_ d: Draft) { queue.async { if !self.isMute { self.wire.send(.draft, json: d) } } }
    public func resize(_ s: GridSize) { queue.async { self.wire.send(.size, json: s) } }
    public func setColors(_ c: TerminalColors) {
        queue.async {
            self.colors = c
            self.engineLock.lock(); self.engine?.setColors(c); self.engineLock.unlock()
            self.wire.send(.colors, json: c)
            self.onEvent(.changed)
        }
    }
    public func setLook(_ l: Look) {
        queue.async {
            guard l != self.look else { return }
            self.look = l
            self.engineLock.lock()
            if let e = self.engine {
                e.look = l.engine; e.setCursor(l.cursor, blinks: l.blinks); e.limitScrollback(l.scrollback)
            }
            self.engineLock.unlock()
            self.onEvent(.changed)
        }
    }
    public func restart() { queue.async { self.wire.send(.restart) } }
    public func end() { queue.async { self.wire.send(.end) } }
    public func clear() { queue.async { self.wire.send(.clear) } }
    public func resetDisplay() { queue.async { self.wire.send(.resetDisplay) } }
}
