// Every setting of the app, each with a control. The list at the side can be searched, and nothing is kept in a file to edit.
import SwiftUI
import UniformTypeIdentifiers
import ScintoraCore
import ScintoraHolder
import ScintoraNet
import ScintoraRender

public enum SettingsSection: String, CaseIterable, Sendable { case general = "General", profiles = "Profiles", window = "Window & Splits", shell = "Shell & Startup", keyboard = "Keyboard", bell = "Bell & Alerts", restore = "Scrollback & Restore", ai = "AI & Models", macs = "Macs & Network", privacy = "Security & Privacy", advanced = "Advanced" }
public enum ProfileTab: String, CaseIterable, Sendable { case text = "Text", window = "Window", tab = "Titles", shell = "Shell", keyboard = "Keyboard", advanced = "Advanced" }

/// What the search finds: the words of a setting and where it is.
struct Place: Identifiable { let words: String, also: String, section: SettingsSection, tab: ProfileTab?; var id: String { words }
    init(_ w: String, _ s: SettingsSection, _ t: ProfileTab? = nil, _ also: String = "") { words = w; section = s; tab = t; self.also = also }
    static let all: [Place] = [Place("Theme", .general, nil, "dark light huddy slate system appearance"), Place("Sessions sidebar width", .window, nil, "sidebar resize pane expand top bar"), Place("When Scintora opens", .general, nil, "startup session group"), Place("New sessions use", .general, nil, "profile"), Place("Settings backup", .general, nil, "export import json"),
        Place("Font and size", .profiles, .text, "nerd typeface"), Place("Ligatures", .profiles, .text), Place("Line height and letter spacing", .profiles, .text), Place("Cursor shape and blinking", .profiles, .text, "block bar underline"), Place("Colors", .profiles, .text, "ansi background foreground selection text bold palette"), Place("Bright colors for bold text", .profiles, .text), Place("Minimum contrast", .profiles, .text, "readable dim"),
        Place("Background opacity and blur", .profiles, .window, "transparent translucent image picture"), Place("Padding", .profiles, .window, "margin"), Place("Columns and rows", .profiles, .window, "size"), Place("Titles", .profiles, .tab, "tab name path folder activity"), Place("Startup command", .profiles, .shell), Place("Starting folder", .profiles, .shell, "working directory home"), Place("Environment", .profiles, .shell, "variables env"), Place("When the shell exits", .profiles, .shell, "close"), Place("Ask before ending", .profiles, .shell, "confirm"),
        Place("Option as Meta", .profiles, .keyboard, "alt esc"), Place("Keys that send text", .profiles, .keyboard, "escape map function"), Place("Copy on select", .profiles, .keyboard, "mouse clipboard"), Place("Mouse reporting", .profiles, .keyboard, "programs vim tmux"), Place("TERM type", .profiles, .advanced, "terminfo xterm"), Place("Delete sends Control-H", .profiles, .advanced), Place("Language variables", .profiles, .advanced, "locale lang"),
        Place("Dim other panes", .window, nil, "split"), Place("⌘1–9", .window, nil, "number"), Place("Login shell", .shell, nil, "zsh bash fish"), Place("Shortcuts", .keyboard, nil, "keys clear reset restart new session split tabs copy paste find"), Place("Bell", .bell, nil, "sound flash badge bounce alert"),
        Place("Scrollback limit", .restore, nil, "lines history"), Place("After the Mac restarts", .restore, nil, "reboot recovery btop top htop relaunch"), Place("Programs that may start again", .restore, nil, "allowlist safe"), Place("Helper", .restore, nil, "restart uninstall login item"), Place("Models", .ai, nil, "mlx ollama lm studio llama.cpp jan apple local runner discover address port key"), Place("Ask in plain English", .ai, nil, "prompt question english # command i trigger"), Place("Prompt bar", .ai, nil, "editor input suggestions autocomplete completion"), Place("Risky commands", .ai, nil, "guard sudo rm erase command return safety strict"), Place("Order to try", .macs, nil, "links between macs thunderbolt ethernet wi-fi fallback failover"), Place("Paired Macs", .macs, nil, "pair remove revoke access allow watch only six digits"), Place("Find Macs by themselves", .macs, nil, "bonjour discovery address"), Place("Reconnect by itself", .macs, nil, "sleep wake network"), Place("Keep this Mac awake on power", .macs, nil, "sleep"), Place("Ask before a Mac types here", .macs, nil, "permission first time"), Place("Port", .macs, nil, "network firewall number"), Place("Encryption", .macs, nil, "security key fingerprint noise curve25519"), Place("Check pasted text", .privacy, nil, "bracketed paste safety"), Place("Saved text", .privacy, nil, "private"), Place("Suite Bridge", .advanced, nil, "bridge url scheme socket companion apps ipc draft no auto run"), Place("Remove Scintora", .advanced, nil, "uninstall")]
    static func find(_ s: String) -> [Place] { let w = s.lowercased().split(separator: " "); return all.filter { p in let t = (p.words + " " + p.also + " " + p.section.rawValue).lowercased(); return w.allSatisfy { t.contains($0) } } }
}
struct SettingsSide: View {
    @Bindable var model: AppModel
    @Environment(\.look) private var t
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Entry("Search settings", $model.sought).padding(.bottom, 8)
            if model.sought.trimmingCharacters(in: .whitespaces).isEmpty { ForEach(SettingsSection.allCases, id: \.self) { s in line(s.rawValue, nil, model.section == s) { model.section = s } } }
            else { let f = Place.find(model.sought); if f.isEmpty { Words("No setting has these words.") }; ScrollView { VStack(alignment: .leading, spacing: 3) { ForEach(f) { p in line(p.words, p.section.rawValue + (p.tab.map { " → " + $0.rawValue } ?? ""), false) { model.section = p.section; if let x = p.tab { model.profileTab = x } } } } } }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func line(_ a: String, _ b: String?, _ on: Bool, _ f: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: t.control)
        return Button(action: f) { VStack(alignment: .leading, spacing: 1) { Text(a).font(.system(size: 12.5, weight: on ? .semibold : .regular)).foregroundStyle(Color(hex: on ? t.onPrimary : t.text)); if let b { Text(b).font(.system(size: 10.5)).foregroundStyle(Color(hex: t.muted)) } }.lineLimit(1).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: b == nil ? 26 : 34, alignment: .leading).background(on ? Color(hex: t.primary) : .clear, in: shape).contentShape(shape) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
struct SettingsStrip: View {
    let model: AppModel
    var body: some View {
        let t = model.theme, p = model.edited, s = model.section
        HStack(spacing: 7) {
            Chip(s.rawValue.uppercased(), t.accent)
            if s == .macs { Chip("ENCRYPTED", t.good) }; if s == .advanced { Chip("BRIDGE V1", t.accent); Chip("NO AUTO-RUN", t.good) }
            if s.usesProfile { Chip("PROFILE · " + p.name.uppercased(), t.good); if model.settings.defaultProfile == p.id { Chip("DEFAULT", t.cyan) } }
            Spacer(minLength: 8)
            if s == .profiles {
                Button("Make Default") { model.settings.defaultProfile = p.id }.disabled(model.settings.defaultProfile == p.id); Button("Duplicate") { model.editing = model.settings.copyProfile(p.id) }
                Button("Use Theme Colors") { model.edited.useThemeColors() }.disabled(p == { var q = p; q.useThemeColors(); return q }())
            } else if s.usesProfile, model.settings.profiles.count > 1 { Menu(p.name) { ForEach(model.settings.profiles) { q in Button(q.name) { model.editing = q.id } } }.menuStyle(.button).fixedSize() }
            else if s == .keyboard { Button("Usual Keys") { model.settings.shortcuts = [:] }.disabled(model.settings.shortcuts.isEmpty) }
        }.buttonStyle(Push())
    }
}
extension SettingsSection { var usesProfile: Bool { [.profiles, .bell, .restore, .privacy].contains(self) } }

struct SettingsPage: View {
    @Bindable var model: AppModel
    @Environment(\.look) private var t
    @State private var families: [String] = []
    private func b<T>(_ k: WritableKeyPath<Profile, T>) -> Binding<T> { let m = model; return Binding { m.edited[keyPath: k] } set: { m.edited[keyPath: k] = $0 } }
    private func choices<T: CaseIterable & Hashable>(_ f: (T) -> String) -> [(T, String)] { T.allCases.map { ($0, f($0)) } }
    var body: some View {
        if model.section == .profiles { profiles } else {
            ScrollView { VStack(spacing: 12) { switch model.section {
                case .general: general; case .window: window; case .shell: shell; case .keyboard: keyboard; case .bell: bell; case .restore: restore; case .ai: ModelsPage(model: model); case .macs: macs; case .privacy: privacy; default: advanced } }.frame(maxWidth: 900).frame(maxWidth: .infinity) }.scrollIndicators(.automatic)
        }
    }

    // MARK: General

    @ViewBuilder private var general: some View {
        Panel("Theme", "for the window and every profile that follows it") {
            HStack(spacing: 10) { ForEach(ThemeChoice.allCases, id: \.self) { c in tile(c.theme(macIsDark: model.macIsDark), c.title, model.settings.general.theme == c) { model.settings.general.theme = c } } }.padding(.vertical, 7); Words("System follows macOS and uses Dark or Light.")
        }
        Panel("Opening") {
            Pick("When Scintora opens, show", "", choices(\.title), $model.settings.general.start)
            if model.settings.general.start == .group { Pick("Group", "Up to four of its sessions share the window.", model.book.groups.map { ($0.id, $0.name) }, $model.settings.general.startGroup) }
            Pick("New sessions use", "", model.settings.profiles.map { ($0.id, $0.name) }, $model.settings.defaultProfile); Switch("Use the current session's profile instead", "", $model.settings.general.sameProfile)
        }
        Panel("Settings backup") {
            Row("Save a copy", "A file with everything here, for another Mac or for later. Sessions are not in it.") { Button("Export…") { do { Files.save("Scintora Settings.json", try model.backup()) { model.problem = $0 } } catch { model.problem = "\(error)" } }.buttonStyle(Push()) }
            Row("Take over a copy", "Replaces the settings above. Sessions stay as they are.") { Button("Import…") { Files.open(["json"]) { u in guard let d = try? Data(contentsOf: u), model.restore(d) else { model.problem = "\(u.lastPathComponent) is not a copy of Scintora's settings."; return } } }.buttonStyle(Push()) }
        }
    }
    private func tile(_ x: Theme, _ name: String, _ on: Bool, _ c: TerminalColors? = nil, _ f: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: t.control), k = c ?? x.terminal
        return Button(action: f) {
            VStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 3) { (Text("❯ ").foregroundStyle(Color(hex: k.ansi[2])) + Text("ls ").foregroundStyle(Color(hex: k.text)) + Text("-la").foregroundStyle(Color(hex: k.ansi[4]))); (Text("src ").foregroundStyle(Color(hex: k.ansi[4])) + Text("a.md").foregroundStyle(Color(hex: k.ansi[3]))) }.font(.system(size: 10.5, design: .monospaced)).lineLimit(1)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: k.back), in: shape).overlay(shape.strokeBorder(on ? Color(hex: t.accent) : t.line, lineWidth: on ? 2 : t.hair))
                Text(name).font(.system(size: 11.5, weight: on ? .semibold : .regular)).foregroundStyle(Color(hex: on ? t.accent : t.text2)).lineLimit(1)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Profiles

    private var profiles: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 8) {
                ScrollView { VStack(spacing: 10) { ForEach(model.settings.profiles) { p in tile(p.theme(model.settings.general.theme, macIsDark: model.macIsDark), p.name, model.editing == p.id, model.colors(of: p)) { model.editing = p.id }.contextMenu { Button("Duplicate") { model.editing = model.settings.copyProfile(p.id) }; Button("Export…") { export(p) }; Button("Delete…", role: .destructive) { model.propose(.deleteProfile(p.id)) }.disabled(model.settings.profiles.count < 2) } } }.padding(2) }.scrollIndicators(.never)
                Button("+ New") { model.editing = model.settings.addProfile() }.buttonStyle(Push(wide: true)); Button("Import…") { take() }.buttonStyle(Push(wide: true)).help("Profiles from Terminal.app, colors from iTerm2 and Ghostty themes"); Button("Export…") { export(model.edited) }.buttonStyle(Push(wide: true)); Button("Delete…") { model.propose(.deleteProfile(model.editing)) }.buttonStyle(Push(bad: true, wide: true)).disabled(model.settings.profiles.count < 2)
            }.frame(width: 112)
            VStack(spacing: 10) {
                Segments(ProfileTab.allCases.map { ($0, $0.rawValue) }, $model.profileTab)
                ScrollView { VStack(spacing: 12) { switch model.profileTab { case .text: text; case .window: look; case .tab: titles; case .shell: profileShell; case .keyboard: profileKeys; case .advanced: profileAdvanced } } }.scrollIndicators(.automatic)
            }
        }.task { if !model.still { families = await TerminalFont.away { TerminalFont.evenFamilies() } } }
    }
    @ViewBuilder private var text: some View {
        let p = model.edited, th = p.theme(model.settings.general.theme, macIsDark: model.macIsDark), c = th.terminal
        Panel("Text and colors") {
            Halves {
                Row("Name") { Entry("Name", b(\.name), width: 170) }
                Row("Font") { Picker("Font", selection: b(\.fontFamily)) { Text("Automatic (\(TerminalFont.automatic))").tag(""); Text(TerminalFont.systemName).tag(TerminalFont.systemName); ForEach(families.filter { $0 != TerminalFont.systemName }, id: \.self) { Text($0).tag($0) }; if !p.fontFamily.isEmpty, p.fontFamily != TerminalFont.systemName, !families.contains(p.fontFamily) { Text(p.fontFamily).tag(p.fontFamily) } }.labelsHidden().controlSize(.small).frame(maxWidth: 190) }
                Row("Size") { HStack(spacing: 6) { Text("\(p.fontSize.formatted()) pt").monospacedDigit(); Stepper("Size", value: b(\.fontSize), in: 8...48, step: 0.5).labelsHidden().controlSize(.small) } }
                Switch("Ligatures", "", b(\.ligatures)); Switch("Smooth text", "", b(\.smooth)); Switch("Bold font for bold text", "", b(\.boldFont)); Switch("Bright colors for bold text", "", b(\.brightBold)); Switch("Blinking text", "", b(\.blinkText))
                Slide("Line height", "", b(\.lineHeight), 0.8...2, 0.05) { String(format: "%.2f×", $0) }; Slide("Letter spacing", "", b(\.letterSpacing), 0.8...1.6, 0.05) { String(format: "%.2f×", $0) }
            } right: {
                Pick("Theme", "", [(nil, "Follow the window")] + ThemeChoice.allCases.map { (Optional($0), $0.title) }, b(\.theme))
                ColorRow("Text", c.text, b(\.textColor)); ColorRow("Background", c.back, b(\.backColor)); ColorRow("Bold text", p.textColor ?? c.text, b(\.boldColor)); ColorRow("Selection", c.selected, b(\.selectionColor)); ColorRow("Cursor", c.cursor, b(\.cursorColor))
                Row("Cursor shape") { HStack(spacing: 4) { ForEach(CursorChoice.allCases, id: \.self) { k in shape(k, p.cursor == k) } } }
                Switch("Blink cursor", "", b(\.cursorBlinks)); Switch("Programs may use colors", "", b(\.ansiColors)); Slide("Minimum contrast", "", b(\.contrast), 1...10, 0.5) { "\($0.formatted()) : 1" }
            }
            Heading("ANSI colors · click any to change")
            Grid(horizontalSpacing: 6, verticalSpacing: 6) { ForEach(0..<2) { r in GridRow { ForEach(0..<8) { i in let n = r * 8 + i; ColorCell(number: n, usual: c.ansi[n], value: Binding { model.edited.ansi[n] } set: { model.edited.ansi[n] = $0 }) } } } }.padding(.bottom, 7)
        }
    }
    private func shape(_ k: CursorChoice, _ on: Bool) -> some View {
        let s = RoundedRectangle(cornerRadius: t.control - 1), c = Color(hex: on ? t.onPrimary : t.text)
        return Button { model.edited.cursor = k } label: { ZStack { switch k { case .block: c.frame(width: 7, height: 13); case .underline: c.frame(width: 8, height: 2).offset(y: 5); case .bar: c.frame(width: 2, height: 13) } }.frame(width: 28, height: 20).background(on ? Color(hex: t.primary) : t.knob, in: s).overlay(s.strokeBorder(t.line, lineWidth: t.hair)).contentShape(s) }.buttonStyle(.plain).help(k.title).accessibilityLabel(k.title).accessibilityAddTraits(on ? .isSelected : [])
    }
    @ViewBuilder private var look: some View {
        let p = model.edited, pc: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }
        Panel("Background") {
            Slide("Opacity", "How solid the terminal's background is. Text stays solid.", b(\.opacity), 0.2...1, 0.01, pc); Slide("Opacity of windows behind", "Used while another window is in front.", b(\.inactiveOpacity), 0.2...1, 0.01, pc)
            Switch("Blur what is behind", "Shows the desktop softly through a background that is not solid. Off shows the window's own color.", b(\.blur))
            Row("Picture", p.image.isEmpty ? "None" : (p.image as NSString).lastPathComponent) { HStack(spacing: 6) { if !p.image.isEmpty { Button("Remove") { model.edited.image = "" } }; Button("Choose…") { picture() } }.buttonStyle(Push()) }
        }
        Panel("Size") {
            Slide("Padding", "Free space around the text.", b(\.padding), 0...40, 1) { "\(Int($0)) pt" }
            Row("Columns and rows", "For a new window. A window you size yourself stays as it is.") { HStack(spacing: 6) { Text("\(p.columns)").monospacedDigit(); Stepper("Columns", value: b(\.columns), in: 20...500).labelsHidden(); Text("× \(p.rows)").monospacedDigit(); Stepper("Rows", value: b(\.rows), in: 5...300).labelsHidden(); Button("Size Window Now") { fit(p) }.buttonStyle(Push()) }.controlSize(.small) }
        }
    }
    @ViewBuilder private var titles: some View {
        Panel("Titles", "what they show, in this order") { Heading("Above the terminal"); parts(\.titleParts); Heading("In the list at the side"); parts(\.rowParts); Color.clear.frame(height: 6) }
        Panel("Activity") { Switch("Mark sessions with new output", "A dot in the list until you look at the session.", b(\.showActivity)) }
    }
    private func parts(_ k: WritableKeyPath<Profile, [TitlePart]>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 7)], alignment: .leading, spacing: 7) { ForEach(TitlePart.allCases, id: \.self) { x in let i = model.edited[keyPath: k].firstIndex(of: x), on = i != nil, s = RoundedRectangle(cornerRadius: t.control)
            Button { if let i { model.edited[keyPath: k].remove(at: i) } else { model.edited[keyPath: k].append(x) } } label: { HStack(spacing: 6) { Text(i.map { "\($0 + 1)" } ?? "+").font(.system(size: 10.5, weight: .bold)).monospacedDigit().foregroundStyle(Color(hex: on ? t.accent : t.muted)).frame(width: 14); Text(x.words).font(.system(size: 12)).foregroundStyle(Color(hex: on ? t.text : t.text2)).lineLimit(1); Spacer(minLength: 0) }.padding(.horizontal, 8).frame(height: 26).background(on ? Color(hex: t.accent).opacity(0.14) : t.knob, in: s).overlay(s.strokeBorder(on ? Color(hex: t.accent).opacity(0.5) : t.line, lineWidth: t.hair)).contentShape(s) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []) } }
    }
    @ViewBuilder private var profileShell: some View {
        let p = model.edited
        Panel("Startup", "for sessions made from now on") {
            Row("Startup command", "Empty starts the shell alone.") { Entry("none", b(\.command), mono: true, width: 260) }
            if !p.command.isEmpty { Switch("Run it inside the shell", "On, the prompt is there when the command has ended. Off, the session ends with it.", b(\.insideShell)) }
            Pick("Starting folder", "", choices(\.title), b(\.folder)); if p.folder == .custom { Row("Folder") { HStack(spacing: 6) { Entry("~/Projects", b(\.customFolder), mono: true, width: 220); Button("Choose…") { Files.open(folder: true) { model.edited.customFolder = ($0.path as NSString).abbreviatingWithTildeInPath } }.buttonStyle(Push()) } } }
        }
        Panel("Environment", "added when a shell starts") {
            ForEach(p.environment.indices, id: \.self) { i in HStack(spacing: 6) { Entry("NAME", Binding { model.edited.environment[at: i]?.name ?? "" } set: { model.edited.environment[i].name = $0 }, mono: true, width: 170); Text("=").foregroundStyle(Color(hex: t.muted)); Entry("value", Binding { model.edited.environment[at: i]?.value ?? "" } set: { model.edited.environment[i].value = $0 }, mono: true); if !p.environment[i].isUsable, !p.environment[i].name.isEmpty { Chip("not a valid name", t.warn) }; remove { model.edited.environment.remove(at: i) } }.padding(.vertical, 4) }
            Button("+ Variable") { model.edited.environment.append(EnvPair()) }.buttonStyle(Push()).padding(.vertical, 6)
        }
        Panel("Ending") {
            Pick("When the shell exits", "", choices(\.title), b(\.onExit)); Pick("Ask before Restart and Delete", "", choices(\.title), b(\.ask))
            if p.ask == .unlessListed { names("Programs that need no question", b(\.quietPrograms)) }
        }
    }
    @ViewBuilder private var profileKeys: some View {
        let p = model.edited
        Panel("Keys that send something else", "\\e is Escape, \\n Return, \\t Tab, \\x1b any byte") {
            ForEach(p.keys.indices, id: \.self) { i in HStack(spacing: 8) { KeyBox(name: "rule \(i + 1)", value: Binding { model.edited.keys[at: i]?.key ?? Shortcut() } set: { model.edited.keys[i].key = $0 }, bare: true); Image(systemName: "arrow.right").foregroundStyle(Color(hex: t.muted)); Entry("\\e[1;5C", Binding { model.edited.keys[at: i]?.text ?? "" } set: { model.edited.keys[i].text = $0 }, mono: true); remove { model.edited.keys.remove(at: i) } }.padding(.vertical, 4) }
            Button("+ Key") { model.edited.keys.append(KeyRule()) }.buttonStyle(Push()).padding(.vertical, 6)
        }
        Panel("Keys and mouse") {
            Switch("Use Option as Meta", "Option sends Escape first, as Emacs and shells expect. Off types signs such as ø.", b(\.optionIsMeta)); Switch("Scroll programs that fill the screen", "The wheel sends arrow keys to programs such as less.", b(\.scrollFullScreen))
            Switch("Copy on select", "Selected text goes to the clipboard at once.", b(\.copyOnSelect)); Switch("Programs get the mouse", "Mouse reporting for programs such as vim, tmux and btop. Shift always selects text.", b(\.programsGetMouse))
        }
    }
    @ViewBuilder private var profileAdvanced: some View {
        Panel("Terminal type") { Pick("Declare terminal as", "For shells started from now on.", Profile.terms.map { ($0, $0) }, b(\.term)); Switch("Set language variables", "LANG follows macOS when nothing else sets it.", b(\.setsLocale)); Switch("Automatic shell integration (command blocks)", "Adds an opt-out OSC 133 hook for zsh and bash without editing your dotfiles.", b(\.usesShellIntegration)) }
        Panel("Input") {
            Switch("Delete sends Control-H", "", b(\.deleteSendsControlH)); Switch("Escape non-ASCII input with Control-V", "", b(\.escapeNonASCII)); Switch("Paste line breaks as Return", "", b(\.pasteReturns)); Switch("Allow keypad mode", "Programs may give the number pad other meanings.", b(\.keypadMode)); Switch("Scroll to the bottom when typing", "", b(\.scrollOnInput))
        }
    }

    // MARK: Window, shell and keys

    @ViewBuilder private var window: some View {
        Panel("Splits") { Switch("Dim panes that are not in use", "", $model.settings.general.dimPanes); Row("Split the window", "The new session starts beside or below the chosen one.") { HStack(spacing: 6) { Button("Right") { model.split(down: false) }; Button("Down") { model.split(down: true) } }.buttonStyle(Push()).disabled(model.feed == nil) } }
        Panel("Sidebar") {
            Row("Sessions sidebar width", "Drag the divider or double-click it to reset. (\(Int(model.settings.general.sidebarWidth)) pt)") {
                HStack(spacing: 8) {
                    Slider(value: $model.settings.general.sidebarWidth, in: GeneralSettings.minSidebarWidth...GeneralSettings.maxSidebarWidth, step: 1).frame(width: 140)
                    Button("Reset") { model.resetSidebarWidth() }.buttonStyle(Push()).disabled(model.settings.general.sidebarWidth == GeneralSettings.defaultSidebarWidth)
                }
            }
        }
        Panel("Switching") { Switch("⌘1–9 go to a session", "In the order of the list at the side.", $model.settings.general.numberKeys) }
        Panel("Look") { Row("Opacity, blur, picture, padding and size", "They belong to a profile.") { Button("Open Profiles → Window") { model.section = .profiles; model.profileTab = .window }.buttonStyle(Push()) }; Row("Titles", "They belong to a profile.") { Button("Open Profiles → Titles") { model.section = .profiles; model.profileTab = .tab }.buttonStyle(Push()) } }
    }
    private static let shells: [String] = ((try? String(contentsOfFile: "/etc/shells", encoding: .utf8)) ?? "/bin/zsh").split(separator: "\n").map(String.init).filter { $0.hasPrefix("/") && access($0, X_OK) == 0 }
    @ViewBuilder private var shell: some View {
        let s = model.settings.general.shell, listed = s.isEmpty || Self.shells.contains(s)
        Panel("Shell", "for sessions made from now on") {
            Pick("New sessions open with", "The login shell is the one macOS has for your account.", [("", "Login shell")] + Self.shells.map { ($0, $0) } + (listed ? [] : [(s, s)]), $model.settings.general.shell)
            Row("Another program", access(s, X_OK) == 0 || s.isEmpty ? "The full path of a shell." : "Nothing can be started there, so the login shell is used.") { HStack(spacing: 6) { Entry("/opt/homebrew/bin/fish", $model.settings.general.shell, mono: true, width: 220); Button("Choose…") { Files.open { model.settings.general.shell = $0.path } }.buttonStyle(Push()) } }
        }
        Words("The startup command, folder, environment and what happens at the end belong to the profile “\(model.edited.name)”.").frame(maxWidth: .infinity, alignment: .leading); profileShell
    }
    @ViewBuilder private var keyboard: some View {
        Panel("Shortcuts", "click one and press the new keys · Delete removes it · Escape leaves it") {
            Halves { keys(.session); keys(.edit) } right: { keys(.view) }
            Color.clear.frame(height: 6)
        }
        Panel("Inside the terminal") { Row("Keys that send something else, Option as Meta, mouse", "They belong to a profile.") { Button("Open Profiles → Keyboard") { model.section = .profiles; model.profileTab = .keyboard }.buttonStyle(Push()) } }
    }
    @ViewBuilder private func keys(_ g: AppCommand.Group) -> some View {
        Heading(g.rawValue)
        ForEach(AppCommand.allCases.filter { $0.group == g }, id: \.self) { c in let k = model.settings.shortcut(c), other = model.settings.owner(of: k, except: c)
            Row(c.title.replacingOccurrences(of: "…", with: ""), other.map { "Also used by \($0.title)" } ?? "") { HStack(spacing: 6) {
                if model.settings.shortcuts[c.rawValue] != nil { Button { model.settings.shortcuts[c.rawValue] = nil } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .semibold)) }.buttonStyle(.plain).foregroundStyle(Color(hex: t.muted)).help("Usual keys: \(c.usual.sign)").accessibilityLabel("Usual keys for \(c.title)") }
                KeyBox(name: c.title, value: Binding { model.settings.shortcut(c) } set: { model.settings.set($0, for: c) })
            } }
        }
    }
    @ViewBuilder private var bell: some View {
        let p = model.edited
        Panel("When a program rings") { Switch("Play the alert sound", "", b(\.bellSound)); Switch("Flash the terminal", "", b(\.bellFlash)); if p.bellFlash { Switch("Flash only while the Mac is muted", "", b(\.flashOnlyWhenMuted)) } }
        Panel("When you are not looking") { Switch("Count on the Dock icon", "", b(\.bellBadge)); Switch("Bounce the Dock icon", "", b(\.bellBounce)); if p.bellBounce { Switch("Keep bouncing until you look", "", b(\.bounceUntilSeen)) } }
    }

    // MARK: Restore

    @ViewBuilder private var restore: some View {
        let p = model.edited, r = $model.settings.recovery
        Panel("Scrollback") { Pick("Keep", "For each session of this profile.", lines(p.scrollback), b(\.scrollback)) }
        Panel("After the Mac restarts") {
            Switch("Save the text of sessions", "So that sessions come back with everything above the prompt. Only your account can read the files.", r.saves); Pick("Bring back", "", lines(model.settings.recovery.rows, all: "Everything saved"), r.rows)
            Pick("Programs that were running", "", choices(\.title), r.choice)
            if model.settings.recovery.choice == .safe { names("Safe programs", r.programs, usual: RecoverySettings.usual); Words("Only a plain command that begins with one of these names is started again, such as “btop” or “htop -d 20”. Any other command is put at the prompt and waits for Return. Nothing else is ever run for you.") }
            if model.settings.recovery.choice == .all { Words("Every command that was running is run again, also one that changes files or sends something. Choose this only if that is what you want.") }
            Switch("Mark where the old text ends", "", r.bookmark)
        }
        Panel("Helper", "keeps sessions running while the app is closed") {
            Row("Status", "It runs for your account only and needs no administrator password.") { HStack(spacing: 6) { Circle().fill(Color(hex: { if case .failed = model.helper { t.bad } else { model.helper == .starting ? t.warn : t.good } }())).frame(width: 7, height: 7); Text(model.helperWords) } }
            Row("Sessions") { Text("\(model.running) running of \(model.status.count)") }
            Row("Restart the helper", "Sessions go on meanwhile.") { Button("Restart Helper") { model.restartHelper() }.buttonStyle(Push()).disabled(model.helper == .starting) }; uninstall
        }
    }
    private var uninstall: some View { Row("Remove Scintora from this Mac", "Ends every session, removes the login item and saved text, then quits.") { Button("End All and Remove…") { model.question = .uninstall }.buttonStyle(Push(bad: true)) } }
    private func lines(_ now: Int?, all: String = "Everything") -> [(Int?, String)] { let some = [1_000, 10_000, 50_000, 100_000, 1_000_000]; return (now.map { some.contains($0) ? [] : [$0] } ?? []).appending(some).map { (Optional($0), "\($0.formatted()) lines") } + [(nil, all)] }
    @ViewBuilder private func names(_ title: String, _ all: Binding<[String]>, usual: [String]? = nil) -> some View {
        Row(title) { HStack(spacing: 6) { if let usual, all.wrappedValue != usual { Button("Usual") { all.wrappedValue = usual }.buttonStyle(Push()) }; Adder { n in if !all.wrappedValue.contains(n) { all.wrappedValue.append(n) } } } }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], alignment: .leading, spacing: 6) { ForEach(all.wrappedValue, id: \.self) { n in HStack(spacing: 5) { Text(n).font(.system(size: 11.5, design: .monospaced)).lineLimit(1); Spacer(minLength: 0); Button { all.wrappedValue.removeAll { $0 == n } } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }.buttonStyle(.plain).foregroundStyle(Color(hex: t.muted)).accessibilityLabel("Remove \(n)") }.foregroundStyle(Color(hex: t.text)).padding(.horizontal, 8).frame(height: 24).background(t.knob, in: RoundedRectangle(cornerRadius: t.control)).overlay(RoundedRectangle(cornerRadius: t.control).strokeBorder(t.line, lineWidth: t.hair)) } }.padding(.vertical, 6)
    }
    private struct Adder: View { let add: (String) -> Void; @State private var name = ""
        private func go() { let n = name.trimmingCharacters(in: .whitespaces); guard !n.isEmpty, !n.contains(" "), !n.contains("/") else { NSSound.beep(); return }; add(n); name = "" }
        var body: some View { HStack(spacing: 6) { Entry("program", $name, mono: true, width: 120).onSubmit(go); Button("Add", action: go).buttonStyle(Push()).disabled(name.isEmpty) } }
    }
    private func remove(_ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: "minus.circle").font(.system(size: 13)) }.buttonStyle(.plain).foregroundStyle(Color(hex: t.muted)).accessibilityLabel("Remove") }

    // MARK: Later versions

    @ViewBuilder private var macs: some View {
        Panel("Paired Macs", model.net.macs.isEmpty ? "none yet" : "\(model.macs) of \(model.net.macs.count) connected") {
            if model.net.macs.isEmpty { Words("Paired Macs show each other's sessions live, and both can type in them.") }
            else { HStack { Text("MAC").frame(maxWidth: .infinity, alignment: .leading); Text("LINK NOW").frame(width: 210, alignment: .leading); Text("HERE IT MAY").frame(width: 170, alignment: .leading); Color.clear.frame(width: 78, height: 1) }.font(t.label(10)).foregroundStyle(Color(hex: t.muted)).padding(.vertical, 6).accessibilityHidden(true) }
            ForEach(model.net.macs) { m in
                HStack { VStack(alignment: .leading, spacing: 1) { Text(m.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color(hex: t.text)); Text("Paired " + m.since.formatted(date: .abbreviated, time: .omitted)).font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)) }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 5) { LinkChip(m, long: true); if m.presence == .coming || m.presence == .away { Button("Connect") { model.connect(m.id) } } }.frame(width: 210, alignment: .leading); AccessPick(model: model, mac: m).frame(width: 170, alignment: .leading); Button("Revoke…") { model.propose(.revoke(m.id)) }.buttonStyle(Push(bad: true)).frame(width: 78, alignment: .trailing)
                }.buttonStyle(Push()).padding(.vertical, 5).overlay(alignment: .bottom) { t.line.opacity(0.65).frame(height: t.hair) }.accessibilityElement(children: .contain).accessibilityLabel(m.name)
            }
            Row("Add another", "Both Macs show the same six digits, and both people say so.") { Button("Pair a Mac…") { model.openPairing() }.buttonStyle(Push(strong: true)).disabled(!model.still && model.line == nil) }
            if let p = model.net.problem { Text(p).font(.system(size: 11.5)).foregroundStyle(Color(hex: t.warn)).fixedSize(horizontal: false, vertical: true).padding(.vertical, 6) }
        }
        Panel("Order to try", "the first one that works carries, and the others stay ready") {
            let kinds = LinkOrder(model.settings.network.links).kinds.filter { $0 != .other }
            ForEach(Array(kinds.enumerated()), id: \.element) { i, k in Row("\(i + 1). \(k.title)", [LinkKind.thunderbolt: "A cable straight from Mac to Mac.", .ethernet: "A network cable or adapter.", .wifi: "Works without any cable."][k] ?? "") { HStack(spacing: 7) { Image(systemName: k.sign).foregroundStyle(Color(hex: k.tone(t))).accessibilityHidden(true); Button("↑") { swap(kinds, i, i - 1) }.disabled(i == 0).accessibilityLabel("\(k.title) earlier"); Button("↓") { swap(kinds, i, i + 1) }.disabled(i + 1 == kinds.count).accessibilityLabel("\(k.title) later") }.buttonStyle(Push()) } }
            Words("A link that stops is left within a second. A better one is used again after two good checks. Sessions and what you type go on.")
        }
        Panel("Connecting") {
            Switch("Find Macs by themselves", "Bonjour: Macs with Scintora on the same network see each other by name.", $model.settings.network.discovers); Switch("Reconnect by itself", "After sleep, a change of network or a restart. If off, use Connect Now.", $model.settings.network.reconnects)
            Switch("Keep this Mac awake on power", "While a Mac is paired. The display may still sleep.", $model.settings.network.staysAwake); Switch("Ask before a Mac types here for the first time", "What a newly paired Mac gets unless you choose otherwise while pairing.", $model.settings.network.asksFirst)
            Row("Port", "Used for paired Macs. Another one is taken when it is busy.") { PortEntry(port: $model.settings.network.port) }
        }
        Panel("Security") {
            Row("Every link is encrypted", "ChaCha20-Poly1305 with fresh keys for each connection. Both Macs prove who they are.") { Chip(t.native ? "Always on" : "ALWAYS ON", t.good) }
            Row("This Mac's key", "Curve25519. It is in a file only your account can read, and it never leaves this Mac.") { Text(model.net.id.isEmpty ? "made when you pair" : stride(from: 0, to: model.net.id.count, by: 4).map { String(model.net.id.dropFirst($0).prefix(4)) }.joined(separator: " ")).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled) }
            Row("Private sessions", "Other Macs never see that they exist.") { Text("Never shared") }; Row("Listening", "Scintora listens from launch. Only paired Macs get past the first message, and pairing is accepted only while Pair a Mac is open.") { Text(model.net.isOn ? "Port \(String(model.net.port))" : "Starting") }
        }
    }
    private func swap(_ k: [LinkKind], _ a: Int, _ b: Int) { var k = k; k.swapAt(a, b); model.settings.network.links = k.map(\.rawValue) }

    // MARK: Privacy and the rest

    @ViewBuilder private var privacy: some View {
        Panel("Pasting") { Switch("Check text with several lines", "Asks first when each line would run at once.", b(\.checkPaste)); Switch("Tell programs what is pasted", "Bracketed paste: a shell then waits for Return.", b(\.bracketedPaste)) }
        Panel("What is saved") {
            Switch("Save the text of sessions", "For after the Mac restarts. It may hold whatever was on the screen.", $model.settings.recovery.saves); Row("Private sessions", "Their text is never saved, and they don't come back after the Mac restarts.") { Button("New Private Session") { model.new(isPrivate: true) }.buttonStyle(Push()) }
            Row("Where", "Only your account can read it.") { Text("Library → Application Support → Scintora") }
        }
        Panel("Network") { Words("Scintora speaks to the model programs on this Mac, and to another address only if you typed it in under AI & Models. It speaks to other Macs only after you paired them with six digits, always encrypted, and straight from Mac to Mac. It sends no usage figures and looks for no updates. The helper and the app talk through a private socket that only your account can use.") }
    }
    @ViewBuilder private var advanced: some View {
        let br = $model.settings.bridge
        Panel("Suite Bridge (v1)", "companion apps on this Mac, never auto-runs") {
            Switch("Enable Suite Bridge", "Lets other apps on this Mac list session names, bring a session forward, or place a command in the prompt bar.", br.enabled)
            Switch("Accept scintora:// links", "Open sessions, new terminals, settings, or prompt drafts from links.", br.acceptsLinks).disabled(!model.settings.bridge.enabled)
            Switch("Allow apps to place commands in the prompt bar", "Commands wait in the prompt bar for your Return. Risky commands still require ⌘Return. Nothing ever runs automatically.", br.allowsDrafts).disabled(!model.settings.bridge.enabled)
            Row("Contract", "Read-only session metadata (never terminal text or private sessions).") { Chip("bridge/v1", t.good) }
            Row("URL scheme", "open, new, draft, settings") { Text("scintora://").font(.system(size: 12, design: .monospaced)).foregroundStyle(Color(hex: t.text2)) }
            Row("Private local socket", "Readable only by your account (0600, same-user check).") { Text(model.settings.bridge.enabled ? "Library → Application Support → Scintora → run → bridge-v1.sock" : "Off").font(.system(size: 11.5)).foregroundStyle(Color(hex: t.text2)).lineLimit(1).truncationMode(.middle) }
        }
        Panel("Terminal") { Row("Terminal type and input", "They belong to a profile.") { Button("Open Profiles → Advanced") { model.section = .profiles; model.profileTab = .advanced }.buttonStyle(Push()) } }
        Panel("Scintora") { Row("Version") { Text(ScintoraVersion.number) }; uninstall }
    }

    // MARK: Files

    private func take() {
        Files.open(ColorFiles.kinds.filter { !$0.isEmpty } + ["json"]) { u in
            let id = model.settings.addProfile(), name = u.deletingPathExtension().lastPathComponent; var base = model.settings.profile(id); base.name = name
            guard let d = try? Data(contentsOf: u), var p = SettingsStore.profile(d) ?? ColorFiles.read(d, name: name, into: base, color: { (try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: $0))?.usingColorSpace(.sRGB).map(\.hex) }) else { model.settings.deleteProfile(id); model.problem = "\(u.lastPathComponent) holds no colors or settings that Scintora can read."; return }
            p.id = id; let taken = Set(model.settings.profiles.filter { $0.id != id }.map(\.name)), n = p.name; p.name = (1...).lazy.map { $0 == 1 ? n : "\(n) \($0)" }.first { !taken.contains($0) }!; if let i = model.settings.profiles.firstIndex(where: { $0.id == id }) { model.settings.profiles[i] = p }; model.editing = id
        }
    }
    private func export(_ p: Profile) { do { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; Files.save("\(p.name.replacingOccurrences(of: "/", with: "-")).json", try e.encode(p)) { model.problem = $0 } } catch { model.problem = "\(error)" } }
    /// The picture is copied, so it is still there when the first file is moved.
    private func picture() { Files.open(["png", "jpg", "jpeg", "heic", "tiff"]) { u in guard NSImage(contentsOf: u) != nil else { model.problem = "\(u.lastPathComponent) is not a picture."; return }; do { model.edited.image = try model.keepPicture(u) } catch { model.problem = "\(error.localizedDescription)" } } }
    private func fit(_ p: Profile) { guard let v = model.terminal ?? model.anyTerminal, let w = v.window, let g = v.grid else { model.problem = "Open a session first, so that there is a terminal to measure."; return }; let c = model.font(of: p).cell; var f = w.frame; let dw = CGFloat(p.columns - g.columns) * c.width, dh = CGFloat(p.rows - g.rows) * c.height; f.size.width += dw; f.size.height += dh; f.origin.y -= dh; w.setFrame(w.constrainFrameRect(f, to: w.screen), display: true, animate: true) }
}
extension Array { subscript(at i: Int) -> Element? { indices.contains(i) ? self[i] : nil }; func appending(_ x: [Element]) -> [Element] { self + x } }

/// A port from 1024 to 65535. Anything else is put back.
struct PortEntry: View {
    @Binding var port: UInt16
    @State private var text = ""
    @FocusState private var typing: Bool
    var body: some View { Entry("47190", $text, mono: true, width: 78).focused($typing).onAppear { text = String(port) }.onChange(of: port) { text = String(port) }.onSubmit(take).onChange(of: typing) { if !typing { take() } }.accessibilityLabel("Port") }
    private func take() { if let n = UInt16(text.trimmingCharacters(in: .whitespaces)), n >= 1024 { port = n } else { text = String(port) } }
}

