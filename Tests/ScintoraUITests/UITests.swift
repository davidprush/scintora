import Testing
import AppKit
import ScintoraCore
import ScintoraEngine
import ScintoraHolder
import ScintoraRender
@testable import ScintoraUI

private final class Tape: TerminalFeed {
    let e: GhosttyEngine; var sent = Data(), sizes: [GridSize] = []
    init() throws { e = try GhosttyEngine(columns: 80, rows: 24) }
    func use<T>(_ f: (any TerminalEngine) -> T) -> T? { f(e) }
    func send(_ d: Data) { sent += d }
    func resize(_ s: GridSize) { sizes.append(s); e.resize(columns: s.columns, rows: s.rows, cellWidth: s.cellWidth, cellHeight: s.cellHeight) }
    func take() -> String { defer { sent = Data() }; return String(decoding: sent, as: UTF8.self) }
}
@MainActor @Suite(.serialized) struct UITests {
    private func stage() throws -> (TerminalView, Tape) { let v = try TerminalView(font: TerminalFont(family: "SF Mono"), colors: Theme.dark.terminal, still: true), t = try Tape(); v.feed = t; v.setFrameSize(NSSize(width: 816, height: 424)); return (v, t) }
    private func key(_ s: String, _ code: UInt16, _ f: NSEvent.ModifierFlags = [], plain: String? = nil) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: s, charactersIgnoringModifiers: plain ?? s, isARepeat: false, keyCode: code)! }
    @Test func keysReachTheProgram() throws {
        let (v, t) = try stage(); v.keyDown(with: key("a", 0)); #expect(t.take() == "a"); v.keyDown(with: key("\u{3}", 8, .control, plain: "c")); #expect(t.take() == "\u{3}"); v.keyDown(with: key("\r", 36)); #expect(t.take() == "\r"); v.keyDown(with: key("\u{7f}", 51)); #expect(t.take() == "\u{7f}")
        v.keyDown(with: key("\u{f700}", 126, [.function, .numericPad])); #expect(t.take() == "\u{1b}[A"); t.e.write(Data("\u{1b}[?1h".utf8)); v.keyDown(with: key("\u{f700}", 126, [.function, .numericPad])); #expect(t.take() == "\u{1b}OA"); v.keyDown(with: key("\t", 48)); #expect(t.take() == "\t"); v.keyDown(with: key("\u{1b}", 53)); #expect(t.take() == "\u{1b}")
    }
    @Test func composedAndDictatedTextArrivesOnce() throws { let (v, t) = try stage(); v.setMarkedText("に", selectedRange: NSRange(), replacementRange: NSRange()); #expect(v.hasMarkedText()); #expect(t.take() == ""); v.insertText("日", replacementRange: NSRange()); #expect(t.take() == "日"); #expect(!v.hasMarkedText()) }
    @Test func theGridFollowsTheView() throws { let (v, t) = try stage(); let c = v.renderer.cell; #expect(t.sizes.last?.columns == Int((816 - 16) / c.width)); #expect(t.sizes.last?.rows == Int((424 - 16) / c.height)); let n = t.sizes.count; v.setFrameSize(NSSize(width: 817, height: 424)); #expect(t.sizes.count == n) }
    @Test func typingLeavesScrollbackAndSelection() throws { let (v, t) = try stage(); for i in 0..<200 { t.e.write(Data("line \(i)\r\n".utf8)) }; t.e.scroll(.top); t.e.selectAll(); v.keyDown(with: key("x", 7)); var f = ScreenFrame(colors: Theme.dark.terminal); t.e.update(&f); #expect(!f.scrolledBack); #expect(t.e.selectedText() == nil) }
    @Test func questionsNameTheRunningProgram() {
        let m = AppModel(macName: "Test", still: true); var s = SessionStatus(info: SessionInfo(id: "abcd", name: "Work"), state: .running); s.program = "btop"; m.status["abcd"] = s; m.book.add("abcd")
        #expect(m.words(.restart("abcd")).title == "Restart “Work”?"); #expect(m.words(.delete("abcd")).text.contains("btop is running")); #expect(m.nextName() == "Shell"); m.status["abcd"]?.info.name = "Shell"; #expect(m.nextName() == "Shell 2")
        m.settings.general.theme = .system; m.macIsDark = false; #expect(m.theme.id == "light"); m.macIsDark = true; #expect(m.theme.id == "dark"); m.book.chosen = "abcd"; m.settings.profiles[0].fontSize = 15; #expect(m.font(of: m.profile(of: "abcd")).size == 15); m.resize(1); #expect(m.settings.profiles[0].fontSize == 16)
    }
    @Test func choicesOfAProfileReachTheKeys() throws {
        let (v, t) = try stage(); v.choices.deleteSendsControlH = true; v.keyDown(with: key("\u{7f}", 51)); #expect(t.take() == "\u{8}"); v.choices.keys = [KeyRule(key: Shortcut("f5"), text: #"\e[99~"#)]; v.keyDown(with: key("\u{f708}", 96, .function)); #expect(t.take() == "\u{1b}[99~")
        t.e.look.optionIsMeta = true; v.choices.optionIsMeta = true; v.keyDown(with: key("∫", 11, .option, plain: "b")); #expect(t.take() == "\u{1b}b"); v.choices.escapeNonASCII = true; v.type("é"); #expect(t.sent == Data([22, 0xc3, 22, 0xa9]))
    }
    @Test func anythingChangedShowsAtOnce() throws {
        let m = AppModel(macName: "T", still: true); var p = m.edited; p.opacity = 0.5; p.padding = 20; p.lineHeight = 1.5; m.edited = p; #expect(m.profile(of: nil).opacity == 0.5); #expect(m.font(of: m.edited).cell.height > m.font(of: Profile()).cell.height); let v = try TerminalView(font: m.font(of: p), colors: m.colors(of: p), still: true); v.style.opacity = p.opacity; #expect(!v.isOpaque)
    }
    @Test func askingOnlyWhenWanted() {
        let m = AppModel(macName: "T", still: true); var s = SessionStatus(info: SessionInfo(id: "abcd", name: "W"), state: .running); s.program = "zsh"; m.status["abcd"] = s; m.book.add("abcd"); #expect(m.needsAsking("abcd")); m.settings.profiles[0].ask = .unlessListed; #expect(!m.needsAsking("abcd")); m.status["abcd"]?.program = "vim"; #expect(m.needsAsking("abcd")); m.settings.profiles[0].ask = .never; m.propose(.delete("abcd")); #expect(m.question == nil); #expect(m.status["abcd"] == nil)
        m.status["abcd"] = s; m.book.add("abcd"); m.status["abcd"]?.folder = "/a/b"; #expect(m.title([.name, .folder, .program, .shortcut], "abcd") == "W · b · zsh · ⌘1")
    }
    @Test func everySettingCanBeFound() { for q in ["btop", "blur", "scrollback", "option meta", "shortcut", "env", "uninstall"] { #expect(!Place.find(q).isEmpty, "\(q)") }; for s in SettingsSection.allCases { #expect(Place.all.contains { $0.section == s }, "\(s)") } }
}
