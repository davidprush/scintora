// How sessions share the window: one, or several side by side and above each other.
import Foundation

public indirect enum Pane: Codable, Equatable, Sendable {
    case one(String)
    /// parts and shares always have the same length, and shares add up to 1.
    case split(down: Bool, parts: [Pane], shares: [Double])

    public var sessions: [String] { switch self { case .one(let s): [s]; case .split(_, let p, _): p.flatMap(\.sessions) } }
    public func replacing(_ old: String, with new: String) -> Pane { switch self { case .one(let s): .one(s == old ? new : s); case .split(let d, let p, let q): .split(down: d, parts: p.map { $0.replacing(old, with: new) }, shares: q) } }
    /// Puts a session beside or below another, taking half of its place.
    public func splitting(_ at: String, with new: String, down: Bool) -> Pane {
        switch self {
        case .one(let s): return s == at ? .split(down: down, parts: [self, .one(new)], shares: [0.5, 0.5]) : self
        case .split(let d, let p, let q):
            if d == down, let i = p.firstIndex(of: .one(at)) { var p = p, q = q; p.insert(.one(new), at: i + 1); q[i] /= 2; q.insert(q[i], at: i + 1); return .split(down: d, parts: p, shares: q) }
            return .split(down: d, parts: p.map { $0.splitting(at, with: new, down: down) }, shares: q)
        }
    }
    /// Nil when nothing is left. The others take over the free place.
    public func removing(_ gone: String) -> Pane? {
        switch self {
        case .one(let s): return s == gone ? nil : self
        case .split(let d, let p, let q):
            let left = zip(p, q).compactMap { p, q in p.removing(gone).map { ($0, q) } }; guard left.count > 1 else { return left.first?.0 }
            let sum = left.reduce(0) { $0 + $1.1 }; return .split(down: d, parts: left.map(\.0), shares: left.map { $0.1 / sum })
        }
    }
    /// Moves the line after a part. Neither side gets less than a tenth.
    public func moving(_ line: Int, by: Double) -> Pane {
        guard case .split(let d, let p, var q) = self, q.indices.contains(line + 1) else { return self }; let sum = q[line] + q[line + 1], low = min(0.1, sum / 2); q[line] = min(sum - low, max(low, q[line] + by)); q[line + 1] = sum - q[line]; return .split(down: d, parts: p, shares: q)
    }
    public func changing(_ path: ArraySlice<Int>, _ f: (Pane) -> Pane) -> Pane {
        guard let i = path.first else { return f(self) }; guard case .split(let d, var p, let q) = self, p.indices.contains(i) else { return self }; p[i] = p[i].changing(path.dropFirst(), f); return .split(down: d, parts: p, shares: q)
    }
    /// A saved layout is used only when it makes sense.
    public func tidy(_ existing: Set<String>) -> Pane? {
        var seen = Set<String>()
        func go(_ x: Pane) -> Pane? { switch x { case .one(let s): return existing.contains(s) && seen.insert(s).inserted ? x : nil
            case .split(let d, let p, let q): guard p.count == q.count, q.allSatisfy({ $0.isFinite && $0 > 0 }) else { return p.lazy.compactMap(go).first }; let l = zip(p, q).compactMap { p, q in go(p).map { ($0, q) } }; guard l.count > 1 else { return l.first?.0 }; let sum = l.reduce(0) { $0 + $1.1 }; return .split(down: d, parts: l.map(\.0), shares: l.map { $0.1 / sum }) } }
        return go(self)
    }
}
