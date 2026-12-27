// The four looks. Every colour of the terminal and the window around it is here, as 0xRRGGBB.
import Foundation

public enum ThemeChoice: String, CaseIterable, Codable, Sendable {
    case system, dark, light, huddy, slate = "huddy-slate"
    public var title: String { switch self { case .system: "System"; case .dark: "Dark"; case .light: "Light"; case .huddy: "HUDdy"; case .slate: "HUDdy Slate" } }
    /// System follows macOS, and only ever to Dark or Light.
    public func theme(macIsDark: Bool) -> Theme { switch self { case .system: macIsDark ? .dark : .light; case .dark: .dark; case .light: .light; case .huddy: .huddy; case .slate: .slate } }
}

public struct TerminalColors: Equatable, Sendable, Codable {
    public var back, text, cursor, onCursor: UInt32
    public var ansi: [UInt32]
    /// How strongly the cursor colour is laid over the background where text is selected.
    public var selection: Double
    /// Chosen colours that a theme does not have: selected text, and bold text without a colour of its own.
    public var selectionColor: UInt32?, bold: UInt32?
    public init(back: UInt32, text: UInt32, cursor: UInt32, onCursor: UInt32, selection: Double, ansi: [UInt32]) { self.back = back; self.text = text; self.cursor = cursor; self.onCursor = onCursor; self.selection = selection; self.ansi = ansi }
    public var selected: UInt32 { selectionColor ?? Shade.mix(cursor, over: back, selection) }
}

public struct Theme: Equatable, Sendable {
    public let id: String, name: String
    /// Native themes use the system's own type and materials. The HUD themes have square corners, marks and monospaced labels.
    public let native: Bool, dark: Bool
    public let window, bar, side, card, border, strongBorder, field: UInt32
    public let text, text2, muted, accent, good, warn, bad, plum, cyan, primary, onPrimary: UInt32
    public let borderAlpha: Double
    public let terminal: TerminalColors
    public var corner: Double { native ? 12 : 4 }
    public var control: Double { native ? 7 : 6 }
    public var hair: Double { native ? 0.5 : 1 }

    public static let all: [Theme] = [.dark, .light, .huddy, .slate]
    public static let dark = Theme(id: "dark", name: "Dark", native: true, dark: true, window: 0x1e1e1e, bar: 0x242427, side: 0x28282c, card: 0x323236, border: 0xffffff, strongBorder: 0xffffff, field: 0x2c2c2e, text: 0xf5f5f7, text2: 0xc7c7cc, muted: 0x98989d, accent: 0x0a84ff, good: 0x30d158, warn: 0xffd60a, bad: 0xff453a, plum: 0xbf5af2, cyan: 0x64d2ff, primary: 0x0a84ff, onPrimary: 0xffffff, borderAlpha: 0.13,
        terminal: TerminalColors(back: 0x1b1b1d, text: 0xe8e8ec, cursor: 0x0a84ff, onCursor: 0xffffff, selection: 0.40, ansi: [0x3a3a3e, 0xff6961, 0x5dd879, 0xe5c04b, 0x6cb6ff, 0xd18cff, 0x6fd6e8, 0xd1d1d6, 0x98989f, 0xff8b84, 0x86e59c, 0xffe066, 0x93caff, 0xe0adff, 0x98e6f2, 0xffffff]))
    public static let light = Theme(id: "light", name: "Light", native: true, dark: false, window: 0xf5f5f7, bar: 0xfafafa, side: 0xf4f4f6, card: 0xffffff, border: 0x000000, strongBorder: 0x000000, field: 0xffffff, text: 0x1d1d1f, text2: 0x3a3a3c, muted: 0x6e6e73, accent: 0x007aff, good: 0x248a3d, warn: 0xa05a00, bad: 0xd70015, plum: 0x8944ab, cyan: 0x0071a4, primary: 0x007aff, onPrimary: 0xffffff, borderAlpha: 0.11,
        terminal: TerminalColors(back: 0xffffff, text: 0x1d1d1f, cursor: 0x007aff, onCursor: 0xffffff, selection: 0.24, ansi: [0x1d1d1f, 0xc41a16, 0x1b7a2e, 0x855400, 0x0b5fad, 0x8a3aa8, 0x0b6b78, 0x5f5f66, 0x59606b, 0xad110d, 0x156b26, 0x744900, 0x0a4f93, 0x742f90, 0x085a66, 0x3a3a3c]))
    public static let huddy = Theme(id: "huddy", name: "HUDdy", native: false, dark: true, window: 0x070d16, bar: 0x0a1420, side: 0x0b1422, card: 0x0f1c2e, border: 0x1e3a5f, strongBorder: 0x2d5a8e, field: 0x0b1523, text: 0xebf5ff, text2: 0x9dc0e0, muted: 0x7fa3c7, accent: 0x38bdf8, good: 0x34d399, warn: 0xfbbf24, bad: 0xfb7185, plum: 0xc084fc, cyan: 0x22d3ee, primary: 0x38bdf8, onPrimary: 0x04121f, borderAlpha: 1,
        terminal: TerminalColors(back: 0x050b14, text: 0xebf5ff, cursor: 0x38bdf8, onCursor: 0x04121f, selection: 0.32, ansi: [0x1e3a5f, 0xfb7185, 0x34d399, 0xfbbf24, 0x38bdf8, 0xc084fc, 0x22d3ee, 0x9dc0e0, 0x7fa3c7, 0xfca5a5, 0x6ee7b7, 0xfcd34d, 0x7dd3fc, 0xd8b4fe, 0x67e8f9, 0xebf5ff]))
    public static let slate = Theme(id: "huddy-slate", name: "HUDdy Slate", native: false, dark: true, window: 0x0d1117, bar: 0x11161e, side: 0x12161d, card: 0x161b22, border: 0x30363d, strongBorder: 0x484f58, field: 0x11161e, text: 0xe6edf3, text2: 0xa9b3bf, muted: 0x8d96a1, accent: 0x4493f8, good: 0x3fb950, warn: 0xd29922, bad: 0xf85149, plum: 0xbc8cff, cyan: 0x56d4dd, primary: 0x2a74d8, onPrimary: 0xffffff, borderAlpha: 1,
        terminal: TerminalColors(back: 0x0a0e14, text: 0xe6edf3, cursor: 0x4493f8, onCursor: 0xffffff, selection: 0.36, ansi: [0x30363d, 0xff7b72, 0x3fb950, 0xd29922, 0x58a6ff, 0xbc8cff, 0x39c5cf, 0xb1bac4, 0x8d96a1, 0xffa198, 0x56d364, 0xe3b341, 0x79c0ff, 0xd2a8ff, 0x56d4dd, 0xffffff]))
}

public enum Shade {
    public static func parts(_ v: UInt32) -> (Double, Double, Double) { (Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255) }
    public static func mix(_ a: UInt32, over b: UInt32, _ amount: Double) -> UInt32 {
        func one(_ s: UInt32) -> UInt32 { UInt32((Double(a >> s & 255) * amount + Double(b >> s & 255) * (1 - amount)).rounded()) << s }
        return one(16) | one(8) | one(0)
    }
    public static func light(_ v: UInt32) -> Double {
        func f(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (r, g, b) = parts(v); return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }
    public static func contrast(_ a: UInt32, _ b: UInt32) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
    /// Dim text is mixed towards what is behind it, but never so far that it can't be read. A colour that was fainter to begin with stays as it is.
    public static func faint(_ ink: UInt32, on ground: UInt32) -> UInt32 { for a in stride(from: 0.62, to: 1, by: 0.06) { let c = mix(ink, over: ground, a); if contrast(c, ground) >= 5 { return c } }; return ink }
    /// Text on a coloured place, such as a prompt's segment. Below 3:1 it becomes black or white. The same colour twice is meant to be unseen.
    public static func readable(_ ink: UInt32, on ground: UInt32, _ least: Double = 3) -> UInt32 { ink == ground || contrast(ink, ground) >= least ? ink : light(ground) > 0.18 ? 0x101012 : 0xffffff }
}
