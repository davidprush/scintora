// Smooth 120 Hz sub-pixel scroll accumulator, window chrome visibility state machine, and persisted window frame.
import Foundation

/// Continuous sub-pixel scroll engine supporting 1:1 trackpad + native momentum,
/// ~120 ms cubic ease-out for discrete mouse-wheel notches and Page/Block jumps,
/// and instant snapping when Reduce Motion is enabled.
public struct ScrollAccumulator: Equatable, Sendable {
    /// Legacy whole-line residual kept for backward-compatible `consume` callers.
    public private(set) var residual: Double = 0
    /// Current fractional pixel offset in points, in `[0, cellHeight)`.
    /// 0 means the top visible row is aligned cleanly to the viewport top edge.
    public private(set) var fractionalOffset: Double = 0
    /// Active ease-out animation state (used for discrete mouse wheel, Page Up/Down, and Jump-to-Block).
    private var animRemaining: Double = 0
    private var animTotal: Double = 0
    private var animStart: Double = 0
    private var animDuration: Double = 0.12
    private var animApplied: Double = 0

    /// True while a smooth wheel/page/jump animation is actively easing toward its target.
    public var isAnimating: Bool { animRemaining != 0 }

    public init() {}

    /// Legacy whole-line consumer (positive = up, negative = down).
    public mutating func consume(deltaY: Double, precise: Bool, cellHeight: Double) -> Int {
        guard deltaY.isFinite, deltaY != 0 else { return 0 }
        let step: Double
        if precise {
            step = deltaY / max(1.0, cellHeight)
        } else {
            let scaled = deltaY * 3.0
            step = abs(scaled) < 1.0 ? (deltaY > 0 ? 1.0 : -1.0) : scaled
        }
        if (residual > 0 && step < 0) || (residual < 0 && step > 0) {
            residual = 0
        }
        residual += step
        let lines = Int(residual)
        if lines != 0 { residual -= Double(lines) }
        return lines
    }

    /// Applies a raw pixel scroll delta (negative = scroll UP toward older scrollback, positive = scroll DOWN toward bottom).
    /// Returns the whole-row delta to pass directly to `engine.scroll(.by(rowDelta))`.
    @discardableResult
    public mutating func applyPixelDelta(_ deltaPixels: Double, cellHeight: Double) -> Int {
        guard deltaPixels.isFinite, deltaPixels != 0 else { return 0 }
        let ch = max(1.0, cellHeight)
        fractionalOffset += deltaPixels
        var rowDelta = 0
        while fractionalOffset < 0 {
            fractionalOffset += ch
            rowDelta -= 1
        }
        while fractionalOffset >= ch {
            fractionalOffset -= ch
            rowDelta += 1
        }
        // Snap tiny floating-point dust near 0 cleanly.
        if abs(fractionalOffset) < 0.001 || abs(fractionalOffset - ch) < 0.001 {
            if fractionalOffset >= ch - 0.001 { rowDelta += 1 }
            fractionalOffset = 0
        }
        return rowDelta
    }

    /// Consumes a high-precision trackpad / momentum event (1:1 finger tracking).
    /// `deltaY > 0` scrolls UP toward history; `deltaY < 0` scrolls DOWN toward bottom.
    /// Returns the whole-row delta for `engine.scroll(.by(rowDelta))`.
    public mutating func addTrackpad(deltaY: Double, cellHeight: Double) -> Int {
        guard deltaY.isFinite, deltaY != 0 else { return 0 }
        cancelAnimation()
        return applyPixelDelta(-deltaY, cellHeight: cellHeight)
    }

    /// Consumes a discrete mouse-wheel notch. Eases smoothly over ~120 ms unless `reduceMotion` is true.
    /// Returns any immediate whole-row delta (non-zero when `reduceMotion` is true).
    public mutating func addWheel(deltaY: Double, cellHeight: Double, reduceMotion: Bool, now: Double) -> Int {
        guard deltaY.isFinite, deltaY != 0 else { return 0 }
        let ch = max(1.0, cellHeight)
        let scaled = deltaY * 3.0
        let lines = abs(scaled) < 1.0 ? (deltaY > 0 ? 1.0 : -1.0) : scaled
        let pixels = -lines * ch
        return animate(pixels: pixels, duration: 0.12, reduceMotion: reduceMotion, now: now)
    }

    /// Starts or extends a smooth cubic ease-out scroll animation by `pixels` (negative = up, positive = down).
    /// When `reduceMotion` is true, snaps immediately and returns the whole-row delta.
    public mutating func animate(pixels: Double, duration: Double = 0.14, reduceMotion: Bool, now: Double) -> Int {
        guard pixels.isFinite, pixels != 0 else { return 0 }
        if reduceMotion {
            cancelAnimation()
            return applyPixelDelta(pixels, cellHeight: max(1.0, abs(pixels)))
        }
        // Flip immediately on direction reversal so scrolling feels crisp.
        if (animRemaining > 0 && pixels < 0) || (animRemaining < 0 && pixels > 0) {
            animRemaining = 0
        }
        animTotal = animRemaining + pixels
        animRemaining = animTotal
        animApplied = 0
        animStart = now
        animDuration = max(0.04, duration)
        return 0
    }

    /// Snaps a jump by `pixels` immediately when Reduce Motion is enabled, or eases smoothly otherwise.
    public mutating func animateJump(pixels: Double, cellHeight: Double, duration: Double = 0.14, reduceMotion: Bool, now: Double) -> Int {
        guard pixels.isFinite, pixels != 0 else { return 0 }
        if reduceMotion {
            cancelAnimation()
            return applyPixelDelta(pixels, cellHeight: cellHeight)
        }
        return animate(pixels: pixels, duration: duration, reduceMotion: false, now: now)
    }

    /// Advances any active ease-out animation to timestamp `now` (seconds).
    /// Returns the whole-row delta for `engine.scroll(.by(rowDelta))`.
    public mutating func tick(now: Double, cellHeight: Double) -> Int {
        guard animRemaining != 0 else { return 0 }
        let elapsed = max(0, now - animStart)
        let t = min(1.0, elapsed / animDuration)
        // Cubic ease-out: 1 - (1 - t)^3
        let inv = 1.0 - t
        let eased = 1.0 - inv * inv * inv
        let targetApplied = animTotal * eased
        let step = targetApplied - animApplied
        animApplied = targetApplied
        animRemaining = animTotal - animApplied
        if t >= 1.0 || abs(animRemaining) < 0.05 {
            let finalStep = step + animRemaining
            cancelAnimation()
            return applyPixelDelta(finalStep, cellHeight: cellHeight)
        }
        return applyPixelDelta(step, cellHeight: cellHeight)
    }

    /// Clamps fractional offset cleanly when the viewport hits the top or bottom of scrollback.
    public mutating func clampAtBounds(offset: Int, rows: Int, total: Int) {
        let maxOffset = max(0, total - rows)
        if maxOffset == 0 {
            fractionalOffset = 0
            cancelAnimation()
            return
        }
        if offset >= maxOffset {
            fractionalOffset = 0
            if animRemaining > 0 { cancelAnimation() }
        } else if offset <= 0 && animRemaining < 0 {
            fractionalOffset = 0
            cancelAnimation()
        }
    }

    /// Drops a fractional offset that wrapped past the top of the scrollback.
    /// Scrolling up past row 0 makes the pixel accumulator wrap the leftover into [0, cellHeight),
    /// which draws the viewport almost a full row away from the top. The engine ignores the
    /// upward row delta, so later upward pixels walk that leftover back down and wrap again:
    /// the text jitters until the gesture ends. The bottom edge already clears its fractional
    /// offset in clampAtBounds. Call this after the viewport scroll, with the offset from
    /// before that scroll and the whole-row delta that was requested.
    /// A remainder produced by landing on row 0 from above (previousOffset + rowDelta == 0)
    /// is a real sub-pixel position and is kept, as is any downward motion away from the top.
    public mutating func settleTopBoundary(previousOffset: Int, rowDelta: Int, offset: Int) {
        guard offset <= 0, rowDelta < 0, previousOffset + rowDelta < 0 else { return }
        fractionalOffset = 0
        if animRemaining < 0 { cancelAnimation() }
    }

    /// Stops any active animation without resetting the current fractional offset.
    public mutating func cancelAnimation() {
        animRemaining = 0
        animTotal = 0
        animApplied = 0
    }

    /// Clears leftover fractional delta and animations (e.g. on resize, clear, or TUI transition).
    public mutating func reset() {
        residual = 0
        fractionalOffset = 0
        cancelAnimation()
    }
}

/// Manages visibility of the Sessions sidebar, Top header bar, and one-click Expand Terminal mode.
/// Fully Codable so every pane visibility state and pre-expand memory persists across quits and relaunches.
public struct ChromeState: Codable, Equatable, Sendable {
    public var showsSidebar: Bool = true
    public var showsTopBar: Bool = true
    public private(set) var isExpanded: Bool = false
    public private(set) var savedSidebar: Bool = true
    public private(set) var savedTopBar: Bool = true

    public init(showsSidebar: Bool = true, showsTopBar: Bool = true, isExpanded: Bool = false, savedSidebar: Bool = true, savedTopBar: Bool = true) {
        self.showsSidebar = isExpanded ? false : showsSidebar
        self.showsTopBar = isExpanded ? false : showsTopBar
        self.isExpanded = isExpanded
        self.savedSidebar = savedSidebar
        self.savedTopBar = savedTopBar
    }

    private enum CodingKeys: String, CodingKey {
        case showsSidebar, showsTopBar, isExpanded, savedSidebar, savedTopBar
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let exp = try c.decodeIfPresent(Bool.self, forKey: .isExpanded) ?? false
        let sb = try c.decodeIfPresent(Bool.self, forKey: .showsSidebar) ?? !exp
        let tb = try c.decodeIfPresent(Bool.self, forKey: .showsTopBar) ?? !exp
        self.showsSidebar = exp ? false : sb
        self.showsTopBar = exp ? false : tb
        self.isExpanded = exp
        self.savedSidebar = try c.decodeIfPresent(Bool.self, forKey: .savedSidebar) ?? true
        self.savedTopBar = try c.decodeIfPresent(Bool.self, forKey: .savedTopBar) ?? true
    }

    /// Toggles the left Sessions sidebar. Revealing it while expanded exits expanded mode cleanly.
    public mutating func toggleSidebar() {
        showsSidebar.toggle()
        if isExpanded, showsSidebar {
            isExpanded = false
        }
    }

    /// Toggles the top Scintora header bar. Revealing it while expanded exits expanded mode cleanly.
    public mutating func toggleTopBar() {
        showsTopBar.toggle()
        if isExpanded, showsTopBar {
            isExpanded = false
        }
    }

    /// Conceals both the sidebar and top bar in one click, or restores the exact prior visibility.
    public mutating func toggleExpand() {
        if isExpanded {
            if !savedSidebar && !savedTopBar {
                showsSidebar = true
                showsTopBar = true
            } else {
                showsSidebar = savedSidebar
                showsTopBar = savedTopBar
            }
            isExpanded = false
        } else {
            savedSidebar = showsSidebar
            savedTopBar = showsTopBar
            showsSidebar = false
            showsTopBar = false
            isExpanded = true
        }
    }

    /// Ensures invariant consistency after decoding from disk.
    public var tidy: ChromeState {
        isExpanded ? ChromeState(showsSidebar: false, showsTopBar: false, isExpanded: true, savedSidebar: savedSidebar, savedTopBar: savedTopBar) : self
    }
}

/// Persisted main window frame (in macOS screen coordinates).
public struct WindowFrame: Codable, Equatable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var isValid: Bool {
        x.isFinite && y.isFinite && width.isFinite && height.isFinite && width >= 860 && height >= 480 && width <= 16_000 && height <= 16_000
    }
}
