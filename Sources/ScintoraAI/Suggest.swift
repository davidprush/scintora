// What could come next on the line: commands, options, files, folders and commands used before. Only folders are read, and nothing is run.
import Foundation

public struct Suggestion: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case command, alias, option, folder, file, past, host, branch }
    public var kind: Kind
    /// What the list shows, and a few words about it.
    public var title: String, note: String
    /// What is put in, and which part of the line it takes the place of, counted in UTF-16.
    public var insert: String, range: Range<Int>
    public var score = 0
    public var id: String { kind.rawValue + title }
    public init(_ kind: Kind, _ title: String, _ note: String, insert: String, range: Range<Int>, score: Int = 0) { self.kind = kind; self.title = title; self.note = note; self.insert = insert; self.range = range; self.score = score }
    /// The line after it was chosen, and where the caret goes. Everything around it stays.
    public func applied(to s: String) -> (text: String, caret: Int) {
        var u = Array(s.utf16), r = range.clamped(to: 0..<u.count); let new = Array(insert.utf16)
        // The rest of the same word is not written twice.
        var tail = r.upperBound; while tail < u.count, u[tail] != 32, u[tail] != 10, u[tail] != 9 { tail += 1 }
        let left = Array(u[r.upperBound..<tail]), bare = new.last == 32 ? Array(new.dropLast()) : new
        if !left.isEmpty, bare.count >= left.count, Array(bare.suffix(left.count)) == left { r = r.lowerBound..<tail }
        var put = new; if put.last == 32, r.upperBound < u.count, u[r.upperBound] == 32 { put.removeLast() }
        u.replaceSubrange(r, with: put); return (String(decoding: u, as: UTF16.self), r.lowerBound + put.count)
    }
}

public struct Suggester: Sendable {
    /// The line is for another Mac, so the folders of this one say nothing about it.
    public var isElsewhere = false
    public var index: CommandIndex, past: [PastCommand], folder: String, home: String, now: Date
    public init(index: CommandIndex, past: [PastCommand] = [], folder: String, home: String = NSHomeDirectory(), now: Date = .now) { self.index = index; self.past = past; self.folder = folder; self.home = home; self.now = now }

    /// How well a name fits what was typed. Nil when it does not.
    public static func fit(_ typed: String, _ name: String) -> Int? {
        if typed.isEmpty { return 100 }; if name == typed { return 1000 }; if name.hasPrefix(typed) { return 900 - min(200, name.count - typed.count) }
        let t = Array(typed.lowercased()), n = Array(name.lowercased()), whole = Array(name); if n.starts(with: t) { return 680 - min(100, n.count - t.count) }; guard t.count > 1, t[0] == n.first || n.count > t.count else { return nil }
        // Letters in order. Those at the start of a part count most, and gaps cost.
        var k = 0, score = 0, last = -1
        for (i, c) in n.enumerated() where k < t.count && c == t[k] { let starts = i == 0 || !n[i - 1].isLetter && !n[i - 1].isNumber || i < whole.count && whole[i].isUppercase; if k == 0, !starts { continue }; score += starts ? 60 : i == last + 1 ? 40 : 4 - min(4, i - last); last = i; k += 1 }
        return k == t.count && score > t.count * 18 ? 200 + min(300, score) - min(100, n.count) : nil
    }

    /// asked is true when the person pressed Tab, and then an empty word is completed too.
    public func suggest(_ s: String, caret: Int, asked: Bool = false, most: Int = 40) -> [Suggestion] {
        let u = Array(s.utf16), at = min(max(0, caret), u.count), before = String(decoding: u[..<at], as: UTF16.self)
        if !asked, at < u.count, ![32, 10, 9, 0x7c, 0x3b, 0x26, 0x29, 0x3e].contains(u[at]) { return [] } // in the middle of a word only when asked
        let all = Shell.tokens(before); var word = ShellToken(.word, at..<at, ""), head = all
        if let l = all.last { if l.kind == .comment { return [] }; if l.kind == .word, l.range.upperBound == at { word = l; head.removeLast() } }
        if let i = word.inner.last, word.open == nil, before.hasSuffix(i.text), !i.text.isEmpty { var s = Suggester(index: index, past: [], folder: folder, home: home, now: now); s.isElsewhere = isElsewhere; return s.suggest(i.text, caret: i.text.utf16.count, asked: asked, most: most).map { var x = $0; let by = at - i.text.utf16.count; x.range = x.range.lowerBound + by..<x.range.upperBound + by; return x } }
        // The words of the command that the caret is in.
        var cut = head.startIndex; for (i, t) in head.enumerated() where t.kind == .sign && !t.text.contains(">") && !t.text.contains("<") { cut = i + 1 }
        var mine = Array(head[cut...]); while let f = mine.first, Shell.isAssignment(f) || !f.isQuoted && Shell.openers.contains(f.text) || ["sudo", "command", "exec", "nohup", "time", "env", "xargs"].contains(f.text) && !(word.text.hasPrefix("-")) { mine.removeFirst() }
        let target = mine.last.map { $0.kind == .sign } ?? false; mine = mine.filter { $0.kind == .word }
        var out: [Suggestion] = []; let typed = word.text, isPath = typed.contains("/") || typed.hasPrefix("~") || typed.hasPrefix(".")
        func add(_ k: Suggestion.Kind, _ t: String, _ n: String, _ bonus: Int = 0, end: String = " ") { if let f = Self.fit(typed, t), t != typed { out.append(Suggestion(k, t, n, insert: t + end, range: word.range, score: f + bonus)) } }
        if mine.isEmpty, !target {
            guard asked || !typed.isEmpty else { return [] }
            if !isPath, !word.isQuoted {
                let used = Dictionary(past.suffix(1500).compactMap { $0.line.split(separator: " ").first.map { (String($0), 1) } }, uniquingKeysWith: +)
                for p in index.programs { add(.command, p, Self.known[p] ?? "command", min(80, used[p, default: 0] * 4)) }
                for (n, w) in CommandIndex.builtins where !index.programs.contains(n) { add(.command, n, w, 10 + min(80, used[n, default: 0] * 4)) }
                for (n, w) in index.aliases { add(.alias, n, w, 40) }
            }
            if isPath { out += files(word, foldersOnly: false) }
        } else {
            let key = path(of: mine), first = (mine.first?.text as NSString?)?.lastPathComponent ?? ""
            let taken = Set(mine.map(\.text))
            if !target, !word.isQuoted, !isPath { for (i, h) in (Hints.all[key] ?? []).enumerated() where h.word.hasPrefix("-") ? typed.hasPrefix("-") || typed.isEmpty : !typed.hasPrefix("-") { if !taken.contains(h.word) { add(h.word.hasPrefix("-") ? .option : .command, h.word, h.what, 60 - min(50, i)) } } }
            if !typed.hasPrefix("-") {
                if first == "ssh" || first == "scp" || first == "sftp", mine.count == 1 { for h in hosts() { add(.host, h, "from your SSH settings", 80, end: first == "ssh" ? " " : ":") } }
                if ["git switch", "git checkout", "git merge", "git rebase", "git branch"].contains(key) { for b in branches() { add(.branch, b, "branch", 80) } }
                let subs = Hints.all[key]?.contains { !$0.word.hasPrefix("-") } ?? false
                if target || !subs, asked || !typed.isEmpty || ["cd", "ls", "open", "cat"].contains(first) { out += files(word, foldersOnly: ["cd", "pushd", "rmdir"].contains(first)) }
            }
        }
        // Whole lines used before, which only go on from the end.
        let start = String(before.drop { $0 == " " }); if at == u.count, start.count >= 2 { var n = 0; for p in past.reversed() where p.line.hasPrefix(start) && p.line != start && !p.line.contains("\n") { out.append(Suggestion(.past, p.line, p.when.map { "used " + Self.ago($0, now) } ?? "used before", insert: p.line, range: before.utf16.count - start.utf16.count..<at, score: 740 - n * 12)); n += 1; if n == 4 { break } } }
        var seen = Set<String>(); return Array(out.sorted { ($0.score, $1.title.count, $1.title) > ($1.score, $0.title.count, $0.title) }.filter { seen.insert($0.insert.trimmingCharacters(in: .whitespaces)).inserted }.prefix(most))
    }
    /// Lines used before that hold what was typed, newest first.
    public func search(_ s: String, most: Int = 40) -> [Suggestion] {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased(); return past.reversed().lazy.filter { t.isEmpty || $0.line.lowercased().contains(t) }.prefix(most).map { Suggestion(.past, $0.line, $0.when.map { Self.ago($0, now) } ?? "", insert: $0.line, range: 0..<s.utf16.count) }
    }

    /// The longest known command: "docker compose up" from its words and options.
    private func path(of w: [ShellToken]) -> String { var k = "", first = true; for t in w { let n = first ? (t.text as NSString).lastPathComponent : t.text; if first { k = n; first = false; continue }; if n.hasPrefix("-") { continue }; if Hints.all[k + " " + n] != nil || Hints.all[k]?.contains(where: { $0.word == n }) == true { k += " " + n } else { break } }; return k }
    static let known = ["git": "versions of your files", "swift": "Swift compiler and packages", "brew": "programs from Homebrew", "docker": "containers", "ssh": "another computer's shell", "ls": "what is in a folder", "find": "look for files", "grep": "look for text", "curl": "talk to a web address", "cat": "show a file", "less": "read a file page by page", "tar": "pack and unpack", "top": "what is running", "btop": "system monitor", "htop": "what is running", "vim": "text editor", "nano": "text editor", "man": "the manual", "open": "open in an app", "cp": "copy", "mv": "move or rename", "rm": "delete for good", "mkdir": "make a folder", "touch": "make a file", "chmod": "who may open a file", "ps": "what is running", "kill": "end a program", "lsof": "open files and ports", "du": "size of folders", "df": "free space", "tail": "end of a file", "head": "start of a file", "sort": "sort lines", "sed": "change text", "awk": "work with columns", "npm": "JavaScript packages", "node": "run JavaScript", "python3": "run Python", "make": "build a project", "xcodebuild": "build with Xcode", "tmux": "several terminals", "rsync": "copy only what changed", "sudo": "run as administrator", "defaults": "settings of apps", "diskutil": "disks", "say": "speak text", "gh": "GitHub"]

    public static func ago(_ d: Date, _ now: Date) -> String { let s = now.timeIntervalSince(d); if s < 60 { return "just now" }; let (n, w) = s < 3600 ? (s / 60, "minute") : s < 86400 ? (s / 3600, "hour") : s < 86400 * 30 ? (s / 86400, "day") : s < 86400 * 365 ? (s / 86400 / 30, "month") : (s / 86400 / 365, "year"); return "\(Int(n)) \(w)\(Int(n) == 1 ? "" : "s") ago" }
    private func files(_ w: ShellToken, foldersOnly: Bool) -> [Suggestion] {
        guard !w.varies, !isElsewhere else { return [] }; let t = w.text, cut = t.lastIndex(of: "/").map { t.index(after: $0) } ?? t.startIndex, above = String(t[..<cut]), name = String(t[cut...]); if t == "~" { return [Suggestion(.folder, "~/", "your home folder", insert: "~/", range: w.range, score: 500)] }
        let real = above.isEmpty ? folder : above.hasPrefix("~/") ? home + above.dropFirst(1) : above.hasPrefix("/") ? above : folder + "/" + above; guard !real.isEmpty else { return [] }
        let root = URL(fileURLWithPath: real, isDirectory: true), all = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [])) ?? []; var out: [Suggestion] = []
        for f in all.prefix(4000) {
            let n = f.lastPathComponent; guard !n.hasPrefix(".") || name.hasPrefix("."), n != name, let fit = Self.fit(name, n) else { continue }
            let v = try? f.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]); var isFolder = v?.isDirectory == true; if v?.isSymbolicLink == true { var b: ObjCBool = false; isFolder = FileManager.default.fileExists(atPath: f.path, isDirectory: &b) && b.boolValue }
            guard isFolder || !foldersOnly else { continue }; let end = isFolder ? "/" : ""
            // Inside open quotes only the quote itself needs care.
            let put = switch w.open { case "\"": "\"" + above + n.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "$", with: "\\$").replacingOccurrences(of: "\u{60}", with: "\\\u{60}") + end + (isFolder ? "" : "\" "); case .some: "'" + above + n.replacingOccurrences(of: "'", with: "'\\''") + end + (isFolder ? "" : "' "); case nil: (above.hasPrefix("~/") ? "~/" + Shell.quotedPath(String(above.dropFirst(2))) : Shell.quotedPath(above)) + Shell.quoted(n) + (isFolder ? "/" : " ") }
            out.append(Suggestion(isFolder ? .folder : .file, n + end, isFolder ? "folder" : "file", insert: put, range: w.range, score: fit - (isFolder ? 0 : 5)))
        }
        return out
    }
    /// Names from the person's SSH settings. Patterns and what is included from elsewhere are left out.
    private func hosts() -> [String] { isElsewhere ? [] : ((try? String(contentsOfFile: home + "/.ssh/config", encoding: .utf8)) ?? "").split(separator: "\n").flatMap { l -> [String] in let w = l.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "=" }).map(String.init); return w.first?.lowercased() == "host" ? w.dropFirst().filter { !$0.contains("*") && !$0.contains("?") && !$0.hasPrefix("!") } : [] } }
    private func branches() -> [String] {
        if isElsewhere { return [] }
        var at = URL(fileURLWithPath: folder, isDirectory: true); let fm = FileManager.default; var git: URL?
        for _ in 0..<40 { let g = at.appending(path: ".git"); var isFolder: ObjCBool = false; if fm.fileExists(atPath: g.path, isDirectory: &isFolder) { if isFolder.boolValue { git = g } else if let s = try? String(contentsOf: g, encoding: .utf8), s.hasPrefix("gitdir: ") { let p = s.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines), d = URL(fileURLWithPath: p, relativeTo: at); git = (try? String(contentsOf: d.appending(path: "commondir"), encoding: .utf8)).map { URL(fileURLWithPath: $0.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: d) } ?? d }; break }; if at.path == "/" { break }; at = at.deletingLastPathComponent() }
        guard let g = git else { return [] }; var out = Set<String>(); let heads = g.appending(path: "refs/heads").standardizedFileURL
        if let e = fm.enumerator(at: heads, includingPropertiesForKeys: [.isRegularFileKey]) { for case let f as URL in e where (try? f.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { let a = f.standardizedFileURL.resolvingSymlinksInPath().pathComponents, b = heads.resolvingSymlinksInPath().pathComponents.count; out.insert(a.dropFirst(b).joined(separator: "/")); if out.count > 500 { break } } }
        for l in ((try? String(contentsOf: g.appending(path: "packed-refs"), encoding: .utf8)) ?? "").split(separator: "\n") { if let r = l.range(of: " refs/heads/") { out.insert(String(l[r.upperBound...])) } }
        return out.sorted()
    }
}
extension Shell { static func quotedPath(_ s: String) -> String { s.isEmpty ? "" : quoted(s) } }
