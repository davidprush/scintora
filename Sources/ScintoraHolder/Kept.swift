// What brings a session back after the Mac restarts: its text, its folder and the command that was running. Only this account can read it.
import Foundation
import ScintoraCore

struct Kept: Codable, Equatable {
    /// The command in front, as a shell would take it. Empty while the shell waits at its prompt.
    var line = ""
    var folder = "", ended: Int32?, size = GridSize(columns: 80, rows: 24)
    /// Counts are kept as well, so that a restored session is not mistaken for a new one.
    var saved = Date.now
    /// Semantic and heuristic command block boundaries preserved across holder restarts.
    var blocks: [CommandBlock]?

    static func read(_ id: String, _ p: Places) -> Kept? { (try? Data(contentsOf: p.last(id))).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } }
    static func forget(_ id: String, _ p: Places) { unlink(p.last(id).path); unlink(p.screen(id).path) }
}

/// The command line of the program in front of a terminal, taken from the processes themselves.
enum Front {
    /// Nil when it can't be read. Parts of a pipeline are put together again; where output was redirected to is not known.
    static func line(group: pid_t, shell: pid_t) -> String? {
        guard group > 0, group != shell else { return "" }
        let stages = members(of: group).filter { parent(of: $0) == shell }.sorted(), all = stages.isEmpty ? [group] : stages
        let lines = all.map(line(of:)); guard lines.allSatisfy({ $0 != nil }) else { return nil }
        let l = lines.compactMap { $0 }.joined(separator: " | "); return l.count <= 4000 ? l : nil
    }
    private static func members(of group: pid_t) -> [pid_t] {
        var p = [pid_t](repeating: 0, count: 256); let n = p.withUnsafeMutableBytes { proc_listpids(UInt32(PROC_PGRP_ONLY), UInt32(group), $0.baseAddress, Int32($0.count)) }
        return p.prefix(max(0, Int(n)) / MemoryLayout<pid_t>.size).filter { $0 > 0 }
    }
    private static func info(_ p: pid_t) -> kinfo_proc? { var k = kinfo_proc(), n = MemoryLayout<kinfo_proc>.stride, m = [CTL_KERN, KERN_PROC, KERN_PROC_PID, p]; return sysctl(&m, 4, &k, &n, nil, 0) == 0 && n > 0 ? k : nil }
    private static func parent(of p: pid_t) -> pid_t { info(p)?.kp_eproc.e_ppid ?? 0 }
    private static func line(of p: pid_t) -> String? {
        if let a = arguments(of: p), !a.isEmpty { return a.allSatisfy { !$0.unicodeScalars.contains { $0.value < 32 || $0.value == 127 } } ? a.map(quoted).joined(separator: " ") : nil }
        // macOS shows the arguments of another account's program to nobody. top is one of those, and its name alone starts it again.
        let name = name(of: p); return RecoverySettings.usual.contains(name) ? name : nil
    }
    /// Works for programs of other accounts as well.
    static func name(of p: pid_t) -> String { guard p > 0, var k = info(p) else { return "" }; return withUnsafeBytes(of: &k.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
    static func arguments(of p: pid_t) -> [String]? {
        var m = [CTL_KERN, KERN_PROCARGS2, p], n = 0; guard sysctl(&m, 3, nil, &n, nil, 0) == 0, n > 4 else { return nil }
        var b = [UInt8](repeating: 0, count: n); guard sysctl(&m, 3, &b, &n, nil, 0) == 0, n > 4 else { return nil }
        let count = b.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }; var i = 4, out: [String] = []
        while i < n, b[i] != 0 { i += 1 }; while i < n, b[i] == 0 { i += 1 }
        while i < n, out.count < count { let s = i; while i < n, b[i] != 0 { i += 1 }; out.append(String(decoding: b[s..<i], as: UTF8.self)); i += 1 }
        return out
    }
    static func quoted(_ s: String) -> String { !s.isEmpty && s.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || "-_.,:/%+@=".unicodeScalars.contains($0) } ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
