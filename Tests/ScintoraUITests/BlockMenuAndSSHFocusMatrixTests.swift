
import AppKit
import Foundation
import ScintoraCore
import ScintoraEngine
import ScintoraHolder
import ScintoraRender
@testable import ScintoraUI
import Testing

private final class MatrixFeed: TerminalFeed {
    let engine: GhosttyEngine
    var sent: [Data] = []
    init(_ engine: GhosttyEngine) { self.engine = engine }
    func use<T>(_ f: (any TerminalEngine) -> T) -> T? { f(engine) }
    func send(_ d: Data) { sent.append(d) }
    func resize(_ s: GridSize) {}
}

@Suite(.serialized) @MainActor struct BlockMenuAndSSHFocusMatrixTests {
    private func waitUntil(_ cond: () -> Bool, timeoutMs: Int = 1500) async {
        let deadline = ContinuousClock.now + .milliseconds(timeoutMs)
        while !cond() && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }
    private func rightClick(_ tv: TerminalView, window: NSWindow, viewportRow: Int) -> NSMenu? {
        let local = NSPoint(x: tv.style.padding + 40, y: tv.style.padding + CGFloat(viewportRow) * tv.renderer.cell.height + 4)
        let winPt = tv.convert(local, to: nil)
        let ev = NSEvent.mouseEvent(with: .rightMouseDown, location: winPt, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        return tv.menu(for: ev)
    }

    @Test func contextMenuActionsCopyExactTextAcrossResizeAndGaps() throws {
        _ = NSApplication.shared
        let eng = try GhosttyEngine(columns: 110, rows: 30, scrollback: 5000, colors: Theme.dark.terminal)
        var s = "\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}echo alpha\r\n\u{1b}]133;C\u{07}alpha_out\r\n\u{1b}]133;D;0\u{07}\r\n"
        s += "\u{1b}]133;A\u{07}dev@host ~ % \u{1b}]133;B\u{07}(\r\n"
        for i in 1...40 { s += "  : line \(i) long padding text to force line wrapping when window narrows sharply\r\n" }
        s += "  echo beta_out\r\n  exit 1\r\n)\r\n\u{1b}]133;C\u{07}beta_out\r\nbeta_err_line2\r\n\u{1b}]133;D;1\u{07}\u{1b}]133;A\u{07}dev@host ~ % "
        eng.write(Data(s.utf8))
        // Resize narrower to trigger heavy wrapping
        eng.resize(columns: 72, rows: 30, cellWidth: 8, cellHeight: 16)
        eng.scroll(.bottom)

        let tv = try TerminalView(font: TerminalFont(family: "Menlo", size: 12.5), colors: Theme.dark.terminal, still: true)
        tv.frame = NSRect(x: 0, y: 0, width: 700, height: 520)
        tv.feed = MatrixFeed(eng)
        let w = NSWindow(contentRect: tv.frame, styleMask: [.titled], backing: .buffered, defer: false)
        w.contentView = tv
        tv.refresh()
        _ = eng.update(&tv.frameNow)

        // Find a viewport row inside block 1's output
        let blk = eng.blocks[1]
        let outRow = (blk.outputStartRow ?? blk.promptStartRow) - tv.frameNow.offset
        #expect(outRow >= 0 && outRow < tv.frameNow.rows)
        let menu = rightClick(tv, window: w, viewportRow: outRow)
        let titles = menu?.items.map { $0.title } ?? []
        #expect(titles.contains("Copy Command"))
        #expect(titles.contains("Copy Output"))
        #expect(titles.contains("Copy Full Block"))
        #expect(titles.contains("Select Block Text"))

        // Invoke Copy Output and verify pasteboard
        tv.copyBlockOutput(nil)
        let pbOut = NSPasteboard.general.string(forType: .string) ?? ""
        #expect(pbOut.contains("beta_out") && pbOut.contains("beta_err_line2"))

        // Invoke Copy Command and verify pasteboard
        tv.copyBlockCommand(nil)
        let pbCmd = NSPasteboard.general.string(forType: .string) ?? ""
        #expect(pbCmd.contains("beta_out") && pbCmd.contains("exit 1"))

        // Invoke Copy Full Block and verify pasteboard
        tv.copyBlockFull(nil)
        let pbFull = NSPasteboard.general.string(forType: .string) ?? ""
        #expect(pbFull.contains("beta_err_line2"))

        // Invoke Select Block Text and verify selection
        tv.selectBlockText(nil)
        #expect(eng.selectedText()?.contains("beta_out") == true)

        // Right-clicking empty idle prompt row at bottom must NOT show block actions
        let idleRow = eng.blocks[2].promptStartRow - tv.frameNow.offset
        if idleRow >= 0 && idleRow < tv.frameNow.rows {
            let idleMenu = rightClick(tv, window: w, viewportRow: idleRow)
            let idleTitles = idleMenu?.items.map { $0.title } ?? []
            #expect(!idleTitles.contains("Copy Output"))
        }
        w.orderOut(nil)
    }

    @Test func sshAndAltScreenInputFocusTransitionsAndAutomaticReturn() async throws {
        _ = NSApplication.shared
        let m = AppModel(still: true)
        m.live = true
        m.settings.ai.noModelsHere = true
        m.settings.ai.promptBar = true
        let id = "sshfocus1"
        var st = SessionStatus(info: SessionInfo(id: id, name: "Shell"), state: .running)
        st.program = "zsh"
        st.atPrompt = true
        m.status = [id: st]
        m.book.add(id)
        m.book.chosen = id
        m.layout = Pane.one(id)
        m.page = .terminal

        let eng = try GhosttyEngine(columns: 100, rows: 28, scrollback: 2000, colors: Theme.dark.terminal)
        // Enable bracketed paste (zsh at prompt)
        eng.write(Data("\u{1b}[?2004h".utf8))
        m.feeds[id] = MatrixFeed(eng)

        let w = AppWindow.make(m)
        w.setFrame(NSRect(x: 100, y: 100, width: 960, height: 640), display: true)
        w.makeKeyAndOrderFront(nil)
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(30))
            if m.terminal != nil && m.editors.object(forKey: id as NSString) != nil { break }
        }
        guard let tv = m.terminal, let ed = m.editors.object(forKey: id as NSString) else {
            Issue.record("TerminalView or PromptEditor not mounted")
            w.orderOut(nil)
            return
        }

        // 1. Before SSH: local zsh at prompt -> pure focus target is .promptBar, and AppKit responder is PromptEditor
        m.follow(id, force: true)
        m.focusInput(id)
        #expect(m.prompt(for: id).isReady)
        #expect(m.desiredFocusTarget(for: id) == .promptBar)
        #expect(m.prompt(for: id).focusTarget == .promptBar)
        await waitUntil { w.firstResponder === ed }
        #expect(w.firstResponder === ed)

        // 2. During SSH: explicit non-shell foreground program (atPrompt == false) -> pure focus target switches to .terminal synchronously and AppKit hands focus to TerminalView immediately (no 250ms race)
        m.status[id]?.program = "ssh"
        m.status[id]?.atPrompt = false
        eng.write(Data("\u{1b}[?2004l".utf8))
        m.follow(id, force: true)
        #expect(!m.prompt(for: id).isReady)
        #expect(m.desiredFocusTarget(for: id) == .terminal)
        #expect(m.prompt(for: id).focusTarget == .terminal)
        await waitUntil { w.firstResponder === tv }
        #expect(w.firstResponder === tv)

        // 3. Full-screen app inside SSH (e.g. vim/btop): alt-screen hides PromptBar, pure focus target & responder stay on TerminalView
        eng.write(Data("\u{1b}[?1049h".utf8))
        m.follow(id, force: true)
        #expect(m.prompt(for: id).isAway)
        #expect(m.desiredFocusTarget(for: id) == .terminal)
        #expect(m.prompt(for: id).focusTarget == .terminal)
        await waitUntil { w.firstResponder === tv }
        #expect(w.firstResponder === tv)

        // 4. Exit full-screen & exit SSH back to local zsh -> pure focus target returns to .promptBar and AppKit regains focus automatically
        eng.write(Data("\u{1b}[?1049l\u{1b}[?2004h".utf8))
        m.status[id]?.program = "zsh"
        m.status[id]?.atPrompt = true
        m.follow(id, force: true)
        #expect(!m.prompt(for: id).isAway)
        #expect(m.prompt(for: id).isReady)
        #expect(m.desiredFocusTarget(for: id) == .promptBar)
        #expect(m.prompt(for: id).focusTarget == .promptBar)
        await waitUntil {
            guard let curEd = m.editors.object(forKey: id as NSString) else { return false }
            return w.firstResponder === curEd
        }
        let returnedEd = m.editors.object(forKey: id as NSString)
        #expect(returnedEd != nil && w.firstResponder === returnedEd)

        // 5. Abnormal SSH exit leaving bracketed paste OFF: still recovers focus automatically after grace period
        m.status[id]?.program = "ssh"
        m.status[id]?.atPrompt = false
        eng.write(Data("\u{1b}[?2004l".utf8))
        m.follow(id, force: true)
        try await Task.sleep(for: .milliseconds(300))
        #expect(w.firstResponder === tv)

        m.status[id]?.program = "zsh"
        m.status[id]?.atPrompt = true
        // Notice bracketed paste stays OFF (\e[?2004l)!
        m.follow(id, force: true)
        try await Task.sleep(for: .milliseconds(700))
        try await Task.sleep(for: .milliseconds(50))
        #expect(m.prompt(for: id).isReady)
        if let finalEd = m.editors.object(forKey: id as NSString) {
            #expect(w.firstResponder === finalEd)
        }
        w.orderOut(nil)
    }
}
