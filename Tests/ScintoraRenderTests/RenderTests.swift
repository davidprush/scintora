import Testing
import AppKit
import ScintoraCore
import ScintoraEngine
@testable import ScintoraRender

private struct Pixels { let w: Int, h: Int, d: [UInt8]
    init(_ i: CGImage) { w = i.width; h = i.height; var b = [UInt8](repeating: 0, count: w * h * 4); let c = CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); d = b }
    subscript(_ x: Int, _ y: Int) -> UInt32 { let i = (y * w + x) * 4; return UInt32(d[i]) << 16 | UInt32(d[i + 1]) << 8 | UInt32(d[i + 2]) }
}
private struct Stage { let e: GhosttyEngine, r: CellRenderer; var f: ScreenFrame, style = RenderStyle(padding: 0)
    init(_ t: String, theme: Theme = .dark, columns: Int = 20, rows: Int = 4, scale: CGFloat = 2) throws { e = try GhosttyEngine(columns: columns, rows: rows, colors: theme.terminal); e.write(Data(t.utf8)); r = try CellRenderer(font: TerminalFont(family: "SF Mono"), scale: scale); f = ScreenFrame(colors: theme.terminal) }
    mutating func picture() -> Pixels { e.update(&f); return Pixels(r.image(&f, size: CGSize(width: r.cell.width * CGFloat(f.columns), height: r.cell.height * CGFloat(f.rows)), style)!) }
    var cw: Int { Int(r.cell.width * r.scale) }; var ch: Int { Int(r.cell.height * r.scale) }
}
/// One at a time: side by side they took every shared thread while Core Text waited for the Mac's font service, and stood still.
@Suite(.serialized) struct RenderTests {
    @Test func exactColoursInEveryTheme() throws {
        for t in Theme.all {
            var s = try Stage("\u{1b}[?25l\u{1b}[41m \u{1b}[48;2;18;52;86m \u{1b}[0m█\u{1b}[34m█", theme: t); let p = s.picture(), y = s.ch / 2, x = s.cw / 2
            #expect(p[x, y] == t.terminal.ansi[1]); #expect(p[x + s.cw, y] == 0x123456); #expect(p[x + 2 * s.cw, y] == t.terminal.text); #expect(p[x + 3 * s.cw, y] == t.terminal.ansi[4]); #expect(p[p.w - 2, p.h - 2] == t.terminal.back)
        }
    }
    @Test func cursorShapesAndFocus() throws {
        var s = try Stage("ab\u{1b}[1;1H"); var p = s.picture(); #expect(p[1, 1] == s.f.colors.cursor); #expect(p[s.cw - 2, s.ch - 2] == s.f.colors.cursor)
        s.style.focused = false; p = s.picture(); #expect(p[0, 0] == s.f.colors.cursor); #expect(p[4, 4] == s.f.colors.back); s.style.cursorShown = false; p = s.picture(); #expect(p[0, 0] == s.f.colors.back)
        s.style = RenderStyle(padding: 0); s.e.write(Data("\u{1b}[6 q".utf8)); p = s.picture(); #expect(p[1, 2] == s.f.colors.cursor); #expect(p[s.cw - 1, 2] == s.f.colors.back)
    }
    @Test func selectionIsTheAccentOverTheBackground() throws { var s = try Stage("\u{1b}[?25l  two"); s.e.select(from: (0, 0), to: (1, 0), .letter); let p = s.picture(); #expect(p[2, 2] == s.f.colors.selected); #expect(p[2 * s.cw + 1, 1] == s.f.colors.back) }
    @Test func boxLinesMeetWithoutGaps() throws {
        for scale in [1.0, 2.0] { var s = try Stage("\u{1b}[?25l┌──┐\r\n│██│\r\n└──┘", scale: scale); let p = s.picture(), line = s.f.colors.text, mid = s.cw / 2
            #expect((s.ch / 2..<s.ch * 2 + s.ch / 2).allSatisfy { y in (mid - 2...mid + 1).contains { p[$0, y] == line } }, "scale \(scale)"); #expect((s.cw / 2..<3 * s.cw + s.cw / 2).allSatisfy { x in (s.ch / 2 - 2...s.ch / 2 + 1).contains { p[x, $0] == line } })
            #expect((s.cw..<3 * s.cw).allSatisfy { p[$0, s.ch + 1] == line }) }
    }
    @Test func everyLineCharacterIsDrawnAndReachesItsEdges() throws {
        let a = try #require(GlyphAtlas(MTLCreateSystemDefaultDevice()!, font: TerminalFont(family: "SF Mono"), scale: 2)); for v in UInt32(0x2500)...0x259f { #expect(a.slot(.letter(v, .plain, 1)).w == Float(a.width), "\(String(v, radix: 16))") }
        #expect(BoxShapes.arm(0x253c) == [1, 1, 1, 1]); #expect(BoxShapes.arm(0x2554) == [0, 0, 3, 3]); #expect(BoxShapes.arm(0x255d) == [3, 3, 0, 0]); #expect(BoxShapes.arm(0x252b) == [2, 2, 0, 2]); #expect(BoxShapes.arm(0x257f) == [0, 2, 0, 1]); #expect(BoxShapes.arm(0x256c) == [3, 3, 3, 3])
    }
    @Test func emojiKeepTheirColoursAndLettersTakeTheInk() throws {
        var s = try Stage("\u{1b}[?25l\u{1b}[?2027h🟥\u{1b}[32mM"); let p = s.picture(), c = p[s.cw, s.ch / 2]; #expect(c >> 16 & 255 > 150 && c >> 8 & 255 < 120)
        var green = false; for y in 0..<s.ch { for x in 2 * s.cw..<3 * s.cw where p[x, y] == s.f.colors.ansi[2] { green = true } }; #expect(green)
    }
    @Test func shapesAreDrawnOnceAndOnlyChangedRowsAreBuilt() throws {
        var s = try Stage("hello\r\nworld", columns: 80, rows: 24); _ = s.picture(); #expect(s.r.builtRows == 24); let n = s.r.shapes; #expect(n == 7)
        _ = s.picture(); #expect(s.r.builtRows == 0); s.e.write(Data("d".utf8)); _ = s.picture(); #expect(s.r.builtRows == 1); #expect(s.r.shapes == n); s.e.write(Data("\u{1b}[1;1H".utf8)); _ = s.picture(); #expect(s.r.builtRows == 2)
    }
    @Test func aFullAtlasStartsAgainAndTheScreenIsStillRight() throws {
        var s = try Stage("", columns: 100, rows: 40); var v = UInt32(0x4e00)
        for _ in 0..<6 { var t = "\u{1b}[?25l\u{1b}[H█"; for _ in 0..<1900 { t.unicodeScalars.append(Unicode.Scalar(v)!); v += 1 }; s.e.write(Data(t.utf8)); let p = s.picture(); #expect(p[s.cw / 2, s.ch / 2] == s.f.colors.text) }
    }
    @Test func textOnASegmentStaysReadable() throws { var s = try Stage("\u{1b}[?25l\u{1b}[43;93m█M"); let p = s.picture(); #expect(p[s.cw / 2, s.ch / 2] == 0x101012) }
    @Test func fontsAndLigatures() {
        #expect(TerminalFont.choose(["Menlo", "JetBrainsMono Nerd Font", "MesloLGS NF", "Symbols Nerd Font"]).text == "MesloLGS NF"); #expect(TerminalFont.choose(["Menlo"]).text == nil); #expect(TerminalFont.choose(["Zed Nerd Font Propo", "Abc Nerd Font Mono"]).text == "Abc Nerd Font Mono")
        #expect(TerminalFont(family: "Helvetica", installed: []).family == nil); #expect(TerminalFont(installed: []).name == "SF Mono"); let f = TerminalFont(family: "Menlo")
        #expect(!f.isStandIn); #expect(f.family == "Menlo"); #expect(f.cell.height == ceil(CTFontGetAscent(f[.plain]) + CTFontGetDescent(f[.plain]) + CTFontGetLeading(f[.plain])) + 2)
        #expect(TerminalFont.joins("fi", CTFontCreateWithName("HoeflerText-Regular" as CFString, 12, nil))); #expect(!TerminalFont.joins("->", f[.plain]))
    }
    @Test func aFontServiceThatNeverAnswersDoesNotStopTheTerminal() { let t = ContinuousClock().measure { #expect(TerminalFont.limited("fallback", 0.2) { Thread.sleep(forTimeInterval: 5); return "late" } == "fallback") }; #expect(t < .seconds(2)) }
    @Test func aLargeGridIsQuick() throws {
        var s = try Stage("", columns: 240, rows: 70); func fill(_ n: Int) { s.e.write(Data(("\u{1b}[H" + (0..<70).map { r in "\u{1b}[3\((r + n) % 8)m" + String(repeating: Character(Unicode.Scalar(UInt8(33 + (r + n) % 90))), count: 239) }.joined(separator: "\r\n")).utf8)) }
        // The thread's own processor time, so that other work on the Mac does not count.
        func spent(_ f: () -> Void) -> Double { let a = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); f(); return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - a) / 1e6 }
        fill(0); _ = s.picture(); var parse = 0.0, update = 0.0, build = 0.0
        for i in 1...20 { parse += spent { fill(i) } / 20; update += spent { s.e.update(&s.f) } / 20; build += spent { s.r.build(s.f, s.style) } / 20 }
        print("every cell of 240 by 70 changed: parse \(parse) ms, update \(update) ms, build \(build) ms")
        #if !DEBUG
        #expect(update + build < 8.3, "one frame at 120 Hz")
        #endif
    }
}
