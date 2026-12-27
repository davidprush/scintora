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
        let d = try Desk(); defer { d.finish() }; let s = try d.open("clear", ["/bin/cat"]), m = try d.mirror(s.id); m.type("words\n"); try until("text") { m.all.contains("words") }; m.clear(); try until("clear") { !m.all.contains("words") }; m.resetDisplay(); m.type("later\n"); try until("later") { m.all.contains("later") }; #expect(m.status?.childPID == s.childPID)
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
    @Test func theLoginShellIsUsed() { let l = Launch(command: [], environment: ["SCINTORA_SUPPORT": "x"]); #expect(l.arguments == ["-" + (l.path as NSString).lastPathComponent]); #expect(l.environment["TERM"] == "xterm-256color"); #expect(l.environment["SCINTORA_SUPPORT"] == nil); #expect(l.environment["LANG"]?.hasSuffix("UTF-8") == true); #expect(Launch(command: ["it's"], environment: [:]).arguments.last == "exec 'it'\\''s'") }
}
private func run(_ p: String, _ input: Data) throws -> String { let t = Process(), i = Pipe(), o = Pipe(); t.executableURL = URL(fileURLWithPath: p); t.standardInput = i; t.standardOutput = o; try t.run(); try i.fileHandleForWriting.write(contentsOf: input); try i.fileHandleForWriting.close(); return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }
