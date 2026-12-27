import Testing
import Foundation
import ScintoraCore
import ScintoraEngine
@testable import ScintoraHolder

/// Real helper processes in a folder of their own, with a login item name nobody uses.
private final class Desk: @unchecked Sendable {
    let places = Places(root: URL(fileURLWithPath: "/tmp/sct-\(SessionInfo.newID())", isDirectory: true), label: "app.scintora.test")
    static let helper = { () -> URL in // built next to the tests
        for a in CommandLine.arguments + [Bundle.main.bundlePath] { var u = URL(fileURLWithPath: a); while u.pathComponents.count > 1 { u.deleteLastPathComponent(); let h = u.appending(path: "scintora-holder"); if FileManager.default.isExecutableFile(atPath: h.path) { return h } } }
        fatalError("scintora-holder is not built")
    }()
    init() throws { try places.prepare(); try Helper.spawn(["agent"], path: Self.helper, places: places); try until("agent") { (try? AgentClient(places)) != nil } }
    func ask(_ a: AgentAsk) throws -> AgentAnswer { try AgentClient(places).ask(a) }
    func open(_ name: String, _ command: [String] = [], folder: String = "/tmp") throws -> SessionStatus { try ask(.init(.open, session: SessionInfo(name: name, command: command, folder: folder), size: GridSize(columns: 80, rows: 24))).sessions[0] }
    func mirror(_ id: String, app: String = "test", readsCopies: Bool = true) throws -> SessionMirror { let m = try SessionMirror(id: id, places: places, app: app, readsCopies: readsCopies) { _ in }; try until("screen") { m.use { _ in true } == true && m.status != nil }; return m }
    func finish() { for s in (try? ask(.init(.list)))?.sessions ?? [] { _ = try? ask(.init(.remove, id: s.id)) }; _ = try? ask(.init(.stop)); try? FileManager.default.removeItem(at: places.root) }
}
private func until(_ what: String, _ limit: TimeInterval = 15, _ f: () throws -> Bool) throws { let end = Date.now + limit; while .now < end { if try f() { return }; usleep(10_000) }; Issue.record("Waited too long for \(what)"); throw HolderError(what) }
private func alive(_ p: Int32) -> Bool { waitpid(p, nil, WNOHANG); return p > 0 && kill(p, 0) == 0 }
extension SessionMirror { fileprivate var all: String { use { $0.text(scrollback: true) } ?? "" }; fileprivate func type(_ s: String) { send(Data(s.utf8)) } }

@Suite(.serialized) struct HolderTests {
    @Test func theAppGoesAndTheProgramStays() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("keep", ["/bin/sh"]); var m: SessionMirror? = try d.mirror(s.id); m!.type("i=0; while [ $i -lt 300 ]; do echo mark-$i; i=$((i+1)); done; echo pid-$$\n")
        try until("output") { m!.all.contains("pid-\(s.childPID)") }; let before = m!.all; m!.close(); m = nil
        let again = try d.mirror(s.id); #expect(again.status?.childPID == s.childPID); #expect(again.status?.holderPID == s.holderPID); #expect(again.all == before); #expect(again.all.contains("mark-0\n")); #expect(alive(s.childPID))
    }
    @Test func theAgentGoesAndEverySessionStays() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("keep", ["/bin/cat"]); let a = try d.ask(.init(.hello)); kill(a.pid, SIGKILL); try until("agent gone") { !alive(a.pid) }; #expect(alive(s.childPID)); #expect(alive(s.holderPID))
        try Helper.spawn(["agent"], path: Desk.helper, places: d.places); try until("agent") { (try? AgentClient(d.places)) != nil }; let l = try d.ask(.init(.list)).sessions; #expect(l.map(\.childPID) == [s.childPID]); #expect(l[0].state == .running)
    }
    @Test func twoWindowsSeeTheSameThing() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("two", ["/bin/cat"]), a = try d.mirror(s.id), b = try d.mirror(s.id); a.type("from a\n"); b.type("from b\n"); try until("both") { a.all.contains("from b") && b.all.contains("from a") && a.position == b.position }; #expect(a.all == b.all)
        a.resize(GridSize(columns: 60, rows: 10)); try until("size") { b.use { $0.columns } == 60 && a.use { $0.rows } == 10 }; #expect(b.status?.viewers.count ?? 0 >= 2)
    }
    @Test func anAppThatCantReadTheCopyStillGetsTheScreen() throws { let d = try Desk(); defer { d.finish() }; let s = try d.open("old", ["/bin/cat"]), a = try d.mirror(s.id); a.type("hello there\n"); try until("text") { a.all.contains("hello there") }; let b = try d.mirror(s.id, readsCopies: false); #expect(b.all.contains("hello there")); #expect(b.use { $0.columns } == 80); a.type("more\n"); try until("more") { b.all.contains("more") } }
    @Test func jobControlSizeAndFolder() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("job", ["/bin/sh"], folder: "/usr/bin"), m = try d.mirror(s.id); m.type("pwd; stty size; tty; sleep 100\n"); try until("sleep") { m.status?.program == "sleep" }; #expect(m.all.contains("/usr/bin")); #expect(m.all.contains("24 80")); #expect(m.all.contains("/dev/ttys"))
        m.type("\u{3}"); try until("shell in front") { m.status?.program == "bash" }; #expect(m.status?.childPID == s.childPID); m.resize(GridSize(columns: 100, rows: 30)); try until("size") { m.use { $0.columns } == 100 }; m.type("stty size\n"); try until("size seen") { m.all.contains("30 100") }
    }
    @Test func restartOnlyWhenAskedAndTheTextStays() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("again", ["/bin/sh"]), m = try d.mirror(s.id); m.type("echo before-$((40+2))\n"); try until("text") { m.all.contains("before-42") }; m.restart()
        try until("new program") { let c = m.status?.childPID ?? 0; return c != 0 && c != s.childPID }; #expect(m.status?.holderPID == s.holderPID); #expect(m.status?.restarts == 1); #expect(m.all.contains("before-42")); #expect(m.all.contains("Restarted")); #expect(!alive(s.childPID))
    }
    @Test func anEndedProgramKeepsItsTextAndDeleteRemovesIt() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("end", ["/bin/sh", "-c", "echo last words; exit 7"]), m = try d.mirror(s.id); try until("end") { m.status?.state == .ended(7) }; #expect(m.all.contains("last words")); #expect(alive(s.holderPID))
        _ = try d.ask(.init(.remove, id: s.id)); try until("holder gone") { !alive(s.holderPID) }; #expect(try d.ask(.init(.list)).sessions.isEmpty); #expect(!FileManager.default.fileExists(atPath: d.places.socket(s.id).path))
    }
    @Test func clearAndResetDisplayEndNothing() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("clear", ["/bin/cat"]), m = try d.mirror(s.id); m.type("words\n"); try until("typed and answered") { m.all.components(separatedBy: "words").count == 3 }; m.clear(); try until("clear") { !m.all.contains("words") }; m.resetDisplay(); m.type("later\n"); try until("later") { m.all.contains("later") }; #expect(m.status?.childPID == s.childPID)
    }
    @Test func aFloodNeitherBlocksNorLosesTheEnd() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("flood", ["/bin/sh"]), slow = try d.mirror(s.id), m = try d.mirror(s.id); let gate = DispatchSemaphore(value: 0); Thread { slow.use { _ in gate.wait() } }.start()
        m.type("yes 'a long line to fill the pipe with something' | head -n 900000; echo the-$((1+1))-end\n"); try until("flood", 60) { m.use { $0.text(scrollback: false).contains("the-2-end") } == true }; gate.signal(); try until("slow window", 60) { slow.position == m.position && slow.use { $0.text(scrollback: false).contains("the-2-end") } == true }
        #expect(slow.use { $0.text(scrollback: false) } == m.use { $0.text(scrollback: false) })
    }
    @Test func aBigPasteArrivesWhole() throws { let d = try Desk(); defer { d.finish() }; let s = try d.open("paste", ["/bin/sh", "-c", "stty raw -echo; echo ready; head -c 300000 | shasum"]), m = try d.mirror(s.id); try until("ready") { m.all.contains("ready") }; let b = Data((0..<300_000).map { UInt8(97 + $0 % 26) }); m.send(b); let want = try run("/usr/bin/shasum", b); try until("sum") { m.all.contains(want.prefix(40)) } }
    @Test func onlyThisAccountCanReachIt() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("private", ["/bin/cat"]); func mode(_ p: String) throws -> Int { try (FileManager.default.attributesOfItem(atPath: p)[.posixPermissions] as! NSNumber).intValue & 0o777 }
        #expect(try mode(d.places.root.path) == 0o700); #expect(try mode(d.places.run.path) == 0o700); #expect(try mode(d.places.agentSocket.path) == 0o600); #expect(try mode(d.places.socket(s.id).path) == 0o600); #expect(try mode(d.places.record(s.id).path) == 0o600)
    }
    @Test func namesAndBadRequests() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.open("old name", ["/bin/cat"]), m = try d.mirror(s.id); _ = try d.ask(.init(.rename, id: s.id, name: "new name")); try until("name") { m.status?.info.name == "new name" }; #expect(throws: HolderError.self) { _ = try d.ask(.init(.rename, id: s.id, name: "  ")) }; #expect(throws: HolderError.self) { _ = try d.ask(.init(.open, session: SessionInfo(id: "../../x", name: "bad"))) }
        let fd = try Socket.connect(d.places.socket(s.id).path); var junk = [UInt8](repeating: 0xff, count: 64); write(fd, &junk, 64); close(fd); #expect(try d.ask(.init(.list)).sessions.count == 1) // junk harms nothing
    }
    /// What a restart does: every process goes, some gently and some not, and only the files stay.
    private func reboot(_ d: Desk, _ all: [SessionStatus], gently: Bool) throws {
        kill(try d.ask(.init(.hello)).pid, SIGKILL); for s in all { if gently { kill(s.holderPID, SIGTERM) } else { kill(s.holderPID, SIGKILL); kill(s.childPID, SIGKILL) } }; for s in all { try until("holder gone") { !alive(s.holderPID) }; try until("shell gone") { !alive(s.childPID) } }
        try? FileManager.default.removeItem(at: d.places.run); try d.places.prepare(); try Helper.spawn(["agent"], path: Desk.helper, places: d.places); try until("agent") { (try? AgentClient(d.places)) != nil }; _ = try d.ask(.init(.list)) // answers once everything is back
    }
    private func plain(_ name: String, _ change: (inout StartInfo) -> Void = { _ in }) -> SessionInfo { var s = StartInfo(); s.shell = "/bin/bash"; change(&s); return SessionInfo(name: name, folder: "/usr/bin", start: s) }
    @Test(arguments: [true, false]) func afterARestartEverythingIsBack(gently: Bool) throws {
        let d = try Desk(); defer { d.finish() }; var all: [SessionStatus] = []; let size = GridSize(columns: 100, rows: 30)
        for n in ["idle", "listed", "other"] { all.append(try d.ask(.init(.open, session: plain(n), size: size)).sessions[0]) }
        for (s, line) in zip(all, ["cd /usr/lib", "top", "sleep 987 | cat"]) { let m = try d.mirror(s.id); m.type("for i in 1 2 3; do echo mark-$i-\(s.info.name); done\n"); try until("text") { m.all.contains("mark-3-") }; m.type(line + "\n"); if s.info.name != "idle" { try until("program") { m.status?.program != "bash" } } }
        func kept(_ i: Int) -> Kept? { Kept.read(all[i].id, d.places) }; try until("saved", 25) { kept(0)?.folder == "/usr/lib" && kept(1)?.line == "top" && kept(2)?.line == "sleep 987 | cat" && (0..<3).allSatisfy { FileManager.default.fileExists(atPath: d.places.screen(all[$0].id).path) } }
        for i in 0..<3 { for u in [d.places.last(all[i].id), d.places.screen(all[i].id)] { #expect(try (FileManager.default.attributesOfItem(atPath: u.path)[.posixPermissions] as! NSNumber).intValue & 0o777 == 0o600) } }
        try reboot(d, all, gently: gently); let back = try d.ask(.init(.list)).sessions; #expect(Set(back.map(\.id)) == Set(all.map(\.id))); #expect(back.allSatisfy { $0.state == .running && $0.restored != nil })
        let m = try all.map { try d.mirror($0.id) }; for (i, s) in all.enumerated() { #expect(m[i].all.contains("mark-1-\(s.info.name)")); #expect(m[i].status?.info.name == s.info.name); #expect(m[i].status?.holderPID != s.holderPID); #expect(m[i].use { $0.columns } == 100) }
        try until("top again", 20) { m[1].status?.program == "top" }; #expect(m[1].use { $0.text(scrollback: false).contains("Processes:") } ?? false || m[1].status?.program == "top"); try until("waiting command", 20) { m[2].status?.placed == "sleep 987 | cat" }; usleep(500_000); #expect(m[2].status?.program == "bash"); #expect(m[2].all.contains("sleep 987 | cat"))
        m[0].type("pwd\n"); try until("folder") { m[0].all.contains("\n/usr/lib\n") }; m[2].type("\r"); try until("run when asked") { m[2].status?.program == "sleep" }; try until("no longer waiting") { m[2].status?.placed == nil }
    }
    @Test func whatWasWrittenJustBeforeARestartIsKept() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.ask(.init(.open, session: plain("last"))).sessions[0], m = try d.mirror(s.id); m.type("echo early-$((1+1))\n"); try until("saved", 25) { FileManager.default.fileExists(atPath: d.places.screen(s.id).path) && Kept.read(s.id, d.places) != nil }; sleep(1)
        m.type("echo late-$((40+2))\n"); try until("text") { m.all.contains("late-42") }; try reboot(d, [s], gently: true); let n = try d.mirror(s.id); #expect(n.all.contains("early-2")); #expect(n.all.contains("late-42"), "The helper has to write its text when macOS tells it to end")
    }
    @Test func itSaysWhenTheShellWaits() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.ask(.init(.open, session: plain("wait"))).sessions[0], m = try d.mirror(s.id); try until("shell waits") { m.status?.atPrompt == true }; m.type("sleep 100\n"); try until("program in front") { m.status?.atPrompt == false }; m.type("\u{3}"); try until("shell again") { m.status?.atPrompt == true }
    }
    /// zsh takes no terminal by itself, unlike bash. Without one there is no ⌃C and no job control.
    @Test(arguments: ["/bin/zsh", "/bin/bash", "/bin/sh"]) func everyShellOwnsItsTerminal(shell: String) throws {
        let d = try Desk(); defer { d.finish() }; var i = plain("tty"); i.start?.shell = shell; i.start?.environment = [EnvPair(name: "ZDOTDIR", value: "/var/empty")]; let s = try d.ask(.init(.open, session: i)).sessions[0], m = try d.mirror(s.id); try until("shell waits") { m.status?.atPrompt == true }
        m.type("ps -o tty= -p $$; sleep 100; echo after-$((1+1))\n"); try until("program in front") { m.status?.program == "sleep" }; #expect(m.status?.atPrompt == false); #expect(m.all.contains("ttys")); m.type("\u{3}"); try until("⌃C reaches the program") { m.status?.atPrompt == true }; m.type("sleep 50\n"); try until("sleep") { m.status?.program == "sleep" }; m.type("\u{1a}"); try until("⌃Z stops it") { m.status?.atPrompt == true }; m.type("jobs\n"); try until("job control") { m.all.lowercased().contains("stopped") || m.all.lowercased().contains("suspended") }
    }
    static let btop: String? = ["/opt/homebrew/bin/btop", "/usr/local/bin/btop"].first { FileManager.default.isExecutableFile(atPath: $0) }
    @Test(.enabled(if: btop != nil)) func btopFillsTheGridAndComesBack() throws {
        func edges(_ m: SessionMirror, _ g: GridSize) -> Bool { m.use { e in var f = ScreenFrame(colors: Theme.dark.terminal); e.update(&f); guard f.rows == g.rows, f.columns == g.columns, let last = f.lines.last?.cells, last.count == g.columns else { return false }; func drawn(_ c: FrameCell) -> Bool { c.scalar > 32 }; return drawn(last[0]) && drawn(last[g.columns - 1]) && drawn(f.lines[0].cells[0]) && drawn(f.lines[0].cells[g.columns - 1]) } ?? false }
        let d = try Desk(); defer { d.finish() }; let s = try d.ask(.init(.open, session: plain("m") { $0.environment = [EnvPair(name: "PATH", value: "\((Self.btop! as NSString).deletingLastPathComponent):/usr/bin:/bin")] }, size: GridSize(columns: 100, rows: 30))).sessions[0], m = try d.mirror(s.id)
        usleep(800_000); m.type("btop\n"); try until("btop fills 100 x 30") { edges(m, GridSize(columns: 100, rows: 30)) }; let big = GridSize(columns: 143, rows: 47); m.resize(big); try until("btop fills 143 x 47") { edges(m, big) }
        try until("saved", 25) { Kept.read(s.id, d.places)?.line == "btop" }; try reboot(d, [s], gently: true); let n = try d.mirror(s.id); try until("btop is back", 25) { n.status?.program == "btop" && edges(n, big) }
    }
    @Test func textOnlyPrivateAndNothingSaved() throws {
        let d = try Desk(); defer { d.finish() }; var set = ScintoraSettings(); set.recovery.choice = .textOnly; try SettingsStore(folder: d.places.root).save(set); var secret = plain("secret"); secret.isPrivate = true
        let a = try d.ask(.init(.open, session: plain("a"))).sessions[0], p = try d.ask(.init(.open, session: secret)).sessions[0]; for s in [a, p] { let m = try d.mirror(s.id); m.type("echo hold-$((1+1)); top\n"); try until("top") { m.status?.program == "top" } }
        try until("saved", 25) { Kept.read(a.id, d.places)?.line == "top" }; sleep(6); #expect(!FileManager.default.fileExists(atPath: d.places.last(p.id).path)); #expect(!FileManager.default.fileExists(atPath: d.places.screen(p.id).path))
        try reboot(d, [a, p], gently: true); let l = try d.ask(.init(.list)).sessions; #expect(l.map(\.id) == [a.id]); let m = try d.mirror(a.id); #expect(m.all.contains("hold-2")); sleep(3); #expect(m.status?.program == "bash"); #expect(m.status?.placed == nil)
    }
    @Test func aStartupCommandIsJudgedToo() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.ask(.init(.open, session: plain("cmd") { $0.line = "sleep 654"; $0.insideShell = false })).sessions[0]; try until("saved", 25) { Kept.read(s.id, d.places)?.line == "sleep 654" }; try reboot(d, [s], gently: false); let m = try d.mirror(s.id); try until("waits", 20) { m.status?.placed == "sleep 654" }; #expect(m.status?.program == "bash")
    }
    @Test func aProfileDecidesHowTheShellStartsAndEnds() throws {
        let d = try Desk(); defer { d.finish() }; let s = try d.ask(.init(.open, session: plain("p") { $0.environment = [EnvPair(name: "FLAVOR", value: "plum")]; $0.term = "vt100"; $0.onExit = .closeIfClean; $0.line = "echo started-$FLAVOR-$TERM" })).sessions[0], m = try d.mirror(s.id); try until("startup command") { m.all.contains("started-plum-vt100") }
        var i = s.info; i.start?.scrollback = 5; _ = try d.ask(.init(.change, session: i)); try until("change") { m.status?.info.start?.scrollback == 5 }; m.type("exit 0\n"); try until("closed") { !m.isAlive }; #expect(try d.ask(.init(.list)).sessions.isEmpty)
    }
    @Test func commandLinesAreReadBackAsTheyWere() { #expect(Front.quoted("a b") == "'a b'"); #expect(Front.quoted("it's") == "'it'\\''s'"); #expect(Front.quoted("-la") == "-la"); #expect(Front.quoted("") == "''"); #expect(Front.arguments(of: getpid())?.isEmpty == false) }
    @Test func theLoginShellIsUsed() { let l = Launch(command: [], environment: ["SCINTORA_SUPPORT": "x"]); #expect(l.arguments == ["-" + (l.path as NSString).lastPathComponent]); #expect(l.environment["TERM"] == "xterm-256color"); #expect(l.environment["SCINTORA_SUPPORT"] == nil); #expect(l.environment["LANG"]?.hasSuffix("UTF-8") == true); #expect(Launch(command: ["it's"], environment: [:]).arguments.last == "exec 'it'\\''s'") }
}
private func run(_ p: String, _ input: Data) throws -> String { let t = Process(), i = Pipe(), o = Pipe(); t.executableURL = URL(fileURLWithPath: p); t.standardInput = i; t.standardOutput = o; try t.run(); try i.fileHandleForWriting.write(contentsOf: input); try i.fileHandleForWriting.close(); return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }
