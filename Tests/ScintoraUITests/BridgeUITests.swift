import Foundation
import Testing
import ScintoraBridge
import ScintoraCore
import ScintoraHolder
import ScintoraUI

@MainActor @Suite struct BridgeUITests {
    private func makeModel() -> AppModel {
        let m = AppModel(macName: "Studio Mac", still: true)
        var pub = SessionInfo(id: "pub1", name: "Project build")
        pub.folder = "/tmp"
        var priv = SessionInfo(id: "priv1", name: "Secret")
        priv.isPrivate = true
        m.status["pub1"] = SessionStatus(info: pub, state: .running)
        m.status["priv1"] = SessionStatus(info: priv, state: .running)
        m.book.add("pub1")
        m.book.add("priv1")
        m.choose("pub1")
        return m
    }

    @Test func statusHidesPrivateSessions() {
        let m = makeModel()
        let r = m.handle(bridgeRequest: .init(action: .status))
        #expect(r.ok)
        #expect(r.status?.contract == "bridge/v1")
        #expect(r.status?.sessions.map(\.id) == ["pub1"])
        #expect(r.status?.runningCount == 1)
    }

    @Test func draftPlacesCommandTriggersGuardrailAndNeverRuns() {
        let m = makeModel()
        let u = BridgeURL.url(for: .draft(command: "rm -rf ./build\n", session: "Project build", app: "Companion"))
        let r = m.handle(url: u)
        #expect(r.ok)
        #expect(r.sessionID == "pub1")
        let p = m.prompt(for: "pub1")
        #expect(p.text == "rm -rf ./build")
        #expect(p.fromApp == "Companion")
        #expect(p.isBlocked)
        #expect(!p.risks.isEmpty)
    }

    @Test func settingsURLOpensRequestedSection() {
        let m = makeModel()
        let r = m.handle(url: URL(string: "scintora://settings?section=advanced")!)
        #expect(r.ok)
        #expect(m.page == .settings)
        #expect(m.section == .advanced)
    }

    @Test func disabledBridgeRefusesLinksAndRequests() {
        let m = makeModel()
        m.settings.bridge.enabled = false
        let r1 = m.handle(url: URL(string: "scintora://open")!)
        let r2 = m.handle(bridgeRequest: .init(action: .status))
        #expect(!r1.ok)
        #expect(!r2.ok)
    }
}
