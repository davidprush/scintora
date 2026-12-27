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
    @Environment(\.look) private var t; @Environment(\.isEnabled) private var on; var strong = false, bad = false, wide = false
    func makeBody(configuration c: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: t.control)
        c.label.font(.system(size: 11.5, weight: .semibold, design: t.native ? .default : .monospaced)).lineLimit(1).fixedSize().foregroundStyle(Color(hex: strong ? t.onPrimary : bad ? t.bad : t.text)).padding(.horizontal, 11).frame(maxWidth: wide ? .infinity : nil).frame(height: 24)
            .background(strong ? Color(hex: t.primary) : t.knob, in: shape).overlay(shape.strokeBorder(strong ? .clear : t.line, lineWidth: t.hair)).opacity(on ? c.isPressed ? 0.7 : 1 : 0.45).contentShape(shape)
    }
}
struct Panel<C: View>: View {
    @Environment(\.look) private var t; let title: String, note: String; @ViewBuilder let content: C
    init(_ title: String, _ note: String = "", @ViewBuilder _ content: () -> C) { self.title = title; self.note = note; self.content = content() }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: t.corner)
        VStack(spacing: 0) {
            HStack(spacing: 8) { Text(t.native ? title : title.uppercased()).font(t.native ? .system(size: 12.5, weight: .semibold) : t.label(12)).foregroundStyle(Color(hex: t.native ? t.text2 : t.text)).accessibilityAddTraits(.isHeader); Text(note).font(.system(size: 11.5)).foregroundStyle(Color(hex: t.muted)).lineLimit(1); Spacer(minLength: 0) }.padding(.horizontal, 12).frame(height: 33)
            t.line.frame(height: t.hair)
            VStack(alignment: .leading, spacing: 0) { content }.padding(.horizontal, 12).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading)
        }.background(Backing(.panel)).clipShape(shape).overlay(shape.strokeBorder(t.line, lineWidth: t.hair)).overlay { if !t.native { Corners().fill(Color(hex: t.accent)).allowsHitTesting(false) } }
            .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}
/// A name, what it does in a few words, and its control.
struct Row<C: View>: View {
    @Environment(\.look) private var t; let name: String, note: String; @ViewBuilder let control: C
    init(_ name: String, _ note: String = "", @ViewBuilder control: () -> C) { self.name = name; self.note = note; self.control = control() }
    var body: some View {
        HStack(spacing: 10) { VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 12.5)).foregroundStyle(Color(hex: t.text)); if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)).fixedSize(horizontal: false, vertical: true) } }; Spacer(minLength: 8); control.font(.system(size: 12)).foregroundStyle(Color(hex: t.text2)) }
            .padding(.vertical, 4).frame(minHeight: 32).overlay(alignment: .bottom) { t.line.opacity(0.65).frame(height: t.hair) }
    }
}
struct Switch: View {
    let name: String, note: String; @Binding var on: Bool
    init(_ name: String, _ note: String = "", _ on: Binding<Bool>) { self.name = name; self.note = note; _on = on }
    var body: some View { Row(name, note) { Toggle(name, isOn: $on).labelsHidden().toggleStyle(.switch).controlSize(.mini) } }
}
/// One of a few, from a menu.
struct Pick<T: Hashable>: View {
    let name: String, note: String, all: [(T, String)]; @Binding var value: T
    init(_ name: String, _ note: String = "", _ all: [(T, String)], _ value: Binding<T>) { self.name = name; self.note = note; self.all = all; _value = value }
    var body: some View { Row(name, note) { Picker(name, selection: $value) { ForEach(all.indices, id: \.self) { Text(all[$0].1).tag(all[$0].0) } }.labelsHidden().controlSize(.small).fixedSize() } }
}
/// A number with a slider, shown as the person would say it.
struct Slide: View {
    let name: String, note: String, range: ClosedRange<Double>, step: Double, words: (Double) -> String; @Binding var value: Double
    init(_ name: String, _ note: String = "", _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, _ words: @escaping (Double) -> String) { self.name = name; self.note = note; _value = value; self.range = range; self.step = step; self.words = words }
    var body: some View { Row(name, note) { HStack(spacing: 8) { Slider(value: Binding { value } set: { value = ($0 / step).rounded() * step }, in: range).controlSize(.mini).frame(width: 96).accessibilityLabel(name).accessibilityValue(words(value)); Text(words(value)).monospacedDigit().lineLimit(1).frame(width: 44, alignment: .trailing) } } }
}
/// A line of text to fill in.
struct Entry: View {
    @Environment(\.look) private var t; let hint: String, mono: Bool, width: CGFloat?; @Binding var text: String
    init(_ hint: String, _ text: Binding<String>, mono: Bool = false, width: CGFloat? = nil) { self.hint = hint; _text = text; self.mono = mono; self.width = width }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: t.control)
        TextField(hint, text: $text).textFieldStyle(.plain).font(.system(size: 12, design: mono ? .monospaced : .default)).foregroundStyle(Color(hex: t.text)).padding(.horizontal, 8).frame(width: width, height: 24).background(t.well, in: shape).overlay(shape.strokeBorder(t.line, lineWidth: t.hair)).autocorrectionDisabled()
    }
}
struct Segments<T: Hashable>: View {
    @Environment(\.look) private var t; let all: [(T, String)]; @Binding var value: T
    init(_ all: [(T, String)], _ value: Binding<T>) { self.all = all; _value = value }
    var body: some View {
        HStack(spacing: 2) { ForEach(all.indices, id: \.self) { i in let on = all[i].0 == value, shape = RoundedRectangle(cornerRadius: t.control - 1)
            Button { value = all[i].0 } label: { Text(all[i].1).font(.system(size: 12, weight: on ? .semibold : .regular, design: t.native ? .default : .monospaced)).foregroundStyle(Color(hex: on ? t.text : t.text2)).frame(maxWidth: .infinity).frame(height: 22).background(on ? (t.native ? (t.dark ? Color(.sRGB, white: 0.39) : .white) : Color(hex: t.primary).opacity(0.28)) : .clear, in: shape).contentShape(shape) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        } }.padding(2).background(t.track, in: RoundedRectangle(cornerRadius: t.control)).overlay(RoundedRectangle(cornerRadius: t.control).strokeBorder(t.line, lineWidth: t.hair))
    }
}
struct Heading: View { @Environment(\.look) private var t; let s: String; init(_ s: String) { self.s = s }; var body: some View { Text(s.uppercased()).font(t.label(10)).foregroundStyle(Color(hex: t.muted)).padding(.top, 10).padding(.bottom, 4).accessibilityAddTraits(.isHeader) } }
struct Words: View { @Environment(\.look) private var t; let s: String; init(_ s: String) { self.s = s }; var body: some View { Text(s).font(.system(size: 11.5)).foregroundStyle(Color(hex: t.muted)).fixedSize(horizontal: false, vertical: true).padding(.vertical, 6) } }
/// Two columns of rows that share a panel.
struct Halves<A: View, B: View>: View { @ViewBuilder let left: A; @ViewBuilder let right: B
    var body: some View { HStack(alignment: .top, spacing: 26) { VStack(alignment: .leading, spacing: 0) { left }.frame(maxWidth: .infinity, alignment: .topLeading); VStack(alignment: .leading, spacing: 0) { right }.frame(maxWidth: .infinity, alignment: .topLeading) } } }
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
