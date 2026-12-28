// The view the terminal is drawn in. It draws only when something changed, in step with the display up to 120 Hz.
import AppKit
import QuartzCore
import ScintoraCore

@MainActor open class MetalCanvas: NSView, CALayerDelegate {
    public private(set) var renderer: CellRenderer
    public var style = RenderStyle() { didSet { if style != oldValue { metal?.isOpaque = isOpaque; if style.padding != oldValue.padding { fit() }; refresh() } } }
    public var frameNow: ScreenFrame
    /// Brings the frame up to date just before it is drawn.
    public var pull: ((inout ScreenFrame) -> Void)?
    /// Called on every 120 Hz display-link tick before drawing. Return true while an animation (scroll easing/momentum) is active.
    public var onDisplayLink: ((Double) -> Bool)?
    /// Called when the grid that fits, or the size of a cell, has changed.
    public var onGrid: ((_ columns: Int, _ rows: Int, _ cell: CGSize) -> Void)?
    public private(set) var framesDrawn = 0
    /// A picture is drawn into the window instead of a live layer, because window pictures can't see Metal layers.
    private let still: Bool
    private var link: CADisplayLink?, dirty = true, told: (Int, Int, CGSize)?
    private var metal: CAMetalLayer? { layer as? CAMetalLayer }

    public init(font: TerminalFont, colors: TerminalColors, still: Bool = false, scale: CGFloat = 2) throws {
        renderer = try CellRenderer(font: font, scale: scale); frameNow = ScreenFrame(colors: colors); self.still = still
        super.init(frame: .zero); wantsLayer = !still; if !still { layerContentsRedrawPolicy = .never }
    }
    public required init?(coder: NSCoder) { nil }
    open override var isFlipped: Bool { true }
    open override var isOpaque: Bool { style.opacity >= 1 }
    open override func makeBackingLayer() -> CALayer {
        let l = CAMetalLayer(); l.device = renderer.device; l.pixelFormat = .bgra8Unorm; l.colorspace = CGColorSpace(name: CGColorSpace.sRGB); l.framebufferOnly = true; l.isOpaque = isOpaque; l.maximumDrawableCount = 3; l.allowsNextDrawableTimeout = true; l.presentsWithTransaction = false; return l
    }
    public func use(font: TerminalFont) { renderer.use(font: font, scale: renderer.scale); fit(); refresh() }
    open override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); link?.invalidate(); link = nil; guard window != nil, !still else { return }
        let l = displayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.isPaused = true; l.add(to: .main, forMode: .common); link = l; viewDidChangeBackingProperties()
    }
    open override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties(); guard !still, let s = window?.backingScaleFactor else { return }
        if s != renderer.scale { renderer.use(font: renderer.font, scale: s) }; metal?.contentsScale = s; fit(); refresh()
    }
    open override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); fit(); refresh() }
    private func fit() {
        guard bounds.width > 20, bounds.height > 20 else { return }
        metal?.drawableSize = CGSize(width: (bounds.width * renderer.scale).rounded(), height: (bounds.height * renderer.scale).rounded())
        let g = renderer.grid(for: bounds.size, padding: style.padding); guard told == nil || told! != (g.columns, g.rows, renderer.cell) else { return }; told = (g.columns, g.rows, renderer.cell); onGrid?(g.columns, g.rows, renderer.cell)
    }
    /// Asks for one more frame (wakes the 120 Hz display link when needed).
    public func refresh() { dirty = true; if still { needsDisplay = true } else { link?.isPaused = false } }
    @objc private func tick() {
        let animating = onDisplayLink?(CACurrentMediaTime()) ?? false
        if animating { dirty = true }
        guard dirty else { link?.isPaused = true; return }
        guard bounds.width > 20, let d = metal?.nextDrawable() else { return }
        dirty = false; pull?(&frameNow); renderer.draw(&frameNow, to: d, style); framesDrawn += 1
        if !animating && !dirty { link?.isPaused = true }
    }
    open override func draw(_ r: NSRect) {
        guard still, let c = NSGraphicsContext.current?.cgContext else { return }
        pull?(&frameNow); guard let i = renderer.image(&frameNow, size: bounds.size, style) else { return }
        c.saveGState(); c.translateBy(x: 0, y: bounds.height); c.scaleBy(x: 1, y: -1); c.draw(i, in: bounds); c.restoreGState(); framesDrawn += 1
    }
    /// Which cell a point in this view lies in.
    public func cell(at p: NSPoint) -> (column: Double, row: Double) {
        (max(0, (p.x - style.padding) / renderer.cell.width), max(0, (p.y - style.padding + CGFloat(frameNow.scrollOffset)) / renderer.cell.height))
    }
}
