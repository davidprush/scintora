// Smooth high-precision scroll delta accumulation, window chrome visibility state machine, and persisted window frame.
import Foundation

/// Accumulates fractional trackpad deltas and discrete wheel ticks into clean whole-line scroll steps.
/// Immediately clears stale opposite-sign residuals on direction reversal so scrolling feels crisp.
public struct ScrollAccumulator: Equatable, Sendable {
    public private(set) var residual: Double = 0
    public init() {}

    /// Consumes one scroll event's Y delta and returns the whole number of lines to scroll (positive = up, negative = down).
    public mutating func consume(deltaY: Double, precise: Bool, cellHeight: Double) -> Int {
        guard deltaY.isFinite, deltaY != 0 else { return 0 }
        let step: Double
        if precise {
            step = deltaY / max(1.0, cellHeight)
        } else {
            let scaled = deltaY * 3.0
            step = abs(scaled) < 1.0 ? (deltaY > 0 ? 1.0 : -1.0) : scaled
        }
        // Instant direction-reversal reset eliminates dead-zone lag when flipping scroll direction.
        if (residual > 0 && step < 0) || (residual < 0 && step > 0) {
            residual = 0
        }
        residual += step
        let lines = Int(residual)
        if lines != 0 { residual -= Double(lines) }
        return lines
    }

    /// Clears leftover fractional delta when a scroll or momentum gesture ends or cancels.
    public mutating func reset() {
        residual = 0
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
