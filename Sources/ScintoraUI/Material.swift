// macOS's own blurred materials behind the title bar, side list, panels and window, with the same tints as the reference design.
// They show what is behind the window. Reduce Transparency makes them solid by itself. The HUD themes are solid by design.
import SwiftUI
import AppKit
import ScintoraCore

struct Glass: NSViewRepresentable {
    let material: NSVisualEffectView.Material, dark: Bool, awake: Bool
    func makeNSView(context: Context) -> NSVisualEffectView { let v = NSVisualEffectView(); v.blendingMode = .behindWindow; updateNSView(v, context: context); return v }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        if v.material != material { v.material = material }
        let wantState: NSVisualEffectView.State = awake ? .active : .followsWindowActiveState
        if v.state != wantState { v.state = wantState }
        let wantName: NSAppearance.Name = dark ? .darkAqua : .aqua
        if v.appearance?.name != wantName { v.appearance = NSAppearance(named: wantName) }
    }
}
/// Sets NSCursor.resizeLeftRight cleanly over the sidebar resize hit strip.
struct ResizeCursorView: NSViewRepresentable {
    final class CursorView: NSView {
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> CursorView { CursorView() }
    func updateNSView(_ v: CursorView, context: Context) {}
}
enum Surface { case window, bar, side, panel }
extension Theme {
    /// The material of a surface, the colour laid over it, and how much of that colour.
    func glass(_ s: Surface) -> (material: NSVisualEffectView.Material, tint: UInt32, amount: Double) {
        switch s { case .window: (.underWindowBackground, window, dark ? 0.55 : 0.45); case .bar: (.titlebar, bar, 0.35); case .side: (.sidebar, side, 0.2); case .panel: (.popover, card, dark ? 0.35 : 0.45) }
    }
    func solid(_ s: Surface) -> UInt32 { switch s { case .window: window; case .bar: bar; case .side: side; case .panel: card } }
    /// Controls on a panel let its material show through.
    var knob: Color { native ? .white.opacity(dark ? 0.09 : 0.75) : Color(hex: field) }
    var well: Color { native ? .white.opacity(dark ? 0.08 : 0.8) : Color(hex: field) }
    var track: Color { native ? (dark ? .white.opacity(0.07) : .black.opacity(0.055)) : Color(hex: field) }
}
extension EnvironmentValues { /// Pictures draw the materials as in the front window. A real window follows its own state.
    @Entry var awake = false }
struct Backing: View {
    @Environment(\.look) private var t
    @Environment(\.awake) private var awake
    let surface: Surface
    init(_ s: Surface) { surface = s }
    var body: some View {
        if t.native { let g = t.glass(surface); ZStack { Glass(material: g.material, dark: t.dark, awake: awake); Color(hex: g.tint).opacity(g.amount) }.accessibilityHidden(true) } else { Color(hex: t.solid(surface)) }
    }
}
/// Gives the window itself the theme's appearance, so its buttons and menus match.
struct WindowLook: NSViewRepresentable {
    let dark: Bool
    final class Probe: NSView { var dark = true { didSet { apply() } }; override func viewDidMoveToWindow() { apply() }; func apply() { let want: NSAppearance.Name = dark ? .darkAqua : .aqua; if window?.appearance?.name != want { window?.appearance = NSAppearance(named: want) } } }
    func makeNSView(context: Context) -> Probe { let v = Probe(); v.dark = dark; return v }
    func updateNSView(_ v: Probe, context: Context) { if v.dark != dark { v.dark = dark } }
}
/// The marks at the corners of every panel in the HUD themes.
struct Corners: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for (x, sx) in [(r.minX, 1.0), (r.maxX, -1.0)] { for (y, sy) in [(r.minY, 1.0), (r.maxY, -1.0)] { p.addRect(CGRect(x: min(x, x + 14 * sx), y: min(y, y + 2 * sy), width: 14, height: 2)); p.addRect(CGRect(x: min(x, x + 2 * sx), y: min(y, y + 14 * sy), width: 2, height: 14)) } }
        return p
    }
}
