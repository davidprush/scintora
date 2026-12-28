// The picture of a screen: what the engine hands to the renderer, with no knowledge of either.
import Foundation

public struct CellMarks: OptionSet, Sendable, Hashable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }
    public static let bold = CellMarks(rawValue: 1), italic = CellMarks(rawValue: 2), faint = CellMarks(rawValue: 4), strike = CellMarks(rawValue: 8), overline = CellMarks(rawValue: 16)
    public static let ground = CellMarks(rawValue: 32), blink = CellMarks(rawValue: 64), hidden = CellMarks(rawValue: 128)
}
public enum Underline: UInt8, Sendable { case none, single, double, curly, dotted, dashed }

public struct FrameCell: Equatable, Sendable {
    /// The character, or 0 when empty. When cluster is not nil it holds the whole joined character, such as an emoji with a skin tone.
    public var scalar: UInt32 = 0
    public var cluster: String?
    public var ink: UInt32 = 0, ground: UInt32 = 0, lineInk: UInt32 = 0
    public var marks: CellMarks = []
    public var underline: Underline = .none
    /// 1 for an ordinary cell, 2 for a wide one, 0 for the place a wide one covers.
    public var width: UInt8 = 1
    public init() {}
}
public struct FrameRow: Equatable, Sendable {
    public var cells: [FrameCell] = []
    public var selected: ClosedRange<Int>?
    public init() {}
}
public enum CursorShape: Sendable, Equatable { case block, bar, underline, hollow }
public struct FrameCursor: Equatable, Sendable {
    public var column: Int, row: Int, shape: CursorShape, blinks: Bool, wide: Bool
    public init(column: Int, row: Int, shape: CursorShape, blinks: Bool = false, wide: Bool = false) { self.column = column; self.row = row; self.shape = shape; self.blinks = blinks; self.wide = wide }
}
public struct ScreenFrame: Sendable {
    public var columns = 0, rows = 0
    public var lines: [FrameRow] = []
    /// Rows that changed since the renderer last drew.
    public var changed: Set<Int> = []
    public var cursor: FrameCursor?
    public var colors: TerminalColors
    /// Scrollback: all rows, the first one shown, and how many are shown.
    public var total = 0, offset = 0
    /// Sub-pixel vertical scroll offset in points (`0 ..< cellHeight`). 0 when aligned to row boundaries.
    public var scrollOffset: Float = 0
    /// Guard rows above (row `offset - 1`) and below (row `offset + rows`) the visible viewport when `scrollOffset != 0`.
    public var guardAbove: FrameRow?
    public var guardBelow: FrameRow?
    /// Discreet command blocks tracked for this terminal screen.
    public var blocks: [CommandBlock] = []
    /// ID of the currently clicked/selected command block, if any.
    public var selectedBlockID: UInt64?
    /// True when the terminal is currently displaying the alternate screen (e.g. vim, btop, less).
    public var onAlternateScreen = false
    public init(colors: TerminalColors) { self.colors = colors }
    public var scrolledBack: Bool { offset + rows < total || scrollOffset > 0 }
}
