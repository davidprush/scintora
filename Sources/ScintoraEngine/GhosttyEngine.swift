// The terminal engine: Ghostty's libghostty-vt, wrapped so nothing outside this file sees its C types.
import Foundation
import GhosttyVt
import ScintoraCore

public final class GhosttyEngine: TerminalEngine, @unchecked Sendable {
    public static let library = "libghostty-vt 1.1.0"
    private final class Hooks { var reply: ((Data) -> Void)?, bell: (() -> Void)?, size = GhosttySizeReportSize() }
    private var t: GhosttyTerminal
    private var state: GhosttyRenderState?, rowsAt: GhosttyRenderStateRowIterator?, cellsAt: GhosttyRenderStateRowCells?
    private var keys: GhosttyKeyEncoder?, key: GhosttyKeyEvent?, mice: GhosttyMouseEncoder?, mouse: GhosttyMouseEvent?
    private let hooks = Hooks()
    private var colors: TerminalColors
    private var fresh = true, search: GhosttySearch?, needle = ""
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
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_XTVERSION, unsafeBitCast(name, to: UnsafeRawPointer.self))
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

    public func write(_ data: Data) { data.withUnsafeBytes { b in if b.count > 0 { ghostty_terminal_vt_write(t, b.bindMemory(to: UInt8.self).baseAddress, b.count) } } }
    public func resize(columns c: Int, rows r: Int, cellWidth: Int, cellHeight: Int) {
        let c = UInt16(clamping: max(1, c)), r = UInt16(clamping: max(1, r))
        hooks.size = GhosttySizeReportSize(rows: r, columns: c, cell_width: UInt32(max(0, cellWidth)), cell_height: UInt32(max(0, cellHeight)))
        ghostty_terminal_resize(t, c, r, UInt32(max(0, cellWidth)), UInt32(max(0, cellHeight))); fresh = true
    }
    public func reset() { ghostty_terminal_reset(t); fresh = true }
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
    public func limitScrollback(_ lines: Int?) { var n = lines.map { max(0, $0) } ?? Int.max; ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &n) }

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
        if f.total != Int(bar.total) || f.offset != Int(bar.offset) { f.total = Int(bar.total); f.offset = Int(bar.offset); changed = true }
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
        switch to { case .top: s.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP; case .bottom: s.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM; case .by(let n): s.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA; s.value.delta = n }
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
}
