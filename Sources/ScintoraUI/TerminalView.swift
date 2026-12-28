// The terminal itself: AppKit, because typing with input methods, selecting and VoiceOver need it. It draws through MetalCanvas.
import AppKit
import QuartzCore
import SwiftUI
import ScintoraCore
import ScintoraEngine
import ScintoraHolder
import ScintoraRender

typealias KeyPress = ScintoraEngine.KeyPress // SwiftUI has one too

/// Where a terminal's screen comes from and where its keys go.
public protocol TerminalFeed: AnyObject {
    func use<T>(_ f: (any TerminalEngine) -> T) -> T?
    func tryUse<T>(_ f: (any TerminalEngine) -> T) -> T?
    func send(_ d: Data)
    func resize(_ s: GridSize)
}
public extension TerminalFeed {
    func tryUse<T>(_ f: (any TerminalEngine) -> T) -> T? { use(f) }
}
extension SessionMirror: TerminalFeed {}

public final class TerminalView: MetalCanvas, @preconcurrency NSTextInputClient {
    public var feed: (any TerminalFeed)? { didSet { guard feed !== oldValue else { return }; marked = ""; anchor = nil; scroller.reset(); frameNow.scrollOffset = 0; frameNow.selectedBlockID = nil; contextBlock = nil; if let g = grid { feed?.resize(g) }; refresh() } }
    public private(set) var grid: GridSize?
    /// The profile of this session: what keys, the mouse and pasting do.
    public var choices = Profile() { didSet { if choices.blinkText != oldValue.blinkText { style.blinkingShown = true; follow(frameNow.cursor) } } }
    public var onFocus: (() -> Void)?
    /// Typing and pasting that belong to the line in the prompt bar go there. False keeps them here.
    var redirect: ((NSEvent) -> Bool)?, takesPaste: ((String) -> Bool)?
    private var typed: String?, marked = "", anchor: (column: Int, row: Int)?, step = SelectionStep.letter, scroller = ScrollAccumulator(), pressed = MouseMove.Button.none, blink: Timer?, phase = true, steady = true, textBlinks = false
    private var downPoint: NSPoint = .zero, didDrag = false
    private var contextBlock: CommandBlock?
    /// Viewport row and whole-row delta of the scroll being applied, so the top edge can drop a wrapped fractional offset.
    private var scrollOffsetBefore = 0, scrollRowDelta = 0

    public override init(font: TerminalFont, colors: TerminalColors, still: Bool = false, scale: CGFloat = 2) throws {
        try super.init(font: font, colors: colors, still: still, scale: scale)
        onDisplayLink = { [weak self] now in
            guard let self else { return false }
            let rowDelta = self.scroller.tick(now: now, cellHeight: self.renderer.cell.height)
            // Keep a row delta recorded by the scroll event until pull settles the top edge.
            if rowDelta != 0 || self.scrollRowDelta == 0 {
                self.scrollOffsetBefore = self.frameNow.offset
                self.scrollRowDelta = rowDelta
            }
            if rowDelta != 0 {
                _ = self.feed?.tryUse { $0.scroll(.by(rowDelta)) }
            }
            self.frameNow.scrollOffset = Float(self.scroller.fractionalOffset)
            return self.scroller.isAnimating
        }
        pull = { [weak self] f in
            guard let self else { return }
            f.scrollOffset = Float(self.scroller.fractionalOffset)
            let updated: Bool?
            if still {
                updated = self.feed?.use { $0.update(&f) }
            } else {
                updated = self.feed?.tryUse { $0.update(&f) }
            }
            if updated == nil {
                if self.feed == nil { f.lines = []; f.rows = 0; f.cursor = nil; f.changed = []; f.blocks = [] }
                else { self.refresh() }
                return
            }
            if f.onAlternateScreen {
                if self.scroller.fractionalOffset != 0 || self.scroller.isAnimating { self.scroller.reset(); f.scrollOffset = 0 }
                if f.selectedBlockID != nil { f.selectedBlockID = nil }
            } else {
                self.scroller.clampAtBounds(offset: f.offset, rows: f.rows, total: f.total)
                self.scroller.settleTopBoundary(previousOffset: self.scrollOffsetBefore, rowDelta: self.scrollRowDelta, offset: f.offset)
                self.scrollRowDelta = 0
                f.scrollOffset = Float(self.scroller.fractionalOffset)
                if let sel = f.selectedBlockID, !f.blocks.contains(where: { $0.id == sel }) {
                    f.selectedBlockID = nil
                }
            }
            self.follow(f.cursor)
        }
        onGrid = { [weak self] c, r, cell in guard let self else { return }; let s = GridSize(columns: c, rows: r, cellWidth: Int(cell.width.rounded()), cellHeight: Int(cell.height.rounded())); self.grid = s; self.feed?.resize(s) }
        style.focused = still
    }
    public required init?(coder: NSCoder) { nil }

    // MARK: Focus and cursor

    public override var acceptsFirstResponder: Bool { true }
    public override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    public override func becomeFirstResponder() -> Bool { focus(window?.isKeyWindow ?? false); onFocus?(); return true }
    public override func resignFirstResponder() -> Bool { focus(false); return true }
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); NotificationCenter.default.removeObserver(self); guard let w = window else { blink?.invalidate(); blink = nil; return }
        NotificationCenter.default.addObserver(self, selector: #selector(windowChanged), name: NSWindow.didBecomeKeyNotification, object: w); NotificationCenter.default.addObserver(self, selector: #selector(windowChanged), name: NSWindow.didResignKeyNotification, object: w)
    }
    @objc private func windowChanged() { focus(window?.isKeyWindow == true && window?.firstResponder === self) }
    private func focus(_ on: Bool) {
        guard on != style.focused else { return }; style.focused = on; style.cursorShown = true
        if feed?.use({ $0.mode(.focus) }) == true { feed?.send(Data((on ? "\u{1b}[I" : "\u{1b}[O").utf8)) }
        follow(frameNow.cursor)
    }
    /// The timer runs only while a program wants a blinking cursor and this window is in front, so an idle terminal does nothing.
    private func follow(_ c: FrameCursor?) {
        let text = choices.blinkText && frameNow.lines.contains { $0.cells.contains { $0.marks.contains(.blink) } }, want = (c?.blinks == true || text) && style.focused && window != nil; steady = c?.blinks != true; textBlinks = text
        if want, blink == nil { blink = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let v = self else { return }; v.phase.toggle(); var s = v.style; s.cursorShown = v.steady || v.phase; s.blinkingShown = !v.textBlinks || v.phase; v.style = s } } }
        else if !want, let b = blink { b.invalidate(); blink = nil; phase = true; Task { self.style.cursorShown = true; self.style.blinkingShown = true } }
    }

    // MARK: Keys

    static func mods(_ f: NSEvent.ModifierFlags) -> KeyPress.Mods {
        var m: KeyPress.Mods = []; if f.contains(.shift) { m.insert(.shift) }; if f.contains(.control) { m.insert(.control) }; if f.contains(.option) { m.insert(.option) }; if f.contains(.command) { m.insert(.command) }; if f.contains(.capsLock) { m.insert(.capsLock) }; return m
    }
    /// Control letters and the private numbers of arrows and function keys are not text.
    static func words(_ s: String?) -> String { guard let s, let v = s.unicodeScalars.first?.value, v >= 32, v != 127, !(0xf700...0xf8ff).contains(v) else { return "" }; return s }
    /// The keys of an event in the form that shortcuts are kept in.
    static func shortcut(_ e: NSEvent) -> Shortcut {
        var m: Shortcut.Mods = []; let f = e.modifierFlags; if f.contains(.shift) { m.insert(.shift) }; if f.contains(.control) { m.insert(.control) }; if f.contains(.option) { m.insert(.option) }; if f.contains(.command) { m.insert(.command) }
        return Shortcut(Shortcut.named.first { $0.code == e.keyCode }?.name ?? (e.characters(byApplyingModifiers: []) ?? "").lowercased(), m)
    }
    public override func keyDown(with e: NSEvent) {
        if marked.isEmpty, rule(e) || redirect?(e) == true { return }
        if marked.isEmpty, e.keyCode == 51, choices.deleteSendsControlH, e.modifierFlags.intersection([.command, .option, .control]).isEmpty { raw(Data([8])); return }
        if marked.isEmpty, choices.optionIsMeta, e.modifierFlags.contains(.option), !e.modifierFlags.contains(.command) {
            let plain = e.characters(byApplyingModifiers: [])?.unicodeScalars.first?.value ?? 0, t = e.characters(byApplyingModifiers: e.modifierFlags.intersection(.shift)) ?? ""
            put(KeyPress(e.isARepeat ? .again : .press, keyCode: e.keyCode, mods: Self.mods(e.modifierFlags), text: Self.words(t), plain: plain < 0xf700 ? plain : 0)); return
        }
        let was = marked; typed = ""; interpretKeyEvents([e]); let t = typed ?? ""; typed = nil
        if !marked.isEmpty || (!was.isEmpty && t.isEmpty) { return } // still composing, or the composition was given up
        if !was.isEmpty { type(t); return }
        let plain = e.characters(byApplyingModifiers: [])?.unicodeScalars.first?.value ?? 0
        put(KeyPress(e.isARepeat ? .again : .press, keyCode: e.keyCode, mods: Self.mods(e.modifierFlags), text: Self.words(t.isEmpty ? e.characters : t), plain: plain < 0xf700 ? plain : 0))
    }
    /// Keys to which the profile gave a text of its own.
    func rule(_ e: NSEvent) -> Bool { guard let r = choices.keys.first(where: { !$0.key.isEmpty && $0.key == Self.shortcut(e) }) else { return false }; raw(r.bytes); return true }

    /// Smoothly scrolls by one page (or jumps to top/bottom), snapping when Reduce Motion is enabled.
    func turn(_ t: PageTurn) {
        let n = max(1, frameNow.rows - 1), ch = Double(renderer.cell.height)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        switch t {
        case .up:
            let rows = scroller.animateJump(pixels: -Double(n) * ch, cellHeight: ch, duration: 0.14, reduceMotion: reduce, now: CACurrentMediaTime())
            scrollOffsetBefore = frameNow.offset
            scrollRowDelta = rows
            if rows != 0 { _ = feed?.use { $0.scroll(.by(rows)) } }
            frameNow.scrollOffset = Float(scroller.fractionalOffset)
        case .down:
            let rows = scroller.animateJump(pixels: Double(n) * ch, cellHeight: ch, duration: 0.14, reduceMotion: reduce, now: CACurrentMediaTime())
            scrollOffsetBefore = frameNow.offset
            scrollRowDelta = rows
            if rows != 0 { _ = feed?.use { $0.scroll(.by(rows)) } }
            frameNow.scrollOffset = Float(scroller.fractionalOffset)
        case .top:
            scroller.reset(); frameNow.scrollOffset = 0; _ = feed?.use { $0.scroll(.top) }
        case .bottom:
            scroller.reset(); frameNow.scrollOffset = 0; _ = feed?.use { $0.scroll(.bottom) }
        }
        refresh()
    }

    /// Jumps to and selects the previous or next discreet command block, animating smoothly unless Reduce Motion is on.
    public func jumpBlock(previous: Bool) {
        guard !frameNow.onAlternateScreen else { return }
        let selectable = (feed?.use { $0.blocks } ?? frameNow.blocks).filter(\.isSelectable)
        guard !selectable.isEmpty else { return }
        let target: CommandBlock
        if let curID = frameNow.selectedBlockID, let idx = selectable.firstIndex(where: { $0.id == curID }) {
            let nextIdx = previous ? max(0, idx - 1) : min(selectable.count - 1, idx + 1)
            target = selectable[nextIdx]
        } else {
            target = previous ? selectable.last! : selectable.first!
        }
        frameNow.selectedBlockID = target.id
        let maxOff = max(0, frameNow.total - frameNow.rows)
        let desiredOffset = min(maxOff, max(0, target.promptStartRow - 1))
        let ch = Double(renderer.cell.height)
        let curPx = Double(frameNow.offset) * ch + scroller.fractionalOffset
        let targetPx = Double(desiredOffset) * ch
        let deltaPx = targetPx - curPx
        if abs(deltaPx) > 0.5 {
            let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let rows = scroller.animateJump(pixels: deltaPx, cellHeight: ch, duration: 0.15, reduceMotion: reduce, now: CACurrentMediaTime())
            scrollOffsetBefore = frameNow.offset
            scrollRowDelta = rows
            if rows != 0 { _ = feed?.use { $0.scroll(.by(rows)) } }
            frameNow.scrollOffset = Float(scroller.fractionalOffset)
        }
        refresh()
    }

    public override func keyUp(with e: NSEvent) { let plain = e.characters(byApplyingModifiers: [])?.unicodeScalars.first?.value ?? 0; if let d = feed?.use({ $0.encode(KeyPress(.release, keyCode: e.keyCode, mods: Self.mods(e.modifierFlags), plain: plain < 0xf700 ? plain : 0)) }) { feed?.send(d) } }
    private func put(_ k: KeyPress) {
        if frameNow.selectedBlockID != nil { frameNow.selectedBlockID = nil }
        guard let d = feed?.use({ e -> Data in let d = e.encode(k); if !d.isEmpty { e.clearSelection(); if choices.scrollOnInput { e.scroll(.bottom) } }; return d }), !d.isEmpty else { return }
        if choices.scrollOnInput { scroller.reset(); frameNow.scrollOffset = 0 }
        style.cursorShown = true; feed?.send(k.text.isEmpty ? d : guarded(d)); refresh()
    }
    /// Some old programs take letters outside ASCII only after a Control-V.
    private func guarded(_ d: Data) -> Data { choices.escapeNonASCII && d.contains { $0 > 127 } ? Data(d.flatMap { $0 > 127 ? [22, $0] : [$0] }) : d }
    private func raw(_ d: Data) {
        guard !d.isEmpty else { return }
        frameNow.selectedBlockID = nil
        if choices.scrollOnInput { scroller.reset(); frameNow.scrollOffset = 0 }
        _ = feed?.use { $0.clearSelection(); if choices.scrollOnInput { $0.scroll(.bottom) } }; feed?.send(d); refresh()
    }
    /// The bell, for eyes.
    public func flash() {
        let v = NSView(frame: bounds); v.wantsLayer = true; v.layer?.backgroundColor = NSColor(hex: frameNow.colors.text).withAlphaComponent(0.22).cgColor; v.autoresizingMask = [.width, .height]; addSubview(v)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.22; v.animator().alphaValue = 0 } completionHandler: { MainActor.assumeIsolated { v.removeFromSuperview() } }
    }
    public func type(_ s: String) {
        guard !s.isEmpty else { return }
        frameNow.selectedBlockID = nil
        if choices.scrollOnInput { scroller.reset(); frameNow.scrollOffset = 0 }
        _ = feed?.use { $0.clearSelection(); if choices.scrollOnInput { $0.scroll(.bottom) } }; style.cursorShown = true; feed?.send(guarded(Data(s.utf8))); refresh()
    }
    public func interrupt() { type("\u{3}") }

    // MARK: Input methods

    public func insertText(_ s: Any, replacementRange r: NSRange) {
        let t = (s as? NSAttributedString)?.string ?? (s as? String) ?? ""
        marked = ""; showMarked(); if typed != nil { typed! += t } else { type(t) }
    }
    public func setMarkedText(_ s: Any, selectedRange: NSRange, replacementRange: NSRange) { marked = (s as? NSAttributedString)?.string ?? (s as? String) ?? ""; showMarked() }
    public func unmarkText() { marked = ""; showMarked() }
    public func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    public func markedRange() -> NSRange { marked.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: marked.utf16.count) }
    public func hasMarkedText() -> Bool { !marked.isEmpty }
    public func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    public func attributedSubstring(forProposedRange r: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    public func characterIndex(for p: NSPoint) -> Int { 0 }
    public override func doCommand(by s: Selector) {} // the key itself is sent, not the Mac's name for it
    private var atCursor: NSRect { let c = frameNow.cursor, s = renderer.cell; return NSRect(x: style.padding + CGFloat(c?.column ?? 0) * s.width, y: style.padding + CGFloat(c?.row ?? 0) * s.height - CGFloat(frameNow.scrollOffset), width: s.width, height: s.height) }
    public func firstRect(forCharacterRange r: NSRange, actualRange: NSRangePointer?) -> NSRect { window?.convertToScreen(convert(atCursor, to: nil)) ?? .zero }
    private lazy var composing: NSTextField = { let l = NSTextField(labelWithString: ""); l.drawsBackground = true; l.isHidden = true; addSubview(l); return l }()
    private func showMarked() {
        composing.isHidden = marked.isEmpty; guard !marked.isEmpty else { return }
        composing.attributedStringValue = NSAttributedString(string: marked, attributes: [.font: NSFont.monospacedSystemFont(ofSize: renderer.font.size, weight: .regular), .underlineStyle: 1, .foregroundColor: NSColor(hex: frameNow.colors.text)]); composing.backgroundColor = NSColor(hex: frameNow.colors.back); composing.sizeToFit(); composing.setFrameOrigin(atCursor.origin)
    }

    // MARK: Mouse

    private func place(_ e: NSEvent) -> (column: Double, row: Double) { cell(at: convert(e.locationInWindow, from: nil)) }
    private func inside(_ p: (column: Double, row: Double)) -> (column: Int, row: Int) { (min(max(0, frameNow.columns - 1), Int(p.column)), min(max(0, frameNow.rows - 1), Int(p.row))) }
    /// Programs that read the mouse get it. Shift always selects text instead.
    private func tell(_ k: MouseMove.Kind, _ b: MouseMove.Button, _ e: NSEvent) -> Bool {
        guard choices.programsGetMouse, !e.modifierFlags.contains(.shift) else { return false }; let p = place(e), c = renderer.cell
        guard let d = feed?.use({ t in t.wantsMouse ? t.encode(MouseMove(k, b, column: p.column, row: p.row, mods: Self.mods(e.modifierFlags)), cellWidth: Int(c.width.rounded()), cellHeight: Int(c.height.rounded())) : nil }), let d else { return false }; feed?.send(d); return true
    }
    public override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self); if tell(.press, .left, e) { pressed = .left; return }
        downPoint = convert(e.locationInWindow, from: nil); didDrag = false
        let p = inside(place(e)); step = e.clickCount == 2 ? .word : e.clickCount >= 3 ? .line : .letter
        if e.modifierFlags.contains(.shift), let a = anchor {
            frameNow.selectedBlockID = nil
            _ = feed?.use { $0.select(from: a, to: p, step) }
        } else {
            anchor = p
            if step != .letter { frameNow.selectedBlockID = nil }
            _ = feed?.use { if step == .letter { $0.clearSelection() } else { $0.select(from: p, to: p, step) } }
        }
        refresh()
    }
    public override func mouseDragged(with e: NSEvent) {
        if pressed == .left { _ = tell(.move, .left, e); return }; guard var a = anchor else { return }
        let pt = convert(e.locationInWindow, from: nil)
        if hypot(pt.x - downPoint.x, pt.y - downPoint.y) > 3 {
            didDrag = true
            if frameNow.selectedBlockID != nil { frameNow.selectedBlockID = nil }
        }
        let y = pt.y, by = y < 0 ? -1 : y > bounds.height ? 1 : 0
        if by != 0 { let before = frameNow.offset; _ = feed?.use { $0.scroll(.by(by)) }; _ = feed?.use { $0.update(&frameNow) }; a.row -= frameNow.offset - before; anchor = a }
        let p = inside(place(e)), from = (column: a.column, row: min(max(0, frameNow.rows - 1), max(0, a.row))); _ = feed?.use { $0.select(from: from, to: p, step) }; refresh()
    }
    public override func mouseUp(with e: NSEvent) {
        if pressed == .left { _ = tell(.release, .left, e); pressed = .none; return }
        if !didDrag && e.clickCount == 1 && !e.modifierFlags.contains(.shift) && !frameNow.onAlternateScreen {
            let p = inside(place(e))
            if let blk = feed?.use({ $0.block(atViewportRow: p.row) }) ?? nil, blk.isSelectable {
                frameNow.selectedBlockID = (frameNow.selectedBlockID == blk.id) ? nil : blk.id
            } else {
                frameNow.selectedBlockID = nil
            }
            refresh()
        } else if choices.copyOnSelect {
            copy(nil)
        }
    }
    public override func rightMouseDown(with e: NSEvent) { if !tell(.press, .right, e) { super.rightMouseDown(with: e) } }
    public override func rightMouseUp(with e: NSEvent) { if !tell(.release, .right, e) { super.rightMouseUp(with: e) } }

    public override func scrollWheel(with e: NSEvent) {
        let allowMouse = choices.programsGetMouse && !e.modifierFlags.contains(.shift)
        let allowAlt = choices.scrollFullScreen
        let p = place(e), c = renderer.cell, mods = Self.mods(e.modifierFlags)

        // Check TUI mouse-reporting / alternate-screen modes without stalling the scroll hot path.
        let cached = (feed as? SessionMirror)?.cachedInputModes
        let wantsMouse: Bool
        let isAltScroll: Bool
        if let m = cached {
            wantsMouse = allowMouse && m.wantsMouse
            isAltScroll = allowAlt && m.onAlternateScreen && m.alternateScroll
        } else {
            let queried = feed?.use { ($0.wantsMouse, $0.onAlternateScreen && $0.mode(.alternateScroll)) }
            wantsMouse = allowMouse && (queried?.0 ?? false)
            isAltScroll = allowAlt && (queried?.1 ?? false)
        }

        // Preserve exact TUI whole-line wheel behavior for btop, vim, less, etc.
        if wantsMouse || isAltScroll {
            if (e.phase == .ended || e.phase == .cancelled) && e.momentumPhase == [] { scroller.reset(); return }
            if e.momentumPhase == .ended || e.momentumPhase == .cancelled { scroller.reset(); return }
            let n = scroller.consume(deltaY: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas, cellHeight: c.height)
            guard n != 0 else { return }
            let count = min(abs(n), 20)
            let data: Data? = feed?.use { eng in
                if wantsMouse {
                    let b: MouseMove.Button = n > 0 ? .wheelUp : .wheelDown
                    return eng.encode(MouseMove(.press, b, column: p.column, row: p.row, mods: mods), cellWidth: Int(c.width.rounded()), cellHeight: Int(c.height.rounded()))
                } else {
                    return eng.encode(KeyPress(keyCode: n > 0 ? 126 : 125))
                }
            }
            if let d = data, !d.isEmpty { for _ in 0..<count { feed?.send(d) } }
            return
        }

        // Normal screen: continuous sub-pixel scrolling at up to 120 Hz.
        if e.hasPreciseScrollingDeltas {
            if e.momentumPhase == .ended || e.momentumPhase == .cancelled {
                scroller.cancelAnimation()
                return
            }
            guard e.scrollingDeltaY != 0 else { return }
            let rowDelta = scroller.addTrackpad(deltaY: e.scrollingDeltaY, cellHeight: c.height)
            scrollOffsetBefore = frameNow.offset
            scrollRowDelta = rowDelta
            if rowDelta != 0 { _ = feed?.use { $0.scroll(.by(rowDelta)) } }
            frameNow.scrollOffset = Float(scroller.fractionalOffset)
            refresh()
        } else {
            guard e.scrollingDeltaY != 0 else { return }
            let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let rowDelta = scroller.addWheel(deltaY: e.scrollingDeltaY, cellHeight: c.height, reduceMotion: reduce, now: CACurrentMediaTime())
            scrollOffsetBefore = frameNow.offset
            scrollRowDelta = rowDelta
            if rowDelta != 0 { _ = feed?.use { $0.scroll(.by(rowDelta)) } }
            frameNow.scrollOffset = Float(scroller.fractionalOffset)
            refresh()
        }
    }

    public override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }

    public override func menu(for e: NSEvent) -> NSMenu? {
        // When mouse reporting is active (e.g. btop, vim), right-click is already passed to the TUI app.
        let allowMouse = choices.programsGetMouse && !e.modifierFlags.contains(.shift)
        let mouseOn = (feed as? SessionMirror)?.cachedInputModes?.wantsMouse ?? (feed?.use { $0.wantsMouse } ?? false)
        if allowMouse && mouseOn { return nil }

        let m = NSMenu()
        contextBlock = nil
        if !frameNow.onAlternateScreen {
            let p = inside(place(e))
            if let blk = feed?.use({ $0.block(atViewportRow: p.row) }) ?? nil, blk.isSelectable {
                contextBlock = blk
                for (title, sel) in [
                    ("Copy Command", #selector(copyBlockCommand(_:))),
                    ("Copy Output", #selector(copyBlockOutput(_:))),
                    ("Copy Full Block", #selector(copyBlockFull(_:))),
                    ("Select Block Text", #selector(selectBlockText(_:))),
                ] {
                    m.addItem(withTitle: title, action: sel, keyEquivalent: "").target = self
                }
                m.addItem(.separator())
            }
        }
        for (t, s) in [("Copy", #selector(copy(_:))), ("Paste", #selector(paste(_:))), ("Select All", #selector(selectAll(_:)))] {
            m.addItem(withTitle: t, action: s, keyEquivalent: "").target = self
        }
        return m
    }

    // MARK: Block context actions

    @objc public func copyBlockCommand(_ s: Any?) { copyBlockPart(.command) }
    @objc public func copyBlockOutput(_ s: Any?) { copyBlockPart(.output) }
    @objc public func copyBlockFull(_ s: Any?) { copyBlockPart(.full) }
    @objc public func selectBlockText(_ s: Any?) {
        guard let blk = contextBlock ?? frameNow.blocks.first(where: { $0.id == frameNow.selectedBlockID }) else { return }
        _ = feed?.use { $0.selectBlock(blk) }
        refresh()
    }
    private func copyBlockPart(_ part: BlockCopyPart) {
        guard let blk = contextBlock ?? frameNow.blocks.first(where: { $0.id == frameNow.selectedBlockID }) else { return }
        guard let text = feed?.use({ $0.blockText(blk, part: part) }), !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Edit menu

    @objc public func copy(_ s: Any?) { guard let t = feed?.use({ $0.selectedText() }), let t, !t.isEmpty else { return }; NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string) }
    @objc public func paste(_ s: Any?) {
        guard let t = NSPasteboard.general.string(forType: .string), !t.isEmpty else { return }; if takesPaste?(t) == true { return }
        // Without bracketed paste every line break is a Return, so the person decides first.
        if choices.checkPaste, t.contains(where: \.isNewline), !choices.bracketedPaste || feed?.use({ $0.mode(.bracketedPaste) }) == false, let w = window {
            let a = NSAlert(); a.messageText = "Paste \(t.split(whereSeparator: \.isNewline).count) lines?"; a.informativeText = "This program treats each line break as Return, so every line may run at once."; a.addButton(withTitle: "Paste"); a.addButton(withTitle: "Cancel")
            a.beginSheetModal(for: w) { r in MainActor.assumeIsolated { if r == .alertFirstButtonReturn { self.insert(t) } } }; return
        }
        insert(t)
    }
    private func insert(_ t: String) {
        frameNow.selectedBlockID = nil
        if !choices.bracketedPaste || (!choices.pasteReturns && feed?.use({ $0.mode(.bracketedPaste) }) == false) {
            let lines = t.replacingOccurrences(of: "\r\n", with: "\n"), plain = String(String.UnicodeScalarView(lines.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 || $0 == "\n" || $0 == "\t" }))
            raw(Data((choices.pasteReturns ? plain.replacingOccurrences(of: "\n", with: "\r") : plain).utf8)); return
        }
        scroller.reset(); frameNow.scrollOffset = 0
        if let d = feed?.use({ e -> Data in e.clearSelection(); e.scroll(.bottom); return e.encodePaste(t) }) { feed?.send(d); refresh() }
    }
    @objc public override func selectAll(_ s: Any?) { frameNow.selectedBlockID = nil; _ = feed?.use { $0.selectAll() }; refresh() }

    // MARK: VoiceOver

    public override func isAccessibilityElement() -> Bool { true }
    public override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
    public override func accessibilityLabel() -> String? { "Terminal" }
    public override func accessibilityValue() -> Any? { feed?.use { $0.text(scrollback: false) } ?? "" }
}
extension NSColor { convenience init(hex v: UInt32) { let (r, g, b) = Shade.parts(v); self.init(srgbRed: r, green: g, blue: b, alpha: 1) } }

/// One session's screen. Everything the person chose for it is handed over here, so a change shows at once.
struct TerminalSurface: NSViewRepresentable {
    let model: AppModel, id: String
    func makeNSView(context: Context) -> NSView {
        let p = model.profile(of: id); guard let v = try? TerminalView(font: model.font(of: p), colors: model.colors(of: p), still: model.still && !model.live) else { return NSTextField(labelWithString: "This Mac has no Metal graphics.") }
        return v
    }
    func updateNSView(_ n: NSView, context: Context) {
        guard let v = n as? TerminalView else { return }; let new = v.feed !== model.feeds[id], p = model.profile(of: id), f = model.font(of: p), th = p.theme(model.settings.general.theme, macIsDark: model.macIsDark), c = model.colors(of: p), m = model, me = id
        model.terminals.setObject(v, forKey: id as NSString); v.onFocus = { m.focused(me) }; v.choices = p; v.redirect = { [weak m] e in m?.redirect(e, me) ?? false }; v.takesPaste = { [weak m] t in m?.paste(t, me) ?? false }
        if !v.renderer.font.matches(f) { v.use(font: f) }
        var s = v.style; s.ligatures = p.ligatures; s.boldFont = p.boldFont; s.padding = p.padding; s.contrast = p.contrast; s.opacity = model.inFront ? p.opacity : min(p.opacity, p.inactiveOpacity); if !p.image.isEmpty { s.opacity = min(s.opacity, 0.85) }
        s.blockBorder = th.border; s.blockBorderAlpha = th.borderAlpha; s.blockAccent = th.accent
        if v.style != s { v.style = s }
        if v.frameNow.colors != c { v.frameNow.colors = c; v.refresh() }
        v.feed = model.feeds[id]
        if new, !model.still || model.live, model.book.chosen == id { Task { m.focusInput(me) } }
    }
}
