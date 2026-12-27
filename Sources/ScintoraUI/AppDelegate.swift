// The app's life: one window, the menus, and nothing that ends a session.
import AppKit
import CoreAudio
import SwiftUI
import ScintoraCore
import ScintoraHolder

@MainActor public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let model = AppModel(bundled: Bundle.main.url(forAuxiliaryExecutable: "scintora-holder"))
    private var window: NSWindow?, looks: NSKeyValueObservation?
    public static func run() -> Never { let a = NSApplication.shared, d = AppDelegate(); a.setActivationPolicy(.regular); a.delegate = d; withExtendedLifetime(d) { a.run() }; exit(0) }

    public func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.mainMenu = menus(); model.keysChanged = { [weak self] in guard let self else { return }; NSApp.mainMenu = self.menus() }; model.onBringToFront = { [weak self] in self?.open() }
        model.macIsDark = isDark; looks = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in DispatchQueue.main.async { guard let self else { return }; self.model.macIsDark = self.isDark } }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.model.lookForModels() } }
        open(); model.begin()
    }
    private var isDark: Bool { NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    public func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { if !v { open() }; return true }
    public func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    public func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }
    /// Nobody can compare digits without a window.
    public func windowWillClose(_ n: Notification) {
        if model.pairing { model.closePairing() }
        if let w = n.object as? NSWindow ?? window { persistWindowFrame(w) }
        model.flushPendingSaves()
    }
    public func windowDidResize(_ n: Notification) { if let w = n.object as? NSWindow ?? window { persistWindowFrame(w) } }
    public func windowDidMove(_ n: Notification) { if let w = n.object as? NSWindow ?? window { persistWindowFrame(w) } }
    private func persistWindowFrame(_ w: NSWindow) {
        let f = w.frame
        model.recordWindowFrame(WindowFrame(x: f.origin.x.rounded(), y: f.origin.y.rounded(), width: f.size.width.rounded(), height: f.size.height.rounded()))
        w.saveFrame(usingName: "main")
    }
    public func application(_ application: NSApplication, open urls: [URL]) { open(); for u in urls { _ = model.handle(url: u) } }
    public func applicationWillTerminate(_ n: Notification) { if let w = window { persistWindowFrame(w) }; model.stopBridge(); model.flushPendingSaves(); model.stopModels() }
    public func applicationDidBecomeActive(_ n: Notification) { model.cameToFront() }
    public func windowDidBecomeKey(_ n: Notification) { model.inFront = true }
    public func windowDidResignKey(_ n: Notification) { model.inFront = false }
    private func open() {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        let w = AppWindow.make(model); w.delegate = self; w.center(); _ = w.setFrameAutosaveName("main")
        if let wf = model.settings.general.windowFrame, wf.isValid {
            let rect = NSRect(x: wf.x, y: wf.y, width: wf.width, height: wf.height)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) { w.setFrame(rect, display: true) }
        }
        window = w; w.makeKeyAndOrderFront(nil); NSApp.activate()
    }

    // MARK: Menus

    /// Made again whenever the person changes a key.
    private func menus() -> NSMenu {
        let bar = NSMenu()
        func menu(_ t: String, _ items: [NSMenuItem]) -> NSMenu { let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(); i.submenu = m; bar.addItem(i); return m }
        func theirs(_ t: String, _ s: Selector, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem { let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i }
        func keyed(_ c: AppCommand, _ i: NSMenuItem) -> NSMenuItem { let k = model.settings.shortcut(c); i.keyEquivalent = k.menuKey; i.keyEquivalentModifierMask = k.mods.flags; return i }
        func mine(_ c: AppCommand) -> NSMenuItem { let i = NSMenuItem(title: model.menuTitle(for: c), action: #selector(run(_:)), keyEquivalent: ""); i.target = self; i.representedObject = c.rawValue; return keyed(c, i) }
        let line = NSMenuItem.separator
        _ = menu("Scintora", [theirs("About Scintora", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), line(), mine(.settings), line(), theirs("Hide Scintora", #selector(NSApplication.hide(_:)), "h"), theirs("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), line(), theirs("Quit Scintora", #selector(NSApplication.terminate(_:)), "q")])
        _ = menu("Session", [mine(.newSession), mine(.newPrivate), mine(.newGroup), mine(.rename), line(), mine(.ask), mine(.interrupt), mine(.clear), mine(.resetDisplay), line(), mine(.restart), mine(.delete), line(), keyed(.closeWindow, theirs("Close Window", #selector(NSWindow.performClose(_:))))])
        _ = menu("Edit", [theirs("Undo", Selector(("undo:")), "z"), theirs("Redo", Selector(("redo:")), "z", [.command, .shift]), theirs("Cut", #selector(NSText.cut(_:)), "x"), keyed(.copy, theirs("Copy", #selector(NSText.copy(_:)))), keyed(.paste, theirs("Paste", #selector(NSText.paste(_:)))), keyed(.selectAll, theirs("Select All", #selector(NSText.selectAll(_:)))), line(), mine(.find), mine(.findNext), mine(.findPrevious)])
        _ = menu("View", [mine(.toggleSidebar), mine(.toggleTopBar), mine(.toggleExpand), line(), mine(.splitRight), mine(.splitDown), mine(.closePane), mine(.nextPane), mine(.previousPane), line(), mine(.bigger), mine(.smaller), mine(.usualSize), line(), theirs("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        NSApp.windowsMenu = menu("Window", [theirs("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), theirs("Zoom", #selector(NSWindow.performZoom(_:))), line(), mine(.nextSession), mine(.previousSession)] + (model.settings.general.numberKeys ? (1...9).map { let i = NSMenuItem(title: "Session \($0)", action: #selector(go(_:)), keyEquivalent: "\($0)"); i.target = self; i.tag = $0 - 1; return i } : []))
        return bar
    }
    private func command(_ i: NSMenuItem) -> AppCommand? { (i.representedObject as? String).flatMap(AppCommand.init) }
    public func validateMenuItem(_ i: NSMenuItem) -> Bool { if i.action == #selector(go(_:)) { return i.tag < model.book.count }; if let c = command(i) { i.title = model.menuTitle(for: c); return model.can(c) }; return true }
    @objc private func run(_ i: NSMenuItem) { guard let c = command(i) else { return }; open(); model.run(c) }
    @objc private func go(_ i: NSMenuItem) { open(); model.choose(number: i.tag) }
}
extension Shortcut.Mods { var flags: NSEvent.ModifierFlags { var f: NSEvent.ModifierFlags = []; if contains(.shift) { f.insert(.shift) }; if contains(.control) { f.insert(.control) }; if contains(.option) { f.insert(.option) }; if contains(.command) { f.insert(.command) }; return f } }

/// The one window. It has no colour of its own, so the materials in it show what is behind.
@MainActor public enum AppWindow {
    public static func make(_ m: AppModel, _ kind: NSWindow.Type = NSWindow.self) -> NSWindow {
        let w = kind.init(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "Scintora"; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false; w.contentMinSize = NSSize(width: 860, height: 480); w.collectionBehavior = .fullScreenPrimary
        w.isOpaque = false; w.backgroundColor = .clear; w.contentView = NSHostingView(rootView: MainView(m)); return w
    }
}
/// Whether the Mac's sound is off.
enum Volume {
    static var isMuted: Bool {
        func read<T: BitwiseCopyable>(_ on: AudioObjectID, _ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ zero: T) -> T? { var a = AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain), v = zero, n = UInt32(MemoryLayout<T>.size); return AudioObjectGetPropertyData(on, &a, 0, nil, &n, &v) == noErr ? v : nil }
        guard let d = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, AudioObjectID(0)) else { return true }
        return read(d, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, UInt32(0)) == 1
    }
}

