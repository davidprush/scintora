// Everything the person can choose. The app shows a control for each of these; nobody edits a file.
import Foundation

public struct EnvPair: Codable, Equatable, Hashable, Sendable, Identifiable { public var id = UUID(), name = "", value = ""; public init(name: String = "", value: String = "") { self.name = name; self.value = value }
    /// What a shell accepts as a name. Names that Scintora itself relies on are left alone.
    public var isUsable: Bool { !name.isEmpty && name.first!.isASCII && (name.first!.isLetter || name.first == "_") && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") } && !name.hasPrefix("SCINTORA_") && !value.contains("\0") }
}
public enum CursorChoice: String, Codable, CaseIterable, Sendable { case block, underline, bar; public var title: String { switch self { case .block: "Block"; case .underline: "Underline"; case .bar: "Bar" } } }
public enum FolderChoice: String, Codable, CaseIterable, Sendable { case home, previous, custom; public var title: String { switch self { case .home: "Home"; case .previous: "Same as the current session"; case .custom: "Another folder" } } }
public enum ExitChoice: String, Codable, CaseIterable, Sendable { case keep, closeIfClean, close; public var title: String { switch self { case .keep: "Keep the session open"; case .closeIfClean: "Close if it ended without an error"; case .close: "Always close the session" } } }
public enum AskChoice: String, Codable, CaseIterable, Sendable { case always, unlessListed, never; public var title: String { switch self { case .always: "Always"; case .unlessListed: "Only if another program is running"; case .never: "Never" } } }
/// What a title can show, in this order.
public enum TitlePart: String, Codable, CaseIterable, Sendable { case name, folder, path, program, title, command, profile, size, shortcut
    public var words: String { switch self { case .name: "Session name"; case .folder: "Folder"; case .path: "Full path"; case .program: "Running program"; case .title: "Title set by the program"; case .command: "Startup command"; case .profile: "Profile"; case .size: "Columns × rows"; case .shortcut: "⌘ number" } }
}
/// A key that sends something else than usual. Text may hold \e, \n, \t, \r, \\ and \x1b.
public struct KeyRule: Codable, Equatable, Hashable, Sendable, Identifiable { public var id = UUID(), key = Shortcut(), text = ""; public init(key: Shortcut = Shortcut(), text: String = "") { self.key = key; self.text = text }
    public var bytes: Data {
        var out = Data(), i = text.startIndex
        while i < text.endIndex {
            guard text[i] == "\\", let n = text.index(i, offsetBy: 1, limitedBy: text.endIndex), n < text.endIndex else { out += Data(String(text[i]).utf8); i = text.index(after: i); continue }
            i = text.index(after: n)
            switch text[n] { case "e", "E": out.append(27); case "n": out.append(10); case "r": out.append(13); case "t": out.append(9); case "\\": out.append(92)
            case "x": let h = text[i...].prefix(2); if h.count == 2, let v = UInt8(h, radix: 16) { out.append(v); i = text.index(i, offsetBy: 2) } else { out += Data("\\x".utf8) }
            default: out += Data(("\\" + String(text[n])).utf8) }
        }
        return out
    }
}

public struct Profile: Codable, Equatable, Identifiable, Sendable {
    public var id = "standard", name = "Standard"
    // Text
    /// Nil follows the window's theme.
    public var theme: ThemeChoice?
    /// Empty means the first installed Nerd Font, otherwise SF Mono.
    public var fontFamily = "", fontSize = 12.5, ligatures = true, smooth = true, boldFont = true, brightBold = false, blinkText = false, ansiColors = true
    public var lineHeight = 1.0, letterSpacing = 1.0, padding = 8.0, contrast = 3.0
    public var cursor = CursorChoice.block, cursorBlinks = false
    /// Nil keeps the theme's colour.
    public var textColor: UInt32?, backColor: UInt32?, boldColor: UInt32?, cursorColor: UInt32?, selectionColor: UInt32?
    public var ansi: [Int: UInt32] = [:]
    public var opacity = 1.0, inactiveOpacity = 1.0, blur = true, image = ""
    // Window and side list
    public var titleParts: [TitlePart] = [.name], rowParts: [TitlePart] = [.program], showActivity = true, columns = 120, rows = 34
    // Shell
    public var command = "", insideShell = true, folder = FolderChoice.previous, customFolder = "", environment: [EnvPair] = [], onExit = ExitChoice.keep, ask = AskChoice.always, quietPrograms = ["zsh", "bash", "fish", "sh", "tmux", "screen", "less", "man"]
    // Keys and mouse
    public var optionIsMeta = false, scrollFullScreen = true, keys: [KeyRule] = [], copyOnSelect = false, checkPaste = true, bracketedPaste = true, programsGetMouse = true
    // Advanced
    public var term = "xterm-256color", deleteSendsControlH = false, escapeNonASCII = false, pasteReturns = true, keypadMode = true, scrollOnInput = true, setsLocale = true
    /// Opt-out automatic zsh/bash OSC 133 shell integration hook for semantic command blocks (nil defaults to true).
    public var shellIntegration: Bool?
    public var usesShellIntegration: Bool { get { shellIntegration ?? true } set { shellIntegration = newValue } }
    public var bellSound = true, bellFlash = false, flashOnlyWhenMuted = false, bellBadge = true, bellBounce = false, bounceUntilSeen = false
    /// Nil keeps everything.
    public var scrollback: Int? = 100_000
    public init(id: String = "standard", name: String = "Standard") { self.id = id; self.name = name }

    public static let terms = ["xterm-256color", "xterm", "xterm-color", "vt100", "vt220", "ansi", "nsterm", "dumb"]
    public func theme(_ window: ThemeChoice, macIsDark: Bool) -> Theme { (theme ?? window).theme(macIsDark: macIsDark) }
    public func colors(_ t: Theme) -> TerminalColors {
        var c = t.terminal; if let v = textColor { c.text = v }; if let v = backColor { c.back = v }; if let v = cursorColor { c.cursor = v; c.onCursor = Shade.light(v) > 0.18 ? 0x101012 : 0xffffff }; c.selectionColor = selectionColor; c.bold = boldColor
        for (i, v) in ansi where c.ansi.indices.contains(i) { c.ansi[i] = v }; return c
    }
    public mutating func useThemeColors() { textColor = nil; backColor = nil; boldColor = nil; cursorColor = nil; selectionColor = nil; ansi = [:] }
    var tidy: Profile {
        var p = self; func fit(_ v: Double, _ r: ClosedRange<Double>, _ d: Double) -> Double { v.isFinite ? min(r.upperBound, max(r.lowerBound, v)) : d }
        p.fontSize = fit(fontSize, 8...48, 12.5); p.lineHeight = fit(lineHeight, 0.8...2, 1); p.letterSpacing = fit(letterSpacing, 0.8...1.6, 1); p.padding = fit(padding, 0...40, 8); p.contrast = fit(contrast, 1...21, 3); p.opacity = fit(opacity, 0.2...1, 1); p.inactiveOpacity = fit(inactiveOpacity, 0.2...1, 1)
        p.columns = min(500, max(20, columns)); p.rows = min(300, max(5, rows)); p.scrollback = scrollback.map { min(10_000_000, max(0, $0)) }; p.ansi = ansi.filter { (0..<16).contains($0.key) && $0.value <= 0xffffff }; if !Self.terms.contains(term) { p.term = Self.terms[0] }
        p.name = String(name.prefix(60)); if p.name.trimmingCharacters(in: .whitespaces).isEmpty { p.name = "Profile" }; return p
    }
}
public enum StartChoice: String, Codable, CaseIterable, Sendable { case last, new, group; public var title: String { switch self { case .last: "The session used last"; case .new: "A new session"; case .group: "A group of sessions" } } }
public struct GeneralSettings: Codable, Equatable, Sendable {
    public static let defaultSidebarWidth = 240.0, minSidebarWidth = 170.0, maxSidebarWidth = 380.0
    public static func clampSidebarWidth(_ w: Double) -> Double {
        w.isFinite ? min(maxSidebarWidth, max(minSidebarWidth, w.rounded())) : defaultSidebarWidth
    }
    public var theme = ThemeChoice.system
    public var start = StartChoice.last, startGroup = ""
    /// Empty is the account's own login shell.
    public var shell = ""
    public var sameProfile = false, numberKeys = true, dimPanes = true
    public var sidebarWidth = GeneralSettings.defaultSidebarWidth
    public var chrome = ChromeState()
    public var windowFrame: WindowFrame?
    public init() {}
}
public enum RecoveryChoice: String, Codable, CaseIterable, Sendable { case safe, textOnly, all
    public var title: String { switch self { case .safe: "Start safe programs again, put other commands back at the prompt"; case .textOnly: "Bring back the text only"; case .all: "Start everything again" } }
}
public struct RecoverySettings: Codable, Equatable, Sendable {
    public static let usual = ["btop", "top", "htop"]
    public var choice = RecoveryChoice.safe, programs = usual, saves = true, bookmark = true
    /// Nil brings back everything that was saved.
    public var rows: Int? = nil
    public init() {}

    public enum Plan: Equatable, Sendable { case run(String), place(String), nothing }
    /// What becomes of the command that was running when the Mac went down.
    public func plan(for line: String) -> Plan {
        let l = line.trimmingCharacters(in: .whitespacesAndNewlines); guard !l.isEmpty, choice != .textOnly else { return .nothing }
        if choice == .all { return .run(l) }
        // Only a plain command counts as safe: one listed name with simple arguments, and nothing a shell would act on.
        let words = l.split(separator: " "), plain = l.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || " -_.,:/%+@".unicodeScalars.contains($0) }
        return plain && !words[0].contains("/") && programs.contains(String(words[0])) ? .run(l) : .place(l)
    }
}
/// Kept from now on so that later versions can add to them without changing anyone's file.
public struct AISettings: Codable, Equatable, Sendable {
    /// The model is written as "ollama|name". Empty means that none was chosen, and then nothing is asked.
    public var noModelsHere = false, model = "", spotsPlainEnglish = true, sharesOutput = false, idleMinutes = 5
    public var promptBar = true, suggests = true, guards = true, strict = false
    /// Addresses other than the usual ones, by runner, and folders with models. keyed says which runners have a key in the keychain; the keys themselves are never in here.
    public var addresses: [String: String] = [:], folders: [String] = [], keyed: [String] = []
    public init() {}
}
public struct NetworkSettings: Codable, Equatable, Sendable { public var links = ["thunderbolt", "ethernet", "wifi"], discovers = true, reconnects = true, staysAwake = false, asksFirst = false, port: UInt16 = 47190; public init() {} }
public struct BridgeSettings: Codable, Equatable, Sendable {
    /// Companion apps on this Mac may list sessions, focus one, or place a command in the prompt bar. Never auto-runs.
    public var enabled = true, acceptsLinks = true, allowsDrafts = true
    public init() {}
}

public struct ScintoraSettings: Codable, Equatable, Sendable {
    public static let current = 2
    public var schema = current
    public var general = GeneralSettings(), profiles = [Profile()], defaultProfile = "standard", recovery = RecoverySettings()
    /// Only what differs from the usual keys. An empty key means none.
    public var shortcuts: [String: Shortcut] = [:]
    public var ai = AISettings(), network = NetworkSettings(), bridge = BridgeSettings()
    public var book: SessionBook?, layout: Pane?
    public init() {}

    public func profile(_ id: String?) -> Profile { profiles.first { $0.id == id } ?? profiles.first { $0.id == defaultProfile } ?? profiles.first ?? Profile() }
    public func shortcut(_ c: AppCommand) -> Shortcut { shortcuts[c.rawValue] ?? c.usual }
    /// The command that already has these keys.
    public func owner(of s: Shortcut, except: AppCommand? = nil) -> AppCommand? { s.isEmpty ? nil : AppCommand.allCases.first { $0 != except && shortcut($0) == s } }
    public mutating func set(_ s: Shortcut, for c: AppCommand) { shortcuts[c.rawValue] = s == c.usual ? nil : s }

    public mutating func copyProfile(_ id: String) -> String { var p = profile(id); let base = p.name + " copy"; p.id = SessionInfo.newID(); p.name = (1...).lazy.map { $0 == 1 ? base : "\(base) \($0)" }.first { n in !profiles.contains { $0.name == n } }!; profiles.insert(p, at: (profiles.firstIndex { $0.id == id } ?? profiles.count - 1) + 1); return p.id }
    public mutating func addProfile() -> String { let n = (1...).lazy.map { $0 == 1 ? "New profile" : "New profile \($0)" }.first { n in !profiles.contains { $0.name == n } }!; profiles.append(Profile(id: SessionInfo.newID(), name: n)); return profiles.last!.id }
    /// The last one can't go. Sessions that used a deleted profile use the default one.
    @discardableResult public mutating func deleteProfile(_ id: String) -> Bool { guard profiles.count > 1, let i = profiles.firstIndex(where: { $0.id == id }) else { return false }; profiles.remove(at: i); if defaultProfile == id { defaultProfile = profiles[0].id }; return true }

    var tidy: ScintoraSettings {
        var s = self; s.schema = Self.current; var seen = Set<String>(); s.profiles = profiles.map(\.tidy).filter { seen.insert($0.id).inserted }; if s.profiles.isEmpty { s.profiles = [Profile()] }
        if !s.profiles.contains(where: { $0.id == s.defaultProfile }) { s.defaultProfile = s.profiles[0].id }
        s.general.sidebarWidth = GeneralSettings.clampSidebarWidth(general.sidebarWidth); s.general.chrome = general.chrome.tidy; if let wf = general.windowFrame, !wf.isValid { s.general.windowFrame = nil }; s.recovery.programs = recovery.programs.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.contains("/") && !$0.contains(" ") }; s.recovery.rows = recovery.rows.map { max(0, $0) }; return s
    }
}

/// Reads whatever can be read. A value that is missing, or of the wrong kind, keeps its default and harms no other.
enum Tolerant {
    static func read<T: Codable>(_ type: T.Type, _ given: Any, _ usual: T) -> T {
        guard let base = plain(usual), let given = given as? [String: Any] else { return usual }
        func make(_ o: Any) -> T? { (try? JSONSerialization.data(withJSONObject: o)).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        if let all = make(merge(base, given)) { return all }
        var good = base; for (k, v) in given { var t = good; t[k] = (good[k] as? [String: Any]).flatMap { b in (v as? [String: Any]).map { merge(b, $0) } } ?? v; if make(t) != nil { good = t } else if let b = good[k] as? [String: Any], let v = v as? [String: Any] { for (kk, vv) in v { var t = good, inner = t[k] as? [String: Any] ?? b; inner[kk] = vv; t[k] = inner; if make(t) != nil { good = t } } } }
        return make(good) ?? usual
    }
    static func plain<T: Encodable>(_ v: T) -> [String: Any]? { (try? JSONEncoder().encode(v)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
    private static func merge(_ a: [String: Any], _ b: [String: Any]) -> [String: Any] { a.merging(b) { x, y in if let x = x as? [String: Any], let y = y as? [String: Any] { return merge(x, y) }; return y } }
}
extension ScintoraSettings {
    /// Nil when it is not our file at all.
    static func parse(_ d: Data) -> (settings: ScintoraSettings, schema: Int)? {
        guard var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let n = o["schema"] as? Int else { return nil }
        let given = o.removeValue(forKey: "profiles") as? [Any]
        var s = Tolerant.read(ScintoraSettings.self, o, ScintoraSettings()); if let given { s.profiles = given.compactMap { $0 is [String: Any] ? Tolerant.read(Profile.self, $0, Profile(id: SessionInfo.newID())) : nil } }
        return (s.tidy, n)
    }
}

/// The app's own settings file. It is replaced whole, readable only by this account, and a file that can't be understood is put aside, never thrown away.
public struct SettingsStore: Sendable {
    public let file: URL
    public init(folder: URL) { file = folder.appending(path: "settings.json") }
    public enum Outcome: Equatable, Sendable { case fresh, read, newer(String), damaged(String) }
    public func load() -> (ScintoraSettings, Outcome) {
        guard let d = try? Data(contentsOf: file) else { return (ScintoraSettings(), .fresh) }
        guard let (s, n) = ScintoraSettings.parse(d) else { return (ScintoraSettings(), .damaged(putAside("damaged"))) }
        return n > ScintoraSettings.current ? (s, .newer(putAside("version-\(n)"))) : (s, .read)
    }
    /// For readers that must not touch the file, such as the helper.
    public func peek() -> ScintoraSettings { (try? Data(contentsOf: file)).flatMap(ScintoraSettings.parse)?.settings ?? ScintoraSettings() }
    private func putAside(_ why: String) -> String { let to = file.deletingLastPathComponent().appending(path: "settings-\(why)-\(Int(Date.now.timeIntervalSince1970)).json"); try? FileManager.default.copyItem(at: file, to: to); chmod(to.path, 0o600); return to.lastPathComponent }
    public func save(_ s: ScintoraSettings) throws { try Private.write(Self.data(s), to: file) }
    public static func data(_ s: ScintoraSettings) throws -> Data { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .prettyPrinted]; return try e.encode(s) }
    /// A profile that was exported on its own.
    public static func profile(_ d: Data) -> Profile? { guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], o["schema"] == nil, o["name"] is String, o["fontFamily"] != nil else { return nil }; return Tolerant.read(Profile.self, o, Profile()).tidy }
    /// For a backup the person chose. The list of sessions belongs to this Mac and stays as it is.
    public static func restore(_ d: Data, over now: ScintoraSettings) -> ScintoraSettings? { guard var s = ScintoraSettings.parse(d)?.settings else { return nil }; s.book = now.book; s.layout = now.layout; return s }
}
public enum Private {
    public struct Failure: Error, CustomStringConvertible, LocalizedError { public let description: String; public var errorDescription: String? { description } }
    /// Whole or not at all, and never readable by anyone else.
    public static func write(_ d: Data, to u: URL) throws {
        let t = u.deletingLastPathComponent().appending(path: ".\(u.lastPathComponent).\(getpid()).\(UInt32.random(in: 0...UInt32.max))")
        let fd = open(t.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600); guard fd >= 0 else { throw Failure(description: "\(u.lastPathComponent) could not be written.") }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do { try h.write(contentsOf: d); try h.synchronize(); try h.close() } catch { unlink(t.path); throw error }
        guard rename(t.path, u.path) == 0 else { unlink(t.path); throw Failure(description: "\(u.lastPathComponent) could not be written.") }
    }
}

