// Reads a command line the way a shell would, far enough to colour it, complete it and see what is risky in it. It never runs anything.
import Foundation

public struct ShellToken: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case word, sign, comment }
    public struct Inner: Equatable, Sendable { public var text: String, isFile: Bool }
    public var kind: Kind
    /// Counted in UTF-16, as text views count.
    public var range: Range<Int>
    /// Without quotes and escapes. For a sign, the sign itself.
    public var text: String
    public var isQuoted = false
    /// The quote that is still open at the end.
    public var open: Character?
    /// The text of $(…), \u{60}…\u{60} and <(…) in it.
    public var inner: [Inner] = []
    /// It holds a $ that the shell will replace.
    public var varies = false
    public init(_ kind: Kind, _ range: Range<Int>, _ text: String) { self.kind = kind; self.range = range; self.text = text }
}
/// One command of a line, with what it is fed and where its output goes.
public struct ShellCommand: Equatable, Sendable {
    public var words: [ShellToken] = [], targets: [(sign: String, to: ShellToken?)] = []
    /// It reads what the command before it writes.
    public var isFed = false
    public static func == (a: Self, b: Self) -> Bool { a.words == b.words && a.isFed == b.isFed && a.targets.map(\.sign) == b.targets.map(\.sign) && a.targets.map(\.to) == b.targets.map(\.to) }
}

public enum Shell {
    static let keywords: Set<String> = ["if", "then", "else", "elif", "fi", "while", "until", "do", "done", "for", "case", "esac", "in", "{", "}", "!", "[[", "]]", "function", "select", "repeat", "coproc"]
    /// Words after which a command begins.
    static let openers: Set<String> = ["if", "then", "else", "elif", "while", "until", "do", "{", "!", "coproc"]

    public static func tokens(_ s: String) -> [ShellToken] { var r = Reader(s); return r.all() }

    private struct Reader {
        let u: [UInt16]; var i = 0
        init(_ s: String) { u = Array(s.utf16) }
        func at(_ k: Int) -> UInt16 { k < u.count ? u[k] : 0 }
        func text(_ r: Range<Int>) -> String { String(decoding: u[r], as: UTF16.self) }
        static func c(_ s: Unicode.Scalar) -> UInt16 { UInt16(s.value) }
        static let tick: UInt16 = 0x60, back: UInt16 = 0x5c, one: UInt16 = 0x27, two: UInt16 = 0x22, dollar: UInt16 = 0x24, open: UInt16 = 0x28, close: UInt16 = 0x29, less: UInt16 = 0x3c, more: UInt16 = 0x3e, pipe: UInt16 = 0x7c, and: UInt16 = 0x26, semi: UInt16 = 0x3b, line: UInt16 = 0x0a, space: UInt16 = 0x20, tab: UInt16 = 0x09, hash: UInt16 = 0x23
        static func isEnd(_ c: UInt16) -> Bool { [space, tab, line, pipe, and, semi, open, close, less, more].contains(c) }

        mutating func all() -> [ShellToken] {
            var out: [ShellToken] = []
            while i < u.count {
                let c = u[i]
                if c == Self.space || c == Self.tab || c == 0x0d { i += 1; continue }
                if c == Self.back, at(i + 1) == Self.line { i += 2; continue }
                if c == Self.hash { let from = i; while i < u.count, u[i] != Self.line { i += 1 }; out.append(ShellToken(.comment, from..<i, text(from..<i))); continue }
                if let s = sign() { out.append(s); continue }
                out.append(word())
            }
            return out
        }
        private mutating func sign() -> ShellToken? {
            let from = i; var k = i; while (0x30...0x39).contains(at(k)) { k += 1 }
            if k > i, at(k) != Self.less, at(k) != Self.more { return nil }
            if at(k) == Self.less || at(k) == Self.more, at(k + 1) == Self.open { return nil } // <(…) is a word
            let signs = ["&>>", "<<<", "<<-", "&&", "||", ";;", "|&", "&>", ">>", ">|", ">&", "<<", "<&", "<>", "|", ";", "&", "(", ")", ">", "<", "\n"]
            for s in signs { let w = Array(s.utf16); if k + w.count <= u.count, Array(u[k..<k + w.count]) == w { i = k + w.count; return ShellToken(.sign, from..<i, s) } }
            return nil
        }
        private mutating func word() -> ShellToken {
            let from = i; var t = ShellToken(.word, from..<from, ""), out: [UInt16] = []
            func isProcess(_ k: Int) -> Bool { (at(k) == Self.less || at(k) == Self.more) && at(k + 1) == Self.open }
            while i < u.count {
                let c = u[i]
                if isProcess(i) { let (s, e) = inside(i + 1); t.inner.append(.init(text: s, isFile: true)); out += u[i..<e]; i = e; continue }
                if Self.isEnd(c) { break }
                switch c {
                case Self.back: if at(i + 1) == Self.line { i += 2 } else { if i + 1 < u.count { out.append(u[i + 1]) }; i = min(u.count, i + 2) }
                case Self.one:
                    t.isQuoted = true; i += 1; while i < u.count, u[i] != Self.one { out.append(u[i]); i += 1 }; if i < u.count { i += 1 } else { t.open = "'" }
                case Self.two:
                    t.isQuoted = true; i += 1; var shut = false
                    while i < u.count { let d = u[i]
                        if d == Self.two { i += 1; shut = true; break }
                        if d == Self.back, i + 1 < u.count { if [Self.two, Self.back, Self.dollar, Self.tick].contains(u[i + 1]) { out.append(u[i + 1]) } else if u[i + 1] != Self.line { out += [d, u[i + 1]] }; i += 2; continue }
                        if replaced(&t, &out) { continue }
                        out.append(d); i += 1
                    }
                    if !shut { t.open = "\"" }
                case Self.dollar where at(i + 1) == Self.one: t.isQuoted = true; i += 2; ansi(&out, &t)
                default: if replaced(&t, &out) { continue }; out.append(c); i += 1
                }
            }
            if i == from { out.append(u[i]); i += 1 } // never stand still
            t.range = from..<i; t.text = String(decoding: out, as: UTF16.self); return t
        }
        /// What the shell replaces: variables and the output of commands.
        private mutating func replaced(_ t: inout ShellToken, _ out: inout [UInt16]) -> Bool {
            if u[i] == Self.tick { var k = i + 1, s: [UInt16] = []; while k < u.count, u[k] != Self.tick { if u[k] == Self.back, k + 1 < u.count { k += 1 }; s.append(u[k]); k += 1 }; t.inner.append(.init(text: String(decoding: s, as: UTF16.self), isFile: false)); let e = min(u.count, k + 1); out += u[i..<e]; i = e; t.varies = true; return true }
            guard u[i] == Self.dollar else { return false }; t.varies = t.varies || i + 1 < u.count && !Self.isEnd(u[i + 1]) || at(i + 1) == Self.open
            guard at(i + 1) == Self.open else { return false }
            let (s, e) = inside(i + 1); if s.hasPrefix("(") { out += u[i..<e] } else { t.inner.append(.init(text: s, isFile: false)); out += u[i..<e] }; i = e; return true
        }
        /// The text between the bracket at k and the one that closes it.
        private func inside(_ k: Int) -> (String, Int) {
            var j = k + 1, deep = 1
            while j < u.count {
                switch u[j] {
                case Self.back: j += 1
                case Self.one: j += 1; while j < u.count, u[j] != Self.one { j += 1 }
                case Self.two: j += 1; while j < u.count, u[j] != Self.two { if u[j] == Self.back { j += 1 }; j += 1 }
                case Self.open: deep += 1
                case Self.close: deep -= 1; if deep == 0 { return (text(k + 1..<j), j + 1) }
                default: break
                }
                j += 1
            }
            return (text(min(k + 1, u.count)..<u.count), u.count)
        }
        /// $'…', where \x72 is a letter too.
        private mutating func ansi(_ out: inout [UInt16], _ t: inout ShellToken) {
            while i < u.count, u[i] != Self.one {
                guard u[i] == Self.back, i + 1 < u.count else { out.append(u[i]); i += 1; continue }
                let n = u[i + 1]; i += 2
                func digits(_ most: Int, _ base: Int) -> UInt16? { var v = 0, k = 0; while k < most, let d = Unicode.Scalar(at(i + k)).flatMap({ Character($0).hexDigitValue }), d < base { v = v * base + d; k += 1 }; i += k; return k > 0 ? UInt16(truncatingIfNeeded: v) : nil }
                switch n { case Self.c("n"): out.append(10); case Self.c("t"): out.append(9); case Self.c("r"): out.append(13); case Self.c("e"): out.append(27); case Self.c("x"): if let v = digits(2, 16) { out.append(v) }; case Self.c("u"): if let v = digits(4, 16) { out.append(v) }
                case 0x30...0x37: i -= 1; if let v = digits(3, 8) { out.append(v) }; default: out.append(n) }
            }
            if i < u.count { i += 1 } else { t.open = "'" }
        }
    }

    /// The commands of a line. Those in one list are joined by pipes.
    public static func commands(_ s: String) -> [[ShellCommand]] { commands(tokens(s)) }
    static func commands(_ all: [ShellToken]) -> [[ShellCommand]] {
        var lines: [[ShellCommand]] = [], line: [ShellCommand] = [], now = ShellCommand(), waits = false
        func end(_ fed: Bool) { if !now.words.isEmpty || !now.targets.isEmpty { line.append(now) }; now = ShellCommand(); now.isFed = fed && !line.isEmpty; waits = false; if !fed, !line.isEmpty { lines.append(line); line = [] } }
        for t in all {
            switch t.kind {
            case .comment: break
            case .sign: switch t.text {
                case "|", "|&": end(true)
                case "&&", "||", ";", ";;", "&", "\n", "(", ")": end(false)
                default: now.targets.append((t.text, nil)); waits = true }
            case .word:
                if waits { now.targets[now.targets.count - 1].to = t; waits = false }
                else if now.words.isEmpty, !t.isQuoted, keywords.contains(t.text) { if !openers.contains(t.text), !["fi", "done", "esac", "}", "]]"].contains(t.text) { now.words.append(t) } }
                else { now.words.append(t) }
            }
        }
        end(false); return lines
    }

    public enum Paint: Sendable { case command, flag, string, variable, sign, comment, plain }
    /// Which part of a line is what, for colouring it.
    public static func paint(_ s: String) -> [(range: Range<Int>, paint: Paint)] {
        var first = true, target = false
        return tokens(s).map { t in
            switch t.kind {
            case .comment: return (t.range, .comment)
            case .sign: target = t.text.contains(">") || t.text.contains("<"); if !target { first = true }; return (t.range, .sign)
            case .word:
                if target { target = false; return (t.range, .plain) }
                if first { if isAssignment(t) { return (t.range, .variable) }; if openers.contains(t.text), !t.isQuoted { return (t.range, .sign) }; first = false; return (t.range, .command) }
                return (t.range, t.isQuoted ? .string : t.text.hasPrefix("-") ? .flag : t.varies ? .variable : .plain)
            }
        }
    }
    static func isAssignment(_ t: ShellToken) -> Bool { guard let e = t.text.firstIndex(of: "="), let f = t.text.first, f.isLetter || f == "_" else { return false }; return t.text[..<e].allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "+" } }
    /// Written so that a shell reads it as one word.
    public static func quoted(_ s: String) -> String {
        guard !s.isEmpty else { return "''" }; if s.contains(where: \.isNewline) { return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return String(s.flatMap { c -> [Character] in c.isLetter || c.isNumber || "-_./,:+@%=^".contains(c) || !c.isASCII && !c.isWhitespace ? [c] : ["\\", c] })
    }
    /// Asks zsh only to read a command, which runs nothing. Nil when it reads well.
    public static func fault(in s: String) -> String? {
        let p = Process(), e = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = ["-fnc", s]; p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = e; p.environment = ["PATH": "/usr/bin:/bin"]
        guard (try? p.run()) != nil else { return nil }; let d = (try? e.fileHandleForReading.readToEnd()) ?? Data(); p.waitUntilExit()
        return p.terminationStatus == 0 ? nil : String(decoding: d, as: UTF8.self).split(separator: "\n").first.map { $0.replacingOccurrences(of: "zsh:1: ", with: "") } ?? "It is not a complete command."
    }
}
