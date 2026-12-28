// Discreet command blocks: semantic OSC 133 prompt/command/output boundaries with heuristic fallback.
import Foundation

/// Which slice of a command block to copy to the clipboard.
public enum BlockCopyPart: String, Sendable, Equatable {
    case command
    case output
    case full
}

/// One command and its output, tracked by absolute row indices across scrollback and viewport.
public struct CommandBlock: Codable, Equatable, Hashable, Sendable, Identifiable {
    public enum Source: String, Codable, Sendable, Hashable {
        case semantic
        case heuristic
    }

    public var id: UInt64
    /// First absolute row of the prompt (0 = oldest row currently in scrollback).
    public var promptStartRow: Int
    /// First absolute row of the typed command (usually equal to promptStartRow).
    public var commandStartRow: Int
    /// First absolute row of command output, or nil when no output has started yet.
    public var outputStartRow: Int?
    /// Last inclusive absolute row belonging to this block.
    public var endRow: Int
    /// Exit status reported by OSC 133;D, if available.
    public var exitCode: Int32?
    /// Optional command line reported by OSC 133;C or parsed heuristically.
    public var commandText: String?
    /// True once OSC 133;D or a subsequent prompt has closed this block.
    public var isComplete: Bool
    public var source: Source

    public init(
        id: UInt64,
        promptStartRow: Int,
        commandStartRow: Int? = nil,
        outputStartRow: Int? = nil,
        endRow: Int? = nil,
        exitCode: Int32? = nil,
        commandText: String? = nil,
        isComplete: Bool = false,
        source: Source = .semantic
    ) {
        self.id = id
        self.promptStartRow = promptStartRow
        self.commandStartRow = commandStartRow ?? promptStartRow
        self.outputStartRow = outputStartRow
        self.endRow = endRow ?? promptStartRow
        self.exitCode = exitCode
        self.commandText = commandText
        self.isComplete = isComplete
        self.source = source
    }

    /// Inclusive absolute row range covered by this block.
    public var rowRange: ClosedRange<Int> {
        let low = max(0, promptStartRow)
        return low...max(low, endRow)
    }

    /// True if the given absolute row falls inside this block.
    public func contains(absoluteRow: Int) -> Bool {
        rowRange.contains(absoluteRow)
    }

    /// True when this block represents a real command (completed or has started output), not an empty idle prompt.
    public var isSelectable: Bool {
        isComplete || outputStartRow != nil || (commandText?.isEmpty == false)
    }

    /// Shifts all row indices down by `trimmed` rows after scrollback eviction.
    /// Returns nil when the entire block has scrolled off the top.
    public func shifted(by trimmed: Int) -> CommandBlock? {
        guard trimmed > 0 else { return self }
        let newEnd = endRow - trimmed
        guard newEnd >= 0 else { return nil }
        var copy = self
        copy.promptStartRow = max(0, promptStartRow - trimmed)
        copy.commandStartRow = max(0, commandStartRow - trimmed)
        if let out = outputStartRow {
            copy.outputStartRow = max(0, out - trimmed)
        }
        copy.endRow = newEnd
        return copy
    }
}
