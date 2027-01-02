
import Foundation
import ScintoraCore
import ScintoraEngine
import Testing

@Suite struct BlockHardeningMatrixTests {
    private func make110LineReproStream() -> String {
        var s = "\u{1b}]133;A\u{07}dev@workstation ~ % \u{1b}]133;B\u{07}echo prior\r\n\u{1b}]133;C\u{07}prior_ok\r\n\u{1b}]133;D;0\u{07}"
        s += "\u{1b}]133;A\u{07}dev@workstation ~ % \u{1b}]133;B\u{07}(\r\n"
        s += "  set -u; d=$(mktemp -d)\r\n"
        s += "  cat > \"$d/install.zsh\" <<'EOF'\r\n"
        for i in 1...60 {
            s += "  : step \(String(format: "%02d", i)) preparing package manifest and verifying SHA-256 checksums across targets\r\n"
        }
        s += "  EOF\r\n"
        s += "  run_all() { local h; for h in node1 node2 node3; do echo \"$h\"; done; }\r\n"
        for i in 1...30 {
            s += "  : audit line \(String(format: "%02d", i)) checking target nodes\r\n"
        }
        s += "  printf 'Continue? [y/n] '; read -r ans </dev/tty\r\n"
        s += "  run_all; exit 1\r\n)\r\n"
        s += "\u{1b}]133;C\u{07}"
        s += "Continue? [y/n] y\r\n"
        s += "node1: installed AppA 2.1.0 build 4; SHA-256 verified.\r\n"
        s += "node2: installed AppA 2.1.0 build 4; SHA-256 verified.\r\n"
        s += "The application /Applications/AppA.app cannot be opened for an unexpected reason, error=Error Domain=TestDomain Code=5 \"Launch failed.\"\r\n"
        s += "UnderlyingError=Code=125 \"Domain does not support specified action\"\r\n"
        s += "node3: FAILED. Stopping.\r\n"
        s += "Successfully installed and relaunched on: node1 node2\r\n"
        s += "\u{1b}]133;D;1\u{07}\u{1b}]133;A\u{07}dev@workstation ~ % "
        return s
    }

    @Test func long110LinePasteHeredocSubshellReadNonZeroExitAndResizeReflow() throws {
        let eng = try GhosttyEngine(columns: 118, rows: 30, scrollback: 10_000, colors: Theme.dark.terminal)
        eng.write(Data(make110LineReproStream().utf8))
        #expect(eng.blocks.count == 3)
        let b2 = eng.blocks[1]
        #expect(b2.isComplete)
        #expect(b2.exitCode == 1)
        #expect(eng.blockText(b2, part: .command).contains("cat >"))
        #expect(eng.blockText(b2, part: .output).contains("node3: FAILED. Stopping."))
        #expect(eng.blockText(b2, part: .full).contains("Successfully installed"))

        // Narrow resize (118 -> 84 cols) wraps long lines; block MUST stay anchored to all its output rows!
        eng.resize(columns: 84, rows: 30, cellWidth: 8, cellHeight: 16)
        eng.scroll(.bottom)
        let afterNarrow = eng.blocks[1]
        #expect(afterNarrow.isSelectable)
        #expect(eng.blockText(afterNarrow, part: .output).contains("node3: FAILED. Stopping."))
        #expect(eng.blockText(afterNarrow, part: .output).contains("Successfully installed"))
        // Hit-test every visible row belonging to block 2
        var hitCount = 0
        for vr in 0..<eng.rows {
            if let hit = eng.block(atViewportRow: vr), hit.id == afterNarrow.id { hitCount += 1 }
        }
        #expect(hitCount >= 8)

        // Widen resize (84 -> 140 cols) unwraps lines; block MUST still stay anchored!
        eng.resize(columns: 140, rows: 34, cellWidth: 8, cellHeight: 16)
        eng.scroll(.bottom)
        let afterWide = eng.blocks[1]
        #expect(eng.blockText(afterWide, part: .output).contains("node3: FAILED. Stopping."))
        #expect(eng.blockText(afterWide, part: .output).contains("Successfully installed"))
    }

    @Test func unquotedHeredocAndPartialFinalLineWithoutNewline() throws {
        let eng = try GhosttyEngine(columns: 100, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        let seq = "\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}cat <<EOF\r\nhello $USER\r\nEOF\r\n\u{1b}]133;C\u{07}hello dev (no newline)\u{1b}]133;D;0\u{07}\r\n\u{1b}]133;A\u{07}dev@host ~ % "
        eng.write(Data(seq.utf8))
        #expect(eng.blocks.count >= 2)
        let b = eng.blocks[0]
        #expect(b.isComplete)
        #expect(eng.blockText(b, part: .output).contains("hello dev (no newline)"))
    }

    @Test func clearAndResetDisplayWipeStalePhantomBlocks() throws {
        let eng = try GhosttyEngine(columns: 80, rows: 24, scrollback: 5000, colors: Theme.dark.terminal)
        for i in 1...30 {
            eng.write(Data("\u{1b}]133;A\u{07}p % \u{1b}]133;B\u{07}cmd\(i)\r\n\u{1b}]133;C\u{07}out\(i)\r\n\u{1b}]133;D;0\u{07}".utf8))
        }
        #expect(eng.blocks.count == 30)

        // Clear (CSI H + CSI 2 J + CSI 3 J)
        eng.write(Data("\u{1b}[H\u{1b}[2J\u{1b}[3J".utf8))
        #expect(eng.blocks.isEmpty)

        // New command after clear works cleanly
        eng.write(Data("\u{1b}]133;A\u{07}p % \u{1b}]133;B\u{07}echo fresh\r\n\u{1b}]133;C\u{07}fresh\r\n\u{1b}]133;D;0\u{07}\u{1b}]133;A\u{07}p % ".utf8))
        #expect(eng.blocks.count == 2)
        #expect(eng.blockText(eng.blocks[0], part: .output).contains("fresh"))

        // Reset Display (ESC c)
        eng.write(Data("\u{1b}c\u{1b}]133;A\u{07}p % \u{1b}]133;B\u{07}echo post_ris\r\n\u{1b}]133;C\u{07}post_ris\r\n\u{1b}]133;D;0\u{07}".utf8))
        #expect(eng.blocks.count == 1)
        #expect(eng.blockText(eng.blocks[0], part: .output).contains("post_ris"))
    }

    @Test func ctrlCMidBlockAndOutputStartWithoutPromptStart() throws {
        let eng = try GhosttyEngine(columns: 80, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        // Normal block + Ctrl-C mid-block (exit 130)
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}sleep 60\r\n\u{1b}]133;C\u{07}working...\r\n^C\r\n\u{1b}]133;D;130\u{07}".utf8))
        #expect(eng.blocks.count == 1)
        #expect(eng.blocks[0].exitCode == 130)
        #expect(eng.blocks[0].isComplete)
        #expect(eng.blockText(eng.blocks[0], part: .output).contains("working..."))

        // Stray 133;C arriving when previous block is already complete must NOT corrupt block 0
        eng.write(Data("\u{1b}]133;C\u{07}remote output\r\n\u{1b}]133;D;0\u{07}".utf8))
        #expect(eng.blocks.count == 2)
        #expect(eng.blocks[0].exitCode == 130)
        #expect(eng.blockText(eng.blocks[1], part: .output).contains("remote output"))
    }

    @Test func fullScreenAltScreenAndReturnPreservesBlocks() throws {
        let eng = try GhosttyEngine(columns: 80, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}echo before_vim\r\n\u{1b}]133;C\u{07}before_vim\r\n\u{1b}]133;D;0\u{07}".utf8))
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}vim file.txt\r\n\u{1b}]133;C\u{07}".utf8))
        // Enter alternate screen
        eng.write(Data("\u{1b}[?1049hVIM FULLSCREEN\r\n".utf8))
        #expect(eng.onAlternateScreen)
        #expect(eng.block(atViewportRow: 0) == nil)
        // Leave alternate screen
        eng.write(Data("\u{1b}[?1049l\u{1b}]133;D;0\u{07}\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}echo after_vim\r\n\u{1b}]133;C\u{07}after_vim\r\n\u{1b}]133;D;0\u{07}".utf8))
        #expect(!eng.onAlternateScreen)
        #expect(eng.blocks.count == 3)
        #expect(eng.blockText(eng.blocks[0], part: .output).contains("before_vim"))
        #expect(eng.blockText(eng.blocks[2], part: .output).contains("after_vim"))
    }

    @Test func streamingHugeOutputAndP10kTwoLineHeuristicPrompt() throws {
        let eng = try GhosttyEngine(columns: 100, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}seq 1 500\r\n\u{1b}]133;C\u{07}".utf8))
        for i in 1...500 {
            eng.write(Data("stream line \(i)\r\n".utf8))
        }
        eng.write(Data("\u{1b}]133;D;0\u{07}\u{1b}]133;A\u{07}dev@host ~ % ".utf8))
        #expect(eng.blocks.count == 2)
        let out = eng.blockText(eng.blocks[0], part: .output)
        #expect(out.contains("stream line 1") && out.contains("stream line 500"))

        // P10k bare ❯ prompt detection
        let parsed = GhosttyEngine.parseHeuristicPrompt("❯ git status -sb")
        #expect(parsed?.command == "git status -sb")
    }

    @Test func snapshotRestoreBackAfterRestartPreservesBlocksAndNewBlocksWork() throws {
        let eng1 = try GhosttyEngine(columns: 100, rows: 24, scrollback: 5000, colors: Theme.dark.terminal)
        eng1.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}echo before_restart\r\n\u{1b}]133;C\u{07}before_restart\r\n\u{1b}]133;D;0\u{07}".utf8))
        let snap = try eng1.snapshot()
        let saved = eng1.blocks

        let eng2 = try GhosttyEngine(snapshot: snap, scrollback: 5000, colors: Theme.dark.terminal)
        eng2.restoreBlocks(saved)
        eng2.write(Data("\r\n── Back after a restart ──\r\n".utf8))
        eng2.write(Data(make110LineReproStream().utf8))
        #expect(eng2.blocks.count == 4)
        #expect(eng2.blockText(eng2.blocks[0], part: .output).contains("before_restart"))
        #expect(eng2.blockText(eng2.blocks[2], part: .output).contains("node3: FAILED. Stopping."))
    }

    @Test func sshWithoutTWithTNestedAndFailedSSHDoNotBreakBlocks() throws {
        let eng = try GhosttyEngine(columns: 100, rows: 24, scrollback: 5000, colors: Theme.dark.terminal)
        // 1. ssh without -t (non-interactive remote command)
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}ssh remote1 uname -s\r\n\u{1b}]133;C\u{07}Darwin\r\n\u{1b}]133;D;0\u{07}".utf8))
        // 2. ssh -t with sudo password prompt and remote shell without OSC 133
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}ssh -t remote1 sudo -S id\r\n\u{1b}]133;C\u{07}Password:\r\nuid=0(root)\r\nConnection to remote1 closed.\r\n\u{1b}]133;D;0\u{07}".utf8))
        // 3. failed ssh (host key verification / timeout, exit 255)
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}ssh -o ConnectTimeout=1 unreachable.example\r\n\u{1b}]133;C\u{07}ssh: connect to host unreachable.example port 22: Operation timed out\r\n\u{1b}]133;D;255\u{07}".utf8))
        // 4. local command afterwards works cleanly
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}echo back_local\r\n\u{1b}]133;C\u{07}back_local\r\n\u{1b}]133;D;0\u{07}\u{1b}]133;A\u{07}dev@host ~ % ".utf8))

        #expect(eng.blocks.count == 5)
        #expect(eng.blockText(eng.blocks[0], part: .output) == "Darwin")
        #expect(eng.blockText(eng.blocks[1], part: .output).contains("Connection to remote1 closed."))
        #expect(eng.blocks[2].exitCode == 255)
        #expect(eng.blockText(eng.blocks[2], part: .output).contains("Operation timed out"))
        #expect(eng.blockText(eng.blocks[3], part: .output) == "back_local")
    }

    @Test func chunkedOneByteOSC133AndSplitClearResetPreserveBlocks() throws {
        let eng = try GhosttyEngine(columns: 100, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        let stream = "\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}echo chunked_ok\r\n\u{1b}]133;C\u{07}chunked_ok\r\n\u{1b}]133;D;0\u{07}"
        for byte in stream.utf8 {
            eng.write(Data([byte]))
        }
        #expect(eng.blocks.count == 1)
        #expect(eng.blocks[0].isSelectable)
        #expect(eng.blocks[0].exitCode == 0)
        #expect(eng.blockText(eng.blocks[0], part: .output).contains("chunked_ok"))

        // Split CSI 2 J and CSI 3 J across separate PTY reads
        eng.write(Data("\u{1b}[H\u{1b}[2J".utf8))
        eng.write(Data("\u{1b}[3J".utf8))
        #expect(eng.blocks.isEmpty)

        // New block followed by ESC c split across two reads
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}echo post_clear\r\n\u{1b}]133;C\u{07}post_clear\r\n\u{1b}]133;D;0\u{07}".utf8))
        #expect(eng.blocks.count == 1)
        eng.write(Data([0x1b]))
        eng.write(Data([0x63]))
        #expect(eng.blocks.isEmpty)
    }

    @Test func scrollbackLimitTrimmingPreservesVisibleClippedBlockOutputWithoutResize() throws {
        let eng = try GhosttyEngine(columns: 60, rows: 20, scrollback: 40, colors: Theme.dark.terminal)
        // Write a long block whose prompt will scroll off the top of scrollback while its output stays visible.
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}run_long_job\r\n\u{1b}]133;C\u{07}".utf8))
        for i in 1...70 {
            eng.write(Data("line_\(i)_with_extra_text_that_wraps_across_two_rows_on_60_cols_xyz\r\n".utf8))
        }
        eng.write(Data("FINAL_VISIBLE_MARKER\r\n\u{1b}]133;D;1\u{07}\u{1b}]133;A\u{07}dev@host ~ % ".utf8))
        eng.scroll(.bottom)

        var frame = ScreenFrame(colors: Theme.dark.terminal)
        _ = eng.update(&frame)
        var markerRow: Int?
        for r in 0..<frame.rows {
            let line = frame.lines[r].cells.map { $0.scalar == 0 ? " " : String(UnicodeScalar($0.scalar) ?? " ") }.joined()
            if line.contains("FINAL_VISIBLE_MARKER") { markerRow = r; break }
        }
        let row = try #require(markerRow)
        let blk = try #require(eng.block(atViewportRow: row))
        #expect(blk.isSelectable)
        #expect(eng.blockText(blk, part: .output).contains("FINAL_VISIBLE_MARKER"))
    }

    @Test func prematureRemoteOSC133DStillKeepsSubsequentLocalOutputSelectable() throws {
        let eng = try GhosttyEngine(columns: 100, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        // Local block starts, remote ssh emits a premature OSC 133;D;0 mid-block, then local output continues before local OSC 133;D;1.
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}( ssh remote true; echo AFTER_REMOTE_STDERR; exit 1 )\r\n\u{1b}]133;C\u{07}remote_ok\r\n\u{1b}]133;D;0\u{07}".utf8))
        eng.write(Data("AFTER_REMOTE_STDERR\r\n".utf8))
        eng.scroll(.bottom)

        var frame = ScreenFrame(colors: Theme.dark.terminal)
        _ = eng.update(&frame)
        var afterRow: Int?
        for r in 0..<frame.rows {
            let line = frame.lines[r].cells.map { $0.scalar == 0 ? " " : String(UnicodeScalar($0.scalar) ?? " ") }.joined()
            if line.contains("AFTER_REMOTE_STDERR") { afterRow = r; break }
        }
        let row = try #require(afterRow)
        let blk = try #require(eng.block(atViewportRow: row))
        #expect(blk.isSelectable)
        #expect(eng.blockText(blk, part: .output).contains("AFTER_REMOTE_STDERR"))
    }

    @Test func restoreBlocksReanchorsWhenMirrorScrollbackIsSmaller() throws {
        let eng = try GhosttyEngine(columns: 80, rows: 20, scrollback: 30, colors: Theme.dark.terminal)
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}echo hi\r\n\u{1b}]133;C\u{07}hi\r\n\u{1b}]133;D;0\u{07}".utf8))
        // Simulate a mirror receiving stale/untrimmed block indices larger than its own scrollback+rows.
        let shifted = [CommandBlock(id: 1, promptStartRow: 200, commandStartRow: 200, outputStartRow: 201, endRow: 205, exitCode: 0, commandText: "echo hi", isComplete: true, source: .semantic)]
        eng.restoreBlocks(shifted)
        let blk = try #require(eng.block(atViewportRow: 1))
        #expect(blk.isSelectable)
        #expect(eng.blockText(blk, part: .output).contains("hi"))
    }

    private func seedBlock(_ eng: GhosttyEngine) {
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}echo keep\r\n\u{1b}]133;C\u{07}keep_out\r\n\u{1b}]133;D;0\u{07}".utf8))
    }

    @Test func clearSplitAtEveryByteBoundaryDropsPreviousBlocks() throws {
        let clear = Array("\u{1b}[H\u{1b}[2J\u{1b}[3J".utf8)
        #expect(clear.count == 11)
        for split in 1..<clear.count {
            let eng = try GhosttyEngine(columns: 80, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
            seedBlock(eng)
            #expect(eng.blocks.count == 1)
            eng.write(Data(clear[..<split]))
            eng.write(Data(clear[split...]))
            #expect(eng.blocks.isEmpty, "single split \(split) left \(eng.blocks.count) blocks")
        }
        for first in 1..<clear.count {
            for second in (first + 1)..<clear.count {
                let eng = try GhosttyEngine(columns: 80, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
                seedBlock(eng)
                eng.write(Data(clear[..<first]))
                eng.write(Data(clear[first..<second]))
                eng.write(Data(clear[second...]))
                #expect(eng.blocks.isEmpty, "double split \(first),\(second) left \(eng.blocks.count) blocks")
            }
        }
        let oneByte = try GhosttyEngine(columns: 80, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        seedBlock(oneByte)
        for b in clear { oneByte.write(Data([b])) }
        #expect(oneByte.blocks.isEmpty)
    }

    @Test func loneClearScreenOrScrollbackDoesNotDropBlocksAndOtherCSIDoesNotArmClear() throws {
        let screenOnly = try GhosttyEngine(columns: 80, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        seedBlock(screenOnly)
        screenOnly.write(Data("\u{1b}[2J".utf8))
        #expect(!screenOnly.blocks.isEmpty)

        let scrollOnly = try GhosttyEngine(columns: 80, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        seedBlock(scrollOnly)
        scrollOnly.write(Data("\u{1b}[3J".utf8))
        #expect(!scrollOnly.blocks.isEmpty)

        let other = try GhosttyEngine(columns: 80, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        seedBlock(other)
        // CSI 2 K, SGR, and cursor moves must not arm a later CSI 3 J.
        other.write(Data("\u{1b}[2K\u{1b}[32m\u{1b}[1;1H".utf8))
        other.write(Data("\u{1b}[3J".utf8))
        #expect(!other.blocks.isEmpty)

        let interleaved = try GhosttyEngine(columns: 80, rows: 24, scrollback: 2000, colors: Theme.dark.terminal)
        seedBlock(interleaved)
        let mixed = Array("\u{1b}[2Jok\u{1b}[3J".utf8)
        interleaved.write(Data(mixed[..<3]))
        interleaved.write(Data(mixed[3...]))
        #expect(interleaved.blocks.isEmpty)
    }

    @Test func blockWhosePromptsAllScrolledOffKeepsItsMenu() throws {
        let eng = try GhosttyEngine(columns: 40, rows: 8, scrollback: 12, colors: Theme.dark.terminal)
        eng.write(Data("\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}run_long_job\r\n\u{1b}]133;C\u{07}".utf8))
        for i in 1...80 {
            eng.write(Data("visible_output_\(i)\r\n".utf8))
        }
        eng.write(Data("TAIL_MARKER_NO_PROMPT\r\n".utf8))
        eng.resize(columns: 36, rows: 8, cellWidth: 8, cellHeight: 16)
        eng.scroll(.bottom)
        var frame = ScreenFrame(colors: Theme.dark.terminal)
        _ = eng.update(&frame)
        var markerRow: Int?
        for r in 0..<frame.rows {
            let line = frame.lines[r].cells.map { $0.scalar == 0 ? " " : String(UnicodeScalar($0.scalar) ?? " ") }.joined()
            if line.contains("TAIL_MARKER_NO_PROMPT") || line.contains("visible_output_") { markerRow = r; break }
        }
        let row = try #require(markerRow)
        let blk = try #require(eng.block(atViewportRow: row))
        #expect(blk.isSelectable)
    }
}
