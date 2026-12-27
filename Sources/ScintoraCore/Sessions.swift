// Sessions and the Macs they are on, in the order the person dragged them to. Nothing is pinned.
import Foundation

public struct SessionInfo: Codable, Equatable, Identifiable, Sendable {
    public var id: String, name: String
    /// Empty for the account's own login shell.
    public var command: [String]
    public var folder: String
    public var created: Date
    public init(id: String = SessionInfo.newID(), name: String, command: [String] = [], folder: String = NSHomeDirectory(), created: Date = .now) { self.id = id; self.name = name; self.command = command; self.folder = folder; self.created = created }
    /// Short, because a socket's path may have only 103 letters.
    public static func newID() -> String { let letters = Array("abcdefghjkmnpqrstuvwxyz23456789"); return String((0..<10).map { _ in letters.randomElement()! }) }
    public static func isID(_ s: String) -> Bool { (4...32).contains(s.count) && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }
}
public struct MacGroup: Codable, Equatable, Identifiable, Sendable {
    public var id: String, name: String, open: Bool, sessions: [String]
    public init(id: String, name: String, open: Bool = true, sessions: [String] = []) { self.id = id; self.name = name; self.open = open; self.sessions = sessions }
}
/// The order of the list at the side. It holds only ids; what each session is comes from its holder.
public struct SessionBook: Codable, Equatable, Sendable {
    public static let here = "this-mac"
    public private(set) var groups: [MacGroup]
    public var chosen: String?
    public init(macName: String) { groups = [MacGroup(id: Self.here, name: macName)] }
    public var count: Int { groups.reduce(0) { $0 + $1.sessions.count } }
    public func group(of session: String) -> MacGroup? { groups.first { $0.sessions.contains(session) } }

    public mutating func add(_ session: String, to group: String = SessionBook.here) {
        guard self.group(of: session) == nil, let g = groups.firstIndex(where: { $0.id == group }) else { return }
        groups[g].sessions.append(session); if chosen == nil { chosen = session }
    }
    public mutating func remove(_ session: String) {
        guard let g = groups.firstIndex(where: { $0.sessions.contains(session) }), let i = groups[g].sessions.firstIndex(of: session) else { return }
        groups[g].sessions.remove(at: i)
        if chosen == session { let s = groups[g].sessions; chosen = s.isEmpty ? groups.flatMap(\.sessions).first : s[min(i, s.count - 1)] }
    }
    /// Puts a session before another of the same Mac, or last when before is nil. A session can't move to another Mac, because its shell runs where it runs.
    @discardableResult public mutating func move(_ session: String, before: String?) -> Bool {
        guard session != before, let g = groups.firstIndex(where: { $0.sessions.contains(session) }), before == nil || groups[g].sessions.contains(before!) else { return false }
        groups[g].sessions.removeAll { $0 == session }
        groups[g].sessions.insert(session, at: before.flatMap { groups[g].sessions.firstIndex(of: $0) } ?? groups[g].sessions.count); return true
    }
    @discardableResult public mutating func moveGroup(_ id: String, before: String?) -> Bool {
        guard id != before, let i = groups.firstIndex(where: { $0.id == id }), before == nil || groups.contains(where: { $0.id == before }) else { return false }
        let g = groups.remove(at: i); groups.insert(g, at: before.flatMap { b in groups.firstIndex { $0.id == b } } ?? groups.count); return true
    }
    public mutating func addGroup(_ g: MacGroup) { if !groups.contains(where: { $0.id == g.id }) { groups.append(g) } }
    public mutating func setOpen(_ id: String, _ open: Bool) { if let i = groups.firstIndex(where: { $0.id == id }) { groups[i].open = open } }
    public mutating func rename(group id: String, _ name: String) { if let i = groups.firstIndex(where: { $0.id == id }) { groups[i].name = name } }
    /// Makes the list match the sessions that exist: new ones go last, missing ones leave, and the order stays.
    public mutating func match(_ existing: [String], in group: String = SessionBook.here) {
        guard let g = groups.first(where: { $0.id == group }) else { return }
        for s in g.sessions where !existing.contains(s) { remove(s) }
        for s in existing { add(s, to: group) }
        if chosen == nil || self.group(of: chosen!) == nil { chosen = groups.flatMap(\.sessions).first }
    }
}
