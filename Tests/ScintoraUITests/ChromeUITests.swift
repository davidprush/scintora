import Foundation
import Testing
@testable import ScintoraCore
@testable import ScintoraHolder
@testable import ScintoraUI

@Suite("Chrome Controls, Dynamic View Menu & Display Equality")
@MainActor
struct ChromeUITests {
    @Test func sidebarResizeCommitAndDoubleClickReset() {
        let m = AppModel(still: true)
        #expect(m.sidebarWidth == GeneralSettings.defaultSidebarWidth)

        m.previewSidebarWidth(320)
        #expect(m.sidebarWidth == 320)
        #expect(m.settings.general.sidebarWidth == GeneralSettings.defaultSidebarWidth) // preview does not mutate settings mid-drag

        m.commitSidebarWidth(320)
        #expect(m.liveSidebarWidth == nil)
        #expect(m.settings.general.sidebarWidth == 320)
        #expect(m.sidebarWidth == 320)

        m.commitSidebarWidth(50) // clamped to min 170
        #expect(m.sidebarWidth == GeneralSettings.minSidebarWidth)

        m.commitSidebarWidth(600) // clamped to max 380
        #expect(m.sidebarWidth == GeneralSettings.maxSidebarWidth)

        m.resetSidebarWidth()
        #expect(m.sidebarWidth == GeneralSettings.defaultSidebarWidth)
        #expect(m.settings.general.sidebarWidth == GeneralSettings.defaultSidebarWidth)
    }

    @Test func viewMenuDynamicTitlesAndCommands() {
        let m = AppModel(still: true)
        #expect(m.menuTitle(for: .toggleSidebar) == "Hide Sessions Sidebar")
        #expect(m.menuTitle(for: .toggleTopBar) == "Hide Top Bar")
        #expect(m.menuTitle(for: .toggleExpand) == "Expand Terminal")

        m.run(.toggleSidebar)
        #expect(!m.chrome.showsSidebar)
        #expect(m.menuTitle(for: .toggleSidebar) == "Show Sessions Sidebar")

        m.run(.toggleTopBar)
        #expect(!m.chrome.showsTopBar)
        #expect(m.menuTitle(for: .toggleTopBar) == "Show Top Bar")

        m.run(.toggleSidebar)
        m.run(.toggleTopBar)
        #expect(m.chrome.showsSidebar && m.chrome.showsTopBar)

        m.run(.toggleExpand)
        #expect(m.chrome.isExpanded && !m.chrome.showsSidebar && !m.chrome.showsTopBar)
        #expect(m.menuTitle(for: .toggleExpand) == "Restore Panes")
        #expect(m.menuTitle(for: .toggleSidebar) == "Show Sessions Sidebar")
        #expect(m.menuTitle(for: .toggleTopBar) == "Show Top Bar")

        m.run(.toggleExpand)
        #expect(!m.chrome.isExpanded && m.chrome.showsSidebar && m.chrome.showsTopBar)
        #expect(m.menuTitle(for: .toggleExpand) == "Expand Terminal")
    }

    @Test func sessionStatusSameDisplayIgnoresWrittenByteChurn() {
        let info = SessionInfo(name: "Shell", command: [], folder: "/tmp", profile: "standard")
        var a = SessionStatus(info: info, state: .running)
        a.program = "zsh"
        a.written = 1024
        var b = a
        b.written = 9_999_999
        #expect(a != b)
        #expect(a.sameDisplay(as: b))

        b.program = "btop"
        #expect(!a.sameDisplay(as: b))
    }
}
