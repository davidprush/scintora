// One program on a pseudo-terminal of its own.
import Foundation
import ScintoraCore

final class PTY: @unchecked Sendable {
    let pid: pid_t
    private let master: Int32, queue: DispatchQueue
    private let input: any DispatchSourceRead, output: any DispatchSourceWrite, watch: any DispatchSourceProcess
    private var waiting = Data(), writing = false, shut = false, collected = false
    private let onOutput: (Data) -> Void, onEnd: (Int32) -> Void

    init(path: String, arguments: [String], environment: [String: String], folder: String, size: GridSize, queue: DispatchQueue, output give: @escaping (Data) -> Void, ended: @escaping (Int32) -> Void) throws {
        var m: Int32 = -1, s: Int32 = -1, ws = winsize(ws_row: UInt16(size.rows), ws_col: UInt16(size.columns), ws_xpixel: UInt16(clamping: size.columns * size.cellWidth), ws_ypixel: UInt16(clamping: size.rows * size.cellHeight))
        var name = [CChar](repeating: 0, count: 128)
        guard openpty(&m, &s, &name, nil, &ws) == 0 else { throw HolderError("A terminal could not be opened: \(String(cString: strerror(errno)))") }
        var t = termios(); if tcgetattr(s, &t) == 0 { t.c_iflag |= tcflag_t(IUTF8); tcsetattr(s, TCSANOW, &t) }
        _ = fcntl(m, F_SETFD, FD_CLOEXEC); _ = fcntl(m, F_SETFL, fcntl(m, F_GETFL) | O_NONBLOCK)
        var fa: posix_spawn_file_actions_t?, at: posix_spawnattr_t?; posix_spawn_file_actions_init(&fa); posix_spawnattr_init(&at)
        defer { posix_spawn_file_actions_destroy(&fa); posix_spawnattr_destroy(&at); close(s) }
        // The new process leads a session, so the first terminal it opens becomes its controlling one. That is what makes ⌃C and job control work.
        posix_spawn_file_actions_addopen(&fa, 0, name, O_RDWR, 0); posix_spawn_file_actions_adddup2(&fa, 0, 1); posix_spawn_file_actions_adddup2(&fa, 0, 2)
        var isFolder: ObjCBool = false; posix_spawn_file_actions_addchdir_np(&fa, FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder) && isFolder.boolValue ? folder : NSHomeDirectory())
        var none = sigset_t(), all = sigset_t(); sigemptyset(&none); sigfillset(&all); posix_spawnattr_setsigmask(&at, &none); posix_spawnattr_setsigdefault(&at, &all)
        posix_spawnattr_setflags(&at, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        let a = arguments.map { strdup($0) } + [nil], e = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]; defer { a.forEach { free($0) }; e.forEach { free($0) } }
        var child: pid_t = 0; let r = posix_spawn(&child, path, &fa, &at, a, e)
        guard r == 0 else { close(m); throw HolderError("\((path as NSString).lastPathComponent) could not start: \(String(cString: strerror(r)))") }
        pid = child; master = m; self.queue = queue; onOutput = give; onEnd = ended
        input = DispatchSource.makeReadSource(fileDescriptor: m, queue: queue); output = DispatchSource.makeWriteSource(fileDescriptor: m, queue: queue); watch = DispatchSource.makeProcessSource(identifier: child, eventMask: .exit, queue: queue)
        let left = DispatchGroup(); left.enter(); left.enter(); input.setCancelHandler { left.leave() }; output.setCancelHandler { left.leave() }; left.notify(queue: queue) { close(m) }
        input.setEventHandler { [weak self] in self?.read() }; output.setEventHandler { [weak self] in self?.flush() }; watch.setEventHandler { [weak self] in self?.collect() }
        input.resume(); watch.resume(); queue.async { [weak self] in self?.collect() } // it may have ended before anyone was watching
    }
    private func read() {
        var b = [UInt8](repeating: 0, count: 64 << 10), got = Data()
        while got.count < 256 << 10 {
            let n = Darwin.read(master, &b, b.count)
            if n > 0 { got.append(contentsOf: b[0..<n]) } else if n < 0, errno == EINTR { continue } else { if n == 0 || errno != EAGAIN { stopReading() }; break }
        }
        if !got.isEmpty { onOutput(got) }
    }
    private var reading = true
    private func stopReading() { if reading { reading = false; input.cancel() } }
    private func collect() {
        guard !collected else { return }
        var s: Int32 = 0; let r = waitpid(pid, &s, WNOHANG); guard r == pid || (r < 0 && errno == ECHILD) else { return }
        collected = true; watch.cancel(); if reading { read() }; shutDown(); onEnd(s & 0x7f == 0 ? s >> 8 & 0xff : 128 + (s & 0x7f))
    }
    private func shutDown() { guard !shut else { return }; shut = true; stopReading(); if !writing { output.resume() }; output.cancel(); waiting = Data() }
    func write(_ d: Data) { guard !shut else { return }; waiting.append(d); if !writing { flush() } }
    private func flush() {
        while !waiting.isEmpty {
            let n = waiting.withUnsafeBytes { Darwin.write(master, $0.baseAddress!, min($0.count, 16 << 10)) }
            if n < 0 { if errno == EINTR { continue }; if errno == EAGAIN { if !writing { writing = true; output.resume() }; return }; waiting = Data(); break }
            waiting = Data(waiting.dropFirst(n))
        }
        if writing, !shut { writing = false; output.suspend() }
    }
    func resize(_ s: GridSize) { guard !shut else { return }; var w = winsize(ws_row: UInt16(s.rows), ws_col: UInt16(s.columns), ws_xpixel: UInt16(clamping: s.columns * s.cellWidth), ws_ypixel: UInt16(clamping: s.rows * s.cellHeight)); _ = ioctl(master, TIOCSWINSZ, &w) }
    /// The group that has the terminal now: the shell's own, or the program it started.
    var front: pid_t { shut ? 0 : max(0, tcgetpgrp(master)) }
    /// Asks everything on this terminal to end, then insists.
    func end() {
        guard !collected else { return }; let f = front, p = pid
        if f > 1 { kill(-f, SIGHUP) }; kill(-p, SIGHUP); kill(p, SIGHUP); if f > 1 { kill(-f, SIGCONT) }
        queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in guard let self, !self.collected else { return }; if f > 1, getpgid(f) > 0 { kill(-f, SIGKILL) }; kill(-p, SIGKILL); kill(p, SIGKILL) }
    }
    func redraw() { let f = front; if f > 1 { kill(-f, SIGWINCH) } }

    static func name(of p: pid_t) -> String { var b = [CChar](repeating: 0, count: 256); guard p > 0, proc_name(p, &b, 256) > 0 else { return Front.name(of: p) }; return b.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } }
    static func folder(of p: pid_t) -> String {
        var i = proc_vnodepathinfo(); let n = Int32(MemoryLayout<proc_vnodepathinfo>.size); guard p > 0, proc_pidinfo(p, PROC_PIDVNODEPATHINFO, 0, &i, n) == n else { return "" }
        return withUnsafeBytes(of: &i.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    }
}
/// How a session's program is started: always through the account's own login shell, so PATH is the one the person knows.
struct Launch {
    let path: String, arguments: [String], environment: [String: String]
    init(command: [String], start: StartInfo? = nil, environment base: [String: String] = ProcessInfo.processInfo.environment) {
        let u = getpwuid(getuid()), home = u.map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory(), user = u.map { String(cString: $0.pointee.pw_name) } ?? NSUserName()
        var shell = u.map { String(cString: $0.pointee.pw_shell) } ?? "/bin/zsh"; if let s = start?.shell, s.hasPrefix("/"), access(s, X_OK) == 0 { shell = s }; if access(shell, X_OK) != 0 { shell = "/bin/zsh" }
        let name = (shell as NSString).lastPathComponent
        path = shell
        if command.isEmpty, let s = start, !s.line.isEmpty, !s.insideShell { arguments = ["-" + name] + (["zsh", "bash", "fish"].contains(name) ? ["-i"] : []) + ["-c", s.line] }
        else if command.isEmpty { arguments = ["-" + name] } else {
            let words = command.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
            arguments = ["-" + name] + (["zsh", "bash", "fish"].contains(name) ? ["-i"] : []) + ["-c", "exec " + words]
        }
        var e = base.filter { !$0.key.hasPrefix("SCINTORA_") && !$0.key.hasPrefix("XPC_") && !["OLDPWD", "PWD", "SHLVL", "_", "TERM_SESSION_ID", "COLUMNS", "LINES", "NO_COLOR"].contains($0.key) }
        e["HOME"] = home; e["USER"] = user; e["LOGNAME"] = user; e["SHELL"] = shell; e["TERM"] = start?.term ?? "xterm-256color"; if e["TERM"] == "xterm-256color" { e["COLORTERM"] = "truecolor" } else { e["COLORTERM"] = nil }; e["TERM_PROGRAM"] = "Scintora"; e["TERM_PROGRAM_VERSION"] = ScintoraVersion.number
        if e["PATH"] == nil { e["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin" }
        if start?.setsLocale != false, e["LC_ALL"] == nil, e["LC_CTYPE"] == nil, e["LANG"] == nil { let l = Locale.current; e["LANG"] = "\(l.language.languageCode?.identifier ?? "en")_\(l.region?.identifier ?? "US").UTF-8" }
        for v in start?.environment ?? [] where v.isUsable { e[v.name] = v.value }
        environment = e
    }
}
