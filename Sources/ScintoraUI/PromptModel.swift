// What the prompt bar of one session holds and what its keys do. It knows no views, so all of it can be tested.
import Foundation
import Observation
import ScintoraAI
import ScintoraCore

/// Everything around a prompt that the app gives it.
@MainActor public protocol PromptDesk: AnyObject {
    var choices: AISettings { get }
    var index: CommandIndex { get }
    func past(for id: String) -> [PastCommand]
    func folder(of id: String) -> String
    /// A command from before a restart that still waits in the shell.
    func waiting(in id: String) -> String?
    /// Writes to the shell. The line goes there only from here.
    func submit(_ line: String, to id: String)
    func raw(_ s: String, to id: String)
    func ask(_ text: String, from p: PromptModel)
    func stopAsking(_ p: PromptModel)
    /// The line changed here, so other windows on the session show it as well.
    func drafted(_ p: PromptModel)
    /// The session runs on another Mac.
    func isElsewhere(_ id: String) -> Bool
}
extension PromptDesk { public func drafted(_ p: PromptModel) {}; public func isElsewhere(_ id: String) -> Bool { false } }
public struct Said: Equatable, Sendable { public var question: String, why: String, changes: String, model: String, seconds: Double, notes: [String]
    public init(question: String, why: String, changes: String, model: String, seconds: Double, notes: [String] = []) { self.question = question; self.why = why; self.changes = changes; self.model = model; self.seconds = seconds; self.notes = notes }
}

@MainActor @Observable public final class PromptModel {
    public enum Phase: Equatable, Sendable { case idle, asking(String), answered(Said), failed(String, String) }
    public enum Key: Equatable, Sendable { case enter, commandEnter, tab, up, down, escape, ask, history }
    public let id: String
    public private(set) var text = ""
    public private(set) var caret = 0
    public package(set) var phase = Phase.idle
    /// The command as far as the model has written it.
    public package(set) var coming = ""
    public private(set) var items: [Suggestion] = []
    public private(set) var row = 0
    public private(set) var picked = false
    public private(set) var risks: [Risk] = []
    public private(set) var isEnglish = false
    /// The shell waits for a line. While a program runs, keys go to that program instead.
    public package(set) var isReady = false
    /// Pure focus-routing target decided from shell/program state (independent of window key state or screen lock).
    public enum InputFocusTarget: String, Equatable, Sendable { case promptBar, terminal }
    /// A program uses the whole screen, so the bar is out of its way.
    public package(set) var isAway = false
    /// Where keyboard input should be routed for this session.
    public package(set) var focusTarget = InputFocusTarget.promptBar
    @ObservationIgnored var focusHandTask: Task<Void, Never>?
    /// Plain Return was pressed on a risky line.
    public private(set) var refused = false
    @ObservationIgnored public weak var desk: (any PromptDesk)?
    /// Changes the text in the view so that Undo knows about it. Without a view the text is changed here.
    @ObservationIgnored package var write: ((_ text: String, _ caret: Int) -> Void)?
    @ObservationIgnored var clock: () -> Date = { .now }
    /// The Mac on which the line is being typed, when that is another one.
    public private(set) var typist: String?
    /// Companion app that placed a command draft here (never auto-run).
    public private(set) var fromApp: String?
    @ObservationIgnored private var hearing = false
    private var forced = false
    @ObservationIgnored private var hushed: Int?
    @ObservationIgnored package var returnedToPromptAt: Date?
    @ObservationIgnored private var landed = Date.distantPast
    @ObservationIgnored private var searching = false
    /// Where in the earlier lines the arrows are, and what was typed before.
    @ObservationIgnored private var place: Int?
    @ObservationIgnored private var draft = ""
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored var knowsPaste = false
    @ObservationIgnored var sentAt = Date.distantPast
    @ObservationIgnored var task: Task<Void, Never>?
    /// Suggestions are worked out at once in tests, and away from the main thread in the app.
    @ObservationIgnored package var atOnce = false
    public init(id: String, desk: (any PromptDesk)? = nil) { self.id = id; self.desk = desk }

    public var isAsking: Bool { if case .asking = phase { true } else { false } }
    /// The line as it is now came from a model.
    public var said: Said? { if case .answered(let s) = phase { s } else { nil } }
    public var isBlocked: Bool { !risks.isEmpty && desk?.choices.guards != false }
    public var effect: Effect { Guard().effect(text) }
    /// Return asks a model instead of running the line.
    public var willAsk: Bool { forced || isEnglish }

    // MARK: Typing

    /// The view tells every change of the text or the caret here.
    public func edited(_ t: String, caret c: Int) {
        if t == text { if c != caret { caret = c; if !searching { looking?.cancel(); items = [] } }; return }
        text = t; caret = c; refused = false; place = nil; if !hearing { typist = nil; fromApp = nil; desk?.drafted(self) }
        if t.isEmpty { phase = .idle; forced = false; hushed = nil }; if case .failed = phase { phase = .idle }
        judge(); if searching { search() } else { look(asked: false) }
    }
    private func judge() {
        let c = desk?.choices ?? AISettings(), i = desk?.index ?? CommandIndex(), marked = English.marked(text) != nil
        isEnglish = marked || (c.spotsPlainEnglish && said == nil && English.isLikely(text) { i.has($0) }); if said != nil, !marked { isEnglish = false; forced = false }
        let line = text.isEmpty ? desk?.waiting(in: id) ?? "" : text; risks = willAsk || line.isEmpty ? [] : Guard(strict: c.strict, aliases: i.aliases).check(line)
    }
    /// Places a command drafted by a companion app or scintora://draft link into the prompt bar. Never runs it.
    public func placeFromApp(_ command: String, app: String?) {
        guard !isAsking else { return }
        let c = command.utf16.count
        phase = .idle; forced = false; refused = false
        if let w = write { w(command, c) }
        if text != command || caret != c { edited(command, caret: c) }
        shut()
        fromApp = app?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? app : "another app"
    }
    /// The line as it is being typed in another window. Nothing is suggested here for it, and it can be typed on.
    package func hear(_ t: String, _ c: Int, from mac: String?) {
        guard !isAsking else { return }; hearing = true; defer { hearing = false }; let c = min(max(0, c), t.utf16.count); if t != text { phase = .idle; forced = false }; if let w = write { w(t, c) }; if text != t || caret != c { edited(t, caret: c) }; shut(); typist = t.isEmpty ? nil : mac
    }
    /// The person changed a choice, so the line is looked at again.
    func again() { judge() }
    private func set(_ t: String, _ c: Int) { let keep = phase; if let w = write { w(t, c) }; if text != t || caret != c { edited(t, caret: c) }; if t.isEmpty { return }; if case .answered = keep { phase = keep; judge() } }

    // MARK: Keys

    /// Says whether the key was used. If not, the text view does with it what every Mac text field does.
    @discardableResult public func press(_ k: Key) -> Bool {
        switch k {
        case .escape: if !items.isEmpty { hushed = items[0].range.lowerBound; shut(); return true }; if isAsking { desk?.stopAsking(self); return true }; if refused { refused = false; return true }; return false
        case .up, .down:
            guard !items.isEmpty else { return remember(k == .up ? 1 : -1) }; row = (row + (k == .down ? (picked || searching ? 1 : 0) : -1) + items.count) % items.count; picked = true; return true
        case .tab: if isAsking { return true }; if !items.isEmpty { take(items[row]); return true }; look(asked: true, now: true); if items.count == 1 { take(items[0]) }; return true
        case .history: guard !isAsking else { return true }; if searching { if !items.isEmpty { row = (row + 1) % items.count; picked = true } } else { searching = true; search() }; return true
        case .ask: guard !isAsking else { return true }; let t = question; guard !t.isEmpty else { forced.toggle(); return true }; send(t); return true
        case .enter:
            if isAsking || !isReady { return true }; if picked || searching, !items.isEmpty { take(items[row]); return true }
            shut(); if willAsk { send(question); return true }
            // A second Return that was meant for the question must not run the answer unseen.
            if said != nil, clock().timeIntervalSince(landed) < 0.7 { return true }
            if isBlocked { refused = true; return true }; run(); return true
        case .commandEnter: if isAsking || !isReady || willAsk || (said != nil && clock().timeIntervalSince(landed) < 0.7) { return true }; shut(); run(); return true
        }
    }
    private var question: String { (English.marked(text) ?? text).trimmingCharacters(in: .whitespacesAndNewlines) }
    private func send(_ q: String) { guard !q.isEmpty else { return }; shut(); coming = ""; forced = false; desk?.ask(q, from: self) }
    private func run() {
        let t = text; sentAt = clock(); refused = false; place = nil; phase = .idle; forced = false; if !t.isEmpty { set("", 0) }; desk?.submit(t, to: id); judge()
    }
    /// ⌃C takes the line away, and goes to the shell when there is none.
    public func interrupt() { shut(); if isAsking { desk?.stopAsking(self) } else if text.isEmpty { desk?.raw("\u{3}", to: id) } else { phase = .idle; place = nil; set("", 0) } }

    // MARK: Answers

    /// The answer takes the place of the question as ordinary text. It is never run from here.
    package func land(_ a: Answer, _ s: Said) { coming = ""; phase = .answered(s); landed = clock(); forced = false; set(a.command, a.command.utf16.count); phase = .answered(s); judge(); shut() }
    package func fail(_ q: String, _ why: String) { coming = ""; phase = .failed(q, why) }
    package func begin(_ q: String) { phase = .asking(q); coming = "" }

    // MARK: Suggestions

    public func choose(_ s: Suggestion) { take(s) }
    private func take(_ s: Suggestion) { let a = s.applied(to: text), more = s.kind == .folder || a.text.hasSuffix(" "); shut(); hushed = nil; set(a.text, a.caret); if !more { shut() } }
    private func shut() { looking?.cancel(); items = []; row = 0; picked = false; searching = false }
    private func search() { items = suggester.search(text); row = 0; picked = false }
    private var suggester: Suggester { var s = Suggester(index: desk?.index ?? CommandIndex(), past: desk?.past(for: id) ?? [], folder: desk?.folder(of: id) ?? ""); s.isElsewhere = desk?.isElsewhere(id) == true; return s }
    private func look(asked: Bool, now: Bool = false) {
        looking?.cancel(); guard asked || (desk?.choices.suggests != false && !willAsk && !text.isEmpty) else { items = []; return }
        let s = suggester, t = text, c = caret
        func show(_ all: [Suggestion]) { let start = all.first?.range.lowerBound; if !asked, let h = hushed, all.contains(where: { $0.range.lowerBound == h }) { items = []; return }; if start != hushed { hushed = nil }; items = all; row = 0; picked = false }
        if atOnce || now { show(s.suggest(t, caret: c, asked: asked)); return }
        looking = Task { [weak self] in let all = await Task.detached(priority: .userInitiated) { s.suggest(t, caret: c, asked: asked) }.value; guard !Task.isCancelled, let self, self.text == t, self.caret == c else { return }; show(all) }
    }

    // MARK: Lines used before

    private func matches() -> [PastCommand] { let d = draft; return (desk?.past(for: id) ?? []).reversed().filter { d.isEmpty || $0.line.hasPrefix(d) } }
    private func remember(_ by: Int) -> Bool {
        guard !isAsking else { return true }; if place == nil { guard by > 0 else { return false }; draft = text }
        let m = matches().filter { $0.line != draft }, i = (place ?? -1) + by; guard i < m.count else { return true }
        shut(); if i < 0 { let d = draft; set(d, d.utf16.count) } else { let l = m[i].line; phase = .idle; set(l, l.utf16.count); place = i }; shut(); return true
    }
}

