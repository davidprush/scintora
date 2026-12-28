import Foundation
import ScintoraCore
import Testing

@Suite struct SmoothScrollAndBlocksCoreTests {
    @Test func trackpadSubPixelContinuousTargets() {
        var acc = ScrollAccumulator()
        let ch = 18.0
        // Small trackpad delta (3.5 pt up) -> fractionalOffset wraps into [0, 18) and steps 1 row up
        let r1 = acc.addTrackpad(deltaY: 3.5, cellHeight: ch)
        #expect(r1 == -1)
        #expect(abs(acc.fractionalOffset - 14.5) < 0.001)
        // Next 3.5 pt up -> stays on same row, smooth sub-pixel shift to 11.0
        let r2 = acc.addTrackpad(deltaY: 3.5, cellHeight: ch)
        #expect(r2 == 0)
        #expect(abs(acc.fractionalOffset - 11.0) < 0.001)
        // Scroll back down 7.0 pt -> returns cleanly to 0 fractional offset and +1 row
        let r3 = acc.addTrackpad(deltaY: -7.0, cellHeight: ch)
        #expect(r3 == 1)
        #expect(abs(acc.fractionalOffset - 0.0) < 0.001)
    }

    @Test func mouseWheelSmoothEasingAndReduceMotionSnap() {
        var acc = ScrollAccumulator()
        let ch = 18.0
        let imm = acc.addWheel(deltaY: 1.0, cellHeight: ch, reduceMotion: false, now: 10.0)
        #expect(imm == 0)
        #expect(acc.isAnimating)
        // Mid-ease at 60 ms -> fractional sub-pixel movement in progress
        var totalRows = 0
        for step in 1...12 {
            let t = 10.0 + Double(step) * 0.010
            totalRows += acc.tick(now: t, cellHeight: ch)
        }
        #expect(!acc.isAnimating)
        #expect(totalRows == -3)
        #expect(abs(acc.fractionalOffset) < 0.01)

        // Reduce Motion snaps immediately with zero animation
        var snap = ScrollAccumulator()
        let snapped = snap.addWheel(deltaY: 1.0, cellHeight: ch, reduceMotion: true, now: 20.0)
        #expect(!snap.isAnimating)
        #expect(snapped == -1 || snapped == -3) // immediate snap
        let jumpSnap = snap.animateJump(pixels: -54.0, cellHeight: ch, reduceMotion: true, now: 20.0)
        #expect(!snap.isAnimating)
        #expect(jumpSnap == -3)
    }

    @Test func clampAtBoundsResetsFractionalOffset() {
        var acc = ScrollAccumulator()
        _ = acc.addTrackpad(deltaY: 5.0, cellHeight: 18.0)
        #expect(acc.fractionalOffset > 0)
        acc.clampAtBounds(offset: 100, rows: 30, total: 130) // at bottom
        #expect(acc.fractionalOffset == 0)
        #expect(!acc.isAnimating)
    }

    @Test func commandBlockTrimShiftingAndShortcuts() {
        let b1 = CommandBlock(id: 1, promptStartRow: 2, commandStartRow: 2, outputStartRow: 3, endRow: 5, exitCode: 0, commandText: "ls", isComplete: true)
        let b2 = CommandBlock(id: 2, promptStartRow: 6, commandStartRow: 6, outputStartRow: 7, endRow: 12, exitCode: 1, commandText: "false", isComplete: true)
        #expect(b1.contains(absoluteRow: 4))
        #expect(!b1.contains(absoluteRow: 6))
        #expect(b1.shifted(by: 6) == nil)
        let s2 = b2.shifted(by: 6)
        #expect(s2?.promptStartRow == 0)
        #expect(s2?.outputStartRow == 1)
        #expect(s2?.endRow == 6)

        // Ensure previousBlock / nextBlock shortcuts don't conflict with any other AppCommand
        let used = AppCommand.allCases.map(\.usual).filter { !$0.isEmpty }
        #expect(Set(used).count == used.count)
        #expect(AppCommand.previousBlock.usual == Shortcut("up", .command))
        #expect(AppCommand.nextBlock.usual == Shortcut("down", .command))
    }
}
