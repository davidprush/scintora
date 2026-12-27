// Makes the pictures of every theme and the icon. All sessions, names and figures in them are invented.
import AppKit
import SwiftUI
import ScintoraCore
import ScintoraEngine
import ScintoraHolder
import ScintoraUI

final class Stage: TerminalFeed {
    let engine: GhosttyEngine, text: String
    init(_ t: Theme, _ text: String) throws { engine = try GhosttyEngine(columns: 80, rows: 24, colors: t.terminal); self.text = text }
    func use<T>(_ f: (any TerminalEngine) -> T) -> T? { f(engine) }
    func send(_ d: Data) {}
    func resize(_ s: GridSize) { engine.resize(columns: s.columns, rows: s.rows, cellWidth: s.cellWidth, cellHeight: s.cellHeight); engine.reset(); engine.write(Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8)) }
}
let e = "\u{1b}["
func prompt(_ folder: String, _ command: String) -> String { "\(e)44;97m  \(folder) \(e)0;34;42m\u{e0b0}\(e)30m \u{e0a0} main \(e)0;32m\u{e0b0}\(e)0m \(command)" }
let shell = """
\(prompt("~/Projects/aurora", "git status -sb"))
\(e)32m## main\(e)0m...\(e)31morigin/main\(e)0m [ahead \(e)32m2\(e)0m]
 \(e)31mM\(e)0m Sources/Aurora/Sky.swift
\(e)31m??\(e)0m Tests/SkyTests.swift
\(prompt("~/Projects/aurora", "swift test"))
\(e)1m[12/12]\(e)0m Linking AuroraTests
\(e)32m✔\(e)0m Test run with 48 tests passed after 1.204 seconds.
\(prompt("~/Projects/aurora", "ls -la --color"))
total 24
drwxr-xr-x   7 demo  staff   224 Jan  4 09:12 \(e)1;34m.\(e)0m
drwxr-xr-x  14 demo  staff   448 Jan  4 08:50 \(e)1;34m..\(e)0m
-rw-r--r--   1 demo  staff   612 Jan  4 09:02 Package.swift
drwxr-xr-x   4 demo  staff   128 Jan  4 08:51 \(e)1;34mSources\(e)0m
-rwxr-xr-x   1 demo  staff   940 Jan  4 09:12 \(e)32mbuild.sh\(e)0m
lrwxr-xr-x   1 demo  staff    11 Jan  4 09:12 \(e)36mlatest\(e)0m -> build/debug
┌─────────────┬──────────┬───────────┐
│ \(e)1mTarget\(e)0m      │ \(e)1mTime\(e)0m     │ \(e)1mResult\(e)0m    │
├─────────────┼──────────┼───────────┤
│ AuroraCore  │ 3.1 s    │ \(e)32mpassed\(e)0m    │
│ AuroraSky   │ 5.8 s    │ \(e)33mwarning\(e)0m   │
╰─────────────┴──────────┴───────────╯
\((0..<8).map { "\(e)4\($0)m    " }.joined())\(e)0m  \(e)1mbold\(e)0m \(e)3mitalic\(e)0m \(e)4munderlined\(e)0m \(e)4:3;58:5:1mcurly\(e)0m \(e)9mstruck\(e)0m
\((0..<8).map { "\(e)10\($0)m    " }.joined())\(e)0m  日本語 café 🚀 ▁▂▃▄▅▆▇█ ⣿⣷⣄⡀
\((0..<56).map { "\(e)48;2;\(255 - $0 * 4);\(80 + $0 * 2);\($0 * 4)m " }.joined())\(e)0m

\(prompt("~/Projects/aurora", "git commit -m \"Ready\""))
"""
func meter(_ n: Int, _ v: Int) -> String { let b = v * 30 / 100; return "\(e)36m\(String(format: "%2d", n))\(e)0m [" + (0..<30).map { "\(e)3\($0 < 14 ? 2 : $0 < 23 ? 3 : 1)m\($0 < b ? "■" : " ")" }.joined() + "\(e)0m \(String(format: "%3d", v))%]" }
let monitor = "\(e)?1049h\(e)H\(e)?25l" + "╭─\(e)1m cpu \(e)0m" + String(repeating: "─", count: 79) + "╮\n" + (0..<4).map { "│ \(meter($0 * 2, [42, 18, 71, 9][$0]))   \(meter($0 * 2 + 1, [12, 88, 35, 27][$0])) │" }.joined(separator: "\n") + "\n╰" + String(repeating: "─", count: 85) + "╯\n\n\(e)30;42m    PID  PROGRAM            CPU%    MEMORY                                                \(e)0m\n" + [("  812", "swift-frontend", "71.2", "1.1 GiB"), ("  640", "WindowServer", "12.4", "412 MiB"), ("  955", "node", " 4.0", "180 MiB"), ("  431", "zsh", " 0.1", "6.2 MiB")].map { "  \($0.0)  \(e)32m\($0.1.padding(toLength: 18, withPad: " ", startingAt: 0))\(e)0m \($0.2)    \($0.3)" }.joined(separator: "\n")

@MainActor func model(_ c: ThemeChoice, _ page: AppModel.Page, _ chosen: String, _ text: String) throws -> AppModel {
    let store = UserDefaults(suiteName: "app.scintora.shots")!; store.removePersistentDomain(forName: "app.scintora.shots")
    let m = AppModel(store: Preferences(store), macName: "Studio-Mac", still: true); m.settings.theme = c; m.helper = .loginItem
    for (id, name, program, state) in [("demo1", "Project build", "zsh", SessionStatus.State.running), ("demo2", "System monitor", "btop", .running), ("demo3", "Notes server", "node", .running), ("demo4", "Logs", "tail", .running), ("demo5", "Old release", "", .ended(0))] {
        var s = SessionStatus(info: SessionInfo(id: id, name: name, folder: "/"), state: state); s.program = program; s.size = GridSize(columns: 124, rows: 34); if id == chosen { s.viewers = [] }; m.status[id] = s; m.book.add(id)
    }
    m.book.chosen = chosen; m.page = page; m.feed = try Stage(m.theme, text); return m
}
@MainActor func picture(_ v: some View, _ size: NSSize, _ to: URL, dark: Bool = true) throws {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false); w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let h = NSHostingView(rootView: v.frame(width: size.width, height: size.height)); w.contentView = h; h.frame = NSRect(origin: .zero, size: size); for _ in 0..<12 { h.layoutSubtreeIfNeeded(); RunLoop.main.run(until: .now + 0.05) }
    let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; b.size = size
    h.cacheDisplay(in: h.bounds, to: b); guard !FileManager.default.fileExists(atPath: to.path) else { throw HolderError("\(to.lastPathComponent) exists already, and pictures are never replaced.") }
    try b.representation(using: .png, properties: [:])!.write(to: to); print(to.path)
}
@MainActor func icon(_ side: Int, _ to: URL) throws {
    let r = ImageRenderer(content: Mark().padding(CGFloat(side) * 0.1).frame(width: CGFloat(side), height: CGFloat(side))); r.scale = 1; try NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!.write(to: to)
}
_ = NSApplication.shared
let args = CommandLine.arguments; guard args.count == 3, ["renders", "icon"].contains(args[1]) else { print("scintora-shots renders|icon folder"); exit(64) }
let folder = URL(fileURLWithPath: args[2], isDirectory: true); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
if args[1] == "icon" { for s in [16, 32, 128, 256, 512] { try icon(s, folder.appending(path: "icon_\(s)x\(s).png")); try icon(s * 2, folder.appending(path: "icon_\(s)x\(s)@2x.png")) }; exit(0) }
for (i, c) in [ThemeChoice.dark, .light, .huddy, .slate].enumerated() {
    for (n, page, id, text) in [("terminal", AppModel.Page.terminal, "demo1", shell), ("monitor", .terminal, "demo2", monitor), ("macs", .macs, "demo1", shell), ("settings", .settings, "demo1", shell)] {
        let m = try model(c, page, id, text); try picture(MainView(m).environment(\.controlActiveState, .key), NSSize(width: 1240, height: 800), folder.appending(path: "\(i + 1)-\(c.rawValue)-\(n).png"), dark: m.theme.dark)
    }
}
exit(0)
