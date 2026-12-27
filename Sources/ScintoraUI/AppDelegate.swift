// The app's life: one window, the menus, and nothing that ends a session.
import AppKit
import SwiftUI
import ScintoraCore
import ScintoraHolder

@MainActor public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let model = AppModel(bundled: Bundle.main.url(forAuxiliaryExecutable: "scintora-holder"))
    private var window: NSWindow?, looks: NSKeyValueObservation?
    public static func run() -> Never { let a = NSApplication.shared, d = AppDelegate(); a.setActivationPolicy(.regular); a.delegate = d; withExtendedLifetime(d) { a.run() }; exit(0) }

    public func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.mainMenu = menus(); model.macIsDark = isDark; looks = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in DispatchQueue.main.async { guard let self else { return }; self.model.macIsDark = self.isDark } }
        open(); model.begin()
    }
    private var isDark: Bool { NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    public func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { if !v { open() }; return true }
    public func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    public func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }
    private func open() {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "Scintora"; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false; w.contentMinSize = NSSize(width: 860, height: 480); w.collectionBehavior = .fullScreenPrimary; w.delegate = self
        w.contentView = NSHostingView(rootView: MainView(model)); w.center(); w.setFrameAutosaveName("main"); window = w; w.makeKeyAndOrderFront(nil); NSApp.activate()
    }

    // MARK: Menus

    private func menus() -> NSMenu {
        let bar = NSMenu()
        func menu(_ t: String, _ items: [NSMenuItem]) -> NSMenu { let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(); i.submenu = m; bar.addItem(i); return m }
        func mine(_ t: String, _ s: Selector, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem { let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.keyEquivalentModifierMask = mods; i.target = self; i.tag = tag; return i }
        func theirs(_ t: String, _ s: Selector, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem { let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i }
        let line = NSMenuItem.separator
        _ = menu("Scintora", [theirs("About Scintora", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), line(), mine("Settings…", #selector(showSettings), ","), line(), theirs("Hide Scintora", #selector(NSApplication.hide(_:)), "h"), theirs("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), line(), theirs("Quit Scintora", #selector(NSApplication.terminate(_:)), "q")])
        _ = menu("Session", [mine("New Session", #selector(newSession), "t"), mine("Rename", #selector(rename)), line(), mine("Interrupt", #selector(interrupt), "."), mine("Clear", #selector(clear), "k"), mine("Reset Display", #selector(resetDisplay), "r", [.command, .option]), line(), mine("Restart…", #selector(restart)), mine("Delete…", #selector(remove)), line(), theirs("Close Window", #selector(NSWindow.performClose(_:)), "w")])
        _ = menu("Edit", [theirs("Cut", #selector(NSText.cut(_:)), "x"), theirs("Copy", #selector(NSText.copy(_:)), "c"), theirs("Paste", #selector(NSText.paste(_:)), "v"), theirs("Select All", #selector(NSText.selectAll(_:)), "a")])
        _ = menu("View", [mine("Bigger", #selector(bigger), "+"), mine("Smaller", #selector(smaller), "-"), mine("Usual Size", #selector(usual), "0"), line(), theirs("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        NSApp.windowsMenu = menu("Window", [theirs("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), theirs("Zoom", #selector(NSWindow.performZoom(_:))), line(), mine("Next Session", #selector(next), "]", [.command, .shift]), mine("Previous Session", #selector(previous), "[", [.command, .shift])] + (1...9).map { mine("Session \($0)", #selector(go(_:)), "\($0)", tag: $0 - 1) })
        return bar
    }
    public func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(rename), #selector(restart), #selector(remove): model.chosen != nil
        case #selector(interrupt), #selector(clear), #selector(resetDisplay): model.feed != nil
        case #selector(go(_:)): i.tag < model.book.groups.reduce(0) { $0 + $1.sessions.count }
        default: true
        }
    }
    @objc private func showSettings() { open(); model.page = .settings }
    @objc private func newSession() { open(); model.new() }
    @objc private func rename() { open(); model.page = .terminal; model.renaming = model.book.chosen }
    @objc private func interrupt() { model.interrupt() }
    @objc private func clear() { model.clear() }
    @objc private func resetDisplay() { model.resetDisplay() }
    @objc private func restart() { open(); model.question = model.book.chosen.map { .restart($0) } }
    @objc private func remove() { open(); model.question = model.book.chosen.map { .delete($0) } }
    @objc private func bigger() { model.settings.fontSize = min(48, model.settings.fontSize + 1) }
    @objc private func smaller() { model.settings.fontSize = max(8, model.settings.fontSize - 1) }
    @objc private func usual() { model.settings.fontSize = AppSettings().fontSize }
    @objc private func next() { model.step(1) }
    @objc private func previous() { model.step(-1) }
    @objc private func go(_ i: NSMenuItem) { open(); model.choose(number: i.tag) }
}
