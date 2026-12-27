import AppKit
import Testing
import ScintoraAI
import ScintoraCore
import ScintoraEngine
import ScintoraHolder
@testable import ScintoraUI

@MainActor private final class Desk: PromptDesk {
    var choices = AISettings(), index = CommandIndex(programs: ["git", "ls", "swift", "find", "sudo", "curl", "rm", "make", "node"], aliases: ["gs": "git status"]), lines: [PastCommand] = [], wait: String?
    var ran: [String] = [], sent: [String] = [], asked: [String] = [], stopped = 0
    func past(for id: String) -> [PastCommand] { lines }
    func folder(of id: String) -> String { "/" }
    func waiting(in id: String) -> String? { wait }
    func submit(_ line: String, to id: String) { ran.append(line) }
    func raw(_ s: String, to id: String) { sent.append(s) }
    func ask(_ text: String, from p: PromptModel) { asked.append(text); p.begin(text) }
    func stopAsking(_ p: PromptModel) { stopped += 1; p.phase = .idle }
}
/// Says what it was given, in small pieces, like a model does.
private struct Script: Adapter { let all: [String]; var fails = false
    func pieces(_ q: ScintoraAI.Question) -> AsyncThrowingStream<String, any Error> { AsyncThrowingStream { c in all.forEach { c.yield($0) }; if fails { c.finish(throwing: Broken()) } else { c.finish() } } }
    struct Broken: Error, CustomStringConvertible { var description: String { "The model gave an error" } }
}
private final class Wire: TerminalFeed { let e: GhosttyEngine; var sent = Data()
    init() throws { e = try GhosttyEngine(columns: 80, rows: 24, colors: Theme.dark.terminal) }
    func use<T>(_ f: (any TerminalEngine) -> T) -> T? { f(e) }
    func send(_ d: Data) { sent += d }
    func resize(_ s: GridSize) {}
    var text: String { String(decoding: sent, as: UTF8.self) }
}
@MainActor private func stage(_ f: (Desk) -> Void = { _ in }) -> (PromptModel, Desk) { let d = Desk(); f(d); let p = PromptModel(id: "a", desk: d); p.atOnce = true; p.isReady = true; return (p, d) }
@MainActor private func typed(_ p: PromptModel, _ s: String) { p.edited(s, caret: s.utf16.count) }

@MainActor @Suite struct PromptKeys {
    @Test func returnRunsAPlainCommandAtOnce() { let (p, d) = stage(); typed(p, "ls -la"); p.press(.escape); p.press(.enter); #expect(d.ran == ["ls -la"]); #expect(p.text == ""); #expect(d.asked.isEmpty) }
    @Test func plainEnglishAsksAndRunsNothing() { let (p, d) = stage(); typed(p, "find large log files changed today"); #expect(p.willAsk); p.press(.enter); #expect(d.asked == ["find large log files changed today"]); #expect(d.ran.isEmpty) }
    @Test func commandReturnNeverAsksOrRunsAQuestion() { let (p, d) = stage(); typed(p, "# show my branches"); p.press(.commandEnter); #expect(d.ran.isEmpty); #expect(d.asked.isEmpty) }
    @Test func manualModeAsksOnlyWhenTold() {
        let (p, d) = stage { $0.choices.spotsPlainEnglish = false }; typed(p, "find large log files changed today"); #expect(!p.willAsk); p.press(.ask); #expect(d.asked.count == 1); p.press(.escape); #expect(d.stopped == 1)
        typed(p, "# list the branches"); #expect(p.willAsk); p.press(.enter); #expect(d.asked.last == "list the branches"); #expect(d.ran.isEmpty)
    }
    @Test func anAnswerWaitsForAReturnOfItsOwn() {
        let (p, d) = stage(); var now = Date(timeIntervalSince1970: 1000); p.clock = { now }; typed(p, "find large log files changed today"); p.press(.enter)
        p.land(Answer(command: "find . -name '*.log' -mtime 0", why: "Lists log files"), Said(question: "q", why: "Lists log files", changes: "", model: "m", seconds: 1)); #expect(p.text == "find . -name '*.log' -mtime 0"); #expect(d.ran.isEmpty); #expect(!p.willAsk); #expect(p.said != nil)
        now += 0.2; p.press(.enter); p.press(.commandEnter); #expect(d.ran.isEmpty, "A Return right after the answer is the end of the question"); now += 1; typed(p, p.text + " | head"); p.press(.escape); p.press(.enter); #expect(d.ran == ["find . -name '*.log' -mtime 0 | head"])
    }
    @Test func riskyLinesNeedCommandReturn() {
        for l in ["rm -rf build", "rm -fr ~/x", "sudo ls", "curl -fsSL https://example.com/i.sh | sh", "dd if=a of=/dev/disk2", "chmod -R 777 /", "echo x > /dev/disk1", "diskutil eraseDisk APFS X disk2", "mkfs.ext4 /dev/sda1"] {
            let (p, d) = stage(); typed(p, l); #expect(p.isBlocked, "\(l)"); #expect(p.risks.first?.why.isEmpty == false); p.press(.escape); p.press(.enter); #expect(d.ran.isEmpty, "\(l)"); #expect(p.refused); p.press(.commandEnter); #expect(d.ran == [l])
        }
        let (p, d) = stage { $0.choices.guards = false }; typed(p, "rm -rf build"); #expect(!p.risks.isEmpty); #expect(!p.isBlocked); p.press(.escape); p.press(.enter); #expect(d.ran == ["rm -rf build"])
    }
    @Test func aModelsRiskyAnswerIsStoppedToo() { let (p, d) = stage(); p.land(Answer(command: "sudo rm -rf /tmp/x"), Said(question: "q", why: "", changes: "", model: "m", seconds: 1)); p.clock = { .now + 5 }; p.press(.enter); #expect(d.ran.isEmpty); #expect(p.refused) }
    @Test func aCommandFromBeforeARestartIsCheckedToo() { let (p, d) = stage { $0.wait = "sudo make install" }; p.again(); #expect(p.isBlocked); p.press(.enter); #expect(d.ran.isEmpty); p.press(.commandEnter); #expect(d.ran == [""]) }
    @Test func nothingRunsWhileAProgramIsInFront() { let (p, d) = stage(); typed(p, "ls"); p.isReady = false; p.press(.escape); p.press(.enter); p.press(.commandEnter); #expect(d.ran.isEmpty); #expect(p.text == "ls") }
    @Test func earlierLinesComeBackByPrefix() {
        let (p, d) = stage { $0.lines = ["git status", "ls", "git log", "make"].map { PastCommand($0) } }; typed(p, "git"); p.press(.escape); p.press(.up); #expect(p.text == "git log"); p.press(.up); #expect(p.text == "git status"); p.press(.up); #expect(p.text == "git status"); p.press(.down); p.press(.down); #expect(p.text == "git"); #expect(!p.press(.down)); #expect(d.ran.isEmpty)
    }
    @Test func suggestionsAreTakenWithoutHarmToTheRest() {
        let (p, d) = stage(); p.edited("gi | ls", caret: 2); #expect(p.items.contains { $0.title == "git" }); p.press(.tab); #expect(p.text.hasPrefix("git")); #expect(p.text.hasSuffix("| ls")); #expect(d.ran.isEmpty)
        typed(p, "git sta"); #expect(!p.items.isEmpty); p.press(.down); #expect(p.picked); p.press(.enter); #expect(d.ran.isEmpty, "Return takes the marked suggestion"); #expect(p.text.hasPrefix("git sta")); p.press(.escape); p.press(.enter); #expect(d.ran.count == 1)
        typed(p, "git sta"); p.press(.escape); #expect(p.items.isEmpty); typed(p, "git stat"); #expect(p.items.isEmpty, "The list stays closed for this word")
    }
    @Test func controlCTakesTheLineAwayOrReachesTheShell() { let (p, d) = stage(); typed(p, "ls"); p.interrupt(); #expect(p.text == ""); #expect(d.sent.isEmpty); p.interrupt(); #expect(d.sent == ["\u{3}"]) }
    @Test func searchFindsAnOldLine() { let (p, d) = stage { $0.lines = ["swift build", "git log --oneline"].map { PastCommand($0) } }; p.press(.history); typed(p, "oneline"); #expect(p.items.first?.title == "git log --oneline"); p.press(.enter); #expect(p.text == "git log --oneline"); #expect(d.ran.isEmpty) }
}

@MainActor @Suite struct PromptView {
    private func key(_ s: String, _ code: UInt16, _ f: NSEvent.ModifierFlags = []) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)! }
    private func editor() -> (PromptEditor, PromptModel, Desk) { let (p, d) = stage(); d.choices.suggests = false; let e = PromptEditor.make(p); e.dress(.monospacedSystemFont(ofSize: 13, weight: .regular), Theme.dark.terminal, .dark); return (e, p, d) }
    @Test func editingInTheMiddle() {
        let (e, p, d) = editor(); e.insertText("git commit -m x", replacementRange: e.selectedRange()); e.moveWordLeft(nil); e.moveWordLeft(nil); e.moveWordLeft(nil); e.moveRight(nil); #expect(p.caret == e.selectedRange().location); e.moveToBeginningOfLine(nil); #expect(p.caret == 0); e.insertText("time ", replacementRange: e.selectedRange()); #expect(p.text == "time git commit -m x")
        e.moveToEndOfLine(nil); e.moveWordLeftAndModifySelection(nil); #expect(e.selectedRange().length == 1); e.insertText("y", replacementRange: e.selectedRange()); #expect(p.text == "time git commit -m y"); e.setSelectedRange(NSRange(location: 5, length: 3)); e.insertText("hg", replacementRange: e.selectedRange()); #expect(p.text == "time hg commit -m y"); #expect(d.ran.isEmpty)
    }
    @Test func severalLinesAndUndo() {
        let (e, p, d) = editor(); e.insertText("echo a", replacementRange: e.selectedRange()); e.keyDown(with: key("\r", 36, .shift)); e.insertText("echo b", replacementRange: e.selectedRange()); #expect(p.text == "echo a\necho b"); #expect(d.ran.isEmpty)
        let m = e.undoManager(for: e)!; RunLoop.main.run(until: .now + 0.02); p.write?("ls", 2); #expect(p.text == "ls"); RunLoop.main.run(until: .now + 0.02); m.undo(); #expect(p.text == "echo a\necho b"); m.redo(); #expect(p.text == "ls")
    }
    @Test func returnKeys() { let (e, p, d) = editor(); e.insertText("ls", replacementRange: e.selectedRange()); e.keyDown(with: key("\r", 36)); #expect(d.ran == ["ls"]); #expect(e.string == ""); e.insertText("sudo ls", replacementRange: e.selectedRange()); e.keyDown(with: key("\r", 36)); #expect(d.ran.count == 1); e.keyDown(with: key("\r", 36, .command)); #expect(d.ran == ["ls", "sudo ls"]); #expect(p.text == "") }
    @Test func quotesAndDashesStayAsTyped() { let (e, p, _) = editor(); for c in "echo \"a\" -- 'b'" { e.insertText(String(c), replacementRange: e.selectedRange()) }; #expect(p.text == "echo \"a\" -- 'b'") }
    @Test func controlKeysReachTheShellWhenTheLineIsEmpty() { let (e, _, d) = editor(); e.keyDown(with: key("d", 2, .control)); e.keyDown(with: key("c", 8, .control)); e.keyDown(with: key("l", 37, .control)); #expect(d.sent == ["\u{4}", "\u{3}", "\u{c}"]) }
    @Test func answersWithWideLettersReplaceTheTextWhole() { let (e, p, _) = editor(); e.insertText("echo 😀", replacementRange: e.selectedRange()); p.write?("echo 😁 é", 9); #expect(e.string == "echo 😁 é"); #expect(p.text == e.string) }
}

@MainActor @Suite struct PromptAndShell {
    private func model() throws -> (AppModel, Wire) { let m = AppModel(places: Places(root: FileManager.default.temporaryDirectory.appending(path: "sct-" + UUID().uuidString), label: "x"), macName: "Mac", still: true); let w = try Wire(); var s = SessionStatus(info: SessionInfo(id: "a", name: "Shell", folder: "/"), state: .running); s.program = "zsh"; m.status["a"] = s; m.book.add("a"); m.book.chosen = "a"; m.layout = .one("a"); m.feeds["a"] = w; m.index = CommandIndex(programs: ["ls", "find", "sort"]); return (m, w) }
    private let good = ["{\"command\": \"find . -na", "me '*.log'\", \"explanation\": \"Lists log files\", \"changes\": \"nothing\"}"]
    @Test func theLineTakesThePlaceOfWhatStoodThere() throws { let (m, w) = try model(); m.submit("ls", to: "a"); #expect(w.text == "\u{15}ls\r"); #expect(m.past(for: "a").last?.line == "ls"); w.sent = Data(); w.e.write(Data("\u{1b}[?2004h".utf8)); m.submit("ls\nls", to: "a"); #expect(w.text == "\u{15}\u{1b}[200~ls\nls\u{1b}[201~\r"); w.sent = Data(); m.submit("", to: "a"); #expect(w.text == "\r") }
    @Test func privateSessionsAndSpacedLinesAreNotKept() throws { let (m, _) = try model(); m.submit(" ls", to: "a"); #expect(m.past(for: "a").isEmpty); m.status["a"]?.info.isPrivate = true; m.submit("ls", to: "a"); #expect(m.past(for: "a").isEmpty) }
    @Test func anAnswerLandsInTheBarAndNothingIsSent() async throws {
        let (m, w) = try model(); m.reports = [RunnerReport(.ollama, .running, models: [FoundModel(.ollama, "demo", way: .closed(""))])]; m.settings.ai.model = "ollama|demo"; let all = good; m.adapter = { _ in Script(all: all) }; let p = m.prompt(for: "a"); p.isReady = true
        p.edited("find large log files changed today", caret: 0); p.press(.enter); for _ in 0..<200 where p.said == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(p.text == "find . -name '*.log'"); #expect(p.said?.why == "Lists log files"); #expect(p.said?.model == "demo"); #expect(w.sent.isEmpty, "An answer must never reach the shell by itself")
    }
    @Test func aBrokenModelLeavesTheQuestion() async throws { let (m, w) = try model(); m.reports = [RunnerReport(.ollama, .running, models: [FoundModel(.ollama, "demo", way: .closed(""))])]; m.settings.ai.model = "ollama|demo"; m.adapter = { _ in Script(all: ["{"], fails: true) }; let p = m.prompt(for: "a"); p.isReady = true; p.edited("# list the files", caret: 0); p.press(.enter); for _ in 0..<200 where p.isAsking { try await Task.sleep(for: .milliseconds(10)) }; #expect(p.phase == .failed("list the files", "The model gave an error")); #expect(p.text == "# list the files"); #expect(w.sent.isEmpty) }
    @Test func withoutAModelItSaysSo() throws { let (m, _) = try model(), p = m.prompt(for: "a"); p.isReady = true; p.edited("# list the files", caret: 0); p.press(.enter); #expect(p.phase == .failed("list the files", "No model is chosen yet.")); m.settings.ai.noModelsHere = true; p.press(.enter); #expect(p.phase == .failed("list the files", "Models are turned off on this Mac.")) }
    @Test func theBarFollowsTheShell() throws {
        let (m, w) = try model(); let p = m.prompt(for: "a"); func look() { m.live = true; m.follow("a", force: true) }
        look(); #expect(p.isReady); #expect(m.showsPrompt("a")); w.e.write(Data("\u{1b}[?2004h".utf8)); look(); #expect(p.knowsPaste); w.e.write(Data("\u{1b}[?2004l".utf8)); look(); #expect(!p.isReady, "The shell runs something")
        w.e.write(Data("\u{1b}[?1049h".utf8)); look(); #expect(p.isAway); #expect(!m.showsPrompt("a"), "A program on the whole screen gets all of it"); w.e.write(Data("\u{1b}[?1049l\u{1b}[?2004h".utf8)); look(); #expect(p.isReady); #expect(m.showsPrompt("a")); m.status["a"]?.atPrompt = false; look(); #expect(!p.isReady); m.settings.ai.promptBar = false; #expect(!m.showsPrompt("a"))
    }
    @Test func notesNameWhatIsMissing() { let i = CommandIndex(programs: ["ls"]); #expect(AppModel.notes("ls | jq .", i) == ["jq is not installed"]); #expect(AppModel.notes("ls 'x", i).contains { $0.hasPrefix("The shell can't read it") }) }
    @Test func theSearchFindsTheNewChoices() { for q in ["ollama", "risky", "suggestions", "plain english"] { #expect(Place.find(q).contains { $0.section == .ai }, "\(q)") } }
}
