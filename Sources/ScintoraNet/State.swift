// What the window shows about links and other Macs. It holds no key and no secret, only the six digits while two Macs are being paired.
import Foundation

public struct LinkState: Codable, Equatable, Sendable { public enum Shape: String, Codable, Sendable { case opening, checking, ready, silent }
    public var kind: LinkKind, shape: Shape, carries: Bool, delay: Double?, loss: Double
    public init(_ kind: LinkKind, _ shape: Shape = .ready, carries: Bool = false, delay: Double? = nil, loss: Double = 0) { self.kind = kind; self.shape = shape; self.carries = carries; self.delay = delay; self.loss = loss }
}
public struct NetEvent: Codable, Equatable, Sendable { public var at: Date, mac: String, words: String; public init(at: Date = .now, mac: String, words: String) { self.at = at; self.mac = mac; self.words = words } }
public struct MacState: Codable, Equatable, Sendable, Identifiable {
    public enum Presence: String, Codable, Sendable { case here, coming, away, left }
    public var id: String, name: String, access: Access, presence: Presence, links: [LinkState] = [], seen: Date?, since: Date
    /// It tried to type and waits for an answer here.
    public var wantsToType = false
    public init(id: String, name: String, access: Access, presence: Presence, links: [LinkState] = [], seen: Date? = nil, since: Date = .now) { self.id = id; self.name = name; self.access = access; self.presence = presence; self.links = links; self.seen = seen; self.since = since }
    public var carrying: LinkState? { links.first(where: \.carries) }
}
public struct NearbyMac: Codable, Equatable, Sendable, Identifiable { public var id: String, name: String, isOpen: Bool, isPaired: Bool; public init(id: String, name: String, isOpen: Bool, isPaired: Bool = false) { self.id = id; self.name = name; self.isOpen = isOpen; self.isPaired = isPaired } }
public struct Pairing: Codable, Equatable, Sendable {
    public enum Stage: String, Codable, Sendable { case looking, reaching, comparing, done, failed }
    public var stage = Stage.looking, name = "", code = "", confirmed = false, theirs = false, words = "", id = ""
    public init() {}
}
public struct NetState: Codable, Equatable, Sendable {
    public var id = "", name = "", isOn = false, port: UInt16 = 0, macs: [MacState] = [], nearby: [NearbyMac] = [], pairing: Pairing?, log: [NetEvent] = [], problem: String?, staysAwake = false
    public init() {}
}
