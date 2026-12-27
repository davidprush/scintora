// Colours from other terminals: Terminal.app profiles, iTerm2 presets and Ghostty themes. Files are only read.
import Foundation

public enum ColorFiles {
    public static let kinds = ["terminal", "itermcolors", "ghostty", "conf", "theme", "txt", ""]
    /// color turns a stored NSColor into its value; the caller has AppKit and this module does not.
    public static func read(_ d: Data, name: String, into p: Profile, color: (Data) -> UInt32?) -> Profile? {
        var p = p; if !name.isEmpty { p.name = String(name.prefix(60)) }
        if let o = (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any] {
            func iterm(_ k: String) -> UInt32? { guard let c = o[k] as? [String: Any] else { return nil }; func v(_ n: String) -> UInt32? { (c[n + " Component"] as? NSNumber).map { UInt32((min(1, max(0, $0.doubleValue)) * 255).rounded()) } }; guard let r = v("Red"), let g = v("Green"), let b = v("Blue") else { return nil }; return r << 16 | g << 8 | b }
            if (0..<16).contains(where: { iterm("Ansi \($0) Color") != nil }) {
                p.useThemeColors(); for i in 0..<16 { p.ansi[i] = iterm("Ansi \(i) Color") }; p.textColor = iterm("Foreground Color"); p.backColor = iterm("Background Color"); p.boldColor = iterm("Bold Color"); p.cursorColor = iterm("Cursor Color"); p.selectionColor = iterm("Selection Color"); return p
            }
            guard o["type"] as? String == "Window Settings" else { return nil }
            func mac(_ k: String) -> UInt32? { (o[k] as? Data).flatMap(color) }; func yes(_ k: String) -> Bool? { (o[k] as? NSNumber)?.boolValue }
            let names = ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"]; p.useThemeColors()
            for (i, n) in names.enumerated() { p.ansi[i] = mac("ANSI\(n)Color"); p.ansi[i + 8] = mac("ANSIBright\(n)Color") }
            p.textColor = mac("TextColor"); p.backColor = mac("BackgroundColor"); p.boldColor = mac("TextBoldColor"); p.cursorColor = mac("CursorColor"); p.selectionColor = mac("SelectionColor")
            if let v = o["CursorType"] as? Int { p.cursor = v == 1 ? .underline : v == 2 ? .bar : .block }; if let v = yes("CursorBlink") { p.cursorBlinks = v }; if let v = yes("useOptionAsMetaKey") { p.optionIsMeta = v }; if let v = yes("UseBrightBold") { p.brightBold = v }; if let v = yes("UseBoldFonts") { p.boldFont = v }; if let v = yes("FontAntialias") { p.smooth = v }
            if let v = o["columnCount"] as? Int { p.columns = v }; if let v = o["rowCount"] as? Int { p.rows = v }; if let v = (o["FontHeightSpacing"] as? NSNumber)?.doubleValue { p.lineHeight = v }; if let v = (o["FontWidthSpacing"] as? NSNumber)?.doubleValue { p.letterSpacing = v }; if let v = o["CommandString"] as? String { p.command = v }
            if let v = o["name"] as? String, !v.isEmpty { p.name = v }; return p.tidy
        }
        guard let t = String(data: d, encoding: .utf8) else { return nil }; var found = false; var q = p; q.useThemeColors()
        func hex(_ s: Substring) -> UInt32? { let h = s.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"#")); return h.count == 6 ? UInt32(h, radix: 16) : nil }
        for l in t.split(whereSeparator: \.isNewline) where !l.trimmingCharacters(in: .whitespaces).hasPrefix("#") {
            let x = l.split(separator: "=", maxSplits: 1); guard x.count == 2 else { continue }
            switch x[0].trimmingCharacters(in: .whitespaces) {
            case "palette": let y = x[1].split(separator: "=", maxSplits: 1); if y.count == 2, let i = Int(y[0].trimmingCharacters(in: .whitespaces)), (0..<16).contains(i), let v = hex(y[1]) { q.ansi[i] = v; found = true }
            case "foreground": if let v = hex(x[1]) { q.textColor = v; found = true }; case "background": if let v = hex(x[1]) { q.backColor = v; found = true }; case "cursor-color": if let v = hex(x[1]) { q.cursorColor = v; found = true }; case "selection-background": if let v = hex(x[1]) { q.selectionColor = v; found = true }
            default: break
            }
        }
        return found ? q : nil
    }
}
