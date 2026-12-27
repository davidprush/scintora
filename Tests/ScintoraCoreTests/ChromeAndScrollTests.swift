import Foundation
import Testing
@testable import ScintoraCore

@Suite("Sidebar, Chrome & High-Precision Scroll")
struct ChromeAndScrollTests {
    @Test func sidebarWidthClampingAndPersistence() throws {
        #expect(GeneralSettings.clampSidebarWidth(100) == GeneralSettings.minSidebarWidth)
        #expect(GeneralSettings.clampSidebarWidth(170) == 170)
        #expect(GeneralSettings.clampSidebarWidth(240) == 240)
        #expect(GeneralSettings.clampSidebarWidth(380) == 380)
        #expect(GeneralSettings.clampSidebarWidth(999) == GeneralSettings.maxSidebarWidth)
        #expect(GeneralSettings.clampSidebarWidth(.nan) == GeneralSettings.defaultSidebarWidth)
        #expect(GeneralSettings.clampSidebarWidth(.infinity) == GeneralSettings.defaultSidebarWidth)

        let dir = URL(fileURLWithPath: "/tmp/sct-sb-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SettingsStore(folder: dir)
        var s = ScintoraSettings()
        s.general.sidebarWidth = 315
        try store.save(s)
        let (loaded, outcome) = store.load()
        #expect(outcome == .read)
        #expect(loaded.general.sidebarWidth == 315)

        // Out-of-bounds value persisted on disk is clamped cleanly on load.
        s.general.sidebarWidth = 900
        try store.save(s)
        let (clamped, _) = store.load()
        #expect(clamped.general.sidebarWidth == GeneralSettings.maxSidebarWidth)
    }

    @Test func chromeStateExpandRestoreAndPartialExit() {
        var c = ChromeState()
        #expect(c.showsSidebar && c.showsTopBar && !c.isExpanded)

        // Hide sidebar, then expand: conceals both, then restores exact prior state (sidebar hidden, top bar visible).
        c.toggleSidebar()
        #expect(!c.showsSidebar && c.showsTopBar && !c.isExpanded)
        c.toggleExpand()
        #expect(!c.showsSidebar && !c.showsTopBar && c.isExpanded)
        c.toggleExpand()
        #expect(!c.showsSidebar && c.showsTopBar && !c.isExpanded)

        // From default, expand conceals both; manually revealing sidebar exits expanded cleanly while keeping top bar hidden.
        c = ChromeState()
        c.toggleExpand()
        #expect(!c.showsSidebar && !c.showsTopBar && c.isExpanded)
        c.toggleSidebar()
        #expect(c.showsSidebar && !c.showsTopBar && !c.isExpanded)

        // Same if user manually reveals top bar while expanded.
        c = ChromeState()
        c.toggleExpand()
        c.toggleTopBar()
        #expect(!c.showsSidebar && c.showsTopBar && !c.isExpanded)
    }

    @Test func shortcutsHaveZeroConflictsAcrossAllMenus() {
        var seen: [Shortcut: AppCommand] = [:]
        for cmd in AppCommand.allCases {
            let s = cmd.usual
            if s.isEmpty { continue }
            #expect(seen[s] == nil, "Duplicate shortcut \(s.sign) on \(cmd) and \(String(describing: seen[s]))")
            seen[s] = cmd
        }
        // Verify zero conflicts with standard macOS system menu shortcuts.
        let system: [Shortcut] = [
            Shortcut("f", [.command, .control]), // Enter Full Screen
            Shortcut("h", .command),             // Hide Scintora
            Shortcut("h", [.command, .option]),  // Hide Others
            Shortcut("q", .command),             // Quit
            Shortcut("z", .command),             // Undo
            Shortcut("z", [.command, .shift]),   // Redo
            Shortcut("x", .command),             // Cut
            Shortcut("m", .command),             // Minimize
        ] + (1...9).map { Shortcut("\($0)", .command) }
        for s in system {
            #expect(seen[s] == nil, "AppCommand \(String(describing: seen[s])) conflicts with system shortcut \(s.sign)")
        }
        #expect(AppCommand.toggleSidebar.usual == Shortcut("s", [.command, .option]))
        #expect(AppCommand.toggleTopBar.usual == Shortcut("t", [.command, .option]))
        #expect(AppCommand.toggleExpand.usual == Shortcut("e", [.command, .option]))
    }

    @Test func scrollAccumulatorPreciseDiscreteAndDirectionReversal() {
        var acc = ScrollAccumulator()
        // Trackpad sub-cell micro-deltas accumulate smoothly without dropping fractions.
        #expect(acc.consume(deltaY: 6, precise: true, cellHeight: 16) == 0)
        #expect(acc.consume(deltaY: 6, precise: true, cellHeight: 16) == 0)
        #expect(acc.consume(deltaY: 6, precise: true, cellHeight: 16) == 1) // 18/16 = 1.125 -> 1, rem 0.125

        // Direction reversal clears stale opposite-sign remainder immediately (no dead-zone lag).
        #expect(acc.consume(deltaY: -16, precise: true, cellHeight: 16) == -1)
        #expect(abs(acc.residual) < 0.0001)

        // Discrete mouse wheel small ticks still step cleanly at least 1 line.
        acc.reset()
        #expect(acc.consume(deltaY: 0.2, precise: false, cellHeight: 16) == 1)
        #expect(acc.consume(deltaY: -2.0, precise: false, cellHeight: 16) == -6)

        // Gesture-end reset zeroes residual.
        _ = acc.consume(deltaY: 8, precise: true, cellHeight: 16)
        #expect(acc.residual != 0)
        acc.reset()
        #expect(acc.residual == 0)
    }

    @Test func backwardCompatibleDecodeOfLegacySettingsJSON() throws {
        let dir = URL(fileURLWithPath: "/tmp/sct-compat-(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Simulate a 1.1.0 settings.json that lacks the new chrome and windowFrame keys.
        let legacyJSON = """
        {
          "schema": 2,
          "defaultProfile": "standard",
          "general": {
            "theme": "dark",
            "sidebarWidth": 288,
            "numberKeys": true,
            "dimPanes": true
          }
        }
        """
        let store = SettingsStore(folder: dir)
        try Data(legacyJSON.utf8).write(to: store.file)

        let (loaded, outcome) = store.load()
        #expect(outcome == .read)
        #expect(loaded.general.theme == .dark)
        #expect(loaded.general.sidebarWidth == 288)
        #expect(loaded.general.chrome == ChromeState(showsSidebar: true, showsTopBar: true))
        #expect(!loaded.general.chrome.isExpanded)
        #expect(loaded.general.windowFrame == nil)
    }

    @Test func chromeStateAndWindowFrameRoundTrip() throws {
        let dir = URL(fileURLWithPath: "/tmp/sct-wf-(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SettingsStore(folder: dir)
        var s = ScintoraSettings()
        var c = ChromeState()
        c.toggleSidebar()   // sidebar hidden, top bar visible
        c.toggleExpand()    // expanded; remembers savedSidebar = false, savedTopBar = true
        s.general.chrome = c
        s.general.windowFrame = WindowFrame(x: 120, y: 80, width: 1440, height: 900)
        try store.save(s)

        let (loaded, outcome) = store.load()
        #expect(outcome == .read)
        #expect(loaded.general.chrome.isExpanded)
        #expect(!loaded.general.chrome.showsSidebar)
        #expect(!loaded.general.chrome.showsTopBar)
        #expect(!loaded.general.chrome.savedSidebar)
        #expect(loaded.general.chrome.savedTopBar)
        #expect(loaded.general.windowFrame == WindowFrame(x: 120, y: 80, width: 1440, height: 900))
    }
}
