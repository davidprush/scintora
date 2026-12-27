// The small parts every page is made of, in the colours and measures of the reference design.
import SwiftUI
import ScintoraCore

extension Color { init(hex v: UInt32) { let (r, g, b) = Shade.parts(v); self.init(.sRGB, red: r, green: g, blue: b) } }
extension EnvironmentValues { @Entry var look: Theme = .dark }
extension Theme {
    var line: Color { Color(hex: border).opacity(borderAlpha) }
    /// Small capitals above groups and in the status bar. The HUD themes set them in the terminal's kind of type.
    func label(_ size: CGFloat = 10, _ w: Font.Weight = .semibold) -> Font { .system(size: size, weight: w, design: native ? .default : .monospaced) }
}
struct Chip: View {
    @Environment(\.look) private var t; let text: String, tone: UInt32
    init(_ text: String, _ tone: UInt32) { self.text = text; self.tone = tone }
    var body: some View { Text(text).font(t.label(10)).lineLimit(1).foregroundStyle(Color(hex: tone)).padding(.horizontal, 8).padding(.vertical, 3).background(Color(hex: tone).opacity(t.dark ? 0.13 : 0.08), in: shape).overlay(shape.strokeBorder(Color(hex: tone).opacity(0.45), lineWidth: t.hair)) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: t.native ? 10 : 3) }
}
struct Push: ButtonStyle {
    @Environment(\.look) private var t; @Environment(\.isEnabled) private var on; var strong = false, bad = false
    func makeBody(configuration c: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: t.control)
        c.label.font(.system(size: 11.5, weight: .semibold, design: t.native ? .default : .monospaced)).lineLimit(1).fixedSize().foregroundStyle(Color(hex: strong ? t.onPrimary : bad ? t.bad : t.text)).padding(.horizontal, 11).frame(height: 24)
            .background(Color(hex: strong ? t.primary : t.card), in: shape).overlay(shape.strokeBorder(strong ? .clear : t.line, lineWidth: t.hair)).opacity(on ? c.isPressed ? 0.7 : 1 : 0.45).contentShape(shape)
    }
}
struct Panel<C: View>: View {
    @Environment(\.look) private var t; let title: String; @ViewBuilder let content: C
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: t.corner)
        VStack(alignment: .leading, spacing: 0) { Text(t.native ? title : title.uppercased()).font(t.native ? .system(size: 13, weight: .semibold) : t.label(11, .bold)).foregroundStyle(Color(hex: t.native ? t.text : t.accent)).padding(.bottom, 8).accessibilityAddTraits(.isHeader); content }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: t.card), in: shape).overlay(shape.strokeBorder(t.line, lineWidth: t.hair))
    }
}
struct Row<C: View>: View {
    @Environment(\.look) private var t; let name: String, note: String; @ViewBuilder let control: C
    init(_ name: String, _ note: String = "", @ViewBuilder control: () -> C) { self.name = name; self.note = note; self.control = control() }
    var body: some View {
        HStack(spacing: 14) { VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 12.5)).foregroundStyle(Color(hex: t.text)); if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)).fixedSize(horizontal: false, vertical: true) } }; Spacer(minLength: 12); control }
            .padding(.vertical, 8).overlay(alignment: .top) { t.line.frame(height: t.hair) }
    }
}
/// The app's sign: a prompt and a spark. The icon is made from the same drawing.
public struct Mark: View {
    public init() {}
    public var body: some View {
        GeometryReader { g in let s = g.size.width
            RoundedRectangle(cornerRadius: s * 0.225, style: .continuous).fill(LinearGradient(colors: [Color(hex: 0x16263d), Color(hex: 0x070d16)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: s * 0.225, style: .continuous).strokeBorder(Color(hex: 0x38bdf8).opacity(0.35), lineWidth: s * 0.012))
            Path { p in p.move(to: CGPoint(x: s * 0.24, y: s * 0.32)); p.addLine(to: CGPoint(x: s * 0.44, y: s * 0.51)); p.addLine(to: CGPoint(x: s * 0.24, y: s * 0.70)) }.stroke(Color(hex: 0x34d399), style: StrokeStyle(lineWidth: s * 0.085, lineCap: .round, lineJoin: .round))
            Path { p in p.move(to: CGPoint(x: s * 0.53, y: s * 0.70)); p.addLine(to: CGPoint(x: s * 0.77, y: s * 0.70)) }.stroke(Color(hex: 0x38bdf8), style: StrokeStyle(lineWidth: s * 0.085, lineCap: .round))
            Path { p in let c = CGPoint(x: s * 0.66, y: s * 0.38), r = s * 0.15, i = s * 0.035
                for k in 0..<8 { let a = Double(k) * .pi / 4, d = k % 2 == 0 ? r : i * 1.4, q = CGPoint(x: c.x + d * sin(a), y: c.y - d * cos(a)); if k == 0 { p.move(to: q) } else { p.addLine(to: q) } }; p.closeSubpath() }.fill(Color(hex: 0xfbbf24))
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}
