// The network itself: listening, finding other Macs with Bonjour, and connections that are tied to one port. Tests put another one in its place.
import Foundation
import Network

public struct Advert: Equatable, Sendable { public var name: String, id: String, isOpen: Bool; public init(name: String, id: String, isOpen: Bool) { self.name = name; self.id = id; self.isOpen = isOpen } }
/// A Mac that Bonjour knows. The name of the service is what it is reached by.
public struct Found: Equatable, Sendable { public var service: String, id: String, isOpen: Bool; public init(service: String, id: String, isOpen: Bool) { self.service = service; self.id = id; self.isOpen = isOpen } }
public enum Target: Equatable, Sendable { case service(String), address(String, UInt16) }

/// All calls are made on one queue, and all news arrives on it.
public protocol Wiring: AnyObject, Sendable {
    var ports: [Port] { get }
    func start(on q: DispatchQueue, changed: @escaping @Sendable () -> Void)
    /// Nil stops it. The number is asked for, and another is taken when it is in use.
    func listen(_ port: UInt16?, _ advert: Advert?, accept: @escaping @Sendable (any Carrier) -> Void, open: @escaping @Sendable (UInt16?, String?) -> Void)
    func browse(_ on: Bool, found: @escaping @Sendable ([Found], String?) -> Void)
    /// Without a port macOS chooses the way.
    func dial(_ t: Target, by port: Port?) -> any Carrier
}

public final class RealWiring: Wiring, @unchecked Sendable {
    static let service = "_scintora._tcp"
    private var queue = DispatchQueue.main, monitor: NWPathMonitor?, listener: NWListener?, browser: NWBrowser?, asked: UInt16?, seen: [Port] = [], readAt = Date.distantPast
    /// Checks stay on this machine: nothing is said on the network it is connected to.
    private let isAlone: Bool
    public init(alone: Bool = false) { isAlone = alone }
    public var ports: [Port] { if isAlone { return [Port(name: "lo0", kind: .ethernet, addresses: ["127.0.0.1"])] }; if Date.now.timeIntervalSince(readAt) > 2 { seen = Ports.now(); readAt = .now }; return seen }
    public func start(on q: DispatchQueue, changed: @escaping @Sendable () -> Void) {
        queue = q; let m = NWPathMonitor(); m.pathUpdateHandler = { [weak self] _ in self?.readAt = .distantPast; changed() }; m.start(queue: q); monitor = m
    }
    private func parameters() -> NWParameters {
        let t = NWProtocolTCP.Options(); t.noDelay = true; t.connectionTimeout = 5; t.enableKeepalive = true; t.keepaliveIdle = 20
        let p = NWParameters(tls: nil, tcp: t); p.includePeerToPeer = true; p.serviceClass = .responsiveData; if isAlone { p.requiredInterfaceType = .loopback }; return p
    }
    private static func note(_ a: Advert?) -> NWListener.Service? { a.map { NWListener.Service(name: $0.name, type: service, txtRecord: NWTXTRecord(["v": "1", "id": $0.id, "open": $0.isOpen ? "1" : "0"])) } }
    public func listen(_ port: UInt16?, _ advert: Advert?, accept: @escaping @Sendable (any Carrier) -> Void, open: @escaping @Sendable (UInt16?, String?) -> Void) {
        if let l = listener, port != nil, port == asked { l.service = Self.note(advert); return }
        listener?.stateUpdateHandler = nil; listener?.cancel(); listener = nil; asked = port; guard let port else { open(nil, nil); return }
        @Sendable func up(_ n: UInt16) {
            let p = self.parameters(); p.allowLocalEndpointReuse = true; guard let l = try? NWListener(using: p, on: n == 0 ? .any : NWEndpoint.Port(rawValue: n)!) else { open(nil, "No port could be opened."); return }
            l.service = Self.note(advert); l.newConnectionLimit = 32; l.newConnectionHandler = { [weak l] c in l?.newConnectionLimit = 32; accept(NWCarrier(c)) }
            l.stateUpdateHandler = { [weak self, weak l] s in guard let self, let l, self.listener === l else { return }
                switch s { case .ready: open(l.port?.rawValue, nil)
                case .failed(let e), .waiting(let e): l.stateUpdateHandler = nil; l.cancel(); self.listener = nil; if n != 0, n < 65535, n < port &+ 20 { up(n &+ 1) } else if n != 0 { up(0) } else { self.asked = nil; open(nil, "\(e.localizedDescription)") }
                default: break } }
            listener = l; l.start(queue: queue)
        }
        up(port)
    }
    public func browse(_ on: Bool, found: @escaping @Sendable ([Found], String?) -> Void) {
        guard on else { browser?.stateUpdateHandler = nil; browser?.cancel(); browser = nil; found([], nil); return }; guard browser == nil else { return }
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: Self.service, domain: nil), using: self.parameters())
        b.browseResultsChangedHandler = { r, _ in
            found(r.compactMap { x in guard case .service(let name, _, _, _) = x.endpoint, case .bonjour(let t) = x.metadata, let id = t["id"], id.count == 16 else { return nil }; return Found(service: name, id: id, isOpen: t["open"] == "1") }, nil)
        }
        b.stateUpdateHandler = { [weak self] s in if case .waiting(let e) = s { found([], Self.words(e)) } else if case .failed(let e) = s { self?.browser?.cancel(); self?.browser = nil; found([], Self.words(e)) } }
        browser = b; b.start(queue: queue)
    }
    /// Since macOS 15 the person has to allow an app to look around on the local network.
    private static func words(_ e: NWError) -> String { if case .dns(let c) = e, c == -65570 { return "macOS doesn't let Scintora look for other Macs. Allow it in System Settings › Privacy & Security › Local Network." }; return "Other Macs can't be looked for just now." }
    public func dial(_ t: Target, by port: Port?) -> any Carrier {
        let p = self.parameters(); if let n = port?.name, !n.isEmpty { p.requiredInterface = IPv6Address("fe80::1%\(n)")?.interface }
        switch t {
        case .service(let s): return NWCarrier(NWConnection(to: .service(name: s, type: Self.service, domain: "local.", interface: nil), using: p))
        case .address(let a, let n): return NWCarrier(NWConnection(host: NWEndpoint.Host(a.hasPrefix("fe80") && !a.contains("%") && port != nil ? a + "%" + port!.name : a), port: NWEndpoint.Port(rawValue: n) ?? 1, using: p))
        }
    }
}

/// A TCP connection.
final class NWCarrier: Carrier, @unchecked Sendable {
    private let c: NWConnection, lock = NSLock(); private var hear: (@Sendable (CarrierNews) -> Void)?, isOpen = false
    init(_ c: NWConnection) { self.c = c }
    func start(on q: DispatchQueue, _ hear: @escaping @Sendable (CarrierNews) -> Void) {
        self.hear = hear
        c.stateUpdateHandler = { [weak self] s in guard let self else { return }
            switch s {
            case .ready: guard !self.isOpen else { return }; self.isOpen = true; let w = self.way(); self.hear?(.open(w.0, port: w.1, from: w.2)); self.read()
            case .waiting(let e), .failed(let e): self.stop(e.localizedDescription)
            case .cancelled: self.stop(nil)
            default: break }
        }
        c.viabilityUpdateHandler = { [weak self] v in guard let self, self.isOpen else { return }; self.hear?(.works(v)) }
        c.start(queue: q)
    }
    private func stop(_ why: String?) { let h = hear; hear = nil; c.cancel(); h?(.closed(why)) }
    /// Which port of this Mac it goes through, known by its own address.
    private func way() -> (LinkKind, String, String) {
        func host(_ e: NWEndpoint?) -> String { guard case .hostPort(let h, _)? = e else { return "" }; switch h { case .ipv4(let a): return Ports.bare("\(a)"); case .ipv6(let a): return Ports.bare(a.asIPv4.map { "\($0)" } ?? "\(a)"); case .name(let n, _): return n; @unknown default: return "" } }
        let mine = host(c.currentPath?.localEndpoint), name = c.currentPath?.availableInterfaces.first?.name, all = Ports.now()
        let p = all.first { $0.addresses.contains { Ports.bare($0) == mine } && (name == nil || !mine.hasPrefix("fe80") || $0.name == name) } ?? all.first { $0.name == name && mine.isEmpty }
        return (p?.kind ?? .other, p?.name ?? "", host(c.currentPath?.remoteEndpoint))
    }
    private func read() { c.receive(minimumIncompleteLength: 1, maximumLength: 256 << 10) { [weak self] d, _, done, e in guard let self else { return }; if let d, !d.isEmpty { self.hear?(.data(d)) }; if done || e != nil { self.stop(e?.localizedDescription) } else if self.hear != nil { self.read() } } }
    func send(_ d: Data) { c.send(content: d, completion: .contentProcessed { [weak self] e in if let e { self?.stop(e.localizedDescription) } }) }
    func close() { hear = nil; c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [c] _ in c.cancel() }); let c = c; DispatchQueue.global().asyncAfter(deadline: .now() + 2) { c.cancel() } }
}
