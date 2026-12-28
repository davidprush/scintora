import Foundation
import ScintoraCore
import ScintoraEngine
@testable import ScintoraHolder
import Testing

@Suite(.serialized) struct BlockPersistenceAndShellHookTests {
    static let helper: URL = {
        for a in CommandLine.arguments + [Bundle.main.bundlePath] {
            var u = URL(fileURLWithPath: a)
            while u.pathComponents.count > 1 {
                u.deleteLastPathComponent()
                let h = u.appending(path: "scintora-holder")
                if FileManager.default.isExecutableFile(atPath: h.path) { return h }
            }
        }
        fatalError("scintora-holder is not built")
    }()

    @Test func shellIntegrationOptInAndOptOut() {
        let zshDir = ShellIntegration.ensureZsh()
        #expect(zshDir != nil)
        #expect(FileManager.default.fileExists(atPath: (zshDir ?? "") + "/.zshrc"))
        let bashRc = ShellIntegration.ensureBash()
        #expect(bashRc != nil)
        #expect(FileManager.default.fileExists(atPath: bashRc ?? ""))

        var start = StartInfo()
        start.shell = "/bin/zsh"
        let onSpec = Launch(command: [], start: start, environment: [:])
        #expect(onSpec.environment["ZDOTDIR"] == zshDir)

        start.shellIntegration = false
        let offSpec = Launch(command: [], start: start, environment: [:])
        #expect(offSpec.environment["ZDOTDIR"] != zshDir)

        start.shellIntegration = true
        let envOff = Launch(command: [], start: start, environment: ["SCINTORA_NO_SHELL_INTEGRATION": "1"])
        #expect(envOff.environment["ZDOTDIR"] != zshDir)
    }

    @Test func blocksSurviveHolderReconnectAndMirrorNonBlockingTryUse() throws {
        let root = URL(fileURLWithPath: "/tmp/sct-blk-\(SessionInfo.newID())", isDirectory: true)
        let places = Places(root: root, label: "app.scintora.test")
        try places.prepare()
        try Helper.spawn(["agent"], path: Self.helper, places: places)
        defer {
            if let c = try? AgentClient(places) {
                for s in (try? c.ask(.init(.list)))?.sessions ?? [] { _ = try? c.ask(.init(.remove, id: s.id)) }
                _ = try? c.ask(.init(.stop))
            }
            try? FileManager.default.removeItem(at: root)
        }
        for _ in 0..<50 { if (try? AgentClient(places)) != nil { break }; Thread.sleep(forTimeInterval: 0.05) }
        let client = try AgentClient(places)
        let cmd = ["/bin/sh", "-c", "printf '\\033]133;A\\007p %% \\033]133;B\\007echo hi\\r\\n\\033]133;C\\007hi\\r\\n\\033]133;D;0\\007\\033]133;A\\007p %% '; sleep 5"]
        let status = try client.ask(.init(.open, session: SessionInfo(name: "Blocks", command: cmd, folder: "/tmp"), size: GridSize(columns: 80, rows: 24))).sessions[0]
        Thread.sleep(forTimeInterval: 0.4)

        let mirror = try SessionMirror(id: status.id, places: places, app: "test", colors: Theme.dark.terminal) { _ in }
        defer { mirror.close() }
        var blocks: [CommandBlock] = []
        for _ in 0..<60 {
            if let b = mirror.tryUse({ $0.blocks }), !b.isEmpty { blocks = b; break }
            Thread.sleep(forTimeInterval: 0.05)
        }
        #expect(!blocks.isEmpty)
        #expect(blocks[0].source == .semantic)
        #expect(blocks[0].exitCode == 0)
        #expect(mirror.cachedInputModes != nil)
    }
}
