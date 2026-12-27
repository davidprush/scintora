// Which faces the terminal draws with. An installed Nerd Font is used first, otherwise SF Mono; the others stand behind it for signs it lacks.
import AppKit
import CoreText

public enum Face: UInt8, Sendable, CaseIterable { case plain, bold, italic, both }

public struct TerminalFont: @unchecked Sendable { // CTFont never changes and is safe on any thread
    public let family: String?, size: CGFloat
    let faces: [CTFont]
    /// In points. The height is the font's own plus two points, as in the reference design.
    public let cell: CGSize
    let rise: CGFloat
    private let spacing: [CGFloat]
    /// Off draws letters without soft edges.
    public let smooth: Bool
    /// The same text would be drawn the same way.
    public func matches(_ f: TerminalFont) -> Bool { family == f.family && size == f.size && spacing == f.spacing && smooth == f.smooth }

    public static let preferred = ["MesloLGS NF", "MesloLGS Nerd Font Mono", "MesloLGS Nerd Font", "JetBrainsMono Nerd Font Mono", "JetBrainsMono Nerd Font", "Hack Nerd Font Mono", "Hack Nerd Font", "FiraCode Nerd Font Mono", "FiraCode Nerd Font", "CaskaydiaCove Nerd Font Mono", "CaskaydiaCove Nerd Font"]
    static let symbols = ["Symbols Nerd Font Mono", "Symbols Nerd Font"]
    static func choose(_ all: [String]) -> (text: String?, behind: [String]) {
        let have = Set(all), known = preferred.filter(have.contains)
        let rest = all.filter { !preferred.contains($0) && !symbols.contains($0) && !$0.contains("Propo") && ($0.contains("Nerd Font") || $0.hasSuffix(" NF") || $0.hasSuffix(" NFM")) }.sorted { ($0.contains("Mono") ? 0 : 1, $0) < ($1.contains("Mono") ? 0 : 1, $1) }
        let text = known.first ?? rest.first; return (text, (symbols.filter(have.contains) + known + rest.prefix(3)).filter { $0 != text })
    }
    /// The families whose letters are all equally wide. It opens every one, so it is used away from the main thread.
    public static func evenFamilies() -> [String] {
        ((CTFontManagerCopyAvailableFontFamilyNames() as? [String]) ?? []).filter { n in !n.hasPrefix(".") && !n.contains("Emoji") && (lookups.withLock { named(n, [], 12, []) }.map { advance($0, 0x4d) > 0 && advance($0, 0x4d) == advance($0, 0x69) && advance($0, 0x57) == advance($0, 0x2e) } ?? false) }.sorted()
    }
    /// Only Core Text is used here, because AppKit's font manager can wait for ever outside the main thread. The font service is another process. If it doesn't answer in time the terminal still opens, with the system's own face.
    static func limited<T: Sendable>(_ otherwise: @autoclosure () -> T, _ seconds: Double = 3, _ find: @escaping @Sendable () -> T) -> T {
        let found = Found<T>(), done = DispatchSemaphore(value: 0)
        Thread.detachNewThread { let v = find(); found.lock.withLock { found.value = v }; done.signal() }
        return done.wait(timeout: .now() + seconds) == .success ? found.lock.withLock { found.value } ?? otherwise() : otherwise()
    }
    /// Lookups wait for another process. They run one after another on threads of their own and never on Swift's shared ones: with all of those waiting, the answer had no thread to arrive on and every one stood still. Drawing does not wait for this lock.
    private static let lookups = NSLock()
    public static func away<T: Sendable>(_ find: @escaping @Sendable () -> T) async -> T { await withCheckedContinuation { c in Thread.detachNewThread { c.resume(returning: find()) } } }
    private struct Made: @unchecked Sendable { var family: String?, faces: [CTFont], late = false }
    /// The font service was too slow, so this is the system's own face for now. Asking again later gives the font that was meant.
    public let isStandIn: Bool
    /// An empty family chooses by itself. A family that is not even, or not installed, falls back the same way.
    public init(family wanted: String = "", size: CGFloat = 12.5, lineHeight: CGFloat = 1, letterSpacing: CGFloat = 1, smooth: Bool = true, installed: [String]? = nil) {
        let made = Self.limited({ var m = Self.system(size, behind: []); m.late = true; return m }()) { Self.lookups.withLock { Self.make(wanted, size, installed ?? (CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? [])) } }
        self.size = size; family = made.family; faces = made.faces; isStandIn = made.late
        let up = CTFontGetAscent(faces[0]), low = CTFontGetDescent(faces[0])
        spacing = [lineHeight, letterSpacing]; self.smooth = smooth; cell = CGSize(width: Self.advance(faces[0], 0x30) * letterSpacing, height: ceil((ceil(up + low + CTFontGetLeading(faces[0])) + 2) * lineHeight)); rise = ((cell.height - up - low) / 2 + low).rounded()
    }
    private static func make(_ wanted: String, _ size: CGFloat, _ installed: [String]) -> Made {
        let chosen = choose(installed), behind = chosen.behind + (chosen.text.map { [$0] } ?? [])
        for t in wanted == systemName ? [] : [wanted.isEmpty ? nil : wanted, chosen.text].compactMap({ $0 }) {
            guard let f = named(t, [], size, behind), advance(f, 0x69) == advance(f, 0x4d), advance(f, 0x4d) > 0 else { continue }
            func face(_ m: CTFontSymbolicTraits) -> CTFont? { named(t, m, size, behind).flatMap { abs(advance($0, 0x4d) - advance(f, 0x4d)) < 0.01 ? $0 : nil } }
            let bold = face(.traitBold) ?? f; return Made(family: t, faces: [f, bold, face(.traitItalic) ?? f, face([.traitBold, .traitItalic]) ?? bold])
        }
        return system(size, behind: behind)
    }
    private static func cascade(_ behind: [String]) -> CFDictionary { [kCTFontCascadeListAttribute: (behind + ["Apple Symbols", "Apple Color Emoji"]).map { CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: $0] as CFDictionary) }] as CFDictionary }
    private static func named(_ family: String, _ traits: CTFontSymbolicTraits, _ size: CGFloat, _ behind: [String]) -> CTFont? {
        let d = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family, kCTFontTraitsAttribute: [kCTFontSymbolicTrait: traits.rawValue]] as CFDictionary)
        guard let m = CTFontDescriptorCreateMatchingFontDescriptor(d, [kCTFontFamilyNameAttribute] as NSSet) else { return nil }
        let f = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(m, cascade(behind)), size, nil)
        guard CTFontCopyFamilyName(f) as String == family, CTFontGetSymbolicTraits(f).intersection([.traitBold, .traitItalic]) == traits else { return nil }; return f
    }
    private static func system(_ size: CGFloat, behind: [String]) -> Made {
        func face(_ w: NSFont.Weight, _ slanted: Bool = false) -> CTFont {
            let f = NSFont.monospacedSystemFont(ofSize: size, weight: w) as CTFont, g = slanted ? CTFontCreateCopyWithSymbolicTraits(f, size, nil, .traitItalic, .traitItalic) ?? f : f
            return CTFontCreateCopyWithAttributes(g, size, nil, CTFontDescriptorCreateWithAttributes(cascade(behind)))
        }
        return Made(family: nil, faces: [face(.regular), face(.bold), face(.regular, true), face(.bold, true)])
    }
    public static let systemName = "SF Mono"
    public var name: String { family ?? Self.systemName }
    static func advance(_ f: CTFont, _ c: UniChar) -> CGFloat { var c = c, g = CGGlyph(), a = CGSize.zero; guard CTFontGetGlyphsForCharacters(f, &c, &g, 1) else { return 0 }; CTFontGetAdvancesForGlyphs(f, .horizontal, &g, &a, 1); return a.width }
    subscript(_ f: Face) -> CTFont { faces[Int(f.rawValue)] }

    /// Whether the font draws these characters differently together than apart, as programming fonts do with -> and !=.
    static func joins(_ s: String, _ f: CTFont) -> Bool {
        let apart = s.unicodeScalars.map { v -> CGGlyph in var u = Array(String(v).utf16), g = [CGGlyph](repeating: 0, count: u.count); CTFontGetGlyphsForCharacters(f, &u, &g, u.count); return g[0] }
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.init(kCTFontAttributeName as String): f, .init(kCTLigatureAttributeName as String): 1]))
        var together: [CGGlyph] = []; for r in CTLineGetGlyphRuns(l) as! [CTRun] { let n = CTRunGetGlyphCount(r); var g = [CGGlyph](repeating: 0, count: n); CTRunGetGlyphs(r, CFRange(location: 0, length: n), &g); together += g }
        return together != apart
    }
}
private final class Found<T: Sendable>: @unchecked Sendable { let lock = NSLock(); var value: T? }
