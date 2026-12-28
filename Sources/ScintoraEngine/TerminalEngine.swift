// What a terminal can do. The rest of the app knows only this, so the engine behind it can be replaced.
import Foundation
import ScintoraCore

public struct KeyPress: Sendable {
    public enum Action: Sendable { case press, again, release }
    public struct Mods: OptionSet, Sendable { public let rawValue: UInt16; public init(rawValue: UInt16) { self.rawValue = rawValue }
        public static let shift = Mods(rawValue: 1), control = Mods(rawValue: 2), option = Mods(rawValue: 4), command = Mods(rawValue: 8), capsLock = Mods(rawValue: 16) }
    public var action: Action, keyCode: UInt16, mods: Mods, text: String, plain: UInt32
    /// keyCode is the Mac's own number of the key. plain is the character of the key without any modifier.
    public init(_ action: Action = .press, keyCode: UInt16, mods: Mods = [], text: String = "", plain: UInt32 = 0) { self.action = action; self.keyCode = keyCode; self.mods = mods; self.text = text; self.plain = plain }
}
public struct MouseMove: Sendable {
    public enum Kind: Sendable { case press, release, move }
    public enum Button: Sendable { case none, left, right, middle, wheelUp, wheelDown }
    public var kind: Kind, button: Button, column: Double, row: Double, mods: KeyPress.Mods
    public init(_ kind: Kind, _ button: Button, column: Double, row: Double, mods: KeyPress.Mods = []) { self.kind = kind; self.button = button; self.column = column; self.row = row; self.mods = mods }
}
public enum TerminalMode: UInt16, Sendable { case applicationCursor = 1, mouseSGR = 1006, focus = 1004, bracketedPaste = 2004, synchronized = 2026, alternateScroll = 1007 }
/// Choices that change how the same screen is shown and how keys are written.
public struct EngineLook: Equatable, Sendable {
    /// Bold text in one of the first eight colours uses the bright one.
    public var brightBold = false
    /// Off shows every program's text in the terminal's own two colours.
    public var ansiColors = true
    public var optionIsMeta = false, keypadMode = true
    public init() {}
}
public enum ScrollTo: Sendable { case top, bottom, by(Int), row(Int) }
public enum SelectionStep: Sendable { case letter, word, line }

/// One terminal. It is not safe to use from two threads at once; whoever owns it keeps it on one queue.
public protocol TerminalEngine: AnyObject {
    var columns: Int { get }
    var rows: Int { get }
    var scrollbackRows: Int { get }
    var blocks: [CommandBlock] { get }
    var title: String { get }
    var folder: String { get }
    var onAlternateScreen: Bool { get }
    var wantsMouse: Bool { get }
    /// Answers the terminal owes to a program's question. Only the holder sends them on, so that two windows never answer twice.
    var onReply: ((Data) -> Void)? { get set }
    var onBell: (() -> Void)? { get set }

    func write(_ data: Data)
    func resize(columns: Int, rows: Int, cellWidth: Int, cellHeight: Int)
    func reset()
    func setColors(_ c: TerminalColors)
    func mode(_ m: TerminalMode) -> Bool

    var look: EngineLook { get set }
    /// The cursor that is used when a program doesn't ask for another.
    func setCursor(_ c: CursorChoice, blinks: Bool)
    /// Nil keeps every line.
    func limitScrollback(_ lines: Int?)
    /// Selects the next or the previous match, brings it into view and says which of how many it is.
    func find(_ text: String, back: Bool) -> (number: Int, of: Int)?
    func endFind()

    /// Brings a frame up to date and says whether anything in it changed.
    @discardableResult func update(_ f: inout ScreenFrame) -> Bool
    func scroll(_ to: ScrollTo)

    func select(from: (column: Int, row: Int), to: (column: Int, row: Int), _ step: SelectionStep)
    func selectAll()
    func clearSelection()
    func selectedText() -> String?
    func text(scrollback: Bool) -> String
    func restoreBlocks(_ blocks: [CommandBlock])
    func block(atViewportRow row: Int) -> CommandBlock?
    func blockText(_ block: CommandBlock, part: BlockCopyPart) -> String
    func selectBlock(_ block: CommandBlock)

    func encode(_ k: KeyPress) -> Data
    func encode(_ m: MouseMove, cellWidth: Int, cellHeight: Int) -> Data
    func encodePaste(_ s: String) -> Data

    /// An exact copy of everything: both screens, scrollback, modes and a half-received sequence.
    func snapshot() throws -> Data
    /// The same screen as ordinary terminal output, for a copy made by another version of the engine.
    func replay() -> Data
}
public struct EngineError: Error, CustomStringConvertible { public let description: String; public init(_ s: String) { description = s } }

public extension TerminalEngine {
    var scrollbackRows: Int { 0 }
    var blocks: [CommandBlock] { [] }
    func restoreBlocks(_ blocks: [CommandBlock]) {}
    func block(atViewportRow row: Int) -> CommandBlock? { nil }
    func blockText(_ block: CommandBlock, part: BlockCopyPart) -> String { "" }
    func selectBlock(_ block: CommandBlock) {}
}
