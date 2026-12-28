// What the app can do from the keyboard, and the keys that do it. All of them can be changed in Settings.
import Foundation

public struct Shortcut: Codable, Equatable, Hashable, Sendable {
    public struct Mods: OptionSet, Codable, Hashable, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
        public static let shift = Mods(rawValue: 1), control = Mods(rawValue: 2), option = Mods(rawValue: 4), command = Mods(rawValue: 8) }
    /// The character without modifiers in lower case, or a name such as "f5", "left" or "return".
    public var key: String, mods: Mods
    public init(_ key: String = "", _ mods: Mods = []) { self.key = key; self.mods = mods }
    public var isEmpty: Bool { key.isEmpty }
    public static let named: [(name: String, code: UInt16, sign: String, scalar: UInt32)] = [("return", 36, "↩", 13), ("tab", 48, "⇥", 9), ("space", 49, "Space", 32), ("delete", 51, "⌫", 8), ("escape", 53, "⎋", 27), ("forwarddelete", 117, "⌦", 0xf728), ("left", 123, "←", 0xf702), ("right", 124, "→", 0xf703), ("down", 125, "↓", 0xf701), ("up", 126, "↑", 0xf700), ("home", 115, "↖", 0xf729), ("end", 119, "↘", 0xf72b), ("pageup", 116, "⇞", 0xf72c), ("pagedown", 121, "⇟", 0xf72d)]
        + [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].enumerated().map { ("f\($0.offset + 1)", UInt16($0.element), "F\($0.offset + 1)", 0xf704 + UInt32($0.offset)) }
    /// As menus write it, such as ⇧⌘D.
    public var sign: String { isEmpty ? "None" : (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "") + (mods.contains(.shift) ? "⇧" : "") + (mods.contains(.command) ? "⌘" : "") + (Self.named.first { $0.name == key }?.sign ?? key.uppercased()) }
    /// What AppKit's menus want.
    public var menuKey: String { Self.named.first { $0.name == key }.flatMap { Unicode.Scalar($0.scalar).map { String($0) } } ?? key }
}
public enum AppCommand: String, CaseIterable, Codable, Sendable {
    case newSession, newPrivate, newGroup, rename, ask, interrupt, clear, resetDisplay, restart, delete, closeWindow
    case copy, paste, selectAll, find, findNext, findPrevious
    case splitRight, splitDown, closePane, nextPane, previousPane, nextSession, previousSession, previousBlock, nextBlock, toggleSidebar, toggleTopBar, toggleExpand, bigger, smaller, usualSize, settings
    public var title: String { switch self { case .newSession: "New Session"; case .newPrivate: "New Private Session"; case .newGroup: "New Group"; case .rename: "Rename"; case .ask: "Ask in Plain English"; case .interrupt: "Interrupt"; case .clear: "Clear"; case .resetDisplay: "Reset Display"; case .restart: "Restart…"; case .delete: "Delete…"; case .closeWindow: "Close Window"
        case .copy: "Copy"; case .paste: "Paste"; case .selectAll: "Select All"; case .find: "Find…"; case .findNext: "Find Next"; case .findPrevious: "Find Previous"
        case .splitRight: "Split Right"; case .splitDown: "Split Down"; case .closePane: "Close Pane"; case .nextPane: "Next Pane"; case .previousPane: "Previous Pane"; case .nextSession: "Next Session"; case .previousSession: "Previous Session"; case .previousBlock: "Previous Block"; case .nextBlock: "Next Block"; case .toggleSidebar: "Hide Sessions Sidebar"; case .toggleTopBar: "Hide Top Bar"; case .toggleExpand: "Expand Terminal"; case .bigger: "Bigger Text"; case .smaller: "Smaller Text"; case .usualSize: "Usual Text Size"; case .settings: "Settings…" } }
    public enum Group: String, CaseIterable, Sendable { case session = "Session", edit = "Edit", view = "View" }
    public var group: Group { switch self { case .newSession, .newPrivate, .newGroup, .rename, .ask, .interrupt, .clear, .resetDisplay, .restart, .delete, .closeWindow: .session; case .copy, .paste, .selectAll, .find, .findNext, .findPrevious: .edit; default: .view } }
    public var usual: Shortcut { switch self {
        case .newSession: Shortcut("t", .command); case .newPrivate: Shortcut("n", [.command, .shift]); case .newGroup: Shortcut(); case .rename: Shortcut("r", [.command, .shift]); case .ask: Shortcut("i", .command); case .interrupt: Shortcut(".", .command); case .clear: Shortcut("k", .command); case .resetDisplay: Shortcut("r", [.command, .option]); case .restart: Shortcut("r", [.command, .control]); case .delete: Shortcut("delete", .command); case .closeWindow: Shortcut("w", .command)
        case .copy: Shortcut("c", .command); case .paste: Shortcut("v", .command); case .selectAll: Shortcut("a", .command); case .find: Shortcut("f", .command); case .findNext: Shortcut("g", .command); case .findPrevious: Shortcut("g", [.command, .shift])
        case .splitRight: Shortcut("d", .command); case .splitDown: Shortcut("d", [.command, .shift]); case .closePane: Shortcut("w", [.command, .shift]); case .nextPane: Shortcut("right", [.command, .option]); case .previousPane: Shortcut("left", [.command, .option]); case .nextSession: Shortcut("]", [.command, .shift]); case .previousSession: Shortcut("[", [.command, .shift]); case .previousBlock: Shortcut("up", .command); case .nextBlock: Shortcut("down", .command); case .toggleSidebar: Shortcut("s", [.command, .option]); case .toggleTopBar: Shortcut("t", [.command, .option]); case .toggleExpand: Shortcut("e", [.command, .option])
        case .bigger: Shortcut("+", .command); case .smaller: Shortcut("-", .command); case .usualSize: Shortcut("0", .command); case .settings: Shortcut(",", .command) } }
}
