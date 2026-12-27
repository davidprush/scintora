// The Macs and Settings pages. A setting is here only when it does something, and nothing is kept in a file to edit.
import SwiftUI
import ScintoraCore
import ScintoraHolder
import ScintoraRender

struct MacsPage: View {
    let model: AppModel
    @Environment(\.look) private var t
    var body: some View {
        ScrollView { VStack(spacing: 12) {
            Panel(title: model.macName) {
                Row("Sessions") { Text("\(model.running) running of \(model.status.count)") }; Row("Helper", "It keeps sessions running while the app is closed.") { Text(model.helperWords) }
                Row("macOS") { Text(ProcessInfo.processInfo.operatingSystemVersion.words) }
            }
            Panel(title: "Other Macs") { Text("This version works with this Mac only. Sessions shared live between Macs come in a later version.").font(.system(size: 12)).foregroundStyle(Color(hex: t.text2)) }
        }.font(.system(size: 12)).foregroundStyle(Color(hex: t.text2)).frame(maxWidth: 720).padding(18).frame(maxWidth: .infinity) }
    }
}
extension OperatingSystemVersion { var words: String { "\(majorVersion).\(minorVersion)" + (patchVersion > 0 ? ".\(patchVersion)" : "") } }
extension AppModel { var helperWords: String { switch helper { case .starting: "Starting"; case .loginItem: "Running as a login item"; case .direct: "Running until the Mac restarts"; case .failed(let s): s } } }

struct SettingsPage: View {
    @Bindable var model: AppModel
    @Environment(\.look) private var t
    @State private var families: [String] = []
    var body: some View {
        ScrollView { VStack(spacing: 12) {
            Panel(title: "Theme") {
                HStack(spacing: 10) { ForEach(ThemeChoice.allCases, id: \.self) { c in tile(c) } }.padding(.bottom, 4)
                Text("System follows macOS and uses Dark or Light.").font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)).padding(.top, 4)
            }
            Panel(title: "Text") {
                Row("Font", "Automatic uses the first Nerd Font it finds, otherwise SF Mono.") {
                    Picker("Font", selection: $model.settings.fontFamily) { Text("Automatic (\(TerminalFont.automatic))").tag(""); Text(TerminalFont.systemName).tag(TerminalFont.systemName); ForEach(families, id: \.self) { Text($0).tag($0) }; if !model.settings.fontFamily.isEmpty, model.settings.fontFamily != TerminalFont.systemName, !families.contains(model.settings.fontFamily) { Text(model.settings.fontFamily).tag(model.settings.fontFamily) } }.labelsHidden().frame(width: 260)
                }
                Row("Size") { HStack(spacing: 8) { Text("\(model.settings.fontSize.formatted()) pt").monospacedDigit(); Stepper("Size", value: $model.settings.fontSize, in: 8...48, step: 0.5).labelsHidden() } }
                Row("Ligatures", "Draws -> and != as one sign when the font has them.") { Toggle("Ligatures", isOn: $model.settings.ligatures).labelsHidden().toggleStyle(.switch) }
            }
            Panel(title: "Sessions and helper") {
                Row("Helper", "It runs for your account only and needs no administrator password.") { Text(model.helperWords).multilineTextAlignment(.trailing) }
                Row("Remove Scintora from this Mac", "Ends every session and removes the login item, then quits.") { Button("End All and Remove…") { model.question = .uninstall }.buttonStyle(Push(bad: true)) }
            }
        }.font(.system(size: 12)).foregroundStyle(Color(hex: t.text2)).frame(maxWidth: 720).padding(18).frame(maxWidth: .infinity) }
            .task { if !model.still { families = await Task.detached { TerminalFont.evenFamilies() }.value } }
    }
    private func tile(_ c: ThemeChoice) -> some View {
        let x = c.theme(macIsDark: model.macIsDark), on = model.settings.theme == c, shape = RoundedRectangle(cornerRadius: t.control)
        return Button { model.settings.theme = c } label: {
            VStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 5) { (Text("❯ ").foregroundStyle(Color(hex: x.terminal.ansi[2])) + Text("ls ").foregroundStyle(Color(hex: x.terminal.text)) + Text("-la").foregroundStyle(Color(hex: x.terminal.ansi[4]))).font(.system(size: 11, design: .monospaced)); HStack(spacing: 0) { ForEach(1..<7) { Color(hex: x.terminal.ansi[$0]) } }.frame(height: 7) }
                    .padding(9).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: x.terminal.back), in: shape).overlay(shape.strokeBorder(on ? Color(hex: t.accent) : t.line, lineWidth: on ? 2 : t.hair))
                Text(c.title).font(.system(size: 11.5, weight: on ? .semibold : .regular)).foregroundStyle(Color(hex: on ? t.accent : t.text2))
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
extension TerminalFont { @MainActor static let automatic = TerminalFont().name }
