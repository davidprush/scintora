// The ways two Macs can reach each other: which there are on this Mac, how good each is, and which one should carry.
import Foundation
import SystemConfiguration

public enum LinkKind: String, Codable, CaseIterable, Sendable {
    case thunderbolt, ethernet, wifi, other
    public var title: String { switch self { case .thunderbolt: "Thunderbolt"; case .ethernet: "Ethernet"; case .wifi: "Wi-Fi"; case .other: "Other network" } }
    private var place: Int { Self.allCases.firstIndex(of: self)! }
    /// A connection is only as good as its weaker end. Both Macs work this out alike, whatever order their owners chose.
    public static func weaker(_ a: LinkKind, _ b: LinkKind) -> LinkKind { a.place >= b.place ? a : b }
}
/// The person's order. Kinds it does not name come last.
public struct LinkOrder: Equatable, Sendable {
    public let kinds: [LinkKind]
    public init(_ names: [String] = []) { var k: [LinkKind] = []; for n in names.compactMap(LinkKind.init) + LinkKind.allCases where n != .other && !k.contains(n) { k.append(n) }; kinds = k + [.other] }
    public func rank(_ k: LinkKind) -> Int { kinds.firstIndex(of: k)! }
}
/// A network port of this Mac that is up and has an address.
public struct Port: Equatable, Sendable, Codable {
    public var name: String, kind: LinkKind, addresses: [String]
    public init(name: String, kind: LinkKind, addresses: [String]) { self.name = name; self.kind = kind; self.addresses = addresses }
}
public enum Ports {
    /// The port's real job. "Thunderbolt Bridge" and "Thunderbolt 1" are cables between Macs, but "Thunderbolt Ethernet" is an adapter for a network cable.
    static func kind(type: String, title: String) -> LinkKind {
        let t = title.lowercased()
        if type == "IEEE80211" { return .wifi }
        if t.hasPrefix("thunderbolt"), t.contains("bridge") || t.dropFirst(11).allSatisfy({ $0.isNumber || $0 == " " }) { return .thunderbolt }
        if t.contains("iphone") || t.contains("ipad") { return .other }
        return type == "Ethernet" ? .ethernet : .other
    }
    public static func now() -> [Port] {
        var kinds: [String: LinkKind] = [:]
        for i in (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]) ?? [] { if let n = SCNetworkInterfaceGetBSDName(i) as String? { kinds[n] = kind(type: SCNetworkInterfaceGetInterfaceType(i) as String? ?? "", title: SCNetworkInterfaceGetLocalizedDisplayName(i) as String? ?? "") } }
        var first: UnsafeMutablePointer<ifaddrs>?, found: [String: [String]] = [:]; guard getifaddrs(&first) == 0 else { return [] }; defer { freeifaddrs(first) }
        var at = first
        while let p = at?.pointee { at = p.ifa_next
            let n = String(cString: p.ifa_name), f = Int32(p.ifa_flags); guard f & IFF_UP != 0, f & IFF_RUNNING != 0, f & IFF_LOOPBACK == 0, let a = p.ifa_addr, [sa_family_t(AF_INET), sa_family_t(AF_INET6)].contains(a.pointee.sa_family), kinds[n] != nil || n.hasPrefix("utun") else { continue }
            var b = [CChar](repeating: 0, count: Int(NI_MAXHOST)); guard getnameinfo(a, socklen_t(a.pointee.sa_len), &b, socklen_t(b.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let s = b.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }; if n.hasPrefix("utun"), s.hasPrefix("fe80") { continue }; found[n, default: []].append(s)
        }
        return found.map { Port(name: $0.key, kind: kinds[$0.key] ?? .other, addresses: $0.value.sorted()) }.sorted { $0.name < $1.name }
    }
    /// An address without the name of the port it belongs to.
    static func bare(_ a: String) -> String { String(a.split(separator: "%", maxSplits: 1).first ?? "") }
}

/// Decides which connection carries. It only looks at figures, so every case can be tested.
public struct LinkPicker: Sendable {
    public struct Check: Equatable, Sendable {
        public var id: Int, kind: LinkKind, good: Int, needed: Int, silent: TimeInterval, works: Bool
        public init(id: Int, kind: LinkKind, good: Int = 2, needed: Int = 2, silent: TimeInterval = 0, works: Bool = true) { self.id = id; self.kind = kind; self.good = good; self.needed = needed; self.silent = silent; self.works = works }
    }
    /// A check that is not answered for this long means that the link has stopped.
    public static let silence = 0.6
    /// A link that stopped is left at once. A better one is taken back only after several good checks in a row.
    public static func pick(now active: Int?, _ all: [Check], _ order: LinkOrder) -> Int? {
        let well = all.filter { $0.works && $0.silent < silence }
        func best(_ c: [Check]) -> Check? { c.min { (order.rank($0.kind), $0.id == active ? 0 : 1, -$0.id) < (order.rank($1.kind), $1.id == active ? 0 : 1, -$1.id) } }
        if let a = well.first(where: { $0.id == active }) { return best(well.filter { $0.good >= $0.needed && order.rank($0.kind) < order.rank(a.kind) })?.id ?? a.id }
        // Nothing answers just now. A silent link is kept, because it may only be slow.
        return (best(well.filter { $0.good > 0 }) ?? best(well))?.id ?? all.first { $0.id == active && $0.works }?.id ?? best(all.filter(\.works))?.id
    }
}
