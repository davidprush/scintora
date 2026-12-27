// Drives the update gate. A build tool for scripts/gate; it is not part of the app.
import AppKit
import ScintoraCore
import ScintoraHolder

let places = Places.standard, args = Array(CommandLine.arguments.dropFirst())
func fail(_ s: String) -> Never { FileHandle.standardError.write(Data("gate: \(s)\n".utf8)); exit(1) }
func out<T: Encodable>(_ v: T) { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; print(String(decoding: try! e.encode(v), as: UTF8.self)) }
func mirror(_ id: String) throws -> SessionMirror {
    let m = try SessionMirror(id: id, places: places, app: "gate") { _ in }; for _ in 0..<500 { if m.use({ _ in true }) == true, m.status != nil { return m }; usleep(10_000) }; fail("no screen from \(id)")
}
do {
    switch args.first {
    case "agent": out(try AgentClient(places).ask(.init(.hello)))
    case "list": out(try AgentClient(places).ask(.init(.list)).sessions)
    case "open" where args.count >= 2: out(try AgentClient(places).ask(.init(.open, session: SessionInfo(name: args[1], command: Array(args.dropFirst(2))), size: GridSize(columns: 120, rows: 34))).sessions[0])
    case "type" where args.count == 3: let m = try mirror(args[1]); m.send(Data((args[2] + "\r").utf8)); usleep(1_500_000)
    case "status" where args.count == 2: out(try mirror(args[1]).status)
    case "text" where args.count == 2: print(try mirror(args[1]).use { $0.text(scrollback: true) } ?? "")
    case "screen" where args.count == 2: print(try mirror(args[1]).use { $0.text(scrollback: false) } ?? "")
    case "remove" where args.count == 2: out(try AgentClient(places).ask(.init(.remove, id: args[1])))
    case "quit": // as ⌘Q does it
        let a = NSRunningApplication.runningApplications(withBundleIdentifier: "app.scintora.Scintora"); a.forEach { $0.terminate() }
        for _ in 0..<100 where a.contains(where: { !$0.isTerminated }) { RunLoop.main.run(until: .now + 0.1) }; if a.contains(where: { !$0.isTerminated }) { fail("the app did not quit") }
    case "uninstall": Helper.remove(places)
    default: fail("agent | list | open name [command…] | type id text | status id | text id | screen id | remove id | quit | uninstall")
    }
} catch { fail("\(error)") }
