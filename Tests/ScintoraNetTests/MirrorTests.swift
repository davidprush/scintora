import Foundation
import ScintoraCore
import ScintoraNet
import Testing
@testable import ScintoraHolder

/// Two helpers with sessions of their own. The first set runs here with cables that can be pulled, and the second as real processes on this machine's own network.
private let program = { () -> URL in // built next to the tests
    for a in CommandLine.arguments + [Bundle.main.bundlePath] { var u = URL(fileURLWithPath: a); while u.pathComponents.count > 1 { u.deleteLastPathComponent(); let h = u.appending(path: "scintora-holder"); if FileManager.default.isExecutableFile(atPath: h.path) { return h } } }
    fatalError("scintora-holder is not built")
}()
private final class Side: @unchecked Sendable {
    let places: Places, state = Held(NetState()), client: Held<NetClient?> = Held(nil)
    private var agent: Agent?
    init(_ n: String, _ c: Cables) throws { places = Places(root: URL(fileURLWithPath: "/tmp/sct-\(SessionInfo.newID())", isDirectory: true), label: "app.scintora.test"); agent = try Agent(places: places, launchd: false, name: n, wiring: TestWiring(n, c), helper: program) {}; try watch() }
    init(_ n: String, port: UInt16) throws {
        places = Places(root: URL(fileURLWithPath: "/tmp/sct-\(SessionInfo.newID())", isDirectory: true), label: "app.scintora.test"); try places.prepare(); var s = ScintoraSettings(); s.network.port = port; s.network.discovers = false; try SettingsStore(folder: places.root).save(s)
        setenv("SCINTORA_MAC_NAME", n, 1); defer { unsetenv("SCINTORA_MAC_NAME") }; try Helper.spawn(["agent"], path: program, places: places); try until("agent") { (try? AgentClient(self.places)) != nil }; try watch()
    }
    func watch() throws { let s = state; let c = try NetClient(places, onState: { n in s.change { $0 = n } }, onClose: {}); client.change { $0 = c }; try until("state") { s.value.name != "" } }
    func net(_ a: NetAsk) { client.value!.send(a) }
    func ask(_ a: AgentAsk, on mac: String? = nil) throws -> AgentAnswer { try AgentClient(places, on: mac).ask(a) }
    func open(_ name: String, _ command: [String] = []) throws -> SessionStatus { try ask(.init(.open, session: SessionInfo(name: name, command: command, folder: "/tmp"), size: GridSize(columns: 80, rows: 24))).sessions[0] }
    func mirror(_ id: String, on mac: String? = nil, _ hear: @escaping @Sendable (SessionMirror.Event) -> Void = { _ in }) throws -> SessionMirror { let m = try SessionMirror(id: id, on: mac, places: places, app: "test", onEvent: hear); try until("screen") { m.use { _ in true } == true && m.status != nil }; return m }
    var other: MacState { state.value.macs[0] }
    func finish() { for s in (try? ask(.init(.list)))?.sessions ?? [] { _ = try? ask(.init(.remove, id: s.id)) }; client.change { $0 = nil }; _ = try? ask(.init(.stop)); usleep(200_000); agent = nil; try? FileManager.default.removeItem(at: places.root) }
}
private func pair(_ a: Side, _ b: Side, _ first: Access = .types, _ second: Access = .types, address: String? = nil) throws {
    a.net(.init(.openPairing)); b.net(.init(.openPairing)); try until("sheets") { a.state.value.pairing != nil && b.state.value.pairing != nil && b.state.value.port > 0 }
    if address == nil { try until("found") { a.state.value.nearby.contains { $0.id == b.state.value.id && $0.isOpen } } }; a.net(.init(.pair, address: address ?? b.state.value.id)); try until("digits") { a.state.value.pairing?.code.isEmpty == false && a.state.value.pairing?.code == b.state.value.pairing?.code }
    a.net(.init(.confirm, access: first)); b.net(.init(.confirm, access: second)); try until("paired") { a.state.value.pairing?.stage == .done && b.state.value.pairing?.stage == .done }; a.net(.init(.closePairing)); b.net(.init(.closePairing)); try until("connected") { a.other.presence == .here && b.other.presence == .here }
}
extension SessionMirror { fileprivate var all: String { use { $0.text(scrollback: true) } ?? "" }; fileprivate func type(_ s: String) { send(Data(s.utf8)) } }

@Suite(.serialized) struct MirrorTests {
    /// The gate of this release: a session streams numbered lines to a window on another Mac while its cables are taken away one by one.
    @Test func theCablesGoAndTheSessionStays() throws {
        let c = Cables(), a = try Side("Studio Mac", c), b = try Side("Desk Mac", c); defer { a.finish(); b.finish() }; try pair(a, b); let mac = b.state.value.id
        func carries(_ k: LinkKind) throws { try until("\(k.title)") { a.other.carrying?.kind == k && b.other.carrying?.kind == k } }; try carries(.thunderbolt)
        let s = try b.open("ticks", ["/bin/sh"]), closed = Held(0), near = try a.mirror(s.id, on: mac) { if case .closed = $0 { closed.change { $0 += 1 } } }, home = try b.mirror(s.id)
        near.type("PS1=; stty -echo; i=1; while [ $i -le 200 ]; do echo tick-$i; i=$((i+1)); sleep 0.02; done; while read x; do echo got-$x; done\n")
        try until("tick 30") { near.all.contains("tick-30\n") }; c.set(.thunderbolt, .cut); try carries(.ethernet); near.type("one-from-studio\n"); home.type("one-from-desk\n")
        try until("tick 90") { near.all.contains("tick-90\n") }; c.set(.ethernet, .silent); near.type("two-from-studio\n"); home.type("two-from-desk\n"); try carries(.wifi)
        try until("tick 200") { near.all.contains("tick-200\n") && home.all.contains("tick-200\n") }
        try until("typing during the changes") { let t = near.all; return ["one", "two"].allSatisfy { t.contains("got-\($0)-from-studio") && t.contains("got-\($0)-from-desk") } }
        near.type("three-from-studio\n"); home.type("three-from-desk\n"); try until("typing over Wi-Fi") { near.all.contains("got-three-from-studio") && near.all.contains("got-three-from-desk") }
        c.set(.thunderbolt, .on); c.set(.ethernet, .on); try carries(.thunderbolt); near.type("back-from-studio\n"); try until("typing after the way back") { near.all.contains("got-back-from-studio") && home.all.contains("got-back-from-studio") }
        let lines = near.all.split(separator: "\n").filter { $0.hasPrefix("tick-") }.map(String.init); #expect(lines == (1...200).map { "tick-\($0)" }) // each one once and in order
        #expect(near.position == home.position); #expect(near.all == home.all); #expect(closed.value == 0); #expect(near.status?.childPID == s.childPID); #expect(near.status?.restarts == 0); #expect(near.isAlive)
        #expect(a.state.value.log.contains { $0.words.hasPrefix("Thunderbolt stopped. Ethernet took over") }); #expect(a.state.value.log.contains { $0.words.hasPrefix("Ethernet stopped. Wi-Fi took over") }); #expect(!String(decoding: c.seen, as: UTF8.self).contains("tick-")); near.close(); home.close()
    }
    @Test func bothMacsShowTheSameSession() throws {
        let c = Cables(), a = try Side("Studio Mac", c), b = try Side("Desk Mac", c); defer { a.finish(); b.finish() }; try pair(a, b); let mac = b.state.value.id, s = try b.open("two"), near = try a.mirror(s.id, on: mac), heard = Held<Draft?>(nil), home = try b.mirror(s.id) { if case .draft(let d) = $0 { heard.change { $0 = d } } }
        try until("prompt") { near.status?.atPrompt == true && near.use { $0.mode(.bracketedPaste) } == true }; near.resize(GridSize(columns: 70, rows: 20)); try until("size") { home.use { $0.columns } == 70 }; near.type("cd /private/var && printf '\\033]2;from afar\\007'\n")
        try until("title and folder") { near.status?.folder == "/private/var" && home.status?.folder == "/private/var" && near.status?.title == home.status?.title }; func cursor(_ m: SessionMirror) -> FrameCursor? { m.use { e in var f = ScreenFrame(colors: Theme.dark.terminal); e.update(&f); return f.cursor } ?? nil }; #expect(cursor(near) != nil); #expect(cursor(near) == cursor(home))
        try until("viewers") { home.status?.viewers.contains { $0.mac == "Studio Mac" && $0.view } == true }
        // The line in the prompt bar goes along letter by letter, and to a window that opens later.
        near.draft(Draft("ls -l", caret: 5)); try until("draft") { heard.value == Draft("ls -l", caret: 5, mac: "Studio Mac") }; let late = Held<Draft?>(nil), third = try b.mirror(s.id) { if case .draft(let d) = $0 { late.change { $0 = d } } }; try until("late draft") { late.value?.text == "ls -l" }; near.draft(Draft("", caret: 0)); try until("sent") { heard.value?.text == "" }
        // Whoever types decides the size.
        home.resize(GridSize(columns: 120, rows: 30)); usleep(150_000); #expect(near.use { $0.columns } == 70); usleep(1_500_000); home.type(" "); try until("size of the other") { near.use { $0.columns } == 120 }
        for m in [near, home, third] { m.close() }
    }
    @Test func sessionsCanBeMadeAndEndedFromAfar() throws {
        let c = Cables(), a = try Side("Studio Mac", c), b = try Side("Desk Mac", c); defer { a.finish(); b.finish() }; try pair(a, b); let mac = b.state.value.id; var start = StartInfo(); start.shell = "/not/there"
        let s = try a.ask(.init(.open, session: SessionInfo(name: "far", folder: "", start: start), size: GridSize(columns: 90, rows: 25)), on: mac).sessions[0]; #expect(s.state == .running); #expect(try b.ask(.init(.list)).sessions.map(\.id) == [s.id]); #expect(try a.ask(.init(.list)).sessions.isEmpty)
        _ = try a.ask(.init(.rename, id: s.id, name: "renamed"), on: mac); try until("name") { try a.ask(.init(.list), on: mac).sessions.first?.info.name == "renamed" }; #expect(try a.ask(.init(.list), on: mac).access == .types); #expect(throws: (any Error).self) { try a.ask(.init(.stop), on: mac) }
        let secret = try b.ask(.init(.open, session: SessionInfo(name: "secret", command: ["/bin/cat"], folder: "/tmp", isPrivate: true))).sessions[0]; #expect(try a.ask(.init(.list), on: mac).sessions.map(\.id) == [s.id]); #expect(throws: (any Error).self) { try a.ask(.init(.remove, id: secret.id), on: mac) }
        let m = try SessionMirror(id: secret.id, on: mac, places: a.places, app: "test") { _ in }; try until("refused") { !m.isAlive }; #expect(m.status == nil)
        _ = try a.ask(.init(.remove, id: s.id), on: mac); #expect(try b.ask(.init(.list)).sessions.map(\.id) == [secret.id])
    }
    @Test func watchingAskingAndRemoving() throws {
        let c = Cables(), a = try Side("Studio Mac", c), b = try Side("Desk Mac", c); defer { a.finish(); b.finish() }; try pair(a, b, .types, .asks); let mac = b.state.value.id, me = a.state.value.id, s = try b.open("cat", ["/bin/cat"]), closed = Held(false), near = try a.mirror(s.id, on: mac) { if case .closed = $0 { closed.change { $0 = true } } }
        near.type("first\n"); try until("asked") { b.other.wantsToType }; usleep(200_000); #expect(!near.all.contains("first")); #expect(throws: (any Error).self) { try a.ask(.init(.open, session: SessionInfo(name: "x")), on: mac) }
        b.net(.init(.access, mac: me, access: .types)); try until("what waited") { near.all.contains("first\nfirst") }; try until("answered") { !b.other.wantsToType && b.other.access == .types } // asked only this once
        b.net(.init(.access, mac: me, access: .watches)); try until("watching") { b.other.access == .watches }; near.type("no\n"); near.end(); near.clear(); near.resize(GridSize(columns: 50, rows: 10)); let home = try b.mirror(s.id); home.type("mine\n"); try until("still live") { near.all.contains("mine\nmine") }; #expect(!near.all.contains("no\n")); #expect(home.use { $0.columns } == 80); #expect(near.status?.state == .running)
        b.net(.init(.revoke, mac: me)); let at = Date.now; try until("cut off") { closed.value && !near.isAlive }; #expect(Date.now.timeIntervalSince(at) < 1); home.type("later\n"); try until("home goes on") { home.all.contains("later\nlater") }; #expect(!near.all.contains("later"))
        try until("told") { a.other.presence == .left }; #expect(throws: (any Error).self) { try a.ask(.init(.list), on: mac) }; a.net(.init(.connect, mac: mac)); usleep(1_000_000); #expect(a.other.presence != .here); #expect(b.state.value.macs.isEmpty); home.close()
    }
    /// The helper as it ships, with real network connections, on this machine only.
    @Test func realHelpersOverARealNetwork() throws {
        let port = UInt16.random(in: 40_000...46_000), a = try Side("Studio Mac", port: port), b = try Side("Desk Mac", port: port + 1); defer { a.finish(); b.finish() }; try pair(a, b, address: "127.0.0.1:\(port + 1)"); let mac = b.state.value.id
        #expect(b.state.value.port == port + 1); #expect(a.other.name == "Desk Mac"); let s = try b.open("real", ["/bin/sh"]), near = try a.mirror(s.id, on: mac); near.type("i=0; while [ $i -lt 20000 ]; do echo line-$i; i=$((i+1)); done; echo pid-$$\n"); try until("a flood", 30) { near.all.contains("pid-\(s.childPID)") }; let home = try b.mirror(s.id); try until("same") { near.position == home.position }; #expect(near.all == home.all); #expect(near.status?.restarts == 0)
        let p = try b.ask(.init(.hello)).pid; kill(p, SIGKILL); try until("gone") { (try? AgentClient(b.places)) == nil }; setenv("SCINTORA_MAC_NAME", "Desk Mac", 1); try Helper.spawn(["agent"], path: program, places: b.places); unsetenv("SCINTORA_MAC_NAME"); try until("agent again") { (try? AgentClient(b.places)) != nil }; try b.watch()
        try until("the old stream ended", 30) { !near.isAlive }; try until("connected again", 30) { a.other.presence == .here && b.state.value.macs.first?.presence == .here }; let again = try a.mirror(s.id, on: mac); #expect(again.status?.childPID == s.childPID); #expect(again.all == home.all); again.close(); home.close()
        for x in ["identity", "macs.json"] { #expect((try FileManager.default.attributesOfItem(atPath: a.places.network.appending(path: x).path)[.posixPermissions] as? Int) == 0o600) }
    }
}
