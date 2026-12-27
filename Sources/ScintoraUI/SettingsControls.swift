// Controls that only Settings needs: colours, keys and files.
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ScintoraCore

/// The Mac's own colour panel, for one colour at a time.
@MainActor final class ColorDesk: NSObject {
    static let shared = ColorDesk(); private var give: ((UInt32) -> Void)?
    func pick(_ now: UInt32, _ f: @escaping (UInt32) -> Void) { let p = NSColorPanel.shared; give = nil; p.showsAlpha = false; p.color = NSColor(hex: now); p.setTarget(self); p.setAction(#selector(changed(_:))); p.isContinuous = true; give = f; p.orderFront(nil) }
    @objc private func changed(_ p: NSColorPanel) { if let c = p.color.usingColorSpace(.sRGB) { give?(c.hex) } }
}
extension NSColor { /// Of a color in sRGB.
    var hex: UInt32 { func v(_ x: CGFloat) -> UInt32 { UInt32((min(1, max(0, x)) * 255).rounded()) }; return v(redComponent) << 16 | v(greenComponent) << 8 | v(blueComponent) } }
/// A colour that follows the theme until the person picks another. The arrow gives it back to the theme.
struct ColorRow: View {
    @Environment(\.look) private var t; let name: String, usual: UInt32; @Binding var value: UInt32?
    init(_ name: String, _ usual: UInt32, _ value: Binding<UInt32?>) { self.name = name; self.usual = usual; _value = value }
    var body: some View {
        Row(name) { HStack(spacing: 7) {
            if value != nil { Button { value = nil } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .semibold)) }.buttonStyle(.plain).foregroundStyle(Color(hex: t.muted)).help("Use the theme's color").accessibilityLabel("Use the theme's color for \(name)") }
            Button { ColorDesk.shared.pick(value ?? usual) { value = $0 } } label: { RoundedRectangle(cornerRadius: 4).fill(Color(hex: value ?? usual)).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(hex: t.text).opacity(0.28), lineWidth: 0.75)).frame(width: 34, height: 16) }.buttonStyle(.plain).accessibilityLabel(name).accessibilityValue(String(format: "%06x", value ?? usual))
        } }
    }
}
struct ColorCell: View {
    @Environment(\.look) private var t; let number: Int, usual: UInt32; @Binding var value: UInt32?
    var body: some View {
        let c = value ?? usual
        Button { ColorDesk.shared.pick(c) { value = $0 } } label: { Text(String(format: "#%06x", c)).font(.system(size: 9.5, weight: .semibold, design: .monospaced)).foregroundStyle(Color(hex: Shade.light(c) > 0.18 ? 0x101012 : 0xffffff)).frame(maxWidth: .infinity).frame(height: 22).background(Color(hex: c), in: RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(value == nil ? t.line : Color(hex: t.accent), lineWidth: value == nil ? 0.5 : 1.5)) }
            .buttonStyle(.plain).contextMenu { Button("Use the Theme's Color") { value = nil }.disabled(value == nil) }.accessibilityLabel("Color \(number)").accessibilityValue(String(format: "%06x", c))
    }
}
/// Shows a shortcut. After a click the next keys pressed become the new one; Escape leaves it and Delete removes it.
struct KeyBox: View {
    @Environment(\.look) private var t; let name: String; @Binding var value: Shortcut; var bare = false
    @State private var listening = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: t.control)
        Button { listening.toggle() } label: { Text(listening ? "Press keys…" : value.sign).font(.system(size: 12, weight: .medium)).foregroundStyle(Color(hex: listening ? t.accent : value.isEmpty ? t.muted : t.text)).lineLimit(1).frame(width: 96, height: 22).background(t.well, in: shape).overlay(shape.strokeBorder(listening ? Color(hex: t.accent) : t.line, lineWidth: listening ? 1.5 : t.hair)).contentShape(shape) }
            .buttonStyle(.plain).background { if listening { Listener(bare: bare) { listening = false; if let s = $0 { value = s } } } }.accessibilityLabel("Keys for \(name)").accessibilityValue(value.sign)
    }
    private struct Listener: NSViewRepresentable {
        let bare: Bool, done: (Shortcut?) -> Void
        final class Ear: NSView {
            var bare = false, done: ((Shortcut?) -> Void)?
            override var acceptsFirstResponder: Bool { true }
            override func viewDidMoveToWindow() { Task { self.window?.makeFirstResponder(self) } }
            private func take(_ e: NSEvent) { if e.keyCode == 53 { done?(nil); return }; if e.keyCode == 51, e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty { done?(Shortcut()); return }
                let s = TerminalView.shortcut(e); guard !s.key.isEmpty, bare || !s.mods.isDisjoint(with: [.command, .control]) || s.key.hasPrefix("f") && s.key.count > 1 else { NSSound.beep(); return }; done?(s) }
            override func performKeyEquivalent(with e: NSEvent) -> Bool { guard window?.firstResponder === self else { return false }; take(e); return true }
            override func keyDown(with e: NSEvent) { take(e) }
            override func resignFirstResponder() -> Bool { let d = done; done = nil; Task { d?(nil) }; return true }
        }
        func makeNSView(context: Context) -> Ear { let e = Ear(); e.bare = bare; e.done = done; return e }
        func updateNSView(_ e: Ear, context: Context) {}
    }
}
@MainActor enum Files {
    static func open(_ kinds: [String]? = nil, folder: Bool = false, _ f: @escaping (URL) -> Void) { let p = NSOpenPanel(); p.canChooseDirectories = folder; p.canChooseFiles = !folder; if let kinds { p.allowedContentTypes = kinds.compactMap { UTType(filenameExtension: $0) }; p.allowsOtherFileTypes = true }; p.begin { r in MainActor.assumeIsolated { if r == .OK, let u = p.url { f(u) } } } }
    static func save(_ name: String, _ d: Data, _ failed: @escaping (String) -> Void) { let p = NSSavePanel(); p.nameFieldStringValue = name; p.begin { r in MainActor.assumeIsolated { if r == .OK, let u = p.url { do { try d.write(to: u, options: .atomic) } catch { failed("\(error.localizedDescription)") } } } } }
}
