import Foundation
import Testing
import ScintoraBridge
import ScintoraCore

@Suite struct BridgeURLTests {
    @Test func parsesAndBuildsAllFourActions() throws {
        let open = try BridgeURL.parse(URL(string: "scintora://open?session=Project%20build")!)
        #expect(open == .open(session: "Project build"))
        #expect(try BridgeURL.parse(BridgeURL.url(for: open)) == open)

        let bareOpen = try BridgeURL.parse(URL(string: "scintora://open")!)
        #expect(bareOpen == .open(session: nil))

        let newSess = try BridgeURL.parse(URL(string: "scintora://new?folder=/tmp&profile=Standard&mac=Desk%20Mac")!)
        #expect(newSess == .new(folder: "/tmp", profile: "Standard", mac: "Desk Mac"))
        #expect(try BridgeURL.parse(BridgeURL.url(for: newSess)) == newSess)

        let draft = try BridgeURL.parse(URL(string: "scintora://draft?command=git%20status%0D%0A&session=abc&app=Companion")!)
        #expect(draft == .draft(command: "git status", session: "abc", app: "Companion"))
        #expect(try BridgeURL.parse(BridgeURL.url(for: draft)) == draft)

        let settings = try BridgeURL.parse(URL(string: "scintora://settings?section=advanced")!)
        #expect(settings == .settings(section: "advanced"))
        #expect(try BridgeURL.parse(BridgeURL.url(for: settings)) == settings)
    }

    @Test func refusesAutoRunActionsAndInvalidSchemes() {
        for bad in ["scintora://run?command=ls", "scintora://exec?command=ls", "scintora://execute?command=ls", "scintora://type?command=ls", "https://open", "scintora://draft?command=%20%0A"] {
            #expect(throws: BridgeError.self) {
                _ = try BridgeURL.parse(URL(string: bad)!)
            }
        }
    }

    @Test func validatesProtocolAndRefusesForbiddenJSONActions() throws {
        let forbidden = Data(#"{"version":1,"action":"run","command":"rm -rf /tmp/x"}"#.utf8)
        #expect(throws: BridgeError.self) { _ = try BridgeRequest.decode(forbidden) }

        var disabled = BridgeSettings()
        disabled.enabled = false
        #expect(throws: BridgeError.self) { _ = try BridgeRequest(action: .status).validate(settings: disabled) }

        var noDrafts = BridgeSettings()
        noDrafts.allowsDrafts = false
        #expect(throws: BridgeError.self) {
            _ = try BridgeRequest(action: .draft, command: "echo hi").validate(settings: noDrafts)
        }

        let cleaned = try BridgeRequest(action: .draft, command: "git diff\r\n\n").validate(settings: BridgeSettings())
        #expect(cleaned.command == "git diff")

        let wrongVersion = BridgeRequest(version: 99, action: .status)
        #expect(throws: BridgeError.self) { _ = try wrongVersion.validate(settings: BridgeSettings()) }
    }

    @Test func privateUnixSocketRoundTrip() throws {
        let dir = URL(fileURLWithPath: "/tmp/sct-bridge-\(SessionInfo.newID())", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let sock = dir.appending(path: BridgeContract.socketName).path

        let server = BridgeServer(path: sock) { req in
            switch req.action {
            case .status:
                let s = BridgeSession(id: "s1", name: "Build", state: "running", program: "zsh", folder: "/tmp", title: "Build")
                return .success(status: BridgeStatus(version: ScintoraVersion.number, runningCount: 1, sessions: [s]))
            case .draft:
                return .success("Placed in prompt bar.", sessionID: "s1")
            default:
                return .success("ok")
            }
        }
        try server.start()
        defer { server.stop() }

        let attrs = try FileManager.default.attributesOfItem(atPath: sock)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect((perms & 0o777) == 0o600)

        let st = try BridgeClient.status(at: sock)
        #expect(st.contract == "bridge/v1")
        #expect(st.version == ScintoraVersion.number)
        #expect(st.runningCount == 1)
        #expect(st.sessions.map(\.name) == ["Build"])

        let reply = try BridgeClient.send(.init(action: .draft, command: "swift test", app: "TestApp"), to: sock)
        #expect(reply.ok)
        #expect(reply.sessionID == "s1")
    }
}
