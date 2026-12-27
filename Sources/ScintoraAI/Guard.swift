// Says why a command is risky before it runs. It reads the words of the command and never runs any of them.
// It is a seat belt and not a wall: a script or program can do anything once it is started.
import Foundation

public struct Risk: Equatable, Hashable, Sendable {
    public enum Kind: String, Sendable, CaseIterable { case deletes, disk, device, rights, admin, download, hidden, power, history, other }
    public let kind: Kind, why: String
    /// The command it was found in, such as "rm -rf build".
    public let part: String
    public init(_ kind: Kind, _ why: String, _ part: String) { self.kind = kind; self.why = why; self.part = part }
}
/// What a command does, when that can be told from its name.
public enum Effect: Equatable, Sendable { case reads, changes(String), unknown }

public struct Guard: Sendable {
    /// Also stops for ordinary commands that delete or overwrite something.
    public var strict = false
    public var aliases: [String: String] = [:]
    public init(strict: Bool = false, aliases: [String: String] = [:]) { self.strict = strict; self.aliases = aliases }

    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish", "csh", "tcsh"]
    static let runners: Set<String> = shells.union(["perl", "ruby", "node", "deno", "bun", "php", "osascript", "swift", "lua", "tclsh"])
    static func runs(_ n: String) -> Bool { runners.contains(n) || n.hasPrefix("python") || n.hasPrefix("pypy") }
    static let fetchers: Set<String> = ["curl", "wget", "fetch", "aria2c", "http", "https", "xh", "nc", "ncat", "lynx", "ftp"]
    static let safeDevices: Set<String> = ["/dev/null", "/dev/stdout", "/dev/stderr", "/dev/stdin", "/dev/tty", "/dev/zero"]

    public func check(_ s: String) -> [Risk] { var seen = Set<Risk>(); return find(s, 0, []).filter { r in seen.insert(r).inserted } }

    private func find(_ s: String, _ deep: Int, _ opened: Set<String>) -> [Risk] {
        guard deep < 8 else { return [Risk(.hidden, "Commands inside commands go too deep to check", String(s.prefix(40)))] }
        var out: [Risk] = [], fetched = Set<String>()
        if s.filter({ !$0.isWhitespace }).contains(":(){:|:&};:") { out.append(Risk(.power, "Starts itself without end until the Mac stops responding", ":(){ :|:& };:")) }
        for line in Shell.commands(s) {
            var before: [String] = []
            for c in line {
                for t in c.words + c.targets.compactMap(\.to) { for i in t.inner { out += find(i.text, deep + 1, opened) } }
                for (sign, to) in c.targets where sign.contains(">") { if let d = to?.text.lowercased(), Self.isDevice(d) { out.append(Risk(.device, "Writes straight to a device, over whatever is on it", "\(sign) \(d)")) } else if strict, sign == ">" || sign == ">|" || sign == "&>", let to, !Self.safeDevices.contains(to.text), !to.text.hasPrefix("&") { out.append(Risk(.other, "Replaces everything in the file", "> \(to.text)")) } }
                let (name, args, admin) = unwrap(c.words)
                if let admin { out.append(Risk(.admin, "Runs as administrator and can change anything on this Mac", admin)) }
                if !name.isEmpty { out += judge(name, args, c, before, fetched, deep, opened) }
                if Self.fetchers.contains(name) { fetched.formUnion(Self.saved(name, args)) }
                before.append(name)
            }
        }
        return out
    }
    static func isDevice(_ p: String) -> Bool { p.hasPrefix("/dev/") && !safeDevices.contains(p) && !p.hasPrefix("/dev/fd/") && !p.hasPrefix("/dev/tty") }

    /// Takes away what only starts another command: sudo, env, xargs and the like.
    private func unwrap(_ words: [ShellToken]) -> (name: String, args: [ShellToken], admin: String?) {
        var w = words[...], admin: String?
        func skip(taking: Set<String>) { while let f = w.first, f.text.hasPrefix("-"), f.text != "-" { w = w.dropFirst(); if f.text == "--" { return }; if taking.contains(f.text), !w.isEmpty { w = w.dropFirst() } } }
        while let f = w.first {
            if Shell.isAssignment(f) { w = w.dropFirst(); continue }
            let n = Self.name(f)
            switch n {
            case "sudo", "doas": admin = words.map(\.text).joined(separator: " "); w = w.dropFirst(); skip(taking: ["-u", "-g", "-C", "-D", "-h", "-p", "-R", "-r", "-T", "-t", "-U", "--user", "--group"])
            case "command": if w.dropFirst().first.map({ ["-v", "-V"].contains($0.text) }) == true { return (n, Array(w.dropFirst()), admin) }; w = w.dropFirst(); skip(taking: [])
            case "builtin", "nohup", "time", "noglob", "nocorrect", "caffeinate", "stdbuf", "setsid", "ionice", "unbuffer", "arch": w = w.dropFirst(); skip(taking: ["-t", "-w", "-i", "-o", "-e"])
            case "exec": w = w.dropFirst(); skip(taking: ["-a"])
            case "env": w = w.dropFirst(); skip(taking: ["-u", "-P", "-C"])
            case "nice": w = w.dropFirst(); skip(taking: ["-n"])
            case "timeout", "gtimeout": w = w.dropFirst(); skip(taking: ["-s", "-k", "--signal", "--kill-after"]); w = w.dropFirst()
            case "xargs", "gxargs", "parallel": w = w.dropFirst(); skip(taking: ["-I", "-J", "-n", "-P", "-L", "-R", "-S", "-s", "-E", "-d", "-j", "-a"])
            default: return (n, Array(w.dropFirst()), admin)
            }
        }
        return ("", [], admin)
    }
    /// macOS finds programs whatever the case of their name.
    static func name(_ t: ShellToken) -> String { (t.text as NSString).lastPathComponent.lowercased() }
    /// Files a download was written to.
    private static func saved(_ n: String, _ a: [ShellToken]) -> Set<String> {
        var out = Set<String>(); for (i, t) in a.enumerated() { if ["-o", "--output", "-O", "--output-document"].contains(t.text), n != "curl" || t.text != "-O", i + 1 < a.count { out.insert(a[i + 1].text) } else if t.text.hasPrefix("--output=") { out.insert(String(t.text.dropFirst(9))) } }
        if n == "wget" || a.contains(where: { $0.text == "-O" || $0.text == "--remote-name" || $0.text.hasPrefix("-") && !$0.text.hasPrefix("--") && $0.text.contains("O") }) { for t in a where t.text.contains("/") && !t.text.hasPrefix("-") { out.insert((t.text as NSString).lastPathComponent) } }
        return Set(out.map { $0.hasPrefix("./") ? String($0.dropFirst(2)) : $0 })
    }
    private static func flags(_ a: [ShellToken]) -> (short: Set<Character>, long: Set<String>, rest: [String]) {
        var s = Set<Character>(), l = Set<String>(), r: [String] = [], over = false
        for t in a.map(\.text) { if over || !t.hasPrefix("-") || t == "-" { r.append(t) } else if t == "--" { over = true } else if t.hasPrefix("--") { l.insert(String(t.dropFirst(2).split(separator: "=").first ?? "")) } else { s.formUnion(t.dropFirst()) } }
        return (s, l, r)
    }

    private func judge(_ n: String, _ a: [ShellToken], _ c: ShellCommand, _ before: [String], _ fetched: Set<String>, _ deep: Int, _ opened: Set<String>) -> [Risk] {
        let part = ([n] + a.map(\.text)).joined(separator: " "), f = Self.flags(a), low = a.map { $0.text.lowercased() }; var out: [Risk] = []
        func say(_ k: Risk.Kind, _ why: String) { out.append(Risk(k, why, String(part.prefix(80)))) }
        if let known = aliases[n], !opened.contains(n) { out += find(known + " " + a.map { Shell.quoted($0.text) }.joined(separator: " "), deep + 1, opened.union([n])) }
        let wide = f.rest.contains { ["/", "/*", "~", "~/", "$HOME", "/System", "/Users", "/Library", "*", "."].contains($0) }
        switch n {
        case "rm", "grm", "unlink":
            let r = f.short.contains("r") || f.short.contains("R") || f.long.contains("recursive"), force = f.short.contains("f") || f.long.contains("force")
            if r && force { say(.deletes, wide ? "Deletes everything there, for good and without asking" : "Deletes folders with everything in them, for good and without asking") } else if r { say(.deletes, "Deletes folders with everything in them, for good") } else if force { say(.deletes, "Deletes files for good, without asking") } else if strict { say(.deletes, "Deletes files for good. They do not go to the Trash") }
        case "shred", "srm", "gshred": say(.deletes, "Overwrites and deletes files, so that nothing can bring them back")
        case "find", "gfind", "fd":
            if low.contains("-delete") { say(.deletes, "Deletes every file it finds, for good") }
            for x in ["-exec", "-execdir", "-ok", "-okdir", "-x", "--exec", "--exec-batch"] { if n != "fd" && !x.hasPrefix("-e") && !x.hasPrefix("-o") { continue }; var from = 0; while let i = low[from...].firstIndex(of: x) { let e = low[(i + 1)...].firstIndex { $0 == ";" || $0 == "+" } ?? low.count; out += find(a[(i + 1)..<e].map { Shell.quoted($0.text) }.joined(separator: " "), deep + 1, opened); from = e; if from >= low.count { break } } }
        case _ where n.hasPrefix("mkfs") || n.hasPrefix("newfs"): say(.disk, "Formats a disk. Everything on it is lost")
        case "dd", "gdd": if low.contains(where: { $0.hasPrefix("of=") || $0.hasPrefix("if=") }) { say(.disk, "Copies raw data over a disk or file. A wrong target is overwritten at once") }
        case "diskutil":
            let verbs = ["erase", "partitiondisk", "reformat", "zerodisk", "randomdisk", "secureerase", "delete", "resetfusion", "mergepartitions", "splitpartition", "destroy", "unmountdisk"]
            if low.contains(where: { v in verbs.prefix(10).contains { v.hasPrefix($0) } }) { say(.disk, "Erases or changes a disk. What is on it can be lost") }
        case "asr": if low.contains("restore") || low.contains("--erase") { say(.disk, "Overwrites a whole volume") }
        case "chmod", "gchmod":
            let all = f.rest.first.map { ["777", "0777", "1777", "a+rwx", "a=rwx", "ugo+rwx", "+rwx", "o+w", "a+w"].contains($0) } ?? false, r = f.short.contains("R") || f.long.contains("recursive")
            if r && all { say(.rights, "Lets everyone change every file in there") } else if r && wide { say(.rights, "Changes who may open every file there. macOS may stop working") } else if all, strict { say(.rights, "Lets everyone change the file") }
        case "chown", "chgrp": if f.short.contains("R"), wide || strict { say(.rights, "Changes who owns every file there") }
        case "tee", "gtee", "cp", "mv", "install": if let d = f.rest.map({ $0.lowercased() }).first(where: Self.isDevice) { say(.device, "Writes straight to a device, over whatever is on it (\(d))") } else if strict, n == "mv" || n == "cp", !f.short.contains("n"), !f.short.contains("i") { say(.other, "Replaces a file of the same name without asking") }
        case "shutdown", "reboot", "halt": say(.power, "Turns off or restarts this Mac")
        case "crontab": if f.short.contains("r") { say(.deletes, "Removes every scheduled job of this account") }
        case "csrutil", "spctl", "nvram": if low.contains(where: { $0.contains("disable") || $0 == "-c" }) { say(.rights, "Turns off a protection of macOS") }
        case "tmutil": if low.contains(where: { $0.hasPrefix("delete") }) { say(.deletes, "Deletes backups") }
        case "eval": out += find(a.map(\.text).joined(separator: " "), deep + 1, opened)
        case "ssh": var w = a[...]; while let x = w.first, x.text.hasPrefix("-") { w = w.dropFirst(); if x.text.count == 2, "bcDEeFIiJLlmOopQRSWw".contains(x.text.last!) { w = w.dropFirst() } }; if w.count > 1 { out += find(w.dropFirst().map(\.text).joined(separator: " "), deep + 1, opened) }
        case "git" where strict:
            if low.first == "push", low.contains("--force") || low.contains("-f") || low.contains("--mirror") { say(.history, "Replaces the history on the server") }
            if low.first == "reset", low.contains("--hard") { say(.history, "Throws away changes that are not committed") }; if low.first == "clean", f.short.contains("f") { say(.deletes, "Deletes files that git does not know") }
            if low.first == "checkout" || low.first == "restore", low.contains(".") { say(.history, "Throws away changes that are not committed") }; if low.first == "branch", a.contains(where: { $0.text == "-D" }) { say(.history, "Deletes a branch, even if it is not merged") }
        case "docker" where strict, "podman" where strict: if low.contains("prune") || low.contains("rm") || low.contains("rmi") { say(.deletes, "Removes containers, images or their data") }
        case "kill", "killall", "pkill": if strict || (n == "kill" && low.last == "-1") { say(.power, "Ends programs. What they have not saved is lost") }
        case "kubectl" where strict, "terraform" where strict: if low.contains("delete") || low.contains("destroy") { say(.deletes, "Removes running services") }
        case "dropdb" where strict: say(.deletes, "Deletes a whole database")
        case "brew" where strict: if ["uninstall", "remove", "rm", "autoremove", "cleanup"].contains(low.first ?? "") { say(.deletes, "Removes installed programs") }
        case "defaults" where strict: if low.first == "delete" { say(.deletes, "Deletes settings of an app") }
        default: break
        }
        // Something that comes from the network and is run without being read.
        let isShell = Self.shells.contains(n), code = a.contains { $0.text == "-c" || $0.text.hasPrefix("-") && !$0.text.hasPrefix("--") && isShell && $0.text.contains("c") }
        func fromNet(_ s: String) -> Bool { Shell.commands(s).joined().contains { Self.fetchers.contains(unwrap($0.words).name) } }
        if Self.runs(n) || ["source", ".", "eval"].contains(n), a.contains(where: { $0.inner.contains { fromNet($0.text) } }) { say(.download, "Runs what it downloads, before anyone can read it") }
        if isShell, let i = a.firstIndex(where: { $0.text.hasPrefix("-") && !$0.text.hasPrefix("--") && $0.text.contains("c") }), i + 1 < a.count { out += find(a[i + 1].text, deep + 1, opened) }
        if n == "osascript", a.contains(where: { $0.text.contains("administrator privileges") }) { say(.admin, "Runs as administrator and can change anything on this Mac") }
        if c.isFed, Self.runs(n), !code {
            // A program that is named reads the download as data. A lone shell, or one with -s, runs it.
            let script = isShell ? !f.short.contains("s") && !f.rest.filter { $0 != "-" }.isEmpty : a.contains { !$0.text.hasPrefix("-") || ["-m", "-e", "-c", "-ne", "-pe", "-lane", "-p", "-n"].contains($0.text) }
            if !script { if before.contains(where: Self.fetchers.contains) { say(.download, "Runs what it downloads, before anyone can read it") } else if before.contains(where: { ["base64", "xxd", "openssl", "gbase64", "uudecode"].contains($0) }) { say(.hidden, "Runs text that is hidden by its encoding") } else if strict { say(.other, "Runs whatever the command before it writes") } }
        }
        let started = Self.runs(n) || ["source", ".", "chmod", "open", "installer"].contains(n) ? f.rest.map { $0.hasPrefix("./") ? String($0.dropFirst(2)) : $0 } : []
        if !fetched.isEmpty, n != "chmod" || low.contains(where: { $0.contains("x") }), started.contains(where: fetched.contains) || fetched.contains(where: { $0.lowercased() == n || ($0 as NSString).lastPathComponent.lowercased() == n }) { say(.download, "Runs what it downloads, before anyone can read it") }
        return out
    }

    // MARK: What it does

    static let reading: Set<String> = ["ls", "pwd", "cat", "less", "more", "head", "tail", "grep", "egrep", "fgrep", "rg", "ag", "wc", "du", "df", "ps", "top", "htop", "btop", "lsof", "who", "whoami", "id", "date", "cal", "uptime", "uname", "sw_vers", "which", "whereis", "type", "file", "stat", "mdfind", "mdls", "man", "echo", "printf", "env", "printenv", "history", "cut", "uniq", "tr", "nl", "column", "diff", "cmp", "comm", "shasum", "md5", "basename", "dirname", "realpath", "tree", "jq", "ping", "dig", "host", "nslookup", "netstat", "ifconfig", "system_profiler", "ioreg", "vm_stat", "cd", "test", "[", "true", "sleep", "bat", "eza", "fd", "fastfetch", "otool", "strings", "hexdump", "xxd", "sysctl", "awk", "sort", "sed", "find", "seq", "groups", "arch", "hostname", "say", "command"]
    static let changing: [String: String] = ["mkdir": "Makes a folder", "touch": "Makes a file or changes its date", "mv": "Moves or renames", "cp": "Copies files", "ln": "Makes a link", "rm": "Deletes files", "rmdir": "Removes an empty folder", "chmod": "Changes who may open files", "chown": "Changes who owns files", "tar": "Packs or unpacks files", "zip": "Makes an archive", "unzip": "Unpacks files here", "kill": "Ends a program", "killall": "Ends programs", "pkill": "Ends programs", "open": "Opens it in an app", "tee": "Writes a file", "rsync": "Copies files", "scp": "Copies files between Macs", "defaults": "Changes settings of an app", "launchctl": "Changes background services", "xattr": "Changes marks on files", "sips": "Changes pictures", "ditto": "Copies files", "curl": "Talks to a server", "wget": "Downloads a file", "ssh": "Opens another computer", "networksetup": "Changes network settings", "pmset": "Changes power settings", "ffmpeg": "Makes a new media file", "code": "Opens an editor", "vim": "Opens an editor", "nano": "Opens an editor", "make": "Builds something", "docker": "Works with containers"]
    static let parts: [String: (reads: Set<String>, changes: [String: String], other: String)] = [
        "git": (["status", "log", "diff", "show", "blame", "shortlog", "describe", "rev-parse", "ls-files", "grep", "reflog"], ["add": "Marks changes for the next commit", "commit": "Saves a commit here", "push": "Sends commits to the server", "pull": "Brings in commits from the server", "fetch": "Downloads news from the server", "checkout": "Changes files in this folder", "switch": "Changes files in this folder", "merge": "Joins two branches", "clone": "Downloads a repository", "stash": "Puts changes aside", "reset": "Undoes commits or marks"], "Changes the repository"),
        "brew": (["list", "info", "search", "outdated", "deps", "uses", "leaves", "doctor", "config", "home", "desc"], ["install": "Installs a program", "upgrade": "Updates programs", "uninstall": "Removes a program", "update": "Updates the list of programs"], "Changes installed programs"),
        "swift": (["--version"], ["build": "Builds the package", "test": "Builds and runs the tests", "run": "Builds and runs the program"], "Builds something"),
        "docker": (["ps", "images", "logs", "inspect", "stats", "version", "info", "top"], [:], "Works with containers"),
        "npm": (["ls", "list", "view", "outdated", "audit"], ["install": "Installs packages here", "run": "Runs a script of the project"], "Changes packages"),
        "diskutil": (["list", "info", "activity"], [:], "Changes a disk")]

    public func effect(_ s: String) -> Effect {
        let all = Shell.commands(s).joined(); guard !all.isEmpty else { return .unknown }; var words: String?, unknown = false
        for c in all {
            if let t = c.targets.first(where: { $0.sign.contains(">") && $0.to.map { !Self.safeDevices.contains($0.text) && !($0.text.allSatisfy(\.isNumber)) } ?? false }) { words = words ?? (t.sign.contains(">>") ? "Adds to a file" : "Writes a file"); continue }
            if c.words.contains(where: { !$0.inner.isEmpty }) { unknown = true }
            let (n, a, admin) = unwrap(c.words); guard !n.isEmpty else { continue }; if admin != nil { unknown = true }
            let low = a.map(\.text)
            if let p = Self.parts[n] { let v = low.first { !$0.hasPrefix("-") } ?? low.first ?? ""; if p.reads.contains(v) { continue }; words = words ?? p.changes[v] ?? p.other; continue }
            if n == "sed", low.contains(where: { $0.hasPrefix("-i") || $0 == "--in-place" }) { words = words ?? "Changes files in place"; continue }
            if n == "sort", low.contains("-o") { words = words ?? "Writes a file"; continue }; if n == "sysctl", low.contains("-w") { words = words ?? "Changes a setting of macOS"; continue }
            if n == "find", let x = low.firstIndex(where: { $0.hasPrefix("-exec") || $0.hasPrefix("-ok") || $0 == "-delete" }) { if low[x] != "-delete", x + 1 < low.count, Self.reading.contains(low[x + 1]) { continue }; words = words ?? "Does something with every file it finds"; continue }
            if n == "awk", low.contains(where: { $0.contains(">") || $0.contains("system(") }) { unknown = true; continue }
            if n == "tar" { if low.first.map({ $0.contains("t") && !$0.contains("x") && !$0.contains("c") }) == true { continue } }
            if Self.reading.contains(n) { continue }; if let w = Self.changing[n] { words = words ?? w; continue }; unknown = true
        }
        return words.map(Effect.changes) ?? (unknown ? .unknown : .reads)
    }
}
