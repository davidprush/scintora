import AppKit
import Foundation
import Metal
import ScintoraCore
import ScintoraEngine
import ScintoraRender
import Testing

@Suite struct SmoothScrollBenchmarkAndPixelCheckTests {
    @Test func pixelIdentical112Vs120NeutralRender() throws {
        let font = TerminalFont(family: "", size: 12.5)
        for (name, theme) in [("dark", Theme.dark), ("light", Theme.light)] {
            let refPath = "/tmp/scintora-112-neutral-\(name).png"
            guard FileManager.default.fileExists(atPath: refPath),
                  let refData = try? Data(contentsOf: URL(fileURLWithPath: refPath)),
                  let refRep = NSBitmapImageRep(data: refData),
                  let refCG = refRep.cgImage else {
                continue
            }
            let renderer = try CellRenderer(font: font, scale: 2)
            let engine = try GhosttyEngine(columns: 100, rows: 28, scrollback: 1000, colors: theme.terminal)
            let sample = "user@host ~/project % ls -la\r\ntotal 48\r\ndrwxr-xr-x  12 user staff  384 Dec 28 15:00 .\r\n-rw-r--r--   1 user staff 1204 Dec 28 15:00 Package.swift\r\n\u{1b}[32m✔ Build complete (0.42s)\u{1b}[0m\r\nuser@host ~/project % "
            engine.write(Data(sample.utf8))
            var frame = ScreenFrame(colors: theme.terminal)
            _ = engine.update(&frame)
            let img = try #require(renderer.image(&frame, size: CGSize(width: 820, height: 520), RenderStyle()))
            #expect(img.width == refCG.width)
            #expect(img.height == refCG.height)
            let w = img.width, h = img.height, totalPixels = w * h
            func rgba(_ cg: CGImage) -> [UInt8] {
                var buf = [UInt8](repeating: 0, count: w * h * 4)
                let cs = CGColorSpace(name: CGColorSpace.sRGB)!
                let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return buf
            }
            let a = rgba(refCG), b = rgba(img)
            var diffPixels = 0
            for i in stride(from: 0, to: a.count, by: 4) {
                if a[i] != b[i] || a[i+1] != b[i+1] || a[i+2] != b[i+2] || a[i+3] != b[i+3] {
                    diffPixels += 1
                }
            }
            print("PIXEL_CHECK_\(name) total=\(totalPixels) diff=\(diffPixels)")
            #expect(diffPixels == 0)
        }
    }

    @Test func measure120SmoothScrollBenchmark() throws {
        let font = TerminalFont(family: "", size: 12.5)
        let renderer = try CellRenderer(font: font, scale: 2)
        let engine = try GhosttyEngine(columns: 120, rows: 34, scrollback: 10_000, colors: Theme.dark.terminal)
        var lines = ""
        for i in 1...1500 { lines += "[\(i)] swift build --build-tests -j 2 :: rendering row \(i) with ANSI \u{1b}[32mPASS\u{1b}[0m\r\n" }
        engine.write(Data(lines.utf8))
        var frame = ScreenFrame(colors: Theme.dark.terminal)
        _ = engine.update(&frame)
        let cellH = Double(renderer.cell.height)
        var acc = ScrollAccumulator()
        var timesMs: [Double] = []
        var pixelDeltas: [Double] = []
        var lastPos = Double(frame.offset) * cellH + Double(frame.scrollOffset)
        let size = CGSize(width: 960, height: 600)
        for _ in 0..<120 {
            let t0 = CFAbsoluteTimeGetCurrent()
            let rowDelta = acc.addTrackpad(deltaY: 3.5, cellHeight: cellH)
            if rowDelta != 0 { engine.scroll(.by(rowDelta)) }
            frame.scrollOffset = Float(acc.fractionalOffset)
            _ = engine.update(&frame)
            _ = renderer.image(&frame, size: size, RenderStyle())
            let dt = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            timesMs.append(dt)
            let curPos = Double(frame.offset) * cellH + Double(frame.scrollOffset)
            pixelDeltas.append(lastPos - curPos)
            lastPos = curPos
        }
        let sorted = timesMs.sorted()
        let p50 = sorted[sorted.count / 2]
        let p95 = sorted[Int(Double(sorted.count) * 0.95)]
        let maxT = sorted.last ?? 0
        let nonZeroFrames = pixelDeltas.filter { abs($0) > 0.01 }.count
        let uniqueDeltas = Set(pixelDeltas.map { ($0 * 10).rounded() / 10 }).sorted()
        print("BENCH_120 cellH=\(cellH) p50_ms=\(String(format: "%.3f", p50)) p95_ms=\(String(format: "%.3f", p95)) max_ms=\(String(format: "%.3f", maxT)) nonZeroFrames=\(nonZeroFrames)/120 uniquePixelDeltas=\(uniqueDeltas)")
        print("BENCH_120_UP framesMoved=\(nonZeroFrames)/120 step=\(uniqueDeltas) p50_ms=\(String(format: "%.3f", p50)) p95_ms=\(String(format: "%.3f", p95))")
        #expect(nonZeroFrames == 120)
        #expect(uniqueDeltas == [3.5])

        // Same 120-frame benchmark scrolling down from the top.
        engine.scroll(.top)
        acc = ScrollAccumulator()
        frame.scrollOffset = 0
        _ = engine.update(&frame)
        timesMs.removeAll()
        pixelDeltas.removeAll()
        lastPos = Double(frame.offset) * cellH + Double(frame.scrollOffset)
        for _ in 0..<120 {
            let t0 = CFAbsoluteTimeGetCurrent()
            let rowDelta = acc.addTrackpad(deltaY: -3.5, cellHeight: cellH)
            if rowDelta != 0 { engine.scroll(.by(rowDelta)) }
            frame.scrollOffset = Float(acc.fractionalOffset)
            _ = engine.update(&frame)
            acc.clampAtBounds(offset: frame.offset, rows: frame.rows, total: frame.total)
            frame.scrollOffset = Float(acc.fractionalOffset)
            _ = renderer.image(&frame, size: size, RenderStyle())
            let dt = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            timesMs.append(dt)
            let curPos = Double(frame.offset) * cellH + Double(frame.scrollOffset)
            pixelDeltas.append(curPos - lastPos)
            lastPos = curPos
        }
        let sortedDown = timesMs.sorted()
        let p50Down = sortedDown[sortedDown.count / 2]
        let p95Down = sortedDown[Int(Double(sortedDown.count) * 0.95)]
        let movedDown = pixelDeltas.filter { abs($0) > 0.01 }.count
        let uniqueDown = Set(pixelDeltas.map { ($0 * 10).rounded() / 10 }).sorted()
        print("BENCH_120_DOWN framesMoved=\(movedDown)/120 step=\(uniqueDown) p50_ms=\(String(format: "%.3f", p50Down)) p95_ms=\(String(format: "%.3f", p95Down))")
        #expect(movedDown == 120)
        #expect(uniqueDown == [3.5])
    }

    @Test func subPixelClippingAndBlockSelectionSprites() throws {
        let font = TerminalFont(family: "", size: 12.5)
        let renderer = try CellRenderer(font: font, scale: 2)
        let engine = try GhosttyEngine(columns: 80, rows: 20, scrollback: 200, colors: Theme.dark.terminal)
        for i in 1...6 {
            let s = "\u{1b}]133;A\u{07}dev@mac ~ % \u{1b}]133;B\u{07}cmd \(i)\r\n\u{1b}]133;C\u{07}output line \(i)\r\n\u{1b}]133;D;0\u{07}"
            engine.write(Data(s.utf8))
        }
        var frame = ScreenFrame(colors: Theme.dark.terminal)
        _ = engine.update(&frame)
        var style = RenderStyle()
        style.blockBorder = Theme.dark.border
        style.blockBorderAlpha = Theme.dark.borderAlpha
        style.blockAccent = Theme.dark.accent
        _ = renderer.image(&frame, size: CGSize(width: 720, height: 420), style)
        let unselectedSprites = renderer.spritesDrawn
        frame.selectedBlockID = frame.blocks.first?.id
        _ = renderer.image(&frame, size: CGSize(width: 720, height: 420), style)
        // Selecting a block adds the 7% accent wash + 2 pt accent bar (+2 sprites)
        #expect(renderer.spritesDrawn == unselectedSprites + 2)
    }
}
