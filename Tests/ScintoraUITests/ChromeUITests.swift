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

    @Test func coldStartRoundTripAllChromeCombinationsAndTerminateFlush() throws {
        func makePlaces() throws -> Places {
            let root = URL(fileURLWithPath: "/tmp/sct-persist-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            return Places(root: root, label: "test")
        }

        // 1. All panes visible + default width
        do {
            let p = try makePlaces()
            defer { try? FileManager.default.removeItem(at: p.root) }
            let m1 = AppModel(places: p)
            m1.settings.general.theme = .dark
            m1.flushPendingSaves()

            let m2 = AppModel(places: p)
            #expect(m2.chrome.showsSidebar && m2.chrome.showsTopBar && !m2.chrome.isExpanded)
            #expect(m2.sidebarWidth == GeneralSettings.defaultSidebarWidth)
            #expect(m2.settings.general.theme == .dark)
            #expect(m2.menuTitle(for: .toggleSidebar) == "Hide Sessions Sidebar")
            #expect(m2.menuTitle(for: .toggleTopBar) == "Hide Top Bar")
            #expect(m2.menuTitle(for: .toggleExpand) == "Expand Terminal")
        }

        // 2. Top header bar hidden + Sessions sidebar visible
        do {
            let p = try makePlaces()
            defer { try? FileManager.default.removeItem(at: p.root) }
            let m1 = AppModel(places: p)
            m1.toggleTopBar()
            m1.flushPendingSaves()

            let m2 = AppModel(places: p)
            #expect(m2.chrome.showsSidebar && !m2.chrome.showsTopBar && !m2.chrome.isExpanded)
            #expect(m2.menuTitle(for: .toggleSidebar) == "Hide Sessions Sidebar")
            #expect(m2.menuTitle(for: .toggleTopBar) == "Show Top Bar")
            #expect(m2.menuTitle(for: .toggleExpand) == "Expand Terminal")
        }

        // 3. Sessions sidebar hidden + Top header bar visible
        do {
            let p = try makePlaces()
            defer { try? FileManager.default.removeItem(at: p.root) }
            let m1 = AppModel(places: p)
            m1.toggleSidebar()
            m1.flushPendingSaves()

            let m2 = AppModel(places: p)
            #expect(!m2.chrome.showsSidebar && m2.chrome.showsTopBar && !m2.chrome.isExpanded)
            #expect(m2.menuTitle(for: .toggleSidebar) == "Show Sessions Sidebar")
            #expect(m2.menuTitle(for: .toggleTopBar) == "Hide Top Bar")
        }

        // 4a. Expand Terminal active (both visible before expand) -> relaunch -> Restore Panes restores both
        do {
            let p = try makePlaces()
            defer { try? FileManager.default.removeItem(at: p.root) }
            let m1 = AppModel(places: p)
            m1.toggleExpandTerminal()
            m1.flushPendingSaves()

            let m2 = AppModel(places: p)
            #expect(m2.chrome.isExpanded && !m2.chrome.showsSidebar && !m2.chrome.showsTopBar)
            #expect(m2.menuTitle(for: .toggleExpand) == "Restore Panes")
            #expect(m2.menuTitle(for: .toggleSidebar) == "Show Sessions Sidebar")
            #expect(m2.menuTitle(for: .toggleTopBar) == "Show Top Bar")

            m2.toggleExpandTerminal()
            #expect(!m2.chrome.isExpanded && m2.chrome.showsSidebar && m2.chrome.showsTopBar)
            #expect(m2.menuTitle(for: .toggleExpand) == "Expand Terminal")
        }

        // 4b. Expand Terminal active (sidebar already hidden before expand) -> relaunch -> Restore Panes restores exact prior state
        do {
            let p = try makePlaces()
            defer { try? FileManager.default.removeItem(at: p.root) }
            let m1 = AppModel(places: p)
            m1.toggleSidebar()          // sidebar hidden, top bar visible
            m1.toggleExpandTerminal()   // both hidden, savedSidebar = false, savedTopBar = true
            m1.flushPendingSaves()

            let m2 = AppModel(places: p)
            #expect(m2.chrome.isExpanded && !m2.chrome.showsSidebar && !m2.chrome.showsTopBar)
            m2.toggleExpandTerminal()
            #expect(!m2.chrome.isExpanded && !m2.chrome.showsSidebar && m2.chrome.showsTopBar)
        }

        // 5 & 8. Custom dragged sidebar width (312 pt) + WindowFrame persist cleanly across immediate flush + relaunch
        do {
            let p = try makePlaces()
            defer { try? FileManager.default.removeItem(at: p.root) }
            let m1 = AppModel(places: p)
            m1.commitSidebarWidth(312)
            m1.recordWindowFrame(WindowFrame(x: 90, y: 60, width: 1500, height: 920))
            // Simulates rapid ⌘Q immediately after drag/resize without waiting for 250ms debounce.
            m1.flushPendingSaves()

            let m2 = AppModel(places: p)
            #expect(m2.sidebarWidth == 312)
            #expect(m2.settings.general.sidebarWidth == 312)
            #expect(m2.settings.general.windowFrame == WindowFrame(x: 90, y: 60, width: 1500, height: 920))
        }
    }
}
