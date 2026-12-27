import AppKit
import Testing
import ScintoraAI
import ScintoraCore
@testable import ScintoraHolder
@testable import ScintoraUI

/// The whole way: a real window, the real helper and a real zsh. Only the model is played.
@MainActor @Suite(.serialized) struct LivePrompt {
    private struct Said: Adapter { func pieces(_ q: ScintoraAI.Question) -> AsyncThrowingStream<String, any Error> { AsyncThrowingStream { c in c.yield("{\"command\": \"echo answer-$((20+3))\", \"explanation\": \"Says a number\"}"); c.finish() } } }
    private struct Late: Error, CustomStringConvertible { let description: String }
    static let helper = { () -> URL? in for a in CommandLine.arguments + [Bundle.main.bundlePath] { var u = URL(fileURLWithPath: a); while u.pathComponents.count > 1 { u.deleteLastPathComponent(); let h = u.appending(path: "scintora-holder"); if FileManager.default.isExecutableFile(atPath: h.path) { return h } } }; return nil }()
    private func until(_ what: String, _ s: Double = 15, _ f: () -> Bool) async throws { let end = Date.now + s; while !f() { guard Date.now < end else { throw Late(description: "waited too long for: \(what)") }; try await Task.sleep(for: .milliseconds(30)) } }
    private static let codes: [String: UInt16] = ["d": 2, "q": 12, "\r": 36, "\t": 48, "\u{1b}": 53]
    private func press(_ w: NSWindow, _ s: String, _ f: NSEvent.ModifierFlags = []) { let c = Self.codes[s] ?? 0, e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: f.contains(.control) ? String(UnicodeScalar(s.unicodeScalars.first!.value & 31)!) : s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: c)!; w.firstResponder?.keyDown(with: e) }
    private func write(_ w: NSWindow, _ s: String) { for c in s { press(w, String(c)) } }

    @Test func fromTheBarToTheShellAndBack() async throws {
        let bin = try #require(Self.helper); let root = URL(fileURLWithPath: "/tmp/sctu-\(UInt32.random(in: 0...9_999_999))"), places = Places(root: root, label: "app.scintora.test.\(UInt32.random(in: 0...9_999_999))"); try places.prepare(); try Helper.spawn(["agent"], path: bin, places: places)
        try await until("helper") { (try? AgentClient(places).ask(.init(.hello))) != nil }
        defer { if let a = try? AgentClient(places) { if let l = try? a.ask(.init(.list)).sessions { for s in l { _ = try? AgentClient(places).ask(.init(.remove, id: s.id)) } } }; _ = try? AgentClient(places).ask(.init(.stop)); try? FileManager.default.removeItem(at: root) }
        var set = ScintoraSettings(); set.general.shell = "/bin/zsh"; set.ai.model = "ollama|demo"; let m = AppModel(places: places, macName: "Mac", settings: set); m.adapter = { _ in Said() }; m.begin()
        let w = AppWindow.make(m); w.orderFrontRegardless(); defer { w.orderOut(nil) }
        try await until("session") { m.book.chosen != nil && m.feed != nil }; let id = m.book.chosen!, p = m.prompt(for: id); func screen() -> String { m.feeds[id]?.use { $0.text(scrollback: true) } ?? "" }
        try await until("the shell waits") { p.isReady && w.firstResponder is PromptEditor }; #expect(m.showsPrompt(id)); try await until("bracketed paste") { p.knowsPaste }

        write(w, "echo hi-$((40+2)) # x"); press(w, "\u{1b}"); #expect(p.text == "echo hi-$((40+2)) # x"); press(w, "\r"); try await until("output") { screen().contains("hi-42") }; #expect(p.text == "")
        try await until("ready again") { p.isReady }; write(w, "cat"); press(w, "\u{1b}"); press(w, "\r"); try await until("the program gets the keys") { !p.isReady && w.firstResponder is TerminalView }; #expect(m.showsPrompt(id)); write(w, "straight"); press(w, "\r"); try await until("both") { screen().components(separatedBy: "straight").count == 3 }; #expect(p.text == ""); press(w, "d", .control); try await until("the bar gets them back") { p.isReady && w.firstResponder is PromptEditor }

        let before = m.terminals.object(forKey: id as NSString)!.grid!.rows; write(w, "less /etc/services"); press(w, "\u{1b}"); press(w, "\r"); try await until("whole screen") { p.isAway && !m.showsPrompt(id) && w.firstResponder is TerminalView }; try await until("the program gets every row") { (m.terminals.object(forKey: id as NSString)?.grid?.rows ?? 0) > before }; write(w, "q"); try await until("back") { p.isReady && m.showsPrompt(id) && w.firstResponder is PromptEditor }

        try await until("search over") { !m.isLooking }; m.reports = [RunnerReport(.ollama, .running, models: [FoundModel(.ollama, "demo", way: .closed(""))])]; write(w, "# say a number"); #expect(p.willAsk); press(w, "\r"); try await until("answer") { p.said != nil }; #expect(p.text == "echo answer-$((20+3))"); try await Task.sleep(for: .milliseconds(900)); #expect(!screen().contains("answer-"), "Nothing runs by itself"); press(w, "\r"); try await until("run by Return") { screen().contains("answer-23") }

        try await until("ready") { p.isReady }; write(w, "rm -rf /tmp/sctu-none"); press(w, "\u{1b}"); press(w, "\r"); #expect(p.refused); #expect(p.text == "rm -rf /tmp/sctu-none"); try await Task.sleep(for: .milliseconds(300)); #expect(!screen().contains("sctu-none")); press(w, "\r", .command); try await until("run by ⌘Return") { screen().contains("sctu-none") && p.isReady }
        write(w, "echo one"); press(w, "\r", .shift); write(w, "echo two"); press(w, "\u{1b}"); press(w, "\r"); try await until("two lines") { screen().contains("\none\ntwo\n") || screen().contains("one\ntwo") }
    }
}
