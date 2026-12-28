// Sessions in groups, in the order the person dragged them to. Nothing is pinned.
import Foundation

public struct SessionInfo: Codable, Equatable, Identifiable, Sendable {
    public var id: String, name: String
    /// Empty for the account's own login shell.
    public var command: [String]
    public var folder: String
    public var created: Date
    /// Which profile it was made with, and the choices of that profile its helper needs. Older sessions have neither.
    public var profile: String?, start: StartInfo?
    /// Never written to disk, so it does not come back after the Mac restarts.
    public var isPrivate: Bool?
    public init(id: String = SessionInfo.newID(), name: String, command: [String] = [], folder: String = NSHomeDirectory(), created: Date = .now, profile: String? = nil, start: StartInfo? = nil, isPrivate: Bool? = nil) { self.id = id; self.name = name; self.command = command; self.folder = folder; self.created = created; self.profile = profile; self.start = start; self.isPrivate = isPrivate }
    /// Short, because a socket's path may have only 103 letters.
    public static func newID() -> String { let letters = Array("abcdefghjkmnpqrstuvwxyz23456789"); return String((0..<10).map { _ in letters.randomElement()! }) }
    public static func isID(_ s: String) -> Bool { (4...32).contains(s.count) && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }
}
/// How a session's shell is started, copied from its profile so that it starts the same way after the Mac restarts.
public struct StartInfo: Codable, Equatable, Sendable {
    public var shell = "", line = "", insideShell = true, environment: [EnvPair] = [], term = "xterm-256color", setsLocale = true, onExit = ExitChoice.keep, scrollback: Int? = 100_000, cursor = CursorChoice.block, cursorBlinks = false, shellIntegration: Bool? = nil
    public init() {}
    public init(_ p: Profile, shell: String) { self.shell = shell; line = p.command.trimmingCharacters(in: .whitespacesAndNewlines); insideShell = p.insideShell; environment = p.environment.filter(\.isUsable); term = p.term; setsLocale = p.setsLocale; onExit = p.onExit; scrollback = p.scrollback; cursor = p.cursor; cursorBlinks = p.cursorBlinks; shellIntegration = p.usesShellIntegration }
}
public struct MacGroup: Codable, Equatable, Identifiable, Sendable {
    public var id: String, name: String, open: Bool, sessions: [String]
    /// The Mac its sessions run on, when that is not the group itself. The person may make any number of groups for one Mac.
    public var mac: String?
    /// The person gave the name, so the Mac's own name no longer replaces it.
    public var renamed: Bool?
    public var host: String { mac ?? id }
    public init(id: String, name: String, open: Bool = true, sessions: [String] = [], mac: String? = nil) { self.mac = mac; self.id = id; self.name = name; self.open = open; self.sessions = sessions }
}
/// What is remembered of a session on another Mac, to show it while that Mac is away. The profile is this Mac's own choice.
public struct FarNote: Codable, Equatable, Sendable { public var name: String, profile: String?; public init(name: String, profile: String? = nil) { self.name = name; self.profile = profile } }
/// The order of the list at the side. It holds only ids; what each session is comes from its holder.
public struct SessionBook: Codable, Equatable, Sendable {
    public static let here = "this-mac"
    public private(set) var groups: [MacGroup]
    public var chosen: String?
    public var far: [String: FarNote]?
    public init(macName: String) { groups = [MacGroup(id: Self.here, name: macName)] }
    public var order: [String] { groups.flatMap(\.sessions) }
    public var count: Int { groups.reduce(0) { $0 + $1.sessions.count } }
    public func group(of session: String) -> MacGroup? { groups.first { $0.sessions.contains(session) } }

    public mutating func add(_ session: String, to group: String = SessionBook.here) {
        guard self.group(of: session) == nil, let g = groups.firstIndex(where: { $0.id == group }) else { return }
        groups[g].sessions.append(session); if chosen == nil { chosen = session }
    }
    public mutating func remove(_ session: String) {
        guard let g = groups.firstIndex(where: { $0.sessions.contains(session) }), let i = groups[g].sessions.firstIndex(of: session) else { return }
        groups[g].sessions.remove(at: i); far?[session] = nil
        if chosen == session { let s = groups[g].sessions; chosen = s.isEmpty ? groups.flatMap(\.sessions).first : s[min(i, s.count - 1)] }
    }
    /// Puts a session before another of the same Mac, or last when before is nil. It can go to another group of the same Mac, but not to another Mac, because its shell runs where it runs.
    @discardableResult public mutating func move(_ session: String, before: String?, to group: String? = nil) -> Bool {
        guard session != before, let from = groups.firstIndex(where: { $0.sessions.contains(session) }), let to = groups.firstIndex(where: { g in before.map { g.sessions.contains($0) } ?? (g.id == group ?? groups[from].id) }), groups[from].host == groups[to].host else { return false }
        groups[from].sessions.removeAll { $0 == session }
        groups[to].sessions.insert(session, at: before.flatMap { groups[to].sessions.firstIndex(of: $0) } ?? groups[to].sessions.count); return true
    }
    /// A new group for sessions of a Mac, put after that Mac's other groups.
    public mutating func newGroup(on mac: String = here) -> String {
        let n = (1...).lazy.map { $0 == 1 ? "New group" : "New group \($0)" }.first { n in !groups.contains { $0.name == n } }!, g = MacGroup(id: SessionInfo.newID(), name: n, mac: mac)
        groups.insert(g, at: (groups.lastIndex { $0.host == mac } ?? groups.count - 1) + 1); return g.id
    }
    /// Its sessions go to the Mac's own group and keep running. A Mac's own group can't be deleted.
    @discardableResult public mutating func deleteGroup(_ id: String) -> Bool {
        guard let i = groups.firstIndex(where: { $0.id == id }), let mac = groups[i].mac, groups.contains(where: { $0.id == mac }) else { return false }
        let s = groups.remove(at: i).sessions; groups[groups.firstIndex { $0.id == mac }!].sessions += s; return true
    }
    @discardableResult public mutating func moveGroup(_ id: String, before: String?) -> Bool {
        guard id != before, let i = groups.firstIndex(where: { $0.id == id }), before == nil || groups.contains(where: { $0.id == before }) else { return false }
        let g = groups.remove(at: i); groups.insert(g, at: before.flatMap { b in groups.firstIndex { $0.id == b } } ?? groups.count); return true
    }
    public mutating func addGroup(_ g: MacGroup) { if !groups.contains(where: { $0.id == g.id }) { groups.append(g) } }
    public mutating func setOpen(_ id: String, _ open: Bool) { if let i = groups.firstIndex(where: { $0.id == id }) { groups[i].open = open } }
    public mutating func rename(group id: String, _ name: String) { if let i = groups.firstIndex(where: { $0.id == id }) { groups[i].name = String(name.prefix(60)); groups[i].renamed = true } }
    public func sessions(on mac: String) -> [String] { groups.filter { $0.host == mac }.flatMap(\.sessions) }
    /// The Mac is no longer paired. Its groups go, and its sessions go on where they are.
    public mutating func forget(mac: String) { guard mac != Self.here else { return }; for s in sessions(on: mac) { remove(s) }; groups.removeAll { $0.host == mac } }
    /// Sessions of other Macs carry that Mac's name in front, so that no Mac can take the place of a session here.
    public static func parts(_ id: String) -> (mac: String?, id: String) { id.firstIndex(of: "/").map { (String(id[..<$0]), String(id[id.index(after: $0)...])) } ?? (nil, id) }
    public mutating func follow(macName: String, of mac: String = here) { if let i = groups.firstIndex(where: { $0.id == mac }), groups[i].renamed != true { groups[i].name = macName } }
    /// Makes the list match the sessions that exist: new ones go last, missing ones leave, and the order stays.
    public mutating func match(_ existing: [String], in group: String = SessionBook.here) {
        guard groups.contains(where: { $0.id == group }) else { return }
        for s in groups.filter({ $0.host == group }).flatMap(\.sessions) where !existing.contains(s) { remove(s) }
        for s in existing { add(s, to: group) }
        if chosen == nil || self.group(of: chosen!) == nil { chosen = groups.flatMap(\.sessions).first }
    }
}
