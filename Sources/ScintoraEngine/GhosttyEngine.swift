// The terminal engine: Ghostty's libghostty-vt, wrapped so nothing outside this file sees its C types.
import Foundation
import GhosttyVt
import ScintoraCore

public final class GhosttyEngine: TerminalEngine, @unchecked Sendable {
    public static let library = "libghostty-vt 1.1.0"
    private final class Hooks { var reply: ((Data) -> Void)?, bell: (() -> Void)?, semanticPrompt: ((GhosttyTerminalSemanticPrompt) -> Void)?, size = GhosttySizeReportSize() }
    private var t: GhosttyTerminal
    private var state: GhosttyRenderState?, rowsAt: GhosttyRenderStateRowIterator?, cellsAt: GhosttyRenderStateRowCells?
    private var keys: GhosttyKeyEncoder?, key: GhosttyKeyEvent?, mice: GhosttyMouseEncoder?, mouse: GhosttyMouseEvent?
    private let hooks = Hooks()
    private var colors: TerminalColors
    private var fresh = true, search: GhosttySearch?, needle = ""
    private var _blocks: [CommandBlock] = [], nextBlockID: UInt64 = 1
    private var sawSemanticPrompt = false, scrollbackLimit: Int? = 100_000, lastHeuristicScanRow = -1
    public var look = EngineLook() { didSet { if look != oldValue { fresh = true } } }
    private static let keep = 1 << 20, version = Array("Scintora".utf8).withUnsafeBufferPointer { b in let p = UnsafeMutablePointer<UInt8>.allocate(capacity: b.count); p.initialize(from: b.baseAddress!, count: b.count); return UInt(bitPattern: p) }, versionLength = 8

    public var onReply: ((Data) -> Void)? { get { hooks.reply } set { hooks.reply = newValue } }
    public var onBell: (() -> Void)? { get { hooks.bell } set { hooks.bell = newValue } }

    public convenience init(columns: Int, rows: Int, scrollback: Int = 100_000, colors: TerminalColors = Theme.dark.terminal) throws {
        var t: GhosttyTerminal?
        guard ghostty_terminal_new(nil, &t, UInt16(clamping: max(1, columns)), UInt16(clamping: max(1, rows))) == GHOSTTY_SUCCESS, let t else { throw EngineError("The terminal engine could not start.") }
        try self.init(t, scrollback: scrollback, colors: colors)
    }
    /// Restores a copy. Throws when the copy was made in a form this version can't read.
    public convenience init(snapshot: Data, scrollback: Int = 100_000, colors: TerminalColors = Theme.dark.terminal) throws {
        var t: GhosttyTerminal?
        let r: GhosttyResult = snapshot.withUnsafeBytes { b in
            var d: GhosttySnapshotDecoder?
            guard ghostty_snapshot_decoder_new_buf(nil, &d, b.bindMemory(to: UInt8.self).baseAddress, b.count) == GHOSTTY_SUCCESS else { return GHOSTTY_INVALID_VALUE }
            defer { ghostty_snapshot_decoder_free(d) }
            var yes = true, most = Self.keep
            ghostty_snapshot_decoder_set(d, GHOSTTY_SNAPSHOT_DECODER_OPT_COMPRESS_HISTORY, &yes)
            ghostty_snapshot_decoder_set(d, GHOSTTY_SNAPSHOT_DECODER_OPT_MAX_CONTINUATION_BYTES, &most)
            ghostty_snapshot_decoder_set(d, GHOSTTY_SNAPSHOT_DECODER_OPT_RETAIN_CONTINUATION, &yes)
            return ghostty_snapshot_decoder_decode(d, &t)
        }
        guard r == GHOSTTY_SUCCESS, let t else { throw EngineError("The saved screen could not be read (\(r.rawValue)).") }
        try self.init(t, scrollback: scrollback, colors: colors)
    }
    private init(_ t: GhosttyTerminal, scrollback: Int, colors: TerminalColors) throws {
        self.t = t; self.colors = colors
        guard ghostty_render_state_new(nil, &state) == GHOSTTY_SUCCESS, ghostty_render_state_row_iterator_new(nil, &rowsAt) == GHOSTTY_SUCCESS, ghostty_render_state_row_cells_new(nil, &cellsAt) == GHOSTTY_SUCCESS,
              ghostty_key_encoder_new(nil, &keys) == GHOSTTY_SUCCESS, ghostty_key_event_new(nil, &key) == GHOSTTY_SUCCESS, ghostty_mouse_encoder_new(nil, &mice) == GHOSTTY_SUCCESS, ghostty_mouse_event_new(nil, &mouse) == GHOSTTY_SUCCESS else { throw EngineError("The terminal engine is out of memory.") }
        var bytes = Int.max, lines = max(0, scrollback), keep = Self.keep
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &bytes)
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &lines)
        if scrollback == 0 { bytes = 0; ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &bytes) }
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_CONTINUATION_MAX_BYTES, &keep)
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(hooks).toOpaque())
        let reply: GhosttyTerminalWritePtyFn = { _, user, data, n in guard let user, let data, n > 0 else { return }; Unmanaged<Hooks>.fromOpaque(user).takeUnretainedValue().reply?(Data(bytes: data, count: n)) }
        let bell: GhosttyTerminalBellFn = { _, user in guard let user else { return }; Unmanaged<Hooks>.fromOpaque(user).takeUnretainedValue().bell?() }
        let size: GhosttyTerminalSizeFn = { _, user, out in guard let user, let out else { return false }; out.pointee = Unmanaged<Hooks>.fromOpaque(user).takeUnretainedValue().size; return out.pointee.cell_width > 0 }
        let name: GhosttyTerminalXtversionFn = { _, _ in GhosttyString(ptr: UnsafePointer(bitPattern: GhosttyEngine.version), len: GhosttyEngine.versionLength) }
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_WRITE_PTY, unsafeBitCast(reply, to: UnsafeRawPointer.self))
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_BELL, unsafeBitCast(bell, to: UnsafeRawPointer.self))
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SIZE, unsafeBitCast(size, to: UnsafeRawPointer.self))
        let semantic: GhosttyTerminalSemanticPromptFn = { _, user, ev in guard let user, let ev else { return }; Unmanaged<Hooks>.fromOpaque(user).takeUnretainedValue().semanticPrompt?(ev.pointee) }
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_XTVERSION, unsafeBitCast(name, to: UnsafeRawPointer.self))
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SEMANTIC_PROMPT, unsafeBitCast(semantic, to: UnsafeRawPointer.self))
        scrollbackLimit = scrollback
        hooks.semanticPrompt = { [weak self] ev in self?.handleSemanticPrompt(ev) }
        hooks.size.columns = UInt16(clamping: columns); hooks.size.rows = UInt16(clamping: rows)
        setColors(colors)
    }
    deinit {
        ghostty_search_free(search)
        ghostty_mouse_event_free(mouse); ghostty_mouse_encoder_free(mice); ghostty_key_event_free(key); ghostty_key_encoder_free(keys)
        ghostty_render_state_row_cells_free(cellsAt); ghostty_render_state_row_iterator_free(rowsAt); ghostty_render_state_free(state); ghostty_terminal_free(t)
    }

    // MARK: State

    private func number<T: BitwiseCopyable>(_ d: GhosttyTerminalData, _ zero: T) -> T { var v = zero; return ghostty_terminal_get(t, d, &v) == GHOSTTY_SUCCESS ? v : zero }
    private func string(_ d: GhosttyTerminalData) -> String { let s = number(d, GhosttyString()); guard let p = s.ptr, s.len > 0 else { return "" }; return String(decoding: UnsafeBufferPointer(start: p, count: s.len), as: UTF8.self) }
    public var columns: Int { Int(number(GHOSTTY_TERMINAL_DATA_COLS, UInt16(0))) }
    public var rows: Int { Int(number(GHOSTTY_TERMINAL_DATA_ROWS, UInt16(0))) }
    public var scrollbackRows: Int { number(GHOSTTY_TERMINAL_DATA_SCROLLBACK_ROWS, 0) }
    public var title: String { string(GHOSTTY_TERMINAL_DATA_TITLE) }
    public var folder: String { let s = string(GHOSTTY_TERMINAL_DATA_PWD); return s.hasPrefix("file:") ? URL(string: s)?.path(percentEncoded: false) ?? "" : s }
    public var onAlternateScreen: Bool { number(GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, GHOSTTY_TERMINAL_SCREEN_PRIMARY) == GHOSTTY_TERMINAL_SCREEN_ALTERNATE }
    public var wantsMouse: Bool { number(GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, false) }
    public func mode(_ m: TerminalMode) -> Bool { var c = GhosttyTerminalModeConfig(mode: m.rawValue, value: false); return ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_MODE, &c) == GHOSTTY_SUCCESS && c.value }

    private static let risSequence = Data([0x1b, 0x63]) // ESC c (RIS)
    private static let clearScrollbackSequence = Data([0x1b, 0x5b, 0x33, 0x4a]) // CSI 3 J
    private static let clearScreenSequence = Data([0x1b, 0x5b, 0x32, 0x4a]) // CSI 2 J
    private enum SequenceCarry { case ground, escape, csi }
    private var sequenceCarry = SequenceCarry.ground
    private var csiParams: [UInt8] = []
    private var csiOverflow = false
    private var sawClearScreenPendingScrollback = false

    public func write(_ data: Data) {
        guard !data.isEmpty else { return }
        // Observe ESC c, CSI 2 J and CSI 3 J across PTY read boundaries.
        // Bytes are still delivered to the terminal unchanged; the scanner only
        // decides where a completed reset or paired clear should drop old blocks.
        let bytes = [UInt8](data)
        var segmentStart = 0
        for index in bytes.indices {
            let b = bytes[index]
            var wipeBlocks = false
            switch sequenceCarry {
            case .ground:
                if b == 0x1b {
                    sequenceCarry = .escape
                } else if sawClearScreenPendingScrollback, b == 0x0a {
                    sawClearScreenPendingScrollback = false
                }
            case .escape:
                if b == 0x5b {
                    sequenceCarry = .csi
                    csiParams.removeAll(keepingCapacity: true)
                    csiOverflow = false
                } else if b == 0x63 {
                    if !onAlternateScreen { wipeBlocks = true }
                    sequenceCarry = .ground
                } else if b == 0x1b {
                    sequenceCarry = .escape
                } else {
                    sequenceCarry = .ground
                }
            case .csi:
                if (0x30...0x3f).contains(b) || (0x20...0x2f).contains(b) {
                    if csiParams.count < 8 { csiParams.append(b) } else { csiOverflow = true }
                } else if (0x40...0x7e).contains(b) {
                    if !csiOverflow, !onAlternateScreen, b == 0x4a {
                        if csiParams == [0x32] {
                            sawClearScreenPendingScrollback = true
                        } else if csiParams == [0x33], sawClearScreenPendingScrollback {
                            wipeBlocks = true
                        }
                    }
                    sequenceCarry = .ground
                    csiParams.removeAll(keepingCapacity: true)
                    csiOverflow = false
                } else if b == 0x1b {
                    sequenceCarry = .escape
                    csiParams.removeAll(keepingCapacity: true)
                    csiOverflow = false
                } else {
                    sequenceCarry = .ground
                    csiParams.removeAll(keepingCapacity: true)
                    csiOverflow = false
                }
            }
            if wipeBlocks {
                let end = index + 1
                if end > segmentStart {
                    writeChunk(Data(bytes[segmentStart..<end]))
                }
                if !onAlternateScreen {
                    _blocks.removeAll()
                    lastHeuristicScanRow = -1
                    sawClearScreenPendingScrollback = false
                }
                segmentStart = end
            }
        }
        if segmentStart < bytes.count {
            writeChunk(Data(bytes[segmentStart..<bytes.count]))
        }
    }

    private func writeChunk(_ data: Data) {
        let wasAlt = onAlternateScreen
        let beforeSB = wasAlt ? 0 : scrollbackRows
        let beforeY = wasAlt ? 0 : activeCursorRow
        let lfCount = (!wasAlt && scrollbackLimit != nil) ? data.reduce(0) { $0 + ($1 == 0x0a ? 1 : 0) } : 0
        data.withUnsafeBytes { b in if b.count > 0 { ghostty_terminal_vt_write(t, b.bindMemory(to: UInt8.self).baseAddress, b.count) } }
        if !wasAlt && !onAlternateScreen {
            let afterSB = scrollbackRows
            if afterSB < beforeSB {
                shiftBlocks(by: beforeSB - afterSB)
            } else if let lim = scrollbackLimit, lim > 0, afterSB >= lim {
                if sawSemanticPrompt && !_blocks.isEmpty {
                    // Re-anchor from the terminal's own prompt marks once the scrollback is full and rows are being evicted.
                    if afterSB == beforeSB { reanchorSemanticBlocks() }
                } else if !sawSemanticPrompt, lfCount > 0 {
                    let pushed = max(0, lfCount - max(0, (rows - 1) - beforeY))
                    let growth = max(0, afterSB - beforeSB)
                    let trimmed = max(0, pushed - growth)
                    if trimmed > 0 { shiftBlocks(by: trimmed) }
                }
            }
            if !sawSemanticPrompt, data.contains(0x0a) {
                scanHeuristicPrompts()
            } else if let last = _blocks.last {
                let cur = scrollbackRows + activeCursorRow
                if cur > last.endRow {
                    if !last.isComplete {
                        _blocks[_blocks.count - 1].endRow = cur
                    } else {
                        // Extend a completed block if real non-blank output arrives before the next OSC 133;A
                        // (for example after a nested remote ssh emitted a premature OSC 133;D mid-block).
                        var nonBlankEnd = last.endRow
                        for r in stride(from: cur, through: last.endRow + 1, by: -1) {
                            if !plainText(fromRow: r, toRow: r).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                nonBlankEnd = r
                                break
                            }
                        }
                        if nonBlankEnd > last.endRow {
                            _blocks[_blocks.count - 1].endRow = nonBlankEnd
                        }
                    }
                }
            }
        }
    }
    public func resize(columns c: Int, rows r: Int, cellWidth: Int, cellHeight: Int) {
        let wasAlt = onAlternateScreen
        let oldSB = wasAlt ? 0 : scrollbackRows
        let c = UInt16(clamping: max(1, c)), r = UInt16(clamping: max(1, r))
        hooks.size = GhosttySizeReportSize(rows: r, columns: c, cell_width: UInt32(max(0, cellWidth)), cell_height: UInt32(max(0, cellHeight)))
        ghostty_terminal_resize(t, c, r, UInt32(max(0, cellWidth)), UInt32(max(0, cellHeight))); fresh = true
        if !wasAlt && !onAlternateScreen && !_blocks.isEmpty {
            reanchorBlocksAfterResize(oldScrollback: oldSB)
        }
    }
    public func reset() { ghostty_terminal_reset(t); _blocks.removeAll(); lastHeuristicScanRow = -1; fresh = true }
    public func setColors(_ c: TerminalColors) {
        colors = c; fresh = true
        func rgb(_ v: UInt32) -> GhosttyColorRgb { GhosttyColorRgb(r: UInt8(v >> 16 & 255), g: UInt8(v >> 8 & 255), b: UInt8(v & 255)) }
        var text = rgb(c.text), back = rgb(c.back), cursor = rgb(c.cursor), all = [GhosttyColorRgb](repeating: GhosttyColorRgb(), count: 256)
        ghostty_color_palette_default(&all); for (i, v) in c.ansi.prefix(16).enumerated() { all[i] = rgb(v) }
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &text); ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &back)
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, &cursor); ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, &all)
    }

    public func setCursor(_ c: CursorChoice, blinks: Bool) {
        var s = c == .bar ? GHOSTTY_CURSOR_STYLE_BAR : c == .underline ? GHOSTTY_CURSOR_STYLE_UNDERLINE : GHOSTTY_CURSOR_STYLE_BLOCK, b = blinks
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_STYLE, &s); ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_BLINK, &b)
    }
    public func limitScrollback(_ lines: Int?) {
        let beforeSB = scrollbackRows
        scrollbackLimit = lines
        var n = lines.map { max(0, $0) } ?? Int.max
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &n)
        let afterSB = scrollbackRows
        if afterSB < beforeSB { shiftBlocks(by: beforeSB - afterSB) }
    }

    // MARK: Find

    public func find(_ text: String, back: Bool) -> (number: Int, of: Int)? {
        guard !text.isEmpty else { endFind(); return nil }
        if search == nil { guard ghostty_search_new(nil, &search, t) == GHOSTTY_SUCCESS else { return nil }; needle = "" }
        if text != needle { needle = text; var u = Array(text.utf8); u.withUnsafeMutableBufferPointer { b in var s = GhosttyString(ptr: UnsafePointer(b.baseAddress), len: b.count); ghostty_search_set(search, GHOSTTY_SEARCH_OPT_NEEDLE, &s) } }
        guard ghostty_search_run(search) == GHOSTTY_SUCCESS else { return nil }
        guard (back ? ghostty_search_select_next(search) : ghostty_search_select_prev(search)) == GHOSTTY_SUCCESS else { clearSelection(); return (0, 0) }
        var n = 0, i = 0, s = GhosttySelection(); ghostty_search_get(search, GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &n); ghostty_search_get(search, GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &i)
        guard n > 0, ghostty_search_get(search, GHOSTTY_SEARCH_DATA_SELECTED_MATCH, &s) == GHOSTTY_SUCCESS else { clearSelection(); return (0, 0) }
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, &s); fresh = true; return (i + 1, n)
    }
    public func endFind() { ghostty_search_free(search); search = nil; needle = "" }

    // MARK: Picture

    private static func hex(_ c: GhosttyColorRgb) -> UInt32 { UInt32(c.r) << 16 | UInt32(c.g) << 8 | UInt32(c.b) }
    @discardableResult public func update(_ f: inout ScreenFrame) -> Bool {
        guard ghostty_render_state_update(state, t) == GHOSTTY_SUCCESS else { return false }
        var dirty = GHOSTTY_RENDER_STATE_DIRTY_FALSE, c = GhosttyRenderStateColors(), cur = GhosttyRenderStateCursor()
        c.size = MemoryLayout<GhosttyRenderStateColors>.size; cur.size = MemoryLayout<GhosttyRenderStateCursor>.size
        ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirty); ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLORS, &c); ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_CURSOR, &cur)
        let w = columns, h = rows, text = Self.hex(c.foreground), back = Self.hex(c.background)
        var shown = colors; shown.text = text; shown.back = back; if c.cursor_has_value { shown.cursor = Self.hex(c.cursor) }
        let whole = fresh || dirty == GHOSTTY_RENDER_STATE_DIRTY_FULL || f.columns != w || f.rows != h || f.colors != shown
        var changed = whole
        if whole { f.columns = w; f.rows = h; f.colors = shown; f.lines = [FrameRow](repeating: FrameRow(), count: h); f.changed = Set(0..<h) }
        if whole || dirty != GHOSTTY_RENDER_STATE_DIRTY_FALSE, ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &rowsAt) == GHOSTTY_SUCCESS {
            var y = 0
            while ghostty_render_state_row_iterator_next(rowsAt) {
                defer { y += 1 }
                guard y < h else { break }
                var touched = false; ghostty_render_state_row_get(rowsAt, GHOSTTY_RENDER_STATE_ROW_DATA_DIRTY, &touched)
                guard whole || touched else { continue }
                readRow(&f.lines[y], w, text, back, c); f.changed.insert(y); changed = true
            }
        }
        ghostty_render_state_clean(state); fresh = false
        let shape: CursorShape = switch cur.visual_style { case GHOSTTY_CURSOR_STYLE_BAR: .bar; case GHOSTTY_CURSOR_STYLE_UNDERLINE: .underline; case GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW: .hollow; default: .block }
        var x = Int(cur.viewport_x); let y = Int(cur.viewport_y); if cur.wide_tail, x > 0 { x -= 1 }
        let next = cur.visible && cur.viewport_has_value ? FrameCursor(column: x, row: y, shape: shape, blinks: cur.blinking, wide: y < h && x < f.lines[y].cells.count && f.lines[y].cells[x].width == 2) : nil
        if next != f.cursor { f.cursor = next; changed = true }
        let bar = number(GHOSTTY_TERMINAL_DATA_SCROLLBAR, GhosttyTerminalScrollbar())
        let total = Int(bar.total), offset = Int(bar.offset)
        if f.total != total || f.offset != offset { f.total = total; f.offset = offset; changed = true }
        let alt = onAlternateScreen
        if f.onAlternateScreen != alt { f.onAlternateScreen = alt; changed = true }
        if !alt && f.scrollOffset > 0 {
            let above = offset > 0 ? readScreenRow(offset - 1, w, text, back, c) : nil
            let below = offset + h < total ? readScreenRow(offset + h, w, text, back, c) : nil
            if f.guardAbove != above { f.guardAbove = above; changed = true }
            if f.guardBelow != below { f.guardBelow = below; changed = true }
        } else {
            if f.guardAbove != nil { f.guardAbove = nil; changed = true }
            if f.guardBelow != nil { f.guardBelow = nil; changed = true }
        }
        let nextBlocks = alt ? [] : _blocks
        if f.blocks != nextBlocks { f.blocks = nextBlocks; changed = true }
        return changed
    }
    private func readRow(_ row: inout FrameRow, _ w: Int, _ text: UInt32, _ back: UInt32, _ c: GhosttyRenderStateColors) {
        var pick = GhosttyRenderStateRowSelection(); pick.size = MemoryLayout<GhosttyRenderStateRowSelection>.size
        row.selected = ghostty_render_state_row_get(rowsAt, GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &pick) == GHOSTTY_SUCCESS && pick.start_x <= pick.end_x ? Int(pick.start_x)...Int(pick.end_x) : nil

        row.cells.removeAll(keepingCapacity: true); row.cells.reserveCapacity(w)
        guard ghostty_render_state_row_get(rowsAt, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &cellsAt) == GHOSTTY_SUCCESS else { row.cells = [FrameCell](repeating: FrameCell(), count: w); return }
        while row.cells.count < w, ghostty_render_state_row_cells_next(cellsAt) {
            var cell = FrameCell(); cell.ink = text; cell.ground = back
            var raw = GhosttyCell(), wide = GHOSTTY_CELL_WIDE_NARROW, tag = GHOSTTY_CELL_CONTENT_CODEPOINT, styled = false, code = UInt32(0)
            ghostty_render_state_row_cells_get(cellsAt, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw)
            ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide); ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CONTENT_TAG, &tag); ghostty_cell_get(raw, GHOSTTY_CELL_DATA_HAS_STYLING, &styled)
            cell.width = wide == GHOSTTY_CELL_WIDE_WIDE ? 2 : wide == GHOSTTY_CELL_WIDE_SPACER_TAIL ? 0 : 1
            if tag == GHOSTTY_CELL_CONTENT_CODEPOINT || tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME { ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CODEPOINT, &code); cell.scalar = code }
            if tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
                var points = [UInt32](repeating: 0, count: 32)
                points.withUnsafeMutableBufferPointer { b in
                    var g = GhosttyCodepointBuffer(ptr: b.baseAddress, cap: b.count, len: 0); ghostty_render_state_row_cells_get(cellsAt, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &g)
                    var s = String.UnicodeScalarView(); for v in b.prefix(min(g.len, b.count)) { if let u = Unicode.Scalar(v) { s.append(u) } }; if s.count > 1 { cell.cluster = String(s) }
                }
            }
            var rgb = GhosttyColorRgb()
            if look.ansiColors, ghostty_render_state_row_cells_get(cellsAt, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &rgb) == GHOSTTY_SUCCESS { cell.ground = Self.hex(rgb); cell.marks.insert(.ground) }
            if styled {
                var s = GhosttyStyle(); ghostty_render_state_row_cells_get(cellsAt, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &s)
                let g = s.flags, bold = g & 1 != 0, tag = UInt32(s.fg_color.tag)
                if look.ansiColors, ghostty_render_state_row_cells_get(cellsAt, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &rgb) == GHOSTTY_SUCCESS { cell.ink = Self.hex(rgb) }
                if bold, tag == UInt32(GHOSTTY_STYLE_COLOR_NONE.rawValue), let v = colors.bold { cell.ink = v }
                if bold, look.brightBold, look.ansiColors, tag == UInt32(GHOSTTY_STYLE_COLOR_PALETTE.rawValue), s.fg_color.value.palette < 8 { cell.ink = withUnsafeBytes(of: c.palette) { Self.hex($0.bindMemory(to: GhosttyColorRgb.self)[Int(s.fg_color.value.palette) + 8]) } }
                if g & 1 != 0 { cell.marks.insert(.bold) }; if g & 2 != 0 { cell.marks.insert(.italic) }; if g & 4 != 0 { cell.marks.insert(.faint) }; if g & 8 != 0 { cell.marks.insert(.blink) }
                if g & 32 != 0 { cell.marks.insert(.hidden) }; if g & 64 != 0 { cell.marks.insert(.strike) }; if g & 128 != 0 { cell.marks.insert(.overline) }
                cell.underline = Underline(rawValue: UInt8(g >> 8 & 7)) ?? .single
                if g & 16 != 0 { swap(&cell.ink, &cell.ground); cell.marks.insert(.ground) }
                cell.lineInk = switch UInt32(s.underline_color.tag) { case UInt32(GHOSTTY_STYLE_COLOR_RGB.rawValue): Self.hex(s.underline_color.value.rgb); case UInt32(GHOSTTY_STYLE_COLOR_PALETTE.rawValue): withUnsafeBytes(of: c.palette) { Self.hex($0.bindMemory(to: GhosttyColorRgb.self)[Int(s.underline_color.value.palette)]) }; default: cell.ink }
            }
            row.cells.append(cell)
        }
        while row.cells.count < w { var e = FrameCell(); e.ink = text; e.ground = back; row.cells.append(e) }
    }
    public func scroll(_ to: ScrollTo) {
        var s = GhosttyTerminalScrollViewport()
        switch to { case .top: s.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP; case .bottom: s.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM; case .by(let n): s.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA; s.value.delta = n; case .row(let r): s.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW; s.value.row = max(0, r) }
        ghostty_terminal_scroll_viewport(t, s)
    }

    // MARK: Selection and text

    private func place(_ p: (column: Int, row: Int)) -> GhosttyGridRef? {
        var g = GhosttyGridRef(), v = GhosttyPoint(); v.tag = GHOSTTY_POINT_TAG_VIEWPORT
        v.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: min(max(0, p.column), columns - 1)), y: UInt32(clamping: min(max(0, p.row), rows - 1)))
        return ghostty_terminal_grid_ref(t, v, &g) == GHOSTTY_SUCCESS ? g : nil
    }
    public func select(from: (column: Int, row: Int), to: (column: Int, row: Int), _ step: SelectionStep) {
        guard let a = place(from), let b = place(to) else { return }
        var s = GhosttySelection(start: a, end: b, rectangle: false)
        func widen(_ find: (GhosttyGridRef) -> GhosttySelection?) {
            let back = (to.row, to.column) < (from.row, from.column), one = find(a), two = find(b)
            if back { s.start = one?.end ?? a; s.end = two?.start ?? b } else { s.start = one?.start ?? a; s.end = two?.end ?? b }
        }
        switch step {
        case .letter: break
        case .word: widen { r in var o = GhosttyTerminalSelectWordOptions(), out = GhosttySelection(); o.size = MemoryLayout.size(ofValue: o); o.ref = r; return ghostty_terminal_select_word(t, &o, &out) == GHOSTTY_SUCCESS ? out : nil }
        case .line: widen { r in var o = GhosttyTerminalSelectLineOptions(), out = GhosttySelection(); o.size = MemoryLayout.size(ofValue: o); o.ref = r; return ghostty_terminal_select_line(t, &o, &out) == GHOSTTY_SUCCESS ? out : nil }
        }
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, &s); fresh = true
    }
    public func selectAll() { var s = GhosttySelection(); if ghostty_terminal_select_all(t, &s) == GHOSTTY_SUCCESS { ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, &s); fresh = true } }
    public func clearSelection() { var s = GhosttySelection(); if ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SELECTION, &s) == GHOSTTY_SUCCESS { ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, nil); fresh = true } }
    public func selectedText() -> String? { var s = GhosttySelection(); guard ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_SELECTION, &s) == GHOSTTY_SUCCESS else { return nil }; return String(decoding: format(GHOSTTY_FORMATTER_FORMAT_PLAIN, &s, extras: 0), as: UTF8.self) }
    public func text(scrollback: Bool) -> String {
        if scrollback { return String(decoding: format(GHOSTTY_FORMATTER_FORMAT_PLAIN, nil, extras: 0), as: UTF8.self) }
        var a = GhosttyPoint(), b = GhosttyPoint(), s = GhosttySelection(); a.tag = GHOSTTY_POINT_TAG_ACTIVE; b.tag = a.tag
        b.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: columns - 1), y: UInt32(clamping: rows - 1))
        guard ghostty_terminal_grid_ref(t, a, &s.start) == GHOSTTY_SUCCESS, ghostty_terminal_grid_ref(t, b, &s.end) == GHOSTTY_SUCCESS else { return "" }
        return String(decoding: format(GHOSTTY_FORMATTER_FORMAT_PLAIN, &s, extras: 0), as: UTF8.self)
    }
    private func format(_ f: GhosttyFormatterFormat, _ s: UnsafeMutablePointer<GhosttySelection>?, extras: UInt32) -> Data {
        var m: GhosttyFormatter?; guard ghostty_formatter_terminal_new(nil, &m, t) == GHOSTTY_SUCCESS else { return Data() }; defer { ghostty_formatter_free(m) }
        var f = f, e = extras, plain = f == GHOSTTY_FORMATTER_FORMAT_PLAIN
        ghostty_formatter_set(m, GHOSTTY_FORMATTER_OPT_EMIT, &f); ghostty_formatter_set(m, GHOSTTY_FORMATTER_OPT_EXTRAS, &e); ghostty_formatter_set(m, GHOSTTY_FORMATTER_OPT_UNWRAP, &plain); ghostty_formatter_set(m, GHOSTTY_FORMATTER_OPT_TRIM, &plain)
        if let s { ghostty_formatter_set(m, GHOSTTY_FORMATTER_OPT_SELECTION, s) }
        var p: UnsafeMutablePointer<UInt8>?, n = 0
        guard ghostty_formatter_format_alloc(m, nil, &p, &n) == GHOSTTY_SUCCESS, let p else { return Data() }; defer { ghostty_free(nil, p, n) }
        return Data(bytes: p, count: n)
    }

    // MARK: Input

    public func encode(_ k: KeyPress) -> Data {
        ghostty_key_encoder_set_from_terminal(keys, t)
        var meta = look.optionIsMeta ? GHOSTTY_OPTION_AS_ALT_TRUE : GHOSTTY_OPTION_AS_ALT_FALSE; ghostty_key_encoder_set(keys, GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &meta)
        if !look.keypadMode { var no = false; ghostty_key_encoder_set(keys, GHOSTTY_KEY_ENCODER_OPT_KEYPAD_KEY_APPLICATION, &no) }
        ghostty_key_event_set_action(key, k.action == .press ? GHOSTTY_KEY_ACTION_PRESS : k.action == .again ? GHOSTTY_KEY_ACTION_REPEAT : GHOSTTY_KEY_ACTION_RELEASE)
        ghostty_key_event_set_key(key, KeyMap.key(k.keyCode)); ghostty_key_event_set_mods(key, k.mods.rawValue); ghostty_key_event_set_unshifted_codepoint(key, k.plain)
        // Shift was used up in making the letter, so it is not reported a second time.
        ghostty_key_event_set_consumed_mods(key, k.text.isEmpty ? 0 : k.mods.intersection([.shift, .capsLock]).rawValue)
        // The encoder makes control characters itself.
        let text = k.text.unicodeScalars.contains { $0.value < 32 || $0.value == 127 || (0xf700...0xf8ff).contains($0.value) } ? [] : Array(k.text.utf8)
        return text.withUnsafeBufferPointer { b in
            ghostty_key_event_set_utf8(key, GhosttyString(ptr: b.baseAddress, len: b.count))
            defer { ghostty_key_event_set_utf8(key, GhosttyString()) }
            return Self.grow { ghostty_key_encoder_encode(keys, key, $0, $1, $2) }
        }
    }
    public func encode(_ m: MouseMove, cellWidth: Int, cellHeight: Int) -> Data {
        ghostty_mouse_encoder_set_from_terminal(mice, t)
        var s = GhosttyMouseEncoderSize(); s.size = MemoryLayout.size(ofValue: s); s.cell_width = UInt32(max(1, cellWidth)); s.cell_height = UInt32(max(1, cellHeight)); s.screen_width = s.cell_width * UInt32(columns); s.screen_height = s.cell_height * UInt32(rows)
        ghostty_mouse_encoder_set(mice, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &s)
        var held = m.kind == .move && m.button != .none; ghostty_mouse_encoder_set(mice, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &held)
        ghostty_mouse_event_set_action(mouse, m.kind == .press ? GHOSTTY_MOUSE_ACTION_PRESS : m.kind == .release ? GHOSTTY_MOUSE_ACTION_RELEASE : GHOSTTY_MOUSE_ACTION_MOTION)
        switch m.button { case .none: ghostty_mouse_event_clear_button(mouse); case .left: ghostty_mouse_event_set_button(mouse, GHOSTTY_MOUSE_BUTTON_LEFT); case .right: ghostty_mouse_event_set_button(mouse, GHOSTTY_MOUSE_BUTTON_RIGHT); case .middle: ghostty_mouse_event_set_button(mouse, GHOSTTY_MOUSE_BUTTON_MIDDLE); case .wheelUp: ghostty_mouse_event_set_button(mouse, GHOSTTY_MOUSE_BUTTON_FOUR); case .wheelDown: ghostty_mouse_event_set_button(mouse, GHOSTTY_MOUSE_BUTTON_FIVE) }
        ghostty_mouse_event_set_mods(mouse, m.mods.rawValue)
        var at = GhosttyMousePosition(); at.x = .init(m.column * Double(cellWidth)); at.y = .init(m.row * Double(cellHeight)); ghostty_mouse_event_set_position(mouse, at)
        return Self.grow { ghostty_mouse_encoder_encode(mice, mouse, $0, $1, $2) }
    }
    public func encodePaste(_ s: String) -> Data {
        var d = Array(s.utf8).map { CChar(bitPattern: $0) }; guard !d.isEmpty else { return Data() }; let n = d.count, marked = mode(.bracketedPaste)
        return d.withUnsafeMutableBufferPointer { b in Self.grow(n + 16) { ghostty_paste_encode(b.baseAddress, n, marked, $0, $1, $2) } }
    }
    private static func grow(_ first: Int = 128, _ make: (UnsafeMutablePointer<UInt8>?, Int, UnsafeMutablePointer<Int>?) -> GhosttyResult) -> Data {
        var size = first
        for _ in 0..<3 {
            var n = 0, b = [UInt8](repeating: 0, count: size); let r = make(&b, size, &n)
            if r == GHOSTTY_SUCCESS { return Data(b.prefix(n)) }; guard r == GHOSTTY_OUT_OF_SPACE, n > size else { return Data() }; size = n
        }
        return Data()
    }

    // MARK: Copies

    public func snapshot() throws -> Data {
        var p: UnsafeMutablePointer<UInt8>?, n = 0; let r = ghostty_snapshot_encode_alloc(t, nil, &p, &n)
        guard r == GHOSTTY_SUCCESS, let p else { throw EngineError("The screen could not be copied (\(r.rawValue)).") }; defer { ghostty_free(nil, p, n) }
        return Data(bytes: p, count: n)
    }
    public func replay() -> Data { format(GHOSTTY_FORMATTER_FORMAT_VT, nil, extras: 0xFFF) }

    // MARK: Command Blocks & Guard Rows

    public var blocks: [CommandBlock] { _blocks }

    public func restoreBlocks(_ blocks: [CommandBlock]) {
        _blocks = blocks
        nextBlockID = (blocks.map(\.id).max() ?? 0) + 1
        if blocks.contains(where: { $0.source == .semantic }) { sawSemanticPrompt = true }
        let maxRow = max(0, scrollbackRows + rows - 1)
        if let maxEnd = _blocks.map(\.endRow).max(), maxEnd > maxRow {
            if sawSemanticPrompt {
                reanchorSemanticBlocks()
            } else {
                shiftBlocks(by: maxEnd - maxRow)
            }
        }
        fresh = true
    }

    private var activeCursorRow: Int {
        Int(number(GHOSTTY_TERMINAL_DATA_CURSOR_Y, UInt16(0)))
    }

    private func shiftBlocks(by trimmed: Int) {
        guard trimmed > 0 else { return }
        _blocks = _blocks.compactMap { $0.shifted(by: trimmed) }
        lastHeuristicScanRow = max(-1, lastHeuristicScanRow - trimmed)
    }

    private func rowSemanticPrompt(atScreenRow absRow: Int) -> GhosttyRowSemanticPrompt {
        guard var ref = screenPoint(column: 0, row: absRow) else { return GHOSTTY_ROW_SEMANTIC_NONE }
        var row = GhosttyRow()
        guard ghostty_grid_ref_row(&ref, &row) == GHOSTTY_SUCCESS else { return GHOSTTY_ROW_SEMANTIC_NONE }
        var sp = GHOSTTY_ROW_SEMANTIC_NONE
        guard ghostty_row_get(row, GHOSTTY_ROW_DATA_SEMANTIC_PROMPT, &sp) == GHOSTTY_SUCCESS else { return GHOSTTY_ROW_SEMANTIC_NONE }
        return sp
    }

    private func rowFirstSemanticContent(atScreenRow absRow: Int) -> GhosttyCellSemanticContent? {
        guard columns > 0 else { return nil }
        for x in 0..<min(columns, 16) {
            guard var ref = screenPoint(column: x, row: absRow) else { continue }
            var cell = GhosttyCell()
            guard ghostty_grid_ref_cell(&ref, &cell) == GHOSTTY_SUCCESS else { continue }
            var tag = GHOSTTY_CELL_CONTENT_CODEPOINT
            ghostty_cell_get(cell, GHOSTTY_CELL_DATA_CONTENT_TAG, &tag)
            var code: UInt32 = 0
            if tag == GHOSTTY_CELL_CONTENT_CODEPOINT || tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
                ghostty_cell_get(cell, GHOSTTY_CELL_DATA_CODEPOINT, &code)
            }
            if code == 0 || code == 32 { continue }
            var sc = GHOSTTY_CELL_SEMANTIC_OUTPUT
            if ghostty_cell_get(cell, GHOSTTY_CELL_DATA_SEMANTIC_CONTENT, &sc) == GHOSTTY_SUCCESS {
                return sc
            }
        }
        return nil
    }

    /// Re-anchors semantic blocks against libghostty-vt's reflowed row semantic prompt metadata after resize or scrollback trim.
    private func reanchorSemanticBlocks() {
        let totalRows = scrollbackRows + rows
        guard totalRows > 0, !_blocks.isEmpty else { return }
        var promptStarts: [Int] = []
        var prevWasPrompt = false
        for r in 0..<totalRows {
            let sp = rowSemanticPrompt(atScreenRow: r)
            let isPrimary = (sp == GHOSTTY_ROW_SEMANTIC_PROMPT)
            if isPrimary && !prevWasPrompt {
                promptStarts.append(r)
            }
            prevWasPrompt = isPrimary || (sp == GHOSTTY_ROW_SEMANTIC_PROMPT_CONTINUATION)
        }
        if promptStarts.isEmpty {
            // Every prompt mark has scrolled off, but output of the newest block can still be on screen.
            // Keep that block over the remaining non-blank rows so its menu is not lost.
            if let last = _blocks.last, rowHasText(fromRow: 0, toRow: totalRows - 1) {
                var endRow = totalRows - 1
                while endRow > 0 && plainText(fromRow: endRow, toRow: endRow).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    endRow -= 1
                }
                var clipped = last
                clipped.promptStartRow = 0
                clipped.commandStartRow = 0
                if clipped.outputStartRow != nil || clipped.isComplete { clipped.outputStartRow = 0 }
                clipped.endRow = endRow
                _blocks = [clipped]
            }
            return
        }
        // Align discovered prompt starts with our semantic blocks from newest to oldest.
        let count = min(promptStarts.count, _blocks.count)
        let blockOffset = _blocks.count - count
        let promptOffset = promptStarts.count - count
        var updated: [CommandBlock] = []
        updated.reserveCapacity(count + 1)
        let curAbs = min(totalRows - 1, scrollbackRows + activeCursorRow)
        // If an older block's prompt scrolled off the top of scrollback while its output is still visible above promptStarts[0],
        // preserve that top clipped block so right-clicking its visible output still offers block actions.
        let firstPrompt = promptStarts[promptOffset]
        if firstPrompt > 0, blockOffset > 0 {
            var topEnd = firstPrompt - 1
            while topEnd > 0 && plainText(fromRow: topEnd, toRow: topEnd).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                topEnd -= 1
            }
            if topEnd >= 0, rowHasText(fromRow: 0, toRow: topEnd) {
                var clipped = _blocks[blockOffset - 1]
                clipped.promptStartRow = 0
                clipped.commandStartRow = 0
                clipped.outputStartRow = 0
                clipped.endRow = topEnd
                updated.append(clipped)
            }
        }
        for i in 0..<count {
            var b = _blocks[blockOffset + i]
            let pStart = promptStarts[promptOffset + i]
            let nextStart = (i + 1 < count) ? promptStarts[promptOffset + i + 1] : (curAbs + 1)
            let rawEnd = max(pStart, min(totalRows - 1, nextStart - 1))
            var endRow = rawEnd
            if i + 1 < count {
                // Trim trailing blank rows before the next prompt if the block had content above.
                while endRow > pStart && plainText(fromRow: endRow, toRow: endRow).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    endRow -= 1
                }
            } else if !b.isComplete {
                endRow = max(pStart, curAbs)
            }
            b.promptStartRow = pStart
            var cmdStart = pStart
            var outStart: Int? = nil
            for r in pStart...endRow {
                if let sc = rowFirstSemanticContent(atScreenRow: r) {
                    if sc == GHOSTTY_CELL_SEMANTIC_INPUT && cmdStart == pStart {
                        cmdStart = r
                    } else if sc == GHOSTTY_CELL_SEMANTIC_OUTPUT {
                        outStart = r
                        break
                    }
                }
            }
            b.commandStartRow = cmdStart
            if b.outputStartRow != nil {
                b.outputStartRow = outStart ?? min(endRow, cmdStart + 1)
            } else if let outStart, b.isComplete {
                b.outputStartRow = outStart
            }
            b.endRow = max(pStart, endRow)
            updated.append(b)
        }
        _blocks = updated
    }

    private func reanchorBlocksAfterResize(oldScrollback: Int) {
        let totalRows = scrollbackRows + rows
        guard totalRows > 0 else { _blocks.removeAll(); return }
        if sawSemanticPrompt {
            let before = _blocks
            reanchorSemanticBlocks()

            if _blocks == before && scrollbackRows != oldScrollback {
                let delta = scrollbackRows - oldScrollback
                let maxRow = max(0, totalRows - 1)
                _blocks = _blocks.compactMap { b in
                    let newEnd = min(maxRow, b.endRow + delta)
                    guard newEnd >= 0 else { return nil }
                    var copy = b
                    copy.promptStartRow = min(newEnd, max(0, b.promptStartRow + delta))
                    copy.commandStartRow = min(newEnd, max(copy.promptStartRow, b.commandStartRow + delta))
                    if let o = b.outputStartRow { copy.outputStartRow = min(newEnd, max(copy.commandStartRow, o + delta)) }
                    copy.endRow = newEnd
                    return copy
                }
            }
        } else {
            _blocks.removeAll()
            lastHeuristicScanRow = -1
            scanHeuristicPrompts(full: true)
        }
    }

    private func handleSemanticPrompt(_ ev: GhosttyTerminalSemanticPrompt) {
        guard !onAlternateScreen else { return }
        if !sawSemanticPrompt {
            sawSemanticPrompt = true
            _blocks.removeAll(where: { $0.source == .heuristic })
        }
        let absRow = scrollbackRows + activeCursorRow
        switch ev.kind {
        case GHOSTTY_SEMANTIC_PROMPT_PROMPT_START:
            guard ev.prompt_kind == GHOSTTY_SEMANTIC_PROMPT_PROMPT_PRIMARY else { return }
            if let last = _blocks.last, !last.isComplete {
                if last.outputStartRow == nil && last.promptStartRow == absRow {
                    return
                }
                _blocks[_blocks.count - 1].endRow = max(last.promptStartRow, absRow - 1)
                _blocks[_blocks.count - 1].isComplete = true
            }
            let id = nextBlockID; nextBlockID += 1
            _blocks.append(CommandBlock(id: id, promptStartRow: absRow, commandStartRow: absRow, outputStartRow: nil, endRow: absRow, exitCode: nil, commandText: nil, isComplete: false, source: .semantic))
        case GHOSTTY_SEMANTIC_PROMPT_INPUT_START:
            if _blocks.isEmpty || _blocks.last?.isComplete == true {
                let id = nextBlockID; nextBlockID += 1
                _blocks.append(CommandBlock(id: id, promptStartRow: absRow, commandStartRow: absRow, outputStartRow: nil, endRow: absRow, exitCode: nil, commandText: nil, isComplete: false, source: .semantic))
            } else {
                _blocks[_blocks.count - 1].commandStartRow = absRow
                _blocks[_blocks.count - 1].endRow = max(_blocks[_blocks.count - 1].endRow, absRow)
            }
        case GHOSTTY_SEMANTIC_PROMPT_OUTPUT_START:
            let cmd: String? = (ev.command.ptr != nil && ev.command.len > 0)
                ? String(decoding: UnsafeBufferPointer(start: ev.command.ptr!, count: ev.command.len), as: UTF8.self)
                : nil
            if _blocks.isEmpty || _blocks.last?.isComplete == true {
                let id = nextBlockID; nextBlockID += 1
                let pStart = max(0, absRow - 1)
                _blocks.append(CommandBlock(id: id, promptStartRow: pStart, commandStartRow: pStart, outputStartRow: absRow, endRow: absRow, exitCode: nil, commandText: cmd, isComplete: false, source: .semantic))
            } else {
                let idx = _blocks.count - 1
                _blocks[idx].outputStartRow = absRow
                _blocks[idx].endRow = max(_blocks[idx].endRow, absRow)
                if let cmd, !cmd.isEmpty { _blocks[idx].commandText = cmd }
            }
        case GHOSTTY_SEMANTIC_PROMPT_COMMAND_END:
            if !_blocks.isEmpty {
                let idx = _blocks.count - 1
                let b = _blocks[idx]
                let curLineBlank = plainText(fromRow: absRow, toRow: absRow).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let end = (absRow > b.promptStartRow && curLineBlank) ? absRow - 1 : absRow
                _blocks[idx].endRow = max(b.promptStartRow, end)
                _blocks[idx].exitCode = ev.has_exit_code ? ev.exit_code : nil
                _blocks[idx].isComplete = true
            }
        default:
            break
        }
        if _blocks.count > 2000 { _blocks.removeFirst(_blocks.count - 2000) }
    }

    private func scanHeuristicPrompts(full: Bool = false) {
        let curAbs = scrollbackRows + activeCursorRow
        let start = full ? 0 : max(0, max(lastHeuristicScanRow + 1, curAbs - 32))
        guard start <= curAbs else { return }
        for r in start...curAbs {
            let line = plainText(fromRow: r, toRow: r).trimmingCharacters(in: .newlines)
            if let parsed = Self.parseHeuristicPrompt(line) {
                if let last = _blocks.last, !last.isComplete, last.promptStartRow < r {
                    _blocks[_blocks.count - 1].endRow = max(last.promptStartRow, r - 1)
                    _blocks[_blocks.count - 1].isComplete = true
                }
                if !parsed.command.isEmpty {
                    let id = nextBlockID; nextBlockID += 1
                    _blocks.append(CommandBlock(id: id, promptStartRow: r, commandStartRow: r, outputStartRow: r + 1, endRow: curAbs, exitCode: nil, commandText: parsed.command, isComplete: false, source: .heuristic))
                }
            } else if let last = _blocks.last, !last.isComplete {
                _blocks[_blocks.count - 1].endRow = max(last.endRow, r)
            }
        }
        lastHeuristicScanRow = max(lastHeuristicScanRow, curAbs - 1)
        if _blocks.count > 2000 { _blocks.removeFirst(_blocks.count - 2000) }
    }

    /// Detects common shell prompts (zsh/bash/p10k/SSH) for legacy/remote shells without OSC 133.
    public static func parseHeuristicPrompt(_ line: String) -> (prompt: String, command: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        // Powerlevel10k / oh-my-zsh 2-line prompts place ❯ or ➜ at column 0.
        for lead in ["❯ ", "➜ "] {
            if trimmed.hasPrefix(lead) {
                let cmd = String(trimmed.dropFirst(lead.count)).trimmingCharacters(in: .whitespaces)
                return (lead, cmd)
            }
        }
        if trimmed == "❯" || trimmed == "➜" {
            return (trimmed, "")
        }
        for sigil in [" % ", " $ ", " # ", " ❯ ", " ➜ "] {
            if let range = trimmed.range(of: sigil) {
                let prefix = String(trimmed[..<range.lowerBound])
                guard !prefix.isEmpty, prefix.count <= 80 else { continue }
                let looksLikePrompt = prefix.contains("@") || prefix.contains("~") || prefix.contains("/") || prefix.hasPrefix("[") || sigil == " ❯ " || sigil == " ➜ "
                guard looksLikePrompt else { continue }
                let cmd = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                return (prefix + sigil, cmd)
            }
        }
        for tail in [" %", " $", " #", " ❯"] {
            if trimmed.hasSuffix(tail) {
                let prefix = String(trimmed.dropLast(tail.count))
                guard !prefix.isEmpty, prefix.count <= 80 else { continue }
                if prefix.contains("@") || prefix.contains("~") || prefix.contains("/") || prefix.hasPrefix("[") || tail == " ❯" {
                    return (trimmed, "")
                }
            }
        }
        return nil
    }

    public func block(atViewportRow row: Int) -> CommandBlock? {
        guard !onAlternateScreen, row >= 0, row < rows else { return nil }
        let bar = number(GHOSTTY_TERMINAL_DATA_SCROLLBAR, GhosttyTerminalScrollbar())
        let absRow = Int(bar.offset) + row
        if let selectable = _blocks.last(where: { $0.isSelectable && $0.contains(absoluteRow: absRow) }) {
            return selectable
        }
        return _blocks.last { $0.contains(absoluteRow: absRow) }
    }

    private func screenPoint(column: Int, row: Int) -> GhosttyGridRef? {
        var g = GhosttyGridRef(), v = GhosttyPoint(); v.tag = GHOSTTY_POINT_TAG_SCREEN
        v.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: min(max(0, column), max(0, columns - 1))), y: UInt32(clamping: max(0, row)))
        return ghostty_terminal_grid_ref(t, v, &g) == GHOSTTY_SUCCESS ? g : nil
    }

    /// True when any row in the inclusive range has a non-blank cell. Stops at the first hit, so a long clipped block stays cheap.
    private func rowHasText(fromRow startRow: Int, toRow endRow: Int) -> Bool {
        guard startRow <= endRow else { return false }
        for r in startRow...endRow {
            if !plainText(fromRow: r, toRow: r).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        }
        return false
    }

    private func plainText(fromRow startRow: Int, toRow endRow: Int) -> String {
        guard startRow <= endRow, columns > 0,
              let a = screenPoint(column: 0, row: startRow),
              let b = screenPoint(column: columns - 1, row: endRow) else { return "" }
        var sel = GhosttySelection(start: a, end: b, rectangle: false)
        return String(decoding: format(GHOSTTY_FORMATTER_FORMAT_PLAIN, &sel, extras: 0), as: UTF8.self)
    }

    public func blockText(_ block: CommandBlock, part: BlockCopyPart) -> String {
        switch part {
        case .command:
            if let cmd = block.commandText, !cmd.isEmpty { return cmd }
            let endCmd = block.outputStartRow.map { max(block.commandStartRow, $0 - 1) } ?? block.endRow
            let raw = plainText(fromRow: block.commandStartRow, toRow: endCmd).trimmingCharacters(in: .whitespacesAndNewlines)
            var cmdLines = raw.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            // Strip a leading p10k 2-line prompt header (e.g. " ~" above "❯ cmd").
            if cmdLines.count >= 2, let parsed = Self.parseHeuristicPrompt(cmdLines[1]), !parsed.command.isEmpty {
                cmdLines.removeFirst()
                cmdLines[0] = parsed.command
                return cmdLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let first = cmdLines.first, let parsed = Self.parseHeuristicPrompt(first), !parsed.command.isEmpty {
                cmdLines[0] = parsed.command
                return cmdLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return raw
        case .output:
            guard let outStart = block.outputStartRow, outStart <= block.endRow else { return "" }
            return plainText(fromRow: outStart, toRow: block.endRow).trimmingCharacters(in: .newlines)
        case .full:
            return plainText(fromRow: block.promptStartRow, toRow: block.endRow).trimmingCharacters(in: .newlines)
        }
    }

    public func selectBlock(_ block: CommandBlock) {
        guard columns > 0,
              let a = screenPoint(column: 0, row: block.promptStartRow),
              let b = screenPoint(column: columns - 1, row: block.endRow) else { return }
        var sel = GhosttySelection(start: a, end: b, rectangle: false)
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SELECTION, &sel)
        fresh = true
    }

    private func paletteHex(_ idx: Int, _ c: GhosttyRenderStateColors) -> UInt32 {
        withUnsafeBytes(of: c.palette) { Self.hex($0.bindMemory(to: GhosttyColorRgb.self)[min(255, max(0, idx))]) }
    }

    private func readScreenRow(_ absRow: Int, _ w: Int, _ text: UInt32, _ back: UInt32, _ c: GhosttyRenderStateColors) -> FrameRow {
        var row = FrameRow()
        row.cells.reserveCapacity(w)
        for x in 0..<w {
            var cell = FrameCell(); cell.ink = text; cell.ground = back
            if let ref = screenPoint(column: x, row: absRow) {
                var r = ref, raw = GhosttyCell(), wide = GHOSTTY_CELL_WIDE_NARROW, tag = GHOSTTY_CELL_CONTENT_CODEPOINT, styled = false, code = UInt32(0)
                if ghostty_grid_ref_cell(&r, &raw) == GHOSTTY_SUCCESS {
                    ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide)
                    ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CONTENT_TAG, &tag)
                    ghostty_cell_get(raw, GHOSTTY_CELL_DATA_HAS_STYLING, &styled)
                    cell.width = wide == GHOSTTY_CELL_WIDE_WIDE ? 2 : wide == GHOSTTY_CELL_WIDE_SPACER_TAIL ? 0 : 1
                    if tag == GHOSTTY_CELL_CONTENT_CODEPOINT || tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
                        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CODEPOINT, &code); cell.scalar = code
                    }
                    if tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
                        var points = [UInt32](repeating: 0, count: 32), n = 0
                        if ghostty_grid_ref_graphemes(&r, &points, points.count, &n) == GHOSTTY_SUCCESS, n > 1 {
                            var s = String.UnicodeScalarView(); for v in points.prefix(min(n, points.count)) { if let u = Unicode.Scalar(v) { s.append(u) } }
                            if s.count > 1 { cell.cluster = String(s) }
                        }
                    }
                    if styled {
                        var st = GhosttyStyle()
                        if ghostty_grid_ref_style(&r, &st) == GHOSTTY_SUCCESS {
                            let g = st.flags, bold = g & 1 != 0, bgTag = UInt32(st.bg_color.tag), fgTag = UInt32(st.fg_color.tag)
                            if look.ansiColors {
                                switch bgTag {
                                case UInt32(GHOSTTY_STYLE_COLOR_RGB.rawValue): cell.ground = Self.hex(st.bg_color.value.rgb); cell.marks.insert(.ground)
                                case UInt32(GHOSTTY_STYLE_COLOR_PALETTE.rawValue): cell.ground = paletteHex(Int(st.bg_color.value.palette), c); cell.marks.insert(.ground)
                                default: break
                                }
                                switch fgTag {
                                case UInt32(GHOSTTY_STYLE_COLOR_RGB.rawValue): cell.ink = Self.hex(st.fg_color.value.rgb)
                                case UInt32(GHOSTTY_STYLE_COLOR_PALETTE.rawValue): cell.ink = paletteHex(Int(st.fg_color.value.palette), c)
                                default: break
                                }
                            }
                            if bold, fgTag == UInt32(GHOSTTY_STYLE_COLOR_NONE.rawValue), let v = colors.bold { cell.ink = v }
                            if bold, look.brightBold, look.ansiColors, fgTag == UInt32(GHOSTTY_STYLE_COLOR_PALETTE.rawValue), st.fg_color.value.palette < 8 { cell.ink = paletteHex(Int(st.fg_color.value.palette) + 8, c) }
                            if g & 1 != 0 { cell.marks.insert(.bold) }; if g & 2 != 0 { cell.marks.insert(.italic) }; if g & 4 != 0 { cell.marks.insert(.faint) }; if g & 8 != 0 { cell.marks.insert(.blink) }
                            if g & 32 != 0 { cell.marks.insert(.hidden) }; if g & 64 != 0 { cell.marks.insert(.strike) }; if g & 128 != 0 { cell.marks.insert(.overline) }
                            cell.underline = Underline(rawValue: UInt8(g >> 8 & 7)) ?? .single
                            if g & 16 != 0 { swap(&cell.ink, &cell.ground); cell.marks.insert(.ground) }
                            cell.lineInk = switch UInt32(st.underline_color.tag) { case UInt32(GHOSTTY_STYLE_COLOR_RGB.rawValue): Self.hex(st.underline_color.value.rgb); case UInt32(GHOSTTY_STYLE_COLOR_PALETTE.rawValue): paletteHex(Int(st.underline_color.value.palette), c); default: cell.ink }
                        }
                    }
                }
            }
            row.cells.append(cell)
        }
        return row
    }
}
