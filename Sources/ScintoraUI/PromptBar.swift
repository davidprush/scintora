// The line at the bottom of a terminal: a Mac text field with a list of suggestions, for commands and for plain English.
import AppKit
import SwiftUI
import ScintoraAI
import ScintoraCore

struct PromptBar: View {
    static let height = 46.0
    let model: AppModel, id: String
    @Bindable var p: PromptModel
    @Environment(\.look) private var t
    @State private var tall = 18.0
    private var program: String { let s = model.status[id]; return s?.atPrompt == false ? s?.program ?? "" : "" }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: t.native ? 9 : 4), bad = p.isBlocked, tone = bad ? t.bad : p.willAsk || p.isAsking ? t.plum : t.accent
        VStack(alignment: .leading, spacing: 5) {
            top
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if p.willAsk { Chip("ASK", t.plum).transition(.opacity) } else if !p.isReady && !p.isAsking && !program.isEmpty && !model.isQuiet(id) { Chip("DIRECT · \(program)", t.warn).transition(.opacity) } else { Text("❯").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(Color(hex: bad ? t.bad : p.isReady || p.isAsking ? t.good : t.muted)).accessibilityHidden(true) }
                // The field stays while a model writes, so that it keeps the keyboard, Escape and what Undo knows.
                PromptField(model: model, p: p, tall: $tall).frame(height: tall).opacity(p.isAsking ? 0 : 1).alignmentGuide(.firstTextBaseline) { _ in 14 }.overlay(alignment: .topLeading) { if p.isAsking { Text(p.coming.isEmpty ? "Writing a command…" : p.coming).font(.system(size: 13, design: .monospaced)).foregroundStyle(Color(hex: t.text2)).lineLimit(1).truncationMode(.head) } }.overlay(alignment: .leading) { if p.text.isEmpty, !p.isAsking { Text(hint).font(.system(size: 12.5)).foregroundStyle(Color(hex: t.muted)).lineLimit(1).allowsHitTesting(false).padding(.leading, 1).accessibilityHidden(true) } }
                if let who = p.typist, !p.isAsking { Text("typed on \(who)").font(.system(size: 10.5, weight: .semibold)).lineLimit(1).foregroundStyle(Color(hex: t.dark ? 0x1c1c1e : 0xffffff)).padding(.horizontal, 7).padding(.vertical, 2).background(Color(hex: t.warn), in: RoundedRectangle(cornerRadius: t.native ? 5 : 2)) }
                if let app = p.fromApp, p.typist == nil, !p.isAsking { Text("from \(app)").font(.system(size: 10.5, weight: .semibold)).lineLimit(1).foregroundStyle(Color(hex: t.dark ? 0x1c1c1e : 0xffffff)).padding(.horizontal, 7).padding(.vertical, 2).background(Color(hex: t.accent), in: RoundedRectangle(cornerRadius: t.native ? 5 : 2)) }
                side
            }
            under
        }.padding(.horizontal, 11).padding(.vertical, 8).background { ZStack { Backing(.panel); Color(hex: tone).opacity(bad ? (t.dark ? 0.16 : 0.08) : t.dark ? 0.11 : 0.06) } }.clipShape(shape).overlay(shape.strokeBorder(Color(hex: tone).opacity(bad ? 0.75 : 0.5), lineWidth: 1))
            .opacity(p.isReady || p.isAsking ? 1 : 0.7).padding(.horizontal, 8).padding(.bottom, 8).accessibilityElement(children: .contain).accessibilityLabel("Prompt")
    }
    private var hint: String { if model.isQuiet(id) { return "Waiting for the other Mac. Nothing you type is sent." }; if !program.isEmpty { return "\(program) is running. What you type goes to it." }; if model.status[id]?.placed != nil { return "Return runs the command that waits above" }; return p.isReady ? "Type a command, or say what you want in plain English" : "" }

    @ViewBuilder private var top: some View {
        switch p.phase {
        case .idle: EmptyView()
        case .asking(let q): question(q, "\(model.model?.title ?? "model") · Esc stops")
        case .answered(let s): question(s.question, "\(s.model) · \(s.seconds.formatted(.number.precision(.fractionLength(1)))) s")
        case .failed(let q, let why):
            question(q, ""); HStack(spacing: 7) { Image(systemName: "exclamationmark.circle").foregroundStyle(Color(hex: t.warn)); Text(why).foregroundStyle(Color(hex: t.text2)).lineLimit(2); Spacer(minLength: 4); Button("Open AI & Models") { model.page = .settings; model.section = .ai }.buttonStyle(Push()) }.font(.system(size: 11.5))
        }
    }
    private func question(_ q: String, _ who: String) -> some View { HStack(spacing: 8) { Chip("ASK", t.plum); Text(q).font(.system(size: 12.5)).foregroundStyle(Color(hex: t.text2)).lineLimit(1).truncationMode(.tail); Spacer(minLength: 8); Text(who).font(.system(size: 10.5)).foregroundStyle(Color(hex: t.muted)).lineLimit(1) }.accessibilityElement(children: .combine) }
    @ViewBuilder private var side: some View {
        if p.isAsking { ProgressView().controlSize(.mini) } else if p.willAsk { word("↩ Ask " + (model.model?.title ?? "a model"), t.plum) } else if p.isBlocked { Button("⌘↩ Run") { p.press(.commandEnter) }.buttonStyle(Push(bad: true)).help("Run the command although it is risky") } else if !p.text.isEmpty { word("↩ Run", t.muted) }
    }
    private func word(_ s: String, _ c: UInt32) -> some View { Text(s).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color(hex: c)).lineLimit(1).fixedSize() }

    /// Why a line is risky, or what an answer does.
    @ViewBuilder private var under: some View {
        if !p.risks.isEmpty {
            let hard = p.isBlocked
            VStack(alignment: .leading, spacing: 3) {
                ForEach(p.risks.prefix(3), id: \.self) { r in HStack(alignment: .firstTextBaseline, spacing: 6) { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(Color(hex: hard ? t.bad : t.warn)); (Text(r.why).fontWeight(.semibold) + Text("  " + r.part).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(hex: t.text2))).lineLimit(1).truncationMode(.tail) } }
                if hard { Text(p.refused ? "Return does not run this. Press ⌘Return if you are sure." : "Needs ⌘Return. Return alone does not run it.").foregroundStyle(Color(hex: p.refused ? t.bad : t.text2)).fontWeight(p.refused ? .bold : .regular) }
            }.font(.system(size: 11.5)).foregroundStyle(Color(hex: t.text)).accessibilityElement(children: .combine)
        }
        if let s = p.said {
            HStack(spacing: 7) {
                if p.risks.isEmpty { switch p.effect { case .reads: Chip(t.native ? "Reads only" : "READS ONLY", t.good); case .changes(let w): Chip(t.native ? w : w.uppercased(), t.warn); case .unknown: Chip(t.native ? "Check it first" : "CHECK IT FIRST", t.warn) } }
                Text(s.why.isEmpty ? "Written by the model" : s.why).lineLimit(1).truncationMode(.tail); ForEach(s.notes, id: \.self) { Text($0).foregroundStyle(Color(hex: t.warn)).lineLimit(1) }; Spacer(minLength: 0); if !p.isBlocked { Text("Edit it if you like. Return runs it.").foregroundStyle(Color(hex: t.muted)).lineLimit(1).layoutPriority(-1) }
            }.font(.system(size: 11.5)).foregroundStyle(Color(hex: t.text2)).accessibilityElement(children: .combine)
        }
    }
}

struct PromptField: NSViewRepresentable {
    let model: AppModel, p: PromptModel; @Binding var tall: Double
    @Environment(\.look) private var t
    func makeNSView(context: Context) -> NSScrollView {
        let s = Fitted(), e = PromptEditor.make(p); s.documentView = e; s.drawsBackground = false; s.hasVerticalScroller = false; s.borderType = .noBorder; s.verticalScrollElasticity = .none
        model.editors.setObject(e, forKey: p.id as NSString); let id = p.id, m = model
        e.onFocus = { m.focused(id) }; e.rule = { m.terminals.object(forKey: id as NSString)?.rule($0) ?? false }; e.scroll = { x in m.terminals.object(forKey: id as NSString)?.turn(x) }; e.onCopy = { m.terminals.object(forKey: id as NSString)?.copy(nil) }; e.meta = { m.profile(of: id).optionIsMeta }
        if m.book.chosen == id { Task { m.focusInput(id) } }; return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        guard let e = s.documentView as? PromptEditor else { return }; let f = model.font(of: model.profile(of: p.id)), n = NSFont(name: f.name, size: f.size) ?? .monospacedSystemFont(ofSize: f.size, weight: .regular), box = $tall
        e.sized = { h in if abs(box.wrappedValue - h) > 0.5 { DispatchQueue.main.async { box.wrappedValue = h } } }; e.dress(n, model.colors(of: model.profile(of: p.id)), t); e.isEditable = !p.isAsking
        e.list.show(p.items, p.row, p.picked, for: e, model)
    }
    static func dismantleNSView(_ s: NSScrollView, coordinator: ()) { (s.documentView as? PromptEditor)?.list.hide() }
}

/// Its text is always as wide as the field, so lines wrap and never slide sideways.
final class Fitted: NSScrollView { override func tile() { super.tile(); if let d = documentView, abs(d.frame.width - contentSize.width) > 0.5, contentSize.width > 20 { d.setFrameSize(NSSize(width: contentSize.width, height: d.frame.height)) } } }
/// An ordinary Mac text view, so clicking, selecting, ⌥ and ⌘ with arrows, Undo, dictation and input methods all work as everywhere.
final class PromptEditor: NSTextView, NSTextViewDelegate {
    private(set) var p: PromptModel!
    var onFocus: (() -> Void)?, rule: ((NSEvent) -> Bool)?, scroll: ((PageTurn) -> Void)?, sized: ((Double) -> Void)?
    let list = SuggestionPanel()
    private var colors = Theme.dark.terminal, face = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular), look: Theme?, history = UndoManager(), writing = false

    static func make(_ p: PromptModel) -> PromptEditor {
        let e = PromptEditor(frame: NSRect(x: 0, y: 0, width: 300, height: 18)); e.p = p; e.delegate = e; e.isRichText = false; e.importsGraphics = false; e.allowsUndo = true; e.drawsBackground = false; e.textContainerInset = .zero; e.textContainer?.lineFragmentPadding = 1; e.textContainer?.widthTracksTextView = true
        e.isVerticallyResizable = true; e.isHorizontallyResizable = false; e.autoresizingMask = .width; e.maxSize = NSSize(width: 1e6, height: 1e6); e.minSize = .zero
        for k in [\PromptEditor.isAutomaticQuoteSubstitutionEnabled, \.isAutomaticDashSubstitutionEnabled, \.isAutomaticTextReplacementEnabled, \.isAutomaticSpellingCorrectionEnabled, \.isContinuousSpellCheckingEnabled, \.isGrammarCheckingEnabled, \.isAutomaticLinkDetectionEnabled, \.isAutomaticDataDetectionEnabled, \.isAutomaticTextCompletionEnabled, \.smartInsertDeleteEnabled] { e[keyPath: k] = false }
        e.inlinePredictionType = .no; if #available(macOS 15.0, *) { e.writingToolsBehavior = .none }; e.setAccessibilityLabel("Command"); e.string = p.text
        p.write = { [weak e] t, c in e?.replace(t, c) }; return e
    }
    func undoManager(for v: NSTextView) -> UndoManager? { history }
    /// As one step that Undo takes back. Only what differs is replaced.
    private func replace(_ t: String, _ c: Int) {
        let a = Array(string.utf16), b = Array(t.utf16); var i = 0; while i < min(a.count, b.count), a[i] == b[i] { i += 1 }; var k = 0; while k < min(a.count, b.count) - i, a[a.count - 1 - k] == b[b.count - 1 - k] { k += 1 }
        if i > 0, i < a.count, UTF16.isTrailSurrogate(a[i]) || i < b.count && UTF16.isTrailSurrogate(b[i]) { i -= 1 }; if k > 0, UTF16.isTrailSurrogate(a[a.count - k]) { k -= 1 }
        let r = NSRange(location: i, length: a.count - i - k), n = String(decoding: b[i..<b.count - k], as: UTF16.self); breakUndoCoalescing(); let could = isEditable; isEditable = true; writing = true; defer { writing = false; tell() }
        if a != b, shouldChangeText(in: r, replacementString: n) { textStorage?.replaceCharacters(in: r, with: n); didChangeText() }; breakUndoCoalescing(); setSelectedRange(NSRange(location: min(c, b.count), length: 0)); isEditable = could
    }
    private var caretNow: Int { let r = selectedRange(); return r.location + r.length }
    private func tell() { guard !hasMarkedText(), !writing else { return }; p.edited(string, caret: caretNow); paint(); fit() }
    func textDidChange(_ n: Notification) { tell() }
    func textViewDidChangeSelection(_ n: Notification) { if !writing, string == p.text { p.edited(string, caret: caretNow) } }

    func dress(_ f: NSFont, _ c: TerminalColors, _ t: Theme) { guard f != face || c != colors || t != look else { fit(); return }; face = f; colors = c; look = t; font = f; insertionPointColor = NSColor(hex: t.accent); selectedTextAttributes = [.backgroundColor: NSColor(hex: t.accent).withAlphaComponent(0.35)]; typingAttributes = [.font: f, .foregroundColor: NSColor(hex: t.text)]; paint(); fit() }
    private func paint() {
        guard let s = textStorage, let t = look else { return }; let all = NSRange(location: 0, length: s.length); s.beginEditing(); s.setAttributes([.font: face, .foregroundColor: NSColor(hex: t.text)], range: all)
        if !p.willAsk { for x in Shell.paint(string) { let r = NSRange(location: x.range.lowerBound, length: x.range.count); guard NSMaxRange(r) <= s.length else { continue }; let v: UInt32? = switch x.paint { case .command: colors.ansi[p.risks.isEmpty ? 2 : 1]; case .flag: colors.ansi[4]; case .string: colors.ansi[3]; case .variable: colors.ansi[6]; case .sign: colors.ansi[5]; case .comment: colors.ansi[8]; case .plain: nil }; if let v { s.addAttribute(.foregroundColor, value: NSColor(hex: v), range: r) } } }
        s.endEditing(); typingAttributes = [.font: face, .foregroundColor: NSColor(hex: t.text)]
    }
    private func fit() { guard let l = layoutManager, let c = textContainer else { return }; l.ensureLayout(for: c); let line = l.defaultLineHeight(for: face), h = max(line, l.usedRect(for: c).height + (l.extraLineFragmentTextContainer != nil && l.usedRect(for: c).height < line * 2 ? 0 : 0)); sized?(min(h, line * 8).rounded(.up)) }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); fit() }

    // MARK: Keys

    override func becomeFirstResponder() -> Bool { let r = super.becomeFirstResponder(); if r { onFocus?() }; return r }
    override func resignFirstResponder() -> Bool { let r = super.resignFirstResponder(); if r, !p.items.isEmpty { p.press(.escape) }; return r }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { if window?.firstResponder === self, e.type == .keyDown, [36, 76].contains(e.keyCode), e.modifierFlags.contains(.command), !hasMarkedText() { if !e.isARepeat { p.press(.commandEnter) }; return true }; return super.performKeyEquivalent(with: e) }
    override func keyDown(with e: NSEvent) {
        if hasMarkedText() { super.keyDown(with: e); return }; let m = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if [36, 76].contains(e.keyCode) { if m == .command { if !e.isARepeat { p.press(.commandEnter) } } else if m == .shift || m == .option { insertText("\n", replacementRange: selectedRange()) } else if !e.isARepeat { p.press(.enter) }; return }
        if rule?(e) == true { return }
        if m == .control { switch e.charactersIgnoringModifiers?.lowercased() {
            case "c": p.interrupt(); return
            case "d": if p.text.isEmpty { p.desk?.raw("\u{4}", to: p.id) } else { deleteForward(nil) }; return
            case "l": p.desk?.raw("\u{c}", to: p.id); return
            case "r": p.press(.history); return
            case "u": deleteToBeginningOfLine(nil); return
            case "w": deleteWordBackward(nil); return
            default: break } }
        if m == .option, meta?() == true { switch e.characters(byApplyingModifiers: []) { case "b": moveWordBackward(nil); return; case "f": moveWordForward(nil); return; case "d": deleteWordForward(nil); return; default: break } }
        super.keyDown(with: e)
    }
    override func doCommand(by s: Selector) {
        switch s {
        case #selector(moveUp(_:)): if (!p.items.isEmpty || onEdge(true)), p.press(.up) { return }
        case #selector(moveDown(_:)): if (!p.items.isEmpty || onEdge(false)), p.press(.down) { return }
        case #selector(insertTab(_:)): p.press(.tab); return
        case #selector(insertBacktab(_:)): if !p.items.isEmpty { p.press(.up) }; return
        case #selector(cancelOperation(_:)): p.press(.escape); return
        case #selector(scrollPageUp(_:)), #selector(pageUp(_:)): scroll?(.up); return
        case #selector(scrollPageDown(_:)), #selector(pageDown(_:)): scroll?(.down); return
        case #selector(scrollToBeginningOfDocument(_:)): scroll?(.top); return
        case #selector(scrollToEndOfDocument(_:)): scroll?(.bottom); return
        default: break
        }
        super.doCommand(by: s)
    }
    /// The caret is in the first or the last row of the text as it is wrapped, so an arrow goes to earlier lines instead.
    private func onEdge(_ first: Bool) -> Bool { guard selectedRange().length == 0, let l = layoutManager, l.numberOfGlyphs > 0 else { return string.isEmpty }; let at = min(l.glyphIndexForCharacter(at: min(caretNow, max(0, string.utf16.count - 1))), l.numberOfGlyphs - 1), r = l.lineFragmentRect(forGlyphAt: at, effectiveRange: nil), end = l.lineFragmentRect(forGlyphAt: l.numberOfGlyphs - 1, effectiveRange: nil); let onExtra = string.hasSuffix("\n") && caretNow == string.utf16.count; return first ? r.minY <= 1 && !onExtra : onExtra || (r.minY >= end.minY - 1 && !string.hasSuffix("\n")) }
    override func paste(_ s: Any?) { pasteAsPlainText(s) }
    /// Without a selection here, Copy takes what is selected in the terminal.
    override func validateUserInterfaceItem(_ i: any NSValidatedUserInterfaceItem) -> Bool { i.action == #selector(copy(_:)) ? true : super.validateUserInterfaceItem(i) }
    override func copy(_ s: Any?) { if selectedRange().length > 0 { super.copy(s) } else { onCopy?() } }
    var onCopy: (() -> Void)?, meta: (() -> Bool)?
    /// Where the list hangs: at the start of the word that is being completed, on the screen.
    func spot(_ at: Int) -> NSRect { firstRect(forCharacterRange: NSRange(location: min(at, string.utf16.count), length: 0), actualRange: nil) }
}
public enum PageTurn: Sendable { case up, down, top, bottom }

/// A small window of its own, so the list can reach over the edges of the bar and takes no keys from it.
@MainActor final class SuggestionPanel {
    private var panel: NSPanel?
    static let line = 25.0, width = 440.0, most = 8
    var isShown: Bool { panel?.isVisible == true }
    var frame: NSRect? { panel?.frame }
    func hide() { if let q = panel { q.parent?.removeChildWindow(q); q.orderOut(nil) } }
    func show(_ all: [Suggestion], _ row: Int, _ picked: Bool, for e: PromptEditor, _ m: AppModel) {
        guard !all.isEmpty, let w = e.window, w.isVisible, let at = all.first?.range.lowerBound else { hide(); return }
        let q = panel ?? { let q = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true); q.isOpaque = false; q.backgroundColor = .clear; q.hasShadow = true; q.isReleasedWhenClosed = false; q.animationBehavior = .none; q.hidesOnDeactivate = false; q.setAccessibilityLabel("Suggestions"); panel = q; return q }()
        let p = e.p!; q.appearance = NSAppearance(named: m.theme.dark ? .darkAqua : .aqua)
        let v = SuggestionList(items: all, row: row, picked: picked) { p.choose($0) }.environment(\.look, m.theme).environment(\.awake, true).environment(\.colorScheme, m.theme.dark ? .dark : .light).transformEnvironment(\.controlActiveState) { $0 = .key }
        if let h = q.contentView as? NSHostingView<AnyView> { h.rootView = AnyView(v) } else { q.contentView = NSHostingView(rootView: AnyView(v)) }
        let size = NSSize(width: Self.width, height: Double(min(all.count, Self.most)) * Self.line + 10 + 22), r = e.spot(at), room = w.frame, below = r.minY - 5 - size.height
        // Below the line when the window has room there, otherwise above it.
        let y = below > room.minY + 4 ? below : r.maxY + 12, x = min(max(room.minX + 6, r.minX - 14), room.maxX - size.width - 6)
        q.level = w.level; q.setFrame(NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: size), display: true); if q.parent !== w { w.addChildWindow(q, ordered: .above) }; q.orderFront(nil)
    }
}
struct SuggestionList: View {
    let items: [Suggestion], row: Int, picked: Bool, choose: (Suggestion) -> Void
    @Environment(\.look) private var t
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: t.native ? 9 : 4)
        VStack(spacing: 0) {
            ScrollViewReader { r in ScrollView { VStack(spacing: 0) { ForEach(Array(items.enumerated()), id: \.offset) { i, s in line(s, i == row).id(i) } }.padding(5) }.scrollIndicators(.automatic).onChange(of: row, initial: true) { r.scrollTo(row) } }
            t.line.frame(height: t.hair); HStack { Text(picked ? "↩ or ⇥ puts it in" : "⇥ puts it in"); Spacer(); Text("↑↓ choose · esc close") }.font(.system(size: 10)).foregroundStyle(Color(hex: t.muted)).padding(.horizontal, 12).frame(height: 21.5)
        }.background(Backing(.panel)).clipShape(shape).overlay(shape.strokeBorder(t.native ? t.line : Color(hex: t.strongBorder), lineWidth: t.hair))
    }
    private func sign(_ k: Suggestion.Kind) -> String { switch k { case .command: "terminal"; case .alias: "arrow.turn.down.right"; case .option: "minus"; case .folder: "folder"; case .file: "doc"; case .past: "clock"; case .host: "network"; case .branch: "arrow.triangle.branch" } }
    private func line(_ s: Suggestion, _ on: Bool) -> some View {
        let full = on && picked, shape = RoundedRectangle(cornerRadius: t.native ? 5 : 3), ink = Color(hex: full ? t.onPrimary : t.text)
        return HStack(spacing: 8) { Image(systemName: sign(s.kind)).font(.system(size: 10, weight: .medium)).frame(width: 14).foregroundStyle(full ? ink : Color(hex: t.muted)); Text(s.title).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(ink).lineLimit(1).truncationMode(.middle); Spacer(minLength: 10); Text(s.note).font(.system(size: 11)).foregroundStyle(full ? ink.opacity(0.9) : Color(hex: t.muted)).lineLimit(1).layoutPriority(-1) }
            .padding(.horizontal, 8).frame(height: SuggestionPanel.line).background(full ? Color(hex: t.primary) : on ? Color(hex: t.primary).opacity(0.18) : .clear, in: shape).contentShape(shape).onTapGesture { choose(s) }.accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

