// Makes the pictures of every theme and the icon. All sessions, names and figures in them are invented.
// Pictures are taken of a real window with its materials and Metal layers, over a backdrop drawn here, so the blur in them is the real one.
import AppKit
import SwiftUI
import ScintoraAI
import ScintoraCore
import ScintoraEngine
import ScintoraHolder
import ScintoraNet
import ScintoraUI

final class Stage: TerminalFeed {
    let engine: GhosttyEngine, text: (Int, Int) -> String
    init(_ c: TerminalColors, _ text: @escaping (Int, Int) -> String) throws { engine = try GhosttyEngine(columns: 80, rows: 24, colors: c); self.text = text }
    func use<T>(_ f: (any TerminalEngine) -> T) -> T? { f(engine) }
    var fitted: (GridSize) -> Void = { _ in }
    func send(_ d: Data) {}
    func resize(_ s: GridSize) { fitted(s); engine.resize(columns: s.columns, rows: s.rows, cellWidth: s.cellWidth, cellHeight: s.cellHeight); engine.reset(); engine.write(Data(text(s.columns, s.rows).replacingOccurrences(of: "\n", with: "\r\n").utf8)) }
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

\(prompt("~/Projects/aurora", ""))
"""

/// A system monitor that fills whatever grid it is given, to the last row and column.
func monitor(_ w: Int, _ h: Int) -> String {
    var out = "\(e)?1049h\(e)?25l"; func at(_ x: Int, _ y: Int, _ s: String) { out += "\(e)\(y + 1);\(x + 1)H\(s)" }
    func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ name: String, _ tone: Int) { guard h > 2 else { return }; at(x, y, "\(e)\(tone)m╭─┐\(e)1;39m\(name)\(e)0;\(tone)m┌" + String(repeating: "─", count: max(0, w - 6 - name.count)) + "╮"); for r in 1..<h - 1 { at(x, y + r, "│"); at(x + w - 1, y + r, "│") }; at(x, y + h - 1, "╰" + String(repeating: "─", count: w - 2) + "╯\(e)0m") }
    func wave(_ i: Int, _ k: Double) -> Double { let x = Double(i); return min(1, max(0.04, 0.42 + 0.24 * sin(x / 7 + k) + 0.18 * sin(x / 2.7 + k * 2) + 0.1 * sin(x * 1.3))) }
    func graph(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ k: Double, _ low: Int, _ high: Int) { for r in 0..<h { var s = ""; for c in 0..<w { let v = wave(c, k) * Double(h) - Double(h - 1 - r); s += v <= 0 ? " " : v >= 1 ? "⣿" : ["⣀", "⣤", "⣶", "⣿"][min(3, Int(v * 4))] }; at(x, y + r, "\(e)\(r < h / 3 ? high : r < h * 2 / 3 ? 33 : low)m\(s)\(e)0m") } }
    func bar(_ v: Int, _ n: Int) -> String { (0..<n).map { "\(e)\($0 * 100 / n >= v ? 90 : $0 < n / 2 ? 32 : $0 < n * 4 / 5 ? 33 : 31)m■" }.joined() + "\(e)0m" }
    if w < 70 || h < 20 {
        let top = h / 2; box(0, 0, w, top, "cpu", 32); graph(2, 1, w - 4, top - 2, 0.4, 32, 31); box(0, top, w, h - top, "mem", 33)
        for (i, (n, v)) in [("Used", 61), ("Available", 39), ("Cached", 28), ("Free", 6), ("Swap", 4), ("Disk", 47)].prefix(max(0, h - top - 2)).enumerated() { at(2, top + 1 + i, "\(e)1m\(n)\(e)0m"); at(13, top + 1 + i, bar(v, max(1, w - 21)) + String(format: " %3d%%", v)) }
        return out
    }
    let top = max(11, h * 2 / 5), left = w * 9 / 20, low = h - top, side = 40
    box(0, 0, w, top, "cpu", 32); graph(2, 1, w - side - 4, top - 2, 0.4, 32, 31); let cx = w - side - 1; at(cx, 1, "\(e)1mAurora M-series\(e)0m      \(e)90m3.2 GHz\(e)0m")
    for (i, v) in [42, 12, 18, 88, 71, 35, 9, 27, 54, 6].prefix(top - 4).enumerated() { at(cx, 2 + i, "C\(i) \(bar(v, 22)) \(String(format: "%3d%%", v))  \(e)36m\(41 + v / 9)°C\(e)0m") }; at(cx, top - 2, "\(e)90mLoad average\(e)0m   2.41  2.08  1.77")
    let mem = max(8, low * 3 / 5); box(0, top, left, mem, "mem", 33)
    for (i, (n, v, a)) in [("Used", 61, "9.8 GiB"), ("Available", 39, "6.2 GiB"), ("Cached", 28, "4.4 GiB"), ("Free", 6, "0.9 GiB"), ("Swap", 4, "0.1 GiB"), ("Disk", 47, "236 GiB")].enumerated() where 1 + i * 2 < mem - 1 { at(2, top + 1 + i * 2, "\(e)1m\(n)\(e)0m"); at(left - 10, top + 1 + i * 2, a); if 2 + i * 2 < mem - 1 { at(2, top + 2 + i * 2, bar(v, left - 10) + String(format: " %3d%%", v)) } }
    box(0, top + mem, left, low - mem, "net", 35); if low - mem > 4 { graph(2, top + mem + 1, left - 22, low - mem - 2, 2.2, 35, 34) }; for (i, s) in ["\(e)32m▼\(e)0m 1.8 MiB/s", "  Total 14 GiB", "\(e)35m▲\(e)0m 212 KiB/s", "  Total 2.1 GiB"].prefix(max(0, low - mem - 2)).enumerated() { at(left - 18, top + mem + 1 + i, s) }
    let px = left, pw = w - left; box(px, top, pw, low, "proc", 31); func col(_ a: String, _ b: String, _ c: String, _ d: String) -> String { let room = max(8, pw - 32); return "\(a)  \(b.padding(toLength: room, withPad: " ", startingAt: 0)) \(c)   \(d)" }
    at(px + 2, top + 1, "\(e)1m" + col("  PID", "Program", "   Mem", " Cpu%") + "\(e)0m")
    let names = ["swift-frontend", "WindowServer", "node", "scintora-holder", "zsh", "Scintora", "clang", "mdworker", "git", "launchd", "postgres", "python3", "coreaudiod", "ssh-agent", "tail", "cloudd", "nginx", "redis-server", "fseventsd", "notifyd", "syslogd", "distnoted", "bird", "trustd", "lsd", "cfprefsd", "logd", "opendirectoryd", "powerd", "sharingd"]
    for i in 0..<max(0, low - 3) { let n = names[i % names.count], c = max(0.1, 71.2 / pow(1.35, Double(i))), l = col(String(format: "%5d", 812 + i * 37), n, String(format: "%5dM", max(3, 1120 - i * 61)), String(format: "%5.1f", c)); at(px + 2, top + 2 + i, i == 0 ? "\(e)7m\(l)\(e)0m" : "\(e)\(c > 10 ? 33 : c > 1 ? 32 : 39)m\(l)\(e)0m") }
    return out
}
/// Runners, models and lines that no Mac has.
let found: [RunnerReport] = [
    RunnerReport(.mlx, .ready, "In the Hugging Face cache", models: [FoundModel(.mlx, "demo-org/Aurora-Coder-7B-4bit", bytes: 4_120_000_000, way: .start(program: "mlx_lm.server", file: "/m")), FoundModel(.mlx, "demo-org/Aurora-Small-1B-4bit", bytes: 690_000_000, way: .start(program: "mlx_lm.server", file: "/m"))]),
    RunnerReport(.mlxServer, .installed, "Installed, not running"),
    RunnerReport(.ollama, .running, "Running", address: "http://127.0.0.1:11434", models: [FoundModel(.ollama, "aurora-coder:7b", bytes: 4_700_000_000, isLoaded: true, way: .ollama(URL(string: "http://127.0.0.1:11434")!)), FoundModel(.ollama, "aurora-mini:3b", bytes: 2_000_000_000, way: .ollama(URL(string: "http://127.0.0.1:11434")!))]),
    RunnerReport(.lmStudio, .running, "Running", address: "http://127.0.0.1:1234", models: [FoundModel(.lmStudio, "aurora-instruct-8b", way: .openAI(URL(string: "http://127.0.0.1:1234")!))]),
    RunnerReport(.llama, .onDisk, "Model files only", models: [FoundModel(.llama, "/m/aurora-coder-7b-q4.gguf", bytes: 4_300_000_000, way: .closed("llama.cpp is not installed."))]),
    RunnerReport(.jan, .needsKey, "Running, and it wants a key", address: "http://127.0.0.1:1337"),
    RunnerReport(.apple, .ready, "Ready", models: [FoundModel(.apple, "Apple Intelligence", way: .apple)])]
let logs = (0..<60).map { i in "\(e)90m09:\(String(format: "%02d:%02d", 10 + i / 4, i * 13 % 60))\(e)0m \(["\(e)32mINFO\(e)0m ", "\(e)36mDEBUG\(e)0m", "\(e)33mWARN\(e)0m ", "\(e)32mINFO\(e)0m "][i % 4]) \(["request finished in 12 ms", "cache holds 482 entries", "retrying in 2 s", "worker 3 is ready"][i % 4])" }.joined(separator: "\n")

@MainActor func model(_ c: ThemeChoice, _ page: AppModel.Page = .terminal, _ chosen: String = "demo1", split: Bool = false, change: (inout ScintoraSettings) -> Void = { _ in }) throws -> AppModel {
    var set = ScintoraSettings(); set.general.theme = c; for (n, x) in [("Dark", ThemeChoice.dark), ("Light", .light), ("HUDdy", .huddy), ("HUDdy Slate", .slate)] { let id = set.addProfile(); let i = set.profiles.firstIndex { $0.id == id }!; set.profiles[i].name = n; set.profiles[i].theme = x }; change(&set)
    let m = AppModel(places: Places(root: FileManager.default.temporaryDirectory.appending(path: "scintora-shots"), label: "app.scintora.shots"), macName: "Studio Mac", still: true, settings: set); m.live = true; m.helper = .loginItem; m.reports = found; m.lookedAt = Calendar.current.date(bySettingHour: 9, minute: 12, second: 0, of: .now); m.settings.ai.model = "ollama|aurora-coder:7b"
    m.index = CommandIndex(programs: ["git", "swift", "find", "sort", "head", "du", "ls", "curl", "rm", "brew", "ssh", "docker", "xargs", "sudo"]); m.pastLines = ["swift build", "git checkout main", "git status -sb", "git checkout -b evening-sky"].map { PastCommand($0) }
    for (id, name, program, state) in [("demo1", "Project build", "zsh", SessionStatus.State.running), ("demo2", "System monitor", "btop", .running), ("demo3", "Notes server", "node", .running), ("demo4", "Logs", "tail", .running), ("demo5", "Old release", "", .ended(0))] {
        var s = SessionStatus(info: SessionInfo(id: id, name: name, folder: "/"), state: state); s.program = program; s.atPrompt = program == "zsh"; s.folder = "/Projects/aurora"; s.size = GridSize(columns: 124, rows: 34); m.status[id] = s; m.book.add(id)
    }
    let g = m.book.newGroup(); m.book.rename(group: g, "Servers"); m.book.move("demo3", before: nil, to: g); m.book.move("demo4", before: nil, to: g); m.news = ["demo4"]
    m.book.chosen = chosen; m.layout = split ? .split(down: false, parts: [.one("demo1"), .split(down: true, parts: [.one("demo2"), .one("demo4")], shares: [0.62, 0.38])], shares: [0.5, 0.5]) : .one(chosen); m.page = page; m.editing = "standard"
    for id in m.layout!.sessions { let s = try Stage(m.colors(of: m.profile(of: id)), { w, h in id == "demo2" ? monitor(w, h) : id == "demo4" ? logs : shell }); let p = m.prompt(for: id); p.isReady = id == "demo1"; p.isAway = id == "demo2"; p.atOnce = true; s.fitted = { size in DispatchQueue.main.async { m.status[id]?.size = size } }; m.feeds[id] = s }; return m
}
/// What stands behind the window: calm hills, or strong shapes that show plainly what the blur does with them.
struct Backdrop: View { let bold: Bool, dark: Bool
    var body: some View { Canvas { g, s in
        g.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: bold ? [.pink, .orange, .yellow, .green, .cyan, .blue, .purple] : dark ? [Color(hex6: 0x1c2f52), Color(hex6: 0x33466e), Color(hex6: 0x5a4a78)] : [Color(hex6: 0xcfe3f7), Color(hex6: 0xe9e4f5), Color(hex6: 0xf7e6dc)]), startPoint: .zero, endPoint: CGPoint(x: s.width, y: s.height)))
        guard bold else { return }
        for i in 0..<14 { let x = CGFloat(i) * s.width / 13; g.fill(Path { p in p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x + 34, y: 0)); p.addLine(to: CGPoint(x: x - 226, y: s.height)); p.addLine(to: CGPoint(x: x - 260, y: s.height)) }, with: .color(.white.opacity(0.55))) }
        for (i, c) in [Color.red, .blue, .green, .yellow, .purple, .orange, .mint, .black].enumerated() { let r = 90 + CGFloat(i % 3) * 45, x = s.width * (0.06 + 0.125 * CGFloat(i)), y = s.height * (i % 2 == 0 ? 0.26 : 0.74); g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(c.opacity(0.9))) }
    } }
}
extension Color { init(hex6 v: UInt32) { let (r, g, b) = Shade.parts(v); self.init(.sRGB, red: r, green: g, blue: b) } }
/// Drawn as the window in front, whichever app has the keyboard just now.
final class FrontApp: NSApplication { override var isActive: Bool { true } }
let desk = "deskmacdeskmacde", book = "bookairbookairbo", rack = "rackminirackmini"
let far = """
\(prompt("~/Projects/harbor", "git status --short"))
 \(e)31mM\(e)0m src/Tide.swift
\(e)31m??\(e)0m Tests/TideTests.swift
\(prompt("~/Projects/harbor", "swift test"))
\(e)1m[9/9]\(e)0m Linking HarborTests
\(e)32m✔\(e)0m Test run with 48 tests passed after 3.104 seconds.
\(prompt("~/Projects/harbor", "for i in {1..6}; do echo \"tide $i\"; done"))
tide 1
tide 2
tide 3
tide 4
tide 5
tide 6

\(prompt("~/Projects/harbor", ""))
"""
/// The same demo with three other Macs: one on every link, one whose cable was pulled out, and one that only watches over Wi-Fi.
@MainActor func macs(_ c: ThemeChoice, _ page: AppModel.Page = .macs, _ chosen: String = "demo1", change: (inout ScintoraSettings) -> Void = { _ in }) throws -> AppModel {
    let m = try model(c, page, "demo1", change: change), day = Calendar.current.startOfDay(for: .now), at = { (h: Int, n: Int, s: Int) in day.addingTimeInterval(Double(h * 3600 + n * 60 + s)) }; var s = NetState(); s.id = "studiomacstudiom"; s.name = "Studio Mac"; s.isOn = true; s.port = 47190
    var a = MacState(id: desk, name: "Desk Mac", access: .types, presence: .here, since: day - 86_400 * 9), b = MacState(id: rack, name: "Rack Mini", access: .types, presence: .here, since: day - 86_400 * 4), d = MacState(id: book, name: "Book Air", access: .watches, presence: .here, since: day - 86_400 * 2)
    a.links = [LinkState(.thunderbolt, carries: true, delay: 0.4), LinkState(.ethernet, delay: 0.9), LinkState(.wifi, delay: 3.8)]; b.links = [LinkState(.thunderbolt, .silent), LinkState(.ethernet, carries: true, delay: 0.8), LinkState(.wifi, delay: 4.1)]; d.links = [LinkState(.wifi, carries: true, delay: 5.2, loss: 0.02)]
    s.macs = [a, b, d]; s.log = [NetEvent(at: at(8, 51, 7), mac: desk, words: "Connected over Thunderbolt"), NetEvent(at: at(8, 51, 9), mac: rack, words: "Connected over Thunderbolt"), NetEvent(at: at(8, 58, 40), mac: book, words: "Connected over Wi-Fi"), NetEvent(at: at(9, 4, 12), mac: desk, words: "Thunderbolt stopped. Ethernet took over after 0.6 s"), NetEvent(at: at(9, 6, 31), mac: desk, words: "Thunderbolt is back and carries again"), NetEvent(at: at(9, 11, 2), mac: rack, words: "Thunderbolt stopped. Ethernet took over after 0.1 s")]
    m.net = s; m.far = [desk: .types, rack: .types, book: .asks]; for x in s.macs { m.book.addGroup(MacGroup(id: x.id, name: x.name)) }
    for (id, name, program) in [(desk + "/far1", "Harbor app", "zsh"), (desk + "/far2", "Tide server", "node"), (rack + "/far3", "Nightly build", "swift"), (book + "/far4", "Notes", "zsh")] { var x = SessionStatus(info: SessionInfo(id: id, name: name, folder: "/"), state: .running); x.program = program; x.atPrompt = program == "zsh"; x.folder = "/Projects/harbor"; x.size = GridSize(columns: 124, rows: 34); x.viewers = [Viewer(app: "Scintora", pid: 1, view: true, mac: nil), Viewer(app: "Scintora", pid: 2, view: true, mac: "Studio Mac")]; m.status[id] = x; m.book.add(id, to: String(id.prefix(16))) }
    if chosen != "demo1" { let id = desk + "/far1", x = try Stage(m.colors(of: m.profile(of: id)), { _, _ in far }), p = m.prompt(for: id); p.isReady = true; p.atOnce = true; x.fitted = { z in DispatchQueue.main.async { m.status[id]?.size = z } }; m.feeds[id] = x; m.book.chosen = id; m.layout = chosen == "both" ? .split(down: false, parts: [.one("demo1"), .one(id)], shares: [0.5, 0.5]) : .one(id) }
    m.page = page; return m
}
@MainActor func pairing(_ c: ThemeChoice, _ f: (inout Pairing) -> Void) throws -> AppModel { let m = try macs(c); m.net.macs = [m.net.macs[1]]; m.net.log = m.net.log.filter { $0.mac == rack }; m.net.nearby = [NearbyMac(id: desk, name: "Desk Mac", isOpen: true), NearbyMac(id: book, name: "Book Air", isOpen: false)]; var p = Pairing(); f(&p); m.net.pairing = p; m.pairing = true; return m }
@MainActor func typed(_ id: String) -> (AppModel, NSWindow) -> Void { { m, _ in m.prompt(for: id).hear("git commit -m \"Add dusk colors\"", 31, from: "Desk Mac") } }
final class Front: NSWindow { override var isKeyWindow: Bool { true }; override var isMainWindow: Bool { true } }
/// Takes a picture of the window alone, or with a wide edge of what is behind it.
@MainActor func picture(_ m: AppModel, _ to: URL, bold: Bool = false, edge: CGFloat = 0, then: (NSWindow) -> Void = { _ in }) throws {
    guard !FileManager.default.fileExists(atPath: to.path) else { throw HolderError("\(to.lastPathComponent) exists already, and pictures are never replaced.") }
    let screen = NSScreen.screens.max { $0.backingScaleFactor < $1.backingScaleFactor }!, f = screen.frame, size = NSSize(width: 1240, height: 800), dark = m.theme.dark
    let back = NSWindow(contentRect: f, styleMask: .borderless, backing: .buffered, defer: false); back.level = .screenSaver; back.isReleasedWhenClosed = false; back.contentView = NSHostingView(rootView: Backdrop(bold: bold, dark: dark)); back.setFrame(f, display: true); back.orderFrontRegardless()
    let w = AppWindow.make(m, Front.self); w.level = NSWindow.Level(NSWindow.Level.screenSaver.rawValue + 1); let place = NSRect(x: (f.midX - size.width / 2).rounded(), y: (f.midY - size.height / 2 - 6).rounded(), width: size.width, height: size.height); w.setFrame(place, display: true); NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil); w.orderFrontRegardless(); w.setFrame(place, display: true); w.becomeKey(); w.becomeMain()
    RunLoop.main.run(until: .now + 1.2); then(w); RunLoop.main.run(until: .now + 0.9); let r = place.insetBy(dx: -edge, dy: -edge), high = NSScreen.screens[0].frame.maxY, p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-t", "png", "-R\(Int(r.minX)),\(Int(high - r.maxY)),\(Int(r.width)),\(Int(r.height))", to.path]; try p.run(); while p.isRunning { RunLoop.main.run(until: .now + 0.05) }
    w.orderOut(nil); back.orderOut(nil); print(to.lastPathComponent, FileManager.default.fileExists(atPath: to.path) ? "" : "WAS NOT TAKEN")
}
@MainActor func icon(_ side: Int, _ to: URL) throws {
    let r = ImageRenderer(content: Mark().padding(CGFloat(side) * 0.1).frame(width: CGFloat(side), height: CGFloat(side))); r.scale = 1; try NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!.write(to: to)
}
let app = FrontApp.shared
let args = CommandLine.arguments; guard args.count >= 3, ["renders", "icon"].contains(args[1]) else { print("scintora-shots renders|icon folder [words that names must hold]"); exit(64) }
let folder = URL(fileURLWithPath: args[2], isDirectory: true); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
if args[1] == "icon" { for s in [16, 32, 128, 256, 512] { try icon(s, folder.appending(path: "icon_\(s)x\(s).png")); try icon(s * 2, folder.appending(path: "icon_\(s)x\(s)@2x.png")) }; exit(0) }
app.setActivationPolicy(.regular); app.finishLaunching(); let only = args.dropFirst(3)
@MainActor func take(_ name: String, bold: Bool = false, edge: CGFloat = 0, then: (AppModel, NSWindow) -> Void = { _, _ in }, _ m: () throws -> AppModel) throws { if only.isEmpty || only.contains(where: name.contains) { let x = try m(); try picture(x, folder.appending(path: name + ".png"), bold: bold, edge: edge) { then(x, $0) } } }
@MainActor func line(_ s: String, _ at: Int? = nil, _ f: @escaping (PromptModel) -> Void = { _ in }) -> (AppModel, NSWindow) -> Void { { m, _ in let p = m.prompt(for: "demo1"); p.write?(s, at ?? s.utf16.count); f(p) } }
@MainActor func answer(_ m: AppModel, _ w: NSWindow) { let p = m.prompt(for: "demo1"), q = "find the five largest log files changed this week"; p.begin(q); p.land(Answer(command: "find . -name '*.log' -mtime -7 -exec du -h {} + | sort -rh | head -5"), Said(question: q, why: "Sizes of log files from the last 7 days, largest first", changes: "", model: "aurora-coder:7b", seconds: 0.6)) }
@MainActor func low(_ m: AppModel, _ w: NSWindow) { func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }; for s in all(w.contentView!) { if let d = s.documentView, d.frame.height > s.contentSize.height + 40 { d.scroll(NSPoint(x: 0, y: d.isFlipped ? d.frame.height : 0)) } } }
for (i, c) in [ThemeChoice.dark, .light, .huddy, .slate].enumerated() {
    let n = "\(i + 1)-\(c.rawValue)"
    try take(n + "-terminal") { try model(c) }; try take(n + "-monitor") { try model(c, .terminal, "demo2") }; try take(n + "-splits") { try model(c, split: true) }
    try take(n + "-settings-profiles") { try model(c, .settings) }; try take(n + "-settings-restore") { let m = try model(c, .settings); m.section = .restore; return m }; try take(n + "-settings-keyboard") { let m = try model(c, .settings); m.section = .keyboard; return m }
    try take(n + "-ask-typed", then: line("find the five largest log files changed this week")) { try model(c) }; try take(n + "-ask-answer", then: answer) { try model(c) }
    try take(n + "-suggestions", then: line("git ch") { $0.press(.down); $0.press(.down) }) { try model(c) }; try take(n + "-suggestions-middle", then: line("swift build && git ch && ls", 21)) { try model(c) }
    try take(n + "-risk-download", then: line("curl -fsSL https://example.com/install.sh | sh") { $0.press(.escape); $0.press(.enter) }) { try model(c) }; try take(n + "-risk-erase", then: line("rm -rf ./build && sudo rm -rf /opt/aurora") { $0.press(.escape); $0.press(.enter) }) { try model(c) }
    try take(n + "-ai-models") { let m = try model(c, .settings); m.section = .ai; return m }; try take(n + "-ai-models-lower", then: low) { let m = try model(c, .settings); m.section = .ai; return m }
    try take(n + "-macs") { try macs(c) }; try take(n + "-pair-digits") { try pairing(c) { $0.stage = .comparing; $0.name = "Desk Mac"; $0.code = "482913" } }
    try take(n + "-remote-terminal", then: typed(desk + "/far1")) { try macs(c, .terminal, "far") }
    if c != .dark, c != .light { try take(n + "-settings-macs-network") { let m = try macs(c, .settings); m.section = .macs; return m }; try take(n + "-settings-advanced") { let m = try model(c, .settings); m.section = .advanced; return m } }
    if c == .dark || c == .light {
        try take(n + "-settings-macs-network-lower", then: low) { let m = try macs(c, .settings); m.section = .macs; return m }; try take(n + "-remote-beside-local") { try macs(c, .terminal, "both") }
        try take(n + "-pair-find") { try pairing(c) { $0.stage = .looking } }; try take(n + "-pair-done") { try pairing(c) { $0.stage = .done; $0.name = "Desk Mac" } }
        try take(n + "-local-watched", then: typed("demo1")) { let m = try macs(c, .terminal); m.status["demo1"]?.viewers = [Viewer(app: "Scintora", pid: 1, view: true, mac: nil), Viewer(app: "Scintora", pid: 2, view: true, mac: "Desk Mac")]; return m }
        try take(n + "-remote-reconnecting") { let m = try macs(c, .terminal, "far"); m.net.macs[0].presence = .coming; m.net.macs[0].links = []; return m }; try take(n + "-remote-away") { let m = try macs(c, .terminal, "far"); m.net.macs[0].presence = .away; m.net.macs[0].links = []; m.net.macs[0].seen = Calendar.current.startOfDay(for: .now) + 32_000; m.feeds[desk + "/far1"] = nil; m.quiet = [desk]; return m }
        try take(n + "-blur-macs", bold: true, edge: 60) { try macs(c) }; try take(n + "-blur-remote-terminal", bold: true, edge: 60, then: typed(desk + "/far1")) { try macs(c, .terminal, "far") }; try take(n + "-blur-pair-digits", bold: true, edge: 60) { try pairing(c) { $0.stage = .comparing; $0.name = "Desk Mac"; $0.code = "482913" } }
        try take(n + "-ask-working", then: { m, _ in let p = m.prompt(for: "demo1"); p.begin("find the five largest log files changed this week"); p.coming = "find . -name '*.log' -mtime -7" }) { try model(c) }; try take(n + "-blur-ask-answer", bold: true, edge: 60, then: answer) { try model(c) }
        for s in SettingsSection.allCases where ![.profiles, .restore, .keyboard].contains(s) { try take(n + "-settings-" + s.rawValue.lowercased().replacingOccurrences(of: " & ", with: "-")) { let m = try s == .macs ? macs(c, .settings) : model(c, .settings); m.section = s; return m } }
        for t in ProfileTab.allCases where t != .text { try take(n + "-profile-" + t.rawValue.lowercased()) { let m = try model(c, .settings); m.profileTab = t; return m } }
        try take(n + "-back-after-restart") { let m = try model(c); m.status["demo1"]?.restored = .now; m.status["demo1"]?.placed = "git commit -m \"Ready\""; return m }
        try take(n + "-sidebar-wide") { let m = try model(c); m.commitSidebarWidth(340); return m }
        try take(n + "-sidebar-narrow") { let m = try model(c); m.commitSidebarWidth(180); return m }
        try take(n + "-sidebar-hidden") { let m = try model(c); m.toggleSidebar(); return m }
        try take(n + "-topbar-hidden") { let m = try model(c); m.toggleTopBar(); return m }
        try take(n + "-expand-terminal") { let m = try model(c); m.toggleExpandTerminal(); return m }
        try take(n + "-blur-terminal", bold: true, edge: 60) { try model(c) }; try take(n + "-blur-settings", bold: true, edge: 60) { try model(c, .settings) }
        try take(n + "-blur-clear-terminal", bold: true, edge: 60) { try model(c) { $0.profiles[0].opacity = 0.72 } }
    }
}
exit(0)

