import AppKit
import Testing
import ScintoraAI
@testable import ScintoraCore
import ScintoraNet
@testable import ScintoraHolder
@testable import ScintoraUI

@MainActor @Suite struct MacsTests {
    private func model(_ access: Access = .types, _ presence: MacState.Presence = .here) -> AppModel {
        let m = AppModel(places: Places(root: URL(fileURLWithPath: "/tmp/sctu-none"), label: "app.scintora.test"), macName: "Studio Mac", still: true, settings: ScintoraSettings()); m.net.macs = [MacState(id: "deskmacdeskmacde", name: "Desk Mac", access: .types, presence: presence)]; m.far["deskmacdeskmacde"] = access; m.book.addGroup(MacGroup(id: "deskmacdeskmacde", name: "Desk Mac")); return m
    }
    private func session(_ id: String, _ name: String = "x") -> SessionStatus { var s = SessionStatus(info: SessionInfo(id: id, name: name), state: .running); s.program = "zsh"; s.atPrompt = true; s.folder = "/tmp"; return s }
    private let desk = "deskmacdeskmacde"

    @Test func anotherMacsSessionCantTakeAPlaceHere() {
        let m = model(); m.status["same2"] = session("same2", "mine"); m.book.add("same2"); m.take([AppModel.far(session("same2", "theirs"), desk)], of: desk); #expect(m.status["same2"]?.info.name == "mine"); #expect(m.status[desk + "/same2"]?.info.name == "theirs")
        #expect(m.book.sessions(on: SessionBook.here) == ["same2"]); #expect(m.book.sessions(on: desk) == [desk + "/same2"]); let crossed = m.book.move(desk + "/same2", before: nil, to: SessionBook.here); #expect(!crossed); #expect(SessionBook.parts(desk + "/same2").id == "same2"); #expect(SessionBook.parts("same2").mac == nil); #expect(!SessionInfo.isID(desk + "/same2"))
    }
    @Test func theListFollowsTheOtherMac() {
        let m = model(); func far(_ x: [String]) -> [SessionStatus] { x.map { AppModel.far(session($0, "n-" + $0), desk) } }; m.take(far(["one1", "two2"]), of: desk); #expect(m.book.sessions(on: desk).count == 2); #expect(m.book.far?[desk + "/one1"]?.name == "n-one1")
        let g = m.book.newGroup(on: desk); m.book.move(desk + "/two2", before: nil, to: g); m.take(far(["two2", "new3"]), of: desk); #expect(m.book.groups.first { $0.id == g }?.sessions == [desk + "/two2"]); #expect(m.book.sessions(on: desk).count == 2); #expect(m.status[desk + "/one1"] == nil); #expect(m.book.far?[desk + "/one1"] == nil)
        var s = m.net; s.macs = []; m.hear(s); #expect(m.book.groups.map(\.id) == [SessionBook.here]); #expect(m.status.isEmpty); #expect(m.far.isEmpty)
    }
    @Test func aMacThatIsAwayShowsIt() {
        let m = model(.types, .away), id = desk + "/one1"; m.status[id] = AppModel.far(session("one1"), desk); #expect(m.reach(id) == .away); #expect(m.reach("mine") == .here); m.net.macs[0].presence = .coming; #expect(m.reach(id) == .coming); m.net.macs[0].presence = .here; #expect(m.reach(id) == .here); m.quiet = [desk]; #expect(m.isQuiet(id)); #expect(!m.isQuiet("mine"))
    }
    @Test func watchingShowsNoPromptBar() { let id = desk + "/one1"; for (a, shows) in [(Access.types, true), (.asks, true), (.watches, false)] { let m = model(a); m.status[id] = AppModel.far(session("one1"), desk); m.book.add(id, to: desk); #expect(m.showsPrompt(id) == shows); #expect(m.isQuiet(id) != shows) } }
    @Test func theLineOfTheOtherMacIsShownAndCheckedToo() {
        final class Desk: PromptDesk { var choices = AISettings(), index = CommandIndex(programs: ["ls", "rm"]), sent: [String] = [], drafts: [String] = []; func past(for id: String) -> [PastCommand] { [] }; func folder(of id: String) -> String { "/" }; func waiting(in id: String) -> String? { nil }; func submit(_ l: String, to id: String) { sent.append(l) }; func raw(_ s: String, to id: String) {}; func ask(_ t: String, from p: PromptModel) {}; func stopAsking(_ p: PromptModel) {}; func drafted(_ p: PromptModel) { drafts.append(p.text) } }
        let d = Desk(), p = PromptModel(id: "a", desk: d); p.atOnce = true; p.isReady = true; p.hear("ls /", 4, from: "Desk Mac"); #expect(p.text == "ls /"); #expect(p.typist == "Desk Mac"); #expect(d.drafts.isEmpty, "What was heard is not sent back"); #expect(p.items.isEmpty)
        p.edited("ls /t", caret: 5); #expect(p.typist == nil); #expect(d.drafts == ["ls /t"]); p.hear("rm -rf /tmp/x", 99, from: "Desk Mac"); #expect(p.caret == 13); #expect(p.isBlocked); p.press(.enter); #expect(d.sent.isEmpty); #expect(p.refused); p.press(.commandEnter); #expect(d.sent == ["rm -rf /tmp/x"]); #expect(d.drafts.last == ""); p.hear("", 0, from: "Desk Mac"); #expect(p.typist == nil)
    }
    @Test func filesOfThisMacAreNotSuggestedForAnother() { var s = Suggester(index: CommandIndex(programs: ["cat"]), folder: "/"); #expect(s.suggest("cat et", caret: 6, asked: true).contains { $0.kind == .folder || $0.kind == .file }); s.isElsewhere = true; #expect(!s.suggest("cat et", caret: 6, asked: true).contains { $0.kind == .folder || $0.kind == .file }) }
    @Test func settingsForMacsAreFoundAndKept() throws {
        for q in ["thunderbolt", "bonjour", "revoke", "encryption", "port", "awake"] { #expect(Place.find(q).contains { $0.section == .macs }, "\(q)") }
        var s = ScintoraSettings(); s.network.links = ["wifi", "ethernet", "thunderbolt"]; s.network.port = 50_000; #expect(ScintoraSettings.parse(try SettingsStore.data(s))?.settings.network == s.network); #expect(LinkOrder(s.network.links).kinds.first == .wifi)
        let old = try #require(ScintoraSettings.parse(Data("{\"schema\":2,\"network\":{\"links\":[\"ethernet\",\"wifi\",\"thunderbolt\"],\"reconnects\":true,\"staysAwake\":true,\"asksFirst\":true}}".utf8))).settings.network; #expect(old.links.first == "ethernet" && old.staysAwake && old.asksFirst && old.port == 47190 && old.discovers)
        let m = model(); #expect(m.words(.revoke(desk)).title.contains("Desk Mac"))
    }

    private struct Late: Error, CustomStringConvertible { let description: String }
    private func until(_ what: String, _ s: Double = 20, _ f: () -> Bool) async throws { let end = Date.now + s; while !f() { guard Date.now < end else { throw Late(description: "waited too long for: \(what)") }; try await Task.sleep(for: .milliseconds(30)) } }
    private func key(_ w: NSWindow, _ s: String, _ f: NSEvent.ModifierFlags = []) { let c: UInt16 = s == "\r" ? 36 : s == "\u{1b}" ? 53 : 0, e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: c)!; w.firstResponder?.keyDown(with: e) }
    /// Two whole apps on this machine, each with a window and a helper of its own: pairing, typing at once, one guard for both, a pause, and taking the access back.
    @Test func twoAppsOneSession() async throws {
        let bin = try #require(LivePrompt.helper), port = UInt16.random(in: 47_300...52_000); var all: [(AppModel, Places, NSWindow)] = []
        for (i, n) in ["Studio Mac", "Desk Mac"].enumerated() {
            let p = Places(root: URL(fileURLWithPath: "/tmp/sctu-\(UInt32.random(in: 0...9_999_999))"), label: "app.scintora.test.\(UInt32.random(in: 0...9_999_999))"); try p.prepare(); var s = ScintoraSettings(); s.general.shell = "/bin/zsh"; s.network.port = port + UInt16(i); s.network.discovers = false; try SettingsStore(folder: p.root).save(s)
            setenv("SCINTORA_MAC_NAME", n, 1); try Helper.spawn(["agent"], path: bin, places: p); unsetenv("SCINTORA_MAC_NAME"); try await until("helper") { (try? AgentClient(p).ask(.init(.hello))) != nil }; let m = AppModel(places: p, macName: n); m.begin(); let w = AppWindow.make(m); w.orderFrontRegardless(); all.append((m, p, w))
        }
        defer { for (_, p, w) in all { w.orderOut(nil); if let l = try? AgentClient(p).ask(.init(.list)).sessions { for s in l { _ = try? AgentClient(p).ask(.init(.remove, id: s.id)) } }; _ = try? AgentClient(p).ask(.init(.stop)); try? FileManager.default.removeItem(at: p.root) } }
        let (a, _, wa) = all[0], (b, pb, _) = all[1]; for m in [a, b] { try await until("ready") { m.book.chosen.map { m.prompt(for: $0).isReady } == true && !m.net.name.isEmpty } }
        a.openPairing(); b.openPairing(); try await until("sheets") { a.net.pairing != nil && b.net.pairing != nil && b.net.port == port + 1 }; a.pair("127.0.0.1:\(port + 1)"); try await until("digits") { a.net.pairing?.code.count == 6 && a.net.pairing?.code == b.net.pairing?.code }; a.confirm(.types); b.confirm(.types); try await until("paired") { a.net.pairing?.stage == .done && b.net.pairing?.stage == .done }; a.closePairing(); b.closePairing()
        let mine = b.book.chosen!, mac = b.net.id, id = mac + "/" + mine; try await until("its session in the list") { a.book.sessions(on: mac) == [id] && a.far[mac] == .types }; #expect(a.book.groups.map(\.name) == ["Studio Mac", "Desk Mac"]); a.show(mac); try await until("live") { a.feeds[id] != nil && a.prompt(for: id).isReady && wa.firstResponder is PromptEditor && a.book.chosen == id }
        func text(_ m: AppModel, _ id: String) -> String { m.feeds[id]?.use { $0.text(scrollback: true) } ?? "" }
        for c in "echo far-$((40+2)) # x" { key(wa, String(c)) }; key(wa, "\u{1b}"); try await until("the line over there") { b.prompt(for: mine).text == "echo far-$((40+2)) # x" }; #expect(b.prompt(for: mine).typist == "Studio Mac"); key(wa, "\r"); try await until("both screens") { text(a, id).contains("far-42") && text(b, mine).contains("far-42") }; try await until("line gone there") { b.prompt(for: mine).text.isEmpty }
        try await until("ready again") { a.prompt(for: id).isReady }; for c in "rm -rf /tmp/sctu-none" { key(wa, String(c)) }; key(wa, "\u{1b}"); key(wa, "\r"); #expect(a.prompt(for: id).refused); try await until("the warning there too") { b.prompt(for: mine).isBlocked }; #expect(!text(b, mine).contains("sctu-none")); key(wa, "\r", .command); try await until("run by ⌘Return") { text(b, mine).contains("sctu-none") }
        try await until("seen from there") { b.status[mine]?.viewers.contains { $0.mac == "Studio Mac" && $0.view } == true }; a.new(group: mac); try await until("new session there") { a.book.sessions(on: mac).count == 2 && b.status.count == 2 || a.problem != nil }; #expect(a.problem == nil); let second = a.book.chosen!; #expect(second.hasPrefix(mac + "/")); #expect(a.status[second]?.folder.isEmpty == false || a.status[second]?.state == .running); a.choose(id)
        // The other Mac falls silent and comes back. Nothing is typed there meanwhile, and the same session goes on.
        let pid = try AgentClient(pb).ask(.init(.hello)).pid, child = b.status[mine]!.childPID; kill(pid, SIGSTOP); try await until("noticed", 30) { a.quiet.contains(mac) && a.reach(id) != .here }; #expect(!a.prompt(for: id).isReady); a.raw("echo lost\r", to: id); try await Task.sleep(for: .milliseconds(200)); kill(pid, SIGCONT); try await until("back", 40) { a.reach(id) == .here && !a.quiet.contains(mac) && a.feeds[id] != nil && a.prompt(for: id).isReady }
        a.submit("echo again-$((1+1))", to: id); try await until("typing works again") { text(b, mine).contains("again-2") && text(a, id).contains("again-2") }; #expect(!text(b, mine).contains("lost")); #expect(b.status[mine]?.childPID == child); #expect(b.status[mine]?.restarts == 0)
        b.answer(.revoke(a.net.id)); try await until("gone at once", 3) { b.net.macs.isEmpty && a.reach(id) == .away }; #expect(b.book.groups.count == 1); try await until("told") { a.net.macs.first?.presence == .left }; b.submit("echo mine", to: mine); try await until("its own session goes on") { text(b, mine).contains("\nmine") }; #expect(!text(a, id).contains("\nmine"))
        a.answer(.revoke(mac)); try await until("nothing left") { a.book.groups.count == 1 && a.status.keys.allSatisfy { !$0.contains("/") } }
    }
}
