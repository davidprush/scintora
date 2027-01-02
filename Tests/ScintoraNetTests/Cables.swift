// Stands in for the cables between two Macs: real TCP on this machine, with one switch for each kind of cable. The app's own code runs on top unchanged.
import Foundation
import Network
@testable import ScintoraNet

final class Cables: @unchecked Sendable {
    enum Switch { case on, cut, silent }
    private let lock = NSLock(); private var state: [LinkKind: Switch] = [:], open: [Weak] = [], macs: [String: TestWiring] = [:]
    private struct Weak { weak var c: TestCarrier? }
    /// Everything that went over the cables, to look for text that should not be readable.
    private(set) var seen = Data()
    /// A person in the middle: changes what passes.
    var meddle: (@Sendable (Data) -> Data)?
    subscript(_ k: LinkKind) -> Switch { lock.withLock { state[k] ?? .on } }
    /// Cut is a cable that is pulled out, so both ends notice at once. Silent is one that stops carrying and says nothing, and holds back what was on its way.
    func set(_ k: LinkKind, _ s: Switch) {
        let (c, w) = lock.withLock { state[k] = s; return (open.compactMap(\.c).filter { $0.kind == k }, Array(macs.values)) }
        for x in c { if s == .cut { x.pulled() } else if s == .on { x.flow() } }; for m in w { m.changed() }
    }
    func add(_ c: TestCarrier) { lock.withLock { open.removeAll { $0.c == nil }; open.append(Weak(c: c)) } }
    func note(_ d: Data) { lock.withLock { seen.append(d) } }
    func add(_ w: TestWiring) { lock.withLock { macs[w.name] = w } }
    func remove(_ w: TestWiring) { lock.withLock { macs[w.name] = nil } }
    func find(_ name: String) -> TestWiring? { lock.withLock { macs[name] } }
    func adverts() -> [Found] {
        let wires = lock.withLock { Array(macs.values) }
        return wires.compactMap { w in w.publishedAdvert().map { Found(service: w.name, id: $0.id, isOpen: $0.isOpen) } }.sorted { $0.service < $1.service }
    }
    func tell() { lock.withLock { Array(macs.values) }.forEach { $0.changed() } }
}
final class TestWiring: Wiring, @unchecked Sendable {
    let name: String, cables: Cables, kinds: [LinkKind]
    private let stateLock = NSLock()
    private var queue = DispatchQueue.main, change: (@Sendable () -> Void)?, hear: (@Sendable ([Found], String?) -> Void)?, listener: NWListener?
    private var _real: UInt16 = 0, _advert: Advert?
    private(set) var dials = 0
    var real: UInt16 { stateLock.withLock { _real } }
    var advert: Advert? { stateLock.withLock { _advert } }
    /// Matches real Bonjour (NWListener): a peer is only advertised once its listener is bound and ready on a real port.
    func publishedAdvert() -> Advert? { stateLock.withLock { _real != 0 ? _advert : nil } }
    init(_ name: String, _ c: Cables, _ kinds: [LinkKind] = [.thunderbolt, .ethernet, .wifi]) { self.name = name; cables = c; self.kinds = kinds; c.add(self) }
    var ports: [ScintoraNet.Port] { kinds.filter { cables[$0] != .cut }.map { ScintoraNet.Port(name: "port-\($0.rawValue)", kind: $0, addresses: ["\(name)-\($0.rawValue)"]) } }
    func start(on q: DispatchQueue, changed: @escaping @Sendable () -> Void) { queue = q; change = changed }
    func changed() { queue.async { self.change?(); self.hear?(self.cables.adverts(), nil) } }
    func listen(_ port: UInt16?, _ a: Advert?, accept: @escaping @Sendable (any Carrier) -> Void, open: @escaping @Sendable (UInt16?, String?) -> Void) {
        let alreadyReady = stateLock.withLock { _advert = a; return _real != 0 }
        let q = queue
        if alreadyReady { DispatchQueue.global().async { [cables] in cables.tell() } }
        guard port != nil else { listener?.cancel(); listener = nil; stateLock.withLock { _real = 0 }; open(nil, nil); DispatchQueue.global().async { [cables] in cables.tell() }; return }
        guard listener == nil else { return }
        let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any); let l = try! NWListener(using: p); listener = l
        l.newConnectionHandler = { [cables] c in accept(TestCarrier(c, cables, kind: nil)) }
        l.stateUpdateHandler = { [weak self] s in if case .ready = s { self?.stateLock.withLock { self?._real = l.port!.rawValue }; open(47190, nil); self?.cables.tell() } }; l.start(queue: q)
    }
    func browse(_ on: Bool, found: @escaping @Sendable ([Found], String?) -> Void) { hear = on ? found : nil; if on { let c = cables; queue.async { found(c.adverts(), nil) } } }
    func dial(_ t: Target, by port: ScintoraNet.Port?) -> any Carrier {
        dials += 1; let to: String = switch t { case .service(let s): s; case .address(let a, _): LinkKind.allCases.reduce(a) { $0.hasSuffix("-" + $1.rawValue) ? String($0.dropLast($1.rawValue.count + 1)) : $0 } }
        let k = port?.kind ?? .other, p = cables[k] == .cut ? 0 : cables.find(to)?.real ?? 0
        return TestCarrier(p == 0 ? nil : NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: p)!, using: { let x = NWParameters.tcp; (x.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options)?.noDelay = true; return x }()), cables, kind: k)
    }
}
/// One connection. The first byte says which cable it stands for.
final class TestCarrier: Carrier, @unchecked Sendable {
    private let c: NWConnection?, cables: Cables, dials: Bool
    private(set) var kind: LinkKind?
    private var queue = DispatchQueue.main, hear: (@Sendable (CarrierNews) -> Void)?, held: [Data] = [], toHear: [Data] = []
    init(_ c: NWConnection?, _ x: Cables, kind: LinkKind?) { self.c = c; cables = x; self.kind = kind; dials = kind != nil }
    func start(on q: DispatchQueue, _ h: @escaping @Sendable (CarrierNews) -> Void) {
        queue = q; hear = h; guard let c else { q.async { self.pulled() }; return }; cables.add(self)
        c.stateUpdateHandler = { [weak self] s in guard let self else { return }
            switch s { case .ready: if self.dials { c.send(content: Data([UInt8(LinkKind.allCases.firstIndex(of: self.kind!)!)]), completion: .idempotent); self.opened(); self.read() } else { c.receive(minimumIncompleteLength: 1, maximumLength: 1) { d, _, _, _ in guard let b = d?.first else { self.end("closed"); return }; self.kind = LinkKind.allCases[Int(b)]; self.opened(); self.read() } }
            case .failed(let e): self.end("\(e)"); default: break } }
        c.start(queue: q)
    }
    private func opened() { if cables[kind!] == .cut { end("cut"); return }; hear?(.open(kind!, port: "port-\(kind!.rawValue)", from: "")) }
    private func read() { c?.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [weak self] d, _, done, e in guard let self else { return }; if let d { if self.cables[self.kind!] == .silent { self.toHear.append(d) } else { self.hear?(.data(d)) } }; if done || e != nil { self.end("closed") } else if self.hear != nil { self.read() } } }
    func send(_ d: Data) { let d = cables.meddle?(d) ?? d; cables.note(d); if kind.map({ cables[$0] }) == .silent { held.append(d) } else { c?.send(content: d, completion: .idempotent) } }
    func flow() { queue.async { let a = self.held, b = self.toHear; self.held = []; self.toHear = []; a.forEach { self.c?.send(content: $0, completion: .idempotent) }; b.forEach { self.hear?(.data($0)) } } }
    func pulled() { queue.async { self.end("The cable was pulled.") } }
    private func end(_ why: String) { let h = hear; hear = nil; c?.forceCancel(); h?(.closed(why)) }
    func close() { hear = nil; guard let c else { return }; if kind.map({ cables[$0] }) == .on { c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() }) } else { c.forceCancel() } }
}
func until(_ what: String, _ limit: TimeInterval = 15, _ f: () throws -> Bool) throws { let end = Date.now + limit; while .now < end { if try f() { return }; usleep(5_000) }; throw Late(what) }
struct Late: Error, CustomStringConvertible { let description: String; init(_ s: String) { description = "Waited too long for " + s } }
final class Held<T>: @unchecked Sendable { private let l = NSLock(); private var v: T; init(_ v: T) { self.v = v }; var value: T { l.withLock { v } }; func change<R>(_ f: (inout T) -> R) -> R { l.withLock { f(&v) } } }
func hex(_ s: String) -> Data { var d = Data(), i = s.startIndex; while i < s.endIndex { let j = s.index(i, offsetBy: 2); d.append(UInt8(s[i..<j], radix: 16)!); i = j }; return d }
