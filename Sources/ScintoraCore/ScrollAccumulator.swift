// Smooth high-precision scroll delta accumulation and window chrome visibility state machine.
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
public struct ChromeState: Equatable, Sendable {
    public var showsSidebar: Bool = true
    public var showsTopBar: Bool = true
    public private(set) var isExpanded: Bool = false
    private var savedSidebar: Bool = true
    private var savedTopBar: Bool = true

    public init(showsSidebar: Bool = true, showsTopBar: Bool = true) {
        self.showsSidebar = showsSidebar
        self.showsTopBar = showsTopBar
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
}
