// The app's side of the prompt bar: which models there are, asking one, and when the shell waits for a line.
import AppKit
import Observation
import Security
import ScintoraAI
import ScintoraCore
import ScintoraHolder

extension AppModel: PromptDesk {
    public var choices: AISettings { settings.ai }
    public func prompt(for id: String) -> PromptModel { if let p = prompts[id] { return p }; let p = PromptModel(id: id, desk: self); prompts[id] = p; return p }
    /// The bar is there for a session that runs a shell and is not taken up by a program on the whole screen.
    public func showsPrompt(_ id: String) -> Bool { settings.ai.promptBar && status[id]?.state == .running && !prompt(for: id).isAway && access(to: id) != .watches }

    // MARK: Looking for models

    /// Reads lists and folders off the main thread (including Keychain lookups). It loads no model and starts no runner.
    public func lookForModels() {
        guard !still else { return }; let a = settings.ai, h = host; isLooking = true; lookAgain?.cancel()
        lookAgain = Task {
            let c = await Task.detached(priority: .utility) {
                var c = Discovery.Choices(); c.off = a.noModelsHere; c.addresses = a.addresses; c.folders = a.folders
                for r in a.keyed { c.keys[r] = KeyChest.read(r) }
                return c
            }.value
            guard !Task.isCancelled else { return }
            await h.allow(!a.noModelsHere); let r = await Discovery().look(c); guard !Task.isCancelled else { return }; reports = r; isLooking = false; lookedAt = .now
        }
    }
    /// Read again now and then, because programs are installed while the app is open.
    func learnCommands() {
        guard !still, learnedAt.map({ Date.now.timeIntervalSince($0) > 60 }) ?? true else { return }; learnedAt = .now; let home = FileManager.default.homeDirectoryForCurrentUser, shell = (settings.general.shell.isEmpty ? Self.loginShell : settings.general.shell) as NSString, name = shell.lastPathComponent
        Task { let (i, p) = await Task.detached(priority: .utility) { (CommandIndex.gather(home: home), PastCommands.read(home: home, shell: name)) }.value; index = i; let mine = pastLines.suffix(pastLines.count - pastRead); pastLines = PastCommands.once(p + mine); pastRead = max(0, pastLines.count - mine.count); prompts.values.forEach { $0.again() } }
    }
    static let shells: Set<String> = ["zsh", "bash", "fish", "sh", "dash", "ksh", "tcsh", "csh", "nu", "pwsh"]
    func stopModels() { let h = host, s = DispatchSemaphore(value: 0); Task.detached { await h.stop(); s.signal() }; _ = s.wait(timeout: .now() + 1) }
    static var loginShell: String { getpwuid(getuid()).map { String(cString: $0.pointee.pw_shell) } ?? "/bin/zsh" }
    public var models: [FoundModel] { reports.flatMap(\.models) }
    public var model: FoundModel? { models.first { $0.id == settings.ai.model } }
    /// For the bar at the bottom of the window.
    public var modelWords: String { settings.ai.noModelsHere ? "off" : settings.ai.model.isEmpty ? "none chosen" : (model?.title ?? "not found") + (prompts.values.contains(where: \.isAsking) ? ", working" : "") }

    /// Typing in an address should not start a search for every letter.
    func modelsChanged(_ old: AISettings) {
        prompts.values.forEach { $0.again() }; let a = settings.ai; guard !still, a.noModelsHere != old.noModelsHere || a.addresses != old.addresses || a.folders != old.folders || a.keyed != old.keyed else { return }
        let h = host; if a.noModelsHere { prompts.values.filter(\.isAsking).forEach { stopAsking($0) }; Task { await h.allow(false) } }
        lookAgain?.cancel(); lookAgain = Task { try? await Task.sleep(for: .milliseconds(700)); if !Task.isCancelled { lookForModels() } }
    }
    /// The command from before a restart, by a button. A risky one still needs ⌘Return.
    func runPlaced(_ id: String) { let p = prompt(for: id); if !showsPrompt(id) { feeds[id]?.send(Data([13])) } else if p.text.isEmpty { p.press(.enter) } else { takeOver(id) } }

    // MARK: Asking

    public func past(for id: String) -> [PastCommand] { pastLines }
    public func folder(of id: String) -> String { status[id]?.folder ?? "" }
    public func isElsewhere(_ id: String) -> Bool { SessionBook.parts(id).mac != nil }
    public func drafted(_ p: PromptModel) { mirror(p.id)?.draft(Draft(p.text, caret: p.caret)) }
    public func waiting(in id: String) -> String? { status[id]?.placed }
    public func ask(_ text: String, from p: PromptModel) {
        guard !settings.ai.noModelsHere else { p.fail(text, "Models are turned off on this Mac."); return }
        guard let m = model else { p.fail(text, settings.ai.model.isEmpty ? "No model is chosen yet." : "The chosen model was not found."); return }
        let id = p.id, s = status[id], v = ProcessInfo.processInfo.operatingSystemVersion.words, shell = s?.info.start?.shell ?? "", from = Date.now
        let q = ScintoraAI.Question(text, shell: ((shell.isEmpty ? Self.loginShell : shell) as NSString).lastPathComponent, folder: ((s?.folder ?? "") as NSString).abbreviatingWithTildeInPath, system: v, output: settings.ai.sharesOutput ? feeds[id]?.use { $0.text(scrollback: false).split(separator: "\n").suffix(40).joined(separator: "\n") } : nil)
        let key = settings.ai.keyed.contains(m.runner.rawValue) ? KeyChest.read(m.runner.rawValue) : nil, minutes = settings.ai.idleMinutes, h = host, known = isElsewhere(id) ? CommandIndex() : index, given = adapter; p.begin(text)
        p.task = Task { [weak p] in
            do {
                let a = try given?(m) ?? Ask.adapter(for: m, key: key, minutes: minutes, host: h), r = try await Ask.run(q, with: a) { c in await MainActor.run { p?.coming = c } }
                let notes = await Task.detached { Self.notes(r.command, known) }.value; try Task.checkCancellation()
                p?.land(r, Said(question: text, why: r.why, changes: r.changes, model: m.title, seconds: Date.now.timeIntervalSince(from), notes: notes))
            } catch { if !Task.isCancelled { p?.fail(text, "\(error)") } }
        }
    }
    public func stopAsking(_ p: PromptModel) { p.task?.cancel(); p.task = nil; p.phase = .idle; p.coming = "" }
    /// What can be seen without running it: a tool that is not here, or a line that no shell can read.
    nonisolated static func notes(_ c: String, _ i: CommandIndex) -> [String] {
        var out: [String] = []; if let f = Shell.fault(in: c) { out.append("The shell can't read it: " + f) }
        if !i.programs.isEmpty { for x in Shell.commands(c).joined() { if let w = x.words.first(where: { !$0.text.contains("=") })?.text, !w.isEmpty, !w.contains("/"), !w.contains("$"), !i.has(w), !out.contains(where: { $0.hasPrefix(w + " ") }) { out.append(w + " is not installed") } } }
        return out
    }

    // MARK: To the shell and back

    public func submit(_ line: String, to id: String) {
        guard let f = feeds[id] else { return }
        if !line.isEmpty { if status[id]?.info.isPrivate != true, !line.hasPrefix(" ") { pastLines = PastCommands.once(pastLines.filter { $0.line != line } + [PastCommand(line, .now)]) } }
        // What stood in the shell's own line is taken away first, so that only the line in the bar runs.
        if let d = f.use({ e -> Data in e.clearSelection(); e.scroll(.bottom); return line.isEmpty ? Data([13]) : Data([21]) + e.encodePaste(line) + Data([13]) }) { f.send(d) }
        status[id]?.placed = nil; terminals.object(forKey: id as NSString)?.refresh()
        let p = prompt(for: id); if !p.knowsPaste { p.isReady = false; Task { try? await Task.sleep(for: .milliseconds(700)); self.follow(id) } }
    }
    public func raw(_ s: String, to id: String) { terminals.object(forKey: id as NSString)?.type(s) ?? feeds[id]?.send(Data(s.utf8)) }
    /// Input-focus rule:
    /// - When the local shell is at its prompt (not on alternate screen), keyboard focus belongs in the bottom PromptBar.
    /// - While an interactive or remote foreground program runs (e.g. ssh, sudo, read, vim, btop, less), keyboard focus moves directly to TerminalView so raw keys reach the program, with a clear indicator in the bar.
    /// - When the foreground program or full-screen app exits back to the local shell, focus returns automatically to the PromptBar (even if SwiftUI is remounting the bar or an abnormal SSH exit left bracketed paste off).
    /// Pure focus-routing target for a session, independent of window key state or screen lock.
    public func desiredFocusTarget(for id: String) -> PromptModel.InputFocusTarget {
        (showsPrompt(id) && prompt(for: id).isReady) ? .promptBar : .terminal
    }
    func follow(_ id: String, force: Bool = false) {
        guard !still || force, let s = status[id] else { return }; let p = prompt(for: id), modes = mirror(id)?.cachedModes ?? feeds[id]?.use { ($0.onAlternateScreen, $0.mode(.bracketedPaste)) }
        let shell = s.atPrompt ?? Self.shells.contains(s.program), (whole, pastes) = modes ?? (false, false); if pastes, shell { p.knowsPaste = true }
        let pasteOK = p.knowsPaste ? (pastes || (s.atPrompt == true && Date.now.timeIntervalSince(p.sentAt) > 0.6 && p.returnedToPromptAt.map { Date.now.timeIntervalSince($0) >= 0.55 } == true)) : Date.now.timeIntervalSince(p.sentAt) > 0.6
        if shell && !whole && s.state == .running && !isQuiet(id) && p.knowsPaste && !pastes {
            if p.returnedToPromptAt == nil {
                p.returnedToPromptAt = .now
                Task { try? await Task.sleep(for: .milliseconds(600)); self.follow(id, force: force) }
            }
        } else {
            p.returnedToPromptAt = nil
        }
        let ready = modes != nil && s.state == .running && !isQuiet(id) && shell && !whole && pasteOK
        let wasAway = p.isAway
        if p.isAway != whole { p.isAway = whole }
        let target: PromptModel.InputFocusTarget = (showsPrompt(id) && ready) ? .promptBar : .terminal
        if p.focusTarget != target { p.focusTarget = target }
        let explicitForegroundProgram = !s.program.isEmpty && !Self.shells.contains(s.program) && (s.atPrompt == false)
        if ready == p.isReady {
            if whole || explicitForegroundProgram { p.focusHandTask?.cancel(); p.focusHandTask = nil; hand(id, toShell: true) }
            else if wasAway && !whole && ready { p.focusHandTask?.cancel(); p.focusHandTask = nil; hand(id, toShell: false) }
            return
        }
        p.isReady = ready
        p.focusHandTask?.cancel(); p.focusHandTask = nil
        if ready {
            hand(id, toShell: false)
        } else if whole || explicitForegroundProgram {
            // An explicit interactive/remote/full-screen program (ssh, sudo, read, vim, btop, less) needs direct terminal input immediately.
            hand(id, toShell: true)
        } else {
            // Brief debounce only for fast local shell builtins/commands so PromptBar does not flicker.
            p.focusHandTask = Task { try? await Task.sleep(for: .milliseconds(250)); guard !Task.isCancelled, !p.isReady else { return }; self.hand(id, toShell: true) }
        }
    }
    /// Moves the keyboard between the bar and the terminal of one session. Any other field (e.g. Find or Rename) keeps focus.
    func hand(_ id: String, toShell: Bool, retries: Int = 3) {
        let e = editors.object(forKey: id as NSString), v = terminals.object(forKey: id as NSString); guard let w = v?.window ?? e?.window else { return }
        if toShell {
            if let v, (e != nil && w.firstResponder === e) || w.firstResponder === w || w.firstResponder == nil {
                w.makeFirstResponder(v)
            }
        } else if book.chosen == id {
            if let e, e.window === w {
                if w.firstResponder === v || w.firstResponder === w || w.firstResponder == nil {
                    w.makeFirstResponder(e)
                }
            } else if retries > 0 {
                // SwiftUI may still be remounting PromptBar after exiting alternate screen (e.g. vim/btop/less).
                Task { try? await Task.sleep(for: .milliseconds(60)); if self.prompt(for: id).isReady { self.hand(id, toShell: false, retries: retries - 1) } }
            }
        }
    }
    /// Where typing goes for a session.
    func focusInput(_ id: String) { let p = prompt(for: id); if showsPrompt(id), p.isReady || (still && live), let e = editors.object(forKey: id as NSString) { e.window?.makeFirstResponder(e) } else if let v = terminals.object(forKey: id as NSString) { v.window?.makeFirstResponder(v) } }
    /// A key that was typed while the terminal had the keyboard. Plain typing belongs to the line in the bar.
    func redirect(_ e: NSEvent, _ id: String) -> Bool { guard showsPrompt(id), prompt(for: id).isReady, e.modifierFlags.isDisjoint(with: [.command, .control]), let t = editors.object(forKey: id as NSString) else { return false }; t.window?.makeFirstResponder(t); t.keyDown(with: e); return true }
    func paste(_ s: String, _ id: String) -> Bool { guard showsPrompt(id), prompt(for: id).isReady, let t = editors.object(forKey: id as NSString) else { return false }; t.window?.makeFirstResponder(t); t.insertText(s, replacementRange: t.selectedRange()); return true }
    /// Takes a command that waits in the shell into the bar.
    func takeOver(_ id: String) { guard let c = status[id]?.placed else { return }; feeds[id]?.send(Data([21])); status[id]?.placed = nil; let p = prompt(for: id); if let w = p.write { w(c, c.utf16.count) } else { p.edited(c, caret: c.utf16.count) }; focusInput(id) }
}
/// Keys of servers that want one. They are in the Mac's keychain and in no file of the app.
enum KeyChest {
    private static func query(_ r: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Scintora model server", kSecAttrAccount as String: r] }
    static func read(_ r: String) -> String? { var q = query(r); q[kSecReturnData as String] = true; var o: CFTypeRef?; guard SecItemCopyMatching(q as CFDictionary, &o) == errSecSuccess, let d = o as? Data else { return nil }; return String(data: d, encoding: .utf8) }
    static func write(_ r: String, _ k: String) -> Bool { SecItemDelete(query(r) as CFDictionary); guard !k.isEmpty else { return true }; var q = query(r); q[kSecValueData as String] = Data(k.utf8); return SecItemAdd(q as CFDictionary, nil) == errSecSuccess }
}
