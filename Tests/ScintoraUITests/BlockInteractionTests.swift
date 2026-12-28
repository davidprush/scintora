import AppKit
import Foundation
import ScintoraCore
import ScintoraEngine
import ScintoraHolder
import ScintoraRender
import ScintoraUI
import Testing

private final class BlockTestFeed: TerminalFeed {
    let engine: GhosttyEngine
    var sent: [Data] = []
    init(_ engine: GhosttyEngine) { self.engine = engine }
    func use<T>(_ f: (any TerminalEngine) -> T) -> T? { f(engine) }
    func send(_ d: Data) { sent.append(d) }
    func resize(_ s: GridSize) {}
}

@Suite @MainActor struct BlockInteractionUITests {
    @Test func jumpBlockAndContextMenuAndMousePassthrough() throws {
        let eng = try GhosttyEngine(columns: 80, rows: 24, scrollback: 500, colors: Theme.dark.terminal)
        let seq = "\u{1b}]133;A\u{07}dev@mac ~ % \u{1b}]133;B\u{07}echo one\r\n\u{1b}]133;C\u{07}one\r\n\u{1b}]133;D;0\u{07}"
                + "\u{1b}]133;A\u{07}dev@mac ~ % \u{1b}]133;B\u{07}echo two\r\n\u{1b}]133;C\u{07}two\r\n\u{1b}]133;D;0\u{07}"
        eng.write(Data(seq.utf8))
        let feed = BlockTestFeed(eng)
        let view = try TerminalView(font: TerminalFont(family: "", size: 12.5), colors: Theme.dark.terminal, still: true)
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 460), styleMask: [.borderless], backing: .buffered, defer: false)
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 460)
        win.contentView = view
        view.feed = feed
        _ = eng.update(&view.frameNow)

        // Keyboard prev/next block jump
        view.jumpBlock(previous: true)
        #expect(view.frameNow.selectedBlockID == eng.blocks.last?.id)
        view.jumpBlock(previous: true)
        #expect(view.frameNow.selectedBlockID == eng.blocks.first?.id)
        view.jumpBlock(previous: false)
        #expect(view.frameNow.selectedBlockID == eng.blocks.last?.id)

        // Right-click menu on a block shows Copy Command / Copy Output / Copy Full Block / Select Block Text + separator + Copy / Paste / Select All
        let ev = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: NSPoint(x: 20, y: 448),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        let menu = try #require(view.menu(for: ev))
        let titles = menu.items.map { $0.isSeparatorItem ? "---" : $0.title }
        #expect(titles == ["Copy Command", "Copy Output", "Copy Full Block", "Select Block Text", "---", "Copy", "Paste", "Select All"])

        // When mouse-reporting is active (e.g. btop/vim), right-click menu returns nil (passthrough)
        eng.write(Data("\u{1b}[?1000h".utf8))
        #expect(eng.wantsMouse)
        #expect(view.menu(for: ev) == nil)
    }
}
