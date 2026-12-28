import Foundation
import ScintoraCore
import ScintoraEngine
import Testing

@Suite struct CommandBlocksEngineTests {
    @Test func osc133SemanticPromptDetectionAndCopyParts() throws {
        let eng = try GhosttyEngine(columns: 80, rows: 24, scrollback: 500, colors: Theme.dark.terminal)
        let seq = "\u{1b}]133;A\u{07}dev@mac ~/repo % \u{1b}]133;B\u{07}echo hello\r\n\u{1b}]133;C\u{07}hello\r\nworld\r\n\u{1b}]133;D;0\u{07}"
                + "\u{1b}]133;A\u{07}dev@mac ~/repo % \u{1b}]133;B\u{07}false\r\n\u{1b}]133;C\u{07}\u{1b}]133;D;1\u{07}"
                + "\u{1b}]133;A\u{07}dev@mac ~/repo % \u{1b}]133;B\u{07}"
        eng.write(Data(seq.utf8))
        #expect(eng.blocks.count >= 2)
        let first = eng.blocks[0]
        #expect(first.source == .semantic)
        #expect(first.isComplete)
        #expect(first.exitCode == 0)
        #expect(eng.blockText(first, part: .command).contains("echo hello"))
        let out = eng.blockText(first, part: .output)
        #expect(out.contains("hello") && out.contains("world"))
        let full = eng.blockText(first, part: .full)
        #expect(full.contains("echo hello") && full.contains("world"))

        let second = eng.blocks[1]
        #expect(second.exitCode == 1)

        // Hit-test and selectBlock
        let hit = eng.block(atViewportRow: first.promptStartRow)
        #expect(hit?.id == first.id)
        eng.selectBlock(first)
        #expect(eng.selectedText()?.contains("hello") == true)
    }

    @Test func heuristicFallbackForLegacyOrSSHShells() throws {
        let eng = try GhosttyEngine(columns: 80, rows: 24, scrollback: 500, colors: Theme.dark.terminal)
        let raw = "user@remote ~/app % git status\r\nOn branch main\r\nnothing to commit\r\nuser@remote ~/app % uname -m\r\narm64\r\nuser@remote ~/app % "
        eng.write(Data(raw.utf8))
        #expect(eng.blocks.count == 2)
        #expect(eng.blocks[0].source == .heuristic)
        #expect(eng.blocks[0].commandText == "git status")
        #expect(eng.blocks[0].isComplete)
        #expect(eng.blocks[1].commandText == "uname -m")
        #expect(eng.blocks[1].isComplete)
        #expect(eng.blockText(eng.blocks[0], part: .output).contains("On branch main"))
    }

    @Test func scrollbackTrimShiftsAndEvictsBlocks() throws {
        let eng = try GhosttyEngine(columns: 80, rows: 10, scrollback: 20, colors: Theme.dark.terminal)
        for i in 1...600 {
            let s = "\u{1b}]133;A\u{07}p % \u{1b}]133;B\u{07}cmd\(i)\r\n\u{1b}]133;C\u{07}out\(i)\r\n\u{1b}]133;D;0\u{07}"
            eng.write(Data(s.utf8))
        }
        let beforeLimit = eng.blocks
        #expect(!beforeLimit.isEmpty)
        #expect(beforeLimit.allSatisfy { $0.promptStartRow >= 0 && $0.endRow >= $0.promptStartRow })
        // Explicitly shrinking scrollback also shifts/evicts cleanly
        eng.limitScrollback(0)
        #expect(eng.blocks.allSatisfy { $0.promptStartRow >= 0 && $0.endRow >= $0.promptStartRow })
        #expect(eng.blocks.count <= beforeLimit.count)
    }

    @Test func guardRowsAndAltScreenSuppression() throws {
        let eng = try GhosttyEngine(columns: 80, rows: 10, scrollback: 100, colors: Theme.dark.terminal)
        for i in 1...30 { eng.write(Data("line \(i)\r\n".utf8)) }
        eng.scroll(.by(-5))
        var f = ScreenFrame(colors: Theme.dark.terminal)
        f.scrollOffset = 6.0
        _ = eng.update(&f)
        #expect(f.guardAbove != nil)
        #expect(f.guardBelow != nil)

        f.scrollOffset = 0
        _ = eng.update(&f)
        #expect(f.guardAbove == nil)
        #expect(f.guardBelow == nil)

        // Alternate screen hides blocks
        eng.write(Data("\u{1b}[?1049h".utf8))
        _ = eng.update(&f)
        #expect(f.onAlternateScreen)
        #expect(f.blocks.isEmpty)
    }
}
