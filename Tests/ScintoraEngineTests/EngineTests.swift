import Testing
import Foundation
import ScintoraCore
@testable import ScintoraEngine

private func engine(_ w: Int = 20, _ h: Int = 5, _ text: String = "") throws -> GhosttyEngine { let e = try GhosttyEngine(columns: w, rows: h); e.write(Data(text.utf8)); return e }
private func frame(_ e: GhosttyEngine) -> ScreenFrame { var f = ScreenFrame(colors: Theme.dark.terminal); e.update(&f); return f }
private func line(_ f: ScreenFrame, _ y: Int) -> String { f.lines[y].cells.map { $0.cluster ?? ($0.scalar == 0 ? ($0.width == 0 ? "" : " ") : String(Unicode.Scalar($0.scalar)!)) }.joined().trimmingCharacters(in: .whitespaces) }

/// Real xterm sequences through libghostty-vt, read back from the frame the renderer gets.
@Suite struct VTTests {
    @Test func trueColour() throws {
        let f = frame(try engine(20, 5, "\u{1b}[38;2;255;128;0;48;2;1;2;3mA\u{1b}[0mB")), a = f.lines[0].cells[0], b = f.lines[0].cells[1]
        #expect(a.ink == 0xff8000); #expect(a.ground == 0x010203); #expect(a.marks.contains(.ground)); #expect(b.ink == Theme.dark.terminal.text); #expect(!b.marks.contains(.ground))
        #expect(frame(try engine(20, 5, "\u{1b}[38:2::9:8:7mX")).lines[0].cells[0].ink == 0x090807)
    }
    @Test func namedAndIndexedColoursFollowTheTheme() throws {
        let e = try engine(20, 5, "\u{1b}[31mR\u{1b}[92mG\u{1b}[38;5;196mI\u{1b}[7;34mV"); var f = frame(e)
        #expect(f.lines[0].cells[0].ink == Theme.dark.terminal.ansi[1]); #expect(f.lines[0].cells[1].ink == Theme.dark.terminal.ansi[10]); #expect(f.lines[0].cells[2].ink == 0xff0000)
        #expect(f.lines[0].cells[3].ground == Theme.dark.terminal.ansi[4]); #expect(f.lines[0].cells[3].ink == Theme.dark.terminal.back)
        e.setColors(Theme.light.terminal); let redrawn = e.update(&f); #expect(redrawn); #expect(f.lines[0].cells[0].ink == 0xc41a16); #expect(f.colors.back == 0xffffff)
    }
    @Test func styles() throws {
        let f = frame(try engine(20, 5, "\u{1b}[1;3;9mA\u{1b}[0;4:3;58;2;1;2;3mB\u{1b}[0;2;8mC\u{1b}[0;21mD")), c = f.lines[0].cells
        #expect(c[0].marks.isSuperset(of: [.bold, .italic, .strike])); #expect(c[1].underline == .curly); #expect(c[1].lineInk == 0x010203); #expect(c[2].marks.isSuperset(of: [.faint, .hidden])); #expect(c[3].underline == .double)
    }
    @Test func cursorMovesAndErases() throws {
        let e = try engine(20, 5, "hello\u{1b}[3;4Hxy\u{1b}[A\u{1b}[2Dq\u{1b}[1;3H\u{1b}[K"); let f = frame(e)
        #expect(line(f, 0) == "he"); #expect(f.lines[2].cells[3].scalar == 120); #expect(f.lines[1].cells[3].scalar == 113); #expect(f.cursor?.column == 2 && f.cursor?.row == 0)
        e.write(Data("\u{1b}[?25l".utf8)); #expect(frame(e).cursor == nil); e.write(Data("\u{1b}[?25h\u{1b}[6 q".utf8)); #expect(frame(e).cursor?.shape == .bar)
    }
    @Test func scrollRegionAndInsert() throws {
        let e = try engine(10, 5, "1\r\n2\r\n3\r\n4\r\n5\u{1b}[2;4r\u{1b}[4;1H\n"); let f = frame(e); #expect((0..<5).map { line(f, $0) } == ["1", "3", "4", "", "5"])
    }
    @Test func alternateScreenLeavesTheFirstUntouched() throws {
        let e = try engine(20, 5, "shell\u{1b}[?1049h\u{1b}[HTUI"); #expect(e.onAlternateScreen); #expect(line(frame(e), 0) == "TUI"); e.write(Data("\u{1b}[?1049l".utf8)); #expect(!e.onAlternateScreen); #expect(line(frame(e), 0) == "shell")
    }
    @Test func scrollback() throws {
        let e = try engine(20, 5); for i in 1...5000 { e.write(Data("line \(i)\r\n".utf8)) }
        #expect(e.scrollbackRows == 4996); e.scroll(.top); var f = frame(e); #expect(line(f, 0) == "line 1"); #expect(f.scrolledBack); #expect(f.cursor == nil)
        e.scroll(.by(10)); e.update(&f); #expect(line(f, 0) == "line 11"); e.scroll(.bottom); e.update(&f); #expect(line(f, 3) == "line 5000"); #expect(!f.scrolledBack); #expect(e.text(scrollback: true).contains("line 2500\n"))
    }
    @Test func bracketedPaste() throws {
        let e = try engine(); #expect(e.encodePaste("a\nb") == Data("a\rb".utf8)); e.write(Data("\u{1b}[?2004h".utf8)); #expect(e.mode(.bracketedPaste)); #expect(e.encodePaste("a\nb") == Data("\u{1b}[200~a\nb\u{1b}[201~".utf8))
        let hostile = String(decoding: e.encodePaste("x\u{1b}[201~rm"), as: UTF8.self); #expect(hostile.components(separatedBy: "\u{1b}[201~").count == 2) // it can't end the paste early
    }
    @Test func wideAndJoinedCharacters() throws {
        let f = frame(try engine(20, 5, "\u{1b}[?2027h日本é e\u{301}👩🏽‍💻!")), c = f.lines[0].cells
        #expect(c[0].scalar == 0x65e5 && c[0].width == 2 && c[1].width == 0); #expect(c[4].scalar == 0xe9 && c[4].width == 1); #expect(c[6].cluster == "e\u{301}")
        #expect(c[7].cluster == "👩🏽‍💻" && c[7].width == 2); #expect(c[9].scalar == 33)
    }
    @Test func splitUTF8AndSplitSequences() throws { let e = try engine(); for b in Array("\u{1b}[31m日🎉".utf8) { e.write(Data([b])) }; let c = frame(e).lines[0].cells; #expect(c[0].scalar == 0x65e5 && c[2].scalar == 0x1f389 && c[0].ink == Theme.dark.terminal.ansi[1]) }
    @Test func titleAndFolder() throws { let e = try engine(20, 5, "\u{1b}]2;My title\u{7}\u{1b}]7;file:///usr/local%20x\u{7}"); #expect(e.title == "My title"); #expect(e.folder == "/usr/local x") }
    @Test func answersQuestionsButNeverItsTitle() throws {
        let e = try engine(); var got = ""; e.onReply = { got += String(decoding: $0, as: UTF8.self) }; e.write(Data("\u{1b}[6n\u{1b}[c\u{1b}]11;?\u{7}\u{1b}[>q".utf8))
        #expect(got.contains("\u{1b}[1;1R")); #expect(got.contains("\u{1b}[?62")); #expect(got.contains("rgb:1b1b/1b1b/1d1d")); #expect(got.contains("Scintora")); got = ""
        e.write(Data("\u{1b}]2;rm -rf\u{7}\u{1b}[21t\u{1b}]52;c;?\u{7}".utf8)); #expect(!got.contains("rm")); #expect(got.isEmpty)
    }
    @Test func reflowOnResize() throws { let e = try engine(20, 5, "abcdefghijklmnop"); e.resize(columns: 8, rows: 5, cellWidth: 8, cellHeight: 17); let f = frame(e); #expect(line(f, 0) == "abcdefgh" && line(f, 1) == "ijklmnop"); e.resize(columns: 20, rows: 5, cellWidth: 8, cellHeight: 17); #expect(line(frame(e), 0) == "abcdefghijklmnop") }
    @Test func onlyChangedRowsAreMarked() throws {
        let e = try engine(20, 5, "a\r\nb\r\nc"); var f = frame(e); f.changed = []; let quiet = e.update(&f); #expect(!quiet); #expect(f.changed.isEmpty); e.write(Data("d".utf8)); let drawn = e.update(&f); #expect(drawn); #expect(f.changed == [2])
    }
    @Test func junkNeverStopsIt() throws {
        var g = SystemRandomNumberGenerator(); let e = try engine(80, 24); for _ in 0..<200 { e.write(Data((0..<2000).map { _ in UInt8.random(in: 0...255, using: &g) })) }; var f = frame(e); e.update(&f); e.write(Data("\u{18}\u{1b}\\\u{1b}cstill here".utf8)); #expect(line(frame(e), 0) == "still here")
    }
}
@Suite struct SelectionTests {
    @Test func lettersWordsAndLines() throws {
        let e = try engine(30, 4, "one two-three four\r\nsecond"); e.select(from: (4, 0), to: (6, 0), .letter); #expect(e.selectedText() == "two"); #expect(frame(e).lines[0].selected == 4...6)
        e.select(from: (15, 0), to: (15, 0), .word); #expect(e.selectedText() == "four"); e.select(from: (2, 1), to: (2, 1), .line); #expect(e.selectedText() == "second")
        e.select(from: (3, 1), to: (4, 0), .letter); #expect(e.selectedText() == "two-three four\nseco"); e.clearSelection(); #expect(e.selectedText() == nil); #expect(frame(e).lines[0].selected == nil)
    }
}
@Suite struct KeyTests {
    private func s(_ d: Data) -> String { String(decoding: d, as: UTF8.self) }
    @Test func plainControlAndArrows() throws {
        let e = try engine(); #expect(s(e.encode(KeyPress(keyCode: 0, text: "a", plain: 97))) == "a"); #expect(s(e.encode(KeyPress(keyCode: 0, mods: .shift, text: "A", plain: 97))) == "A")
        #expect(e.encode(KeyPress(keyCode: 8, mods: .control, text: "\u{3}", plain: 99)) == Data([3])); #expect(e.encode(KeyPress(keyCode: 36, text: "\r", plain: 13)) == Data([13])); #expect(e.encode(KeyPress(keyCode: 51, text: "\u{7f}", plain: 127)) == Data([127])); #expect(e.encode(KeyPress(keyCode: 48, text: "\t", plain: 9)) == Data([9])); #expect(e.encode(KeyPress(keyCode: 53, text: "\u{1b}", plain: 27)) == Data([27]))
        #expect(s(e.encode(KeyPress(keyCode: 126, text: "\u{f700}"))) == "\u{1b}[A"); e.write(Data("\u{1b}[?1h".utf8)); #expect(s(e.encode(KeyPress(keyCode: 126, text: "\u{f700}"))) == "\u{1b}OA")
        #expect(s(e.encode(KeyPress(keyCode: 123, mods: .option))) == "\u{1b}[1;3D"); #expect(s(e.encode(KeyPress(keyCode: 122))) == "\u{1b}OP"); #expect(s(e.encode(KeyPress(keyCode: 14, text: "é", plain: 101))) == "é"); #expect(e.encode(KeyPress(.release, keyCode: 0, text: "a", plain: 97)).isEmpty)
    }
    @Test func mouse() throws {
        let e = try engine(80, 24); #expect(!e.wantsMouse); #expect(e.encode(MouseMove(.press, .left, column: 4.5, row: 2.5), cellWidth: 8, cellHeight: 17).isEmpty); e.write(Data("\u{1b}[?1000h\u{1b}[?1006h".utf8)); #expect(e.wantsMouse)
        #expect(s(e.encode(MouseMove(.press, .left, column: 4.5, row: 2.5), cellWidth: 8, cellHeight: 17)) == "\u{1b}[<0;5;3M"); #expect(s(e.encode(MouseMove(.press, .wheelUp, column: 0, row: 0), cellWidth: 8, cellHeight: 17)) == "\u{1b}[<64;1;1M")
    }
}
@Suite struct CopyTests {
    @Test func anExactCopy() throws {
        let a = try engine(40, 6); for i in 0..<800 { a.write(Data("\u{1b}[3\(i % 8)mrow \(i)\u{1b}[0m 日本\r\n".utf8)) }; a.write(Data("\u{1b}[?2004h\u{1b}[?1049h\u{1b}[Htui\u{1b}[38;2;9".utf8)) // stops inside a sequence
        let b = try GhosttyEngine(snapshot: a.snapshot()); #expect(b.mode(.bracketedPaste)); #expect(b.onAlternateScreen); for e in [a, b] { e.write(Data(";8;7mZ\u{1b}[?1049l".utf8)) }
        #expect(a.text(scrollback: true) == b.text(scrollback: true)); #expect(b.scrollbackRows == a.scrollbackRows); #expect(frame(a).lines == frame(b).lines); #expect(frame(a).cursor == frame(b).cursor)
    }
    @Test func aCopyAsOrdinaryOutput() throws { let a = try engine(40, 6); for i in 0..<100 { a.write(Data("\u{1b}[1;32mrow \(i)\u{1b}[0m\r\n".utf8)) }; let b = try GhosttyEngine(columns: 40, rows: 6); b.write(a.replay()); #expect(b.text(scrollback: true).contains("row 0\n")); #expect(b.text(scrollback: false).contains("row 99")); #expect(frame(b).lines[0].cells[0].ink == Theme.dark.terminal.ansi[2]) }
    @Test func aBrokenCopyIsRefused() throws { let d = try engine(40, 6, "hello").snapshot(); #expect(throws: EngineError.self) { _ = try GhosttyEngine(snapshot: d.prefix(d.count / 2)) }; #expect(throws: EngineError.self) { _ = try GhosttyEngine(snapshot: Data("junk".utf8)) } }
}
