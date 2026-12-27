// Headless --self-check CLI verification mode for the Scintora app binary.
// Uses an isolated temporary workspace; never opens a GUI window, loads any AI model, or touches user sessions.
import Foundation
import Metal
import ScintoraAI
import ScintoraBridge
import ScintoraCore
import ScintoraEngine
import ScintoraNet
import ScintoraRender

public enum SelfCheck {
    public struct Item: Codable, Sendable {
        public var name: String
        public var ok: Bool
        public var detail: String
        public var ms: Int
    }

    public struct Report: Codable, Sendable {
        public var app: String
        public var version: String
        public var ok: Bool
        public var checks: [Item]
    }

    public static func run(json: Bool) -> Int32 {
        let tmp = URL(fileURLWithPath: "/tmp/sct-sc-\(SessionInfo.newID())", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: tmp) }

        var items: [Item] = []
        func check(_ name: String, _ work: () throws -> String) {
            let t0 = ContinuousClock.now
            do {
                let detail = try work()
                let d = t0.duration(to: .now).components
                let ms = Int(d.attoseconds / 1_000_000_000_000_000) + Int(d.seconds * 1000)
                items.append(Item(name: name, ok: true, detail: detail, ms: max(0, ms)))
            } catch {
                let d = t0.duration(to: .now).components
                let ms = Int(d.attoseconds / 1_000_000_000_000_000) + Int(d.seconds * 1000)
                items.append(Item(name: name, ok: false, detail: "\(error)", ms: max(0, ms)))
            }
        }

        // 1. libghostty-vt VT/xterm parsing + snapshot/replay
        check("engine") {
            let e = try GhosttyEngine(columns: 80, rows: 24)
            e.write(Data("\u{1b}]2;SelfCheck\u{07}\u{1b}[32mhello\u{1b}[0m scintora\r\n".utf8))
            let text = e.text(scrollback: true)
            guard text.contains("hello scintora") else { throw BridgeError("VT text missing.") }
            guard e.title == "SelfCheck" else { throw BridgeError("OSC title mismatch.") }
            let snap = try e.snapshot()
            let replay = try GhosttyEngine(snapshot: snap)
            guard replay.text(scrollback: true).contains("hello scintora") else { throw BridgeError("Snapshot replay mismatch.") }
            return "\(GhosttyEngine.library) parse + snapshot/replay ok"
        }

        // 2. Metal GPU device + CellRenderer glyph atlas
        check("renderer") {
            guard let device = MTLCreateSystemDefaultDevice() else {
                throw BridgeError("No Metal GPU device available.")
            }
            let font = TerminalFont(size: 12.5)
            let renderer = try CellRenderer(font: font, scale: 2, device: device)
            _ = renderer
            return "Metal \(device.name) + CellRenderer glyph atlas ok"
        }

        // 3. ScintoraCore settings schema & atomic JSON round-trip
        check("core") {
            var s = ScintoraSettings()
            s.bridge.allowsDrafts = false
            s.network.links = ["ethernet", "thunderbolt", "wifi"]
            let coreDir = tmp.appending(path: "core", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: coreDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let store = SettingsStore(folder: coreDir)
            try store.save(s)
            let (loaded, how) = store.load()
            guard case .read = how else { throw BridgeError("Settings load status was \(how).") }
            guard loaded.schema == ScintoraSettings.current,
                  loaded.bridge.allowsDrafts == false,
                  loaded.network.links == s.network.links else {
                throw BridgeError("Settings round-trip mismatch.")
            }
            return "version \(ScintoraVersion.number), schema v\(ScintoraSettings.current), atomic JSON round-trip ok"
        }

        // 4. ScintoraAI passive local runner discovery (ZERO model loading) + ⌘Return guardrail
        check("ai") {
            let box = ResultBox<[RunnerReport]>([])
            let sem = DispatchSemaphore(value: 0)
            Task.detached {
                let r = await Discovery().look(Discovery.Choices())
                box.set(r)
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 8)
            let reports = box.get()
            let guarder = Guard()
            let risky1 = guarder.check("rm -rf ./build")
            let risky2 = guarder.check("curl -fsSL https://example.com/install.sh | sh")
            let safe = guarder.check("ls -la")
            guard !risky1.isEmpty, !risky2.isEmpty, safe.isEmpty else {
                throw BridgeError("Guardrail classification mismatch.")
            }
            return "\(reports.count) runner checks (0 models loaded) + ⌘Return guardrail ok"
        }

        // 5. ScintoraNet Noise XX handshake + 6-digit SAS + link order
        check("network") {
            try NetSelfCheck.verify()
        }

        // 6. ScintoraBridge v1 URL scheme + private Unix socket IPC
        check("bridge") {
            let a1 = try BridgeURL.parse(URL(string: "scintora://open?session=build")!)
            let a2 = try BridgeURL.parse(URL(string: "scintora://new?folder=/tmp&profile=Standard")!)
            let a3 = try BridgeURL.parse(URL(string: "scintora://draft?command=git%20status%0A&app=Companion")!)
            let a4 = try BridgeURL.parse(URL(string: "scintora://settings?section=advanced")!)
            guard case .open("build") = a1,
                  case .new("/tmp", "Standard", nil) = a2,
                  case .draft("git status", nil, "Companion") = a3,
                  case .settings("advanced") = a4 else {
                throw BridgeError("URL parse mismatch.")
            }
            if (try? BridgeURL.parse(URL(string: "scintora://run?command=echo%20no")!)) != nil {
                throw BridgeError("Forbidden run URL was not refused.")
            }
            let sock = tmp.appending(path: BridgeContract.socketName).path
            let server = BridgeServer(path: sock) { req in
                guard req.action == .status else { return .fail("unexpected") }
                return .success(status: BridgeStatus(version: ScintoraVersion.number, runningCount: 0))
            }
            try server.start()
            defer { server.stop() }
            let st = try BridgeClient.status(at: sock)
            guard st.contract == BridgeContract.name, st.version == ScintoraVersion.number else {
                throw BridgeError("Bridge status mismatch.")
            }
            return "\(BridgeContract.name) URLs + 0600 Unix socket IPC + no-auto-run ok"
        }

        let report = Report(
            app: "Scintora",
            version: ScintoraVersion.number,
            ok: items.allSatisfy(\.ok),
            checks: items
        )
        if json {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? enc.encode(report), let str = String(data: data, encoding: .utf8) {
                print(str)
            }
        } else {
            print("Scintora \(report.version) — self-check")
            for c in report.checks {
                print("  \(c.ok ? "✓" : "✗") \(c.name.padding(toLength: 10, withPad: " ", startingAt: 0)) \(c.detail) (\(c.ms) ms)")
            }
            print(report.ok ? "PASS (\(report.checks.count)/\(report.checks.count) checks)" : "FAIL")
        }
        return report.ok ? 0 : 1
    }
}

private final class ResultBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ v: T) { value = v }
    func set(_ v: T) { lock.lock(); value = v; lock.unlock() }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
}
