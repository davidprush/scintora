// The commands a person used before, read from the shell's own history file. It is only ever read.
import Foundation

public struct PastCommand: Equatable, Sendable { public var line: String, when: Date?; public init(_ line: String, _ when: Date? = nil) { self.line = line; self.when = when } }

public enum PastCommands {
    /// Oldest first, each command once at the place it was used last.
    public static func read(home: URL, shell: String = "zsh", most: Int = 5000) -> [PastCommand] {
        let f = home.appending(path: shell == "bash" ? ".bash_history" : shell == "fish" ? ".local/share/fish/fish_history" : ".zsh_history")
        guard let h = try? FileHandle(forReadingFrom: f) else { return [] }; defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0, from = size > 2 << 20 ? size - 2 << 20 : 0; try? h.seek(toOffset: from); guard var d = (try? h.readToEnd()) ?? nil else { return [] }
        if from > 0, let n = d.firstIndex(of: 10) { d = Data(d[(n + 1)...]) }
        return once(shell == "fish" ? fish(d) : parse(d), most)
    }
    public static func once(_ all: [PastCommand], _ most: Int = 5000) -> [PastCommand] { var seen = Set<String>(); return all.reversed().filter { !$0.line.isEmpty && seen.insert($0.line).inserted }.prefix(most).reversed() }

    /// zsh writes ": time:length;command", marks some bytes with 0x83, and continues a line after a backslash. bash writes "#time" above a command, or only the command.
    static func parse(_ d: Data) -> [PastCommand] {
        var b: [UInt8] = []; b.reserveCapacity(d.count); var marked = false
        for x in d { if marked { b.append(x ^ 32); marked = false } else if x == 0x83 { marked = true } else { b.append(x) } }
        var out: [PastCommand] = [], held = "", when: Date?
        for l in String(decoding: b, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if held.isEmpty {
                if l.isEmpty { continue }
                if l.hasPrefix("#"), let t = Double(l.dropFirst()) { when = Date(timeIntervalSince1970: t); continue }
                if let m = l.prefixMatch(of: /: (\d+):\d+;/) { when = Double(m.1).map { Date(timeIntervalSince1970: $0) }; held = String(l[m.range.upperBound...]) } else { held = l }
            } else { held += l }
            if held.hasSuffix("\\") { held = held.dropLast() + "\n"; continue }
            out.append(PastCommand(held.trimmingCharacters(in: .whitespacesAndNewlines), when)); held = ""; when = nil
        }
        return out
    }
    static func fish(_ d: Data) -> [PastCommand] {
        var out: [PastCommand] = []
        for l in String(decoding: d, as: UTF8.self).split(separator: "\n") { if l.hasPrefix("- cmd: ") { out.append(PastCommand(l.dropFirst(7).replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\\", with: "\\"))) } else if l.hasPrefix("  when: "), let t = Double(l.dropFirst(8)), !out.isEmpty { out[out.count - 1].when = Date(timeIntervalSince1970: t) } }
        return out
    }
}
/// Which words can be run on this Mac: programs in PATH, words of the shell and the person's aliases. Files are listed and nothing is started.
public struct CommandIndex: Sendable {
    public var programs: Set<String> = [], aliases: [String: String] = [:]
    public static let builtins: [String: String] = ["cd": "Go to a folder", "alias": "Give a command a short name", "export": "Set a variable for programs", "source": "Read commands from a file", "history": "Commands used before", "exit": "End the shell", "jobs": "Programs in the background", "fg": "Bring a program to the front", "bg": "Go on in the background", "echo": "Write text", "pwd": "Show the folder", "type": "Say what a word is", "unset": "Forget a variable", "unalias": "Forget an alias", "pushd": "Go to a folder and remember this one", "popd": "Go back to the remembered folder", "dirs": "Remembered folders", "umask": "Rights of new files", "ulimit": "Limits for programs", "set": "Options of the shell", "read": "Read a line", "wait": "Wait for the background", "exec": "Replace the shell", "eval": "Run text as a command", "test": "Check a condition", "true": "Do nothing", "command": "Run a program and no alias", "rehash": "Look for programs again", "setopt": "Turn on an option of zsh", "unsetopt": "Turn off an option of zsh"]
    public init(programs: Set<String> = [], aliases: [String: String] = [:]) { self.programs = programs; self.aliases = aliases }
    public func has(_ w: String) -> Bool { programs.contains(w) || Self.builtins[w] != nil || aliases[w] != nil }

    /// The folders that a login shell looks in, without asking one.
    public static func folders(home: URL, etc: URL = URL(fileURLWithPath: "/etc")) -> [String] {
        var out = ["/opt/homebrew/bin", "/opt/homebrew/sbin"]
        func lines(_ u: URL) -> [String] { ((try? String(contentsOf: u, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init).filter { $0.hasPrefix("/") } }
        out += lines(etc.appending(path: "paths")); let more = etc.appending(path: "paths.d"); for f in ((try? FileManager.default.contentsOfDirectory(atPath: more.path)) ?? []).sorted() { out += lines(more.appending(path: f)) }
        out += [".local/bin", "bin", ".cargo/bin", "go/bin", ".bun/bin", ".lmstudio/bin", ".cache/lm-studio/bin"].map { home.appending(path: $0).path }; var seen = Set<String>(); return out.filter { seen.insert($0).inserted }
    }
    public static func gather(home: URL, folders given: [String]? = nil) -> CommandIndex {
        var i = CommandIndex(); let fm = FileManager.default
        for f in given ?? folders(home: home) { for n in (try? fm.contentsOfDirectory(atPath: f)) ?? [] where !n.hasPrefix(".") && fm.isExecutableFile(atPath: f + "/" + n) { i.programs.insert(n) } }
        for f in [".aliases", ".zprofile", ".zshrc", ".zsh_aliases", ".bash_profile", ".bashrc", ".bash_aliases"] { if let s = try? String(contentsOf: home.appending(path: f), encoding: .utf8) { i.aliases.merge(aliases(in: s)) { _, b in b } } }
        return i
    }
    static func aliases(in s: String) -> [String: String] {
        var out: [String: String] = [:]
        for l in s.split(separator: "\n") { let t = Shell.tokens(String(l)); guard t.count > 1, t[0].text == "alias" else { continue }; for w in t.dropFirst() where w.kind == .word { if let e = w.text.firstIndex(of: "="), !w.text.hasPrefix("-") { out[String(w.text[..<e])] = String(w.text[w.text.index(after: e)...]) } } }
        return out
    }
}
