// Everything between this Mac and the others: who may connect, pairing with six digits, dialing every port there is, and dialing again after sleep or a change of network.
// It lives in the helper, so other Macs stay connected while the window is closed. Everything happens on one queue.
import Foundation
import ScintoraCore

public final class Hub: @unchecked Sendable {
    public static let usualPort: UInt16 = 47190
    /// After so long without any link the streams end. A Mac that comes back later gets whole screens instead.
    static let patience: TimeInterval = 60
    public let queue = DispatchQueue(label: "scintora.net", qos: .userInteractive)
    public let keyring: Keyring
    private let name: String, wiring: any Wiring, choices: @Sendable () -> NetworkSettings
    private var now = NetworkSettings(), links: [Int: Link] = [:], trunks: [String: Trunk] = [:], count = 0, port: UInt16 = 0, isOn = false, wanted: (UInt16?, Advert?) = (nil, nil), browsing = false
    private struct Try { var times = 0, next: Date }
    private var tries: [String: Try] = [:], found: [Found] = [], log: [NetEvent] = [], problem: String?, trouble: String?, begged: Set<String> = [], forced: Set<String> = []
    private var ticker: (any DispatchSourceTimer)?, pace = 0.0, ticked = Date.now, told = false, awake = Awake(), awakeAt = Date.distantPast, readAt = Date.distantPast, last: NetState?
    /// On the hub's queue: a stream another Mac opened, a change of what the window shows, and a change of what a Mac may do.
    public var onChannel: ((Channel, PairedMac, Data) -> Void)?, onState: ((NetState) -> Void)?, onAccess: ((String, Access?) -> Void)?

    public init(folder: URL, name: String, wiring: any Wiring = RealWiring(), choices: @escaping @Sendable () -> NetworkSettings) throws { keyring = try Keyring(folder: folder); self.name = name; self.wiring = wiring; self.choices = choices }
    public func start() { queue.async { [self] in wiring.start(on: queue) { [weak self] in self?.moved() }; for m in keyring.macs { trunk(m.id) }; settle(); hurry() } }
    public func stop() { queue.sync { quit() } }
    /// The same, for whoever is on the hub's queue already.
    public func quit() { do { ticker?.cancel(); ticker = nil; for l in links.values { l.close() }; for t in trunks.values { t.end() }; wiring.listen(nil, nil, accept: { _ in }) { _, _ in }; wiring.browse(false) { _, _ in }; awake.set(false) } }

    // MARK: State

    public var state: NetState {
        var s = NetState(); s.id = keyring.id; s.name = name; s.isOn = isOn; s.port = port; s.problem = problem ?? trouble; s.log = log; s.staysAwake = awake.isHeld; if let d = desk { s.pairing = d.shown }
        s.nearby = found.filter { $0.id != keyring.id }.map { f in NearbyMac(id: f.id, name: f.service, isOpen: f.isOpen, isPaired: keyring.mac(f.id) != nil) }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        s.macs = keyring.macs.map { m in
            let t = trunks[m.id], mine = links.values.filter { $0.mac == m.id && $0.purpose == .join }, at = Date.now
            var all: [LinkKind: LinkState] = [:]
            for l in mine.sorted(by: { $0.id < $1.id }) { let on = t?.active === l, silent = !l.works || l.silent(at) >= LinkPicker.silence; let x = LinkState(l.kind, !l.begun ? .opening : silent ? .silent : l.good >= l.needed ? .ready : .checking, carries: on, delay: l.delay.map { $0 * 1000 }, loss: l.loss); if l.begun || all[l.kind] == nil, all[l.kind]?.carries != true, l.begun || on || l.isSecure { all[l.kind] = x } }
            var x = MacState(id: m.id, name: m.name, access: m.access, presence: m.hasLeft == true ? .left : t?.active != nil ? .here : t?.lostAt != nil || (t?.links.isEmpty == false) ? .coming : .away, seen: m.seen, since: m.since)
            x.links = all.values.sorted { order.rank($0.kind) < order.rank($1.kind) }; x.wantsToType = begged.contains(m.id); return x
        }
        return s
    }
    private var order: LinkOrder { LinkOrder(now.links) }
    /// Many changes in a row are told once.
    private func touch() { guard !told else { return }; told = true; queue.asyncAfter(deadline: .now() + 0.04) { [self] in told = false; let s = state; if s != last { last = s; onState?(s) } } }
    private func note(_ mac: String, _ words: String) { log.append(NetEvent(mac: mac, words: words)); if log.count > 40 { log.removeFirst() }; touch() }

    // MARK: Choices

    private func settle() {
        now = choices(); readAt = .now; let o = order; for t in trunks.values where t.order != o { t.order = o; t.choose() }
        // Listen on every launch, so another Mac can reach this one by address even before Pair a Mac is open.
        // Bonjour advertises and looks around whenever finding Macs is on, and says whether pairing is open.
        let open = desk != nil, want: UInt16 = now.port == 0 ? Self.usualPort : now.port
        let a = now.discovers ? Advert(name: name, id: keyring.id, isOpen: open) : nil, p: UInt16? = want
        if wanted.0 != p || wanted.1 != a { wanted = (p, a); wiring.listen(p, a, accept: { [weak self] c in self?.admit(c) }) { [weak self] n, why in guard let self else { return }; self.port = n ?? 0; self.isOn = n != nil; self.problem = why; self.touch() } }
        if browsing != now.discovers { browsing = now.discovers; wiring.browse(browsing) { [weak self] f, why in guard let self, f != self.found || why != self.trouble else { return }; let new = f.contains { x in !self.found.contains(where: { $0.service == x.service && $0.id == x.id }) }; self.found = f; self.trouble = why; if new { self.tries = [:] }; self.reach(); self.touch() } }
    }
    public func settingsChanged() { queue.async { [self] in settle(); reach(); touch() } }

    // MARK: The clock

    private func hurry() { // fast while something is going on, slow otherwise, and not at all while this Mac knows no other
        if keyring.macs.isEmpty, desk == nil, links.isEmpty { ticker?.cancel(); ticker = nil; pace = 0; return }
        let fast = trunks.values.contains { $0.isBusy || $0.lostAt != nil } || links.values.contains { !$0.begun } || desk != nil, p = fast ? 0.1 : 1; guard p != pace || ticker == nil else { return }
        pace = p; ticker?.cancel(); let t = DispatchSource.makeTimerSource(queue: queue); t.schedule(deadline: .now(), repeating: p, leeway: .milliseconds(fast ? 5 : 100)); t.setEventHandler { [weak self] in self?.tick() }; ticker = t; t.resume()
    }
    private func tick() {
        let at = Date.now; if at.timeIntervalSince(ticked) > pace + 3 { woke() }; ticked = at
        if at.timeIntervalSince(readAt) >= 1 { settle() }
        for l in links.values {
            if !l.begun { if l.purpose == .join || !l.isSecure, at.timeIntervalSince(l.born) > 6 { l.close("It did not answer.") }; continue }
            guard let t = l.mac.flatMap({ trunks[$0] }) else { continue }
            l.judge(at); if l.silent(at) > 6 { l.close("It stopped answering."); continue }; if at.timeIntervalSince(l.checkedAt) >= (t.isBusy ? 0.19 : 0.95) { l.check(at, got: t.got) }
        }
        for (id, t) in trunks { t.choose(); if t.expire(at, after: Self.patience) { note(id, "Away") } }
        if let d = desk { if d.link != nil, at.timeIntervalSince(d.since) > 120 { fail("The other Mac took too long. Try again.") } }
        reach(); if at.timeIntervalSince(awakeAt) > 10 { awakeAt = at; awake.set(now.staysAwake && !keyring.macs.isEmpty && Awake.isOnPower) }
        hurry(); if at.timeIntervalSince(toldAt) >= 1 { toldAt = at; touch() }
    }
    private var toldAt = Date.distantPast
    private func moved() { tries = [:]; for l in links.values where l.begun { l.check(.now, got: l.mac.flatMap { trunks[$0]?.got } ?? 0) }; reach(); touch(); hurry() }
    private func woke() { for l in links.values { l.forgive() }; moved() }

    // MARK: Dialing

    private func leads(_ id: String) -> Bool { keyring.id < id }
    @discardableResult private func trunk(_ id: String) -> Trunk {
        if let t = trunks[id] { return t }; let t = Trunk(lead: leads(id)); t.order = order; trunks[id] = t
        t.onBusy = { [weak self] in self?.hurry() }
        t.onChannel = { [weak self] c, d in guard let self, let m = self.keyring.mac(id), let f = self.onChannel else { c.close(); return }; f(c, m, d) }
        t.onChange = { [weak self] from, to, stopped, gap in guard let self else { return }
            switch (from, to) { case (nil, let to?): self.note(id, "Connected over \(to.title)"); self.forced.remove(id)
            case (let from?, let to?): if from != to { self.note(id, stopped ? "\(from.title) stopped. \(to.title) took over after \(max(0.1, gap).formatted(.number.precision(.fractionLength(1)))) s" : self.order.rank(to) < self.order.rank(from) ? "\(to.title) is back and carries again" : "\(to.title) carries now") }
            case (_?, nil): self.note(id, "Connection lost") ; default: break }; self.touch(); self.hurry() }
        return t
    }
    /// Keeps one connection open on every port that leads to a paired Mac, so the next best is ready before it is needed.
    /// The Mac with the smaller name dials first. The other one waits a moment, because it may be the only one that can.
    private func reach() {
        let at = Date.now, ports = wiring.ports
        for m in keyring.macs where m.hasLeft != true || forced.contains(m.id) {
            let t = trunk(m.id); if !now.reconnects, t.links.isEmpty, !forced.contains(m.id) { continue }
            for p in ports + [Port(name: "", kind: .other, addresses: [])] {
                let mine = links.values.filter { $0.mac == m.id && $0.purpose == .join }
                if p.name.isEmpty ? !t.links.isEmpty || mine.contains(where: { $0.port.isEmpty }) : mine.contains(where: { $0.port == p.name }) { continue }
                let to = targets(m, p); guard !to.isEmpty else { continue }; let k = m.id + " " + p.name
                guard let x = tries[k] else { tries[k] = Try(next: at + (leads(m.id) ? 0 : 1.5)); if leads(m.id) { dial(m, p, to, k) }; continue }
                if at >= x.next { dial(m, p, to, k) }
            }
        }
    }
    private func targets(_ m: PairedMac, _ p: Port) -> [Target] {
        if p.name.isEmpty { return (m.addresses["typed"] ?? []).compactMap(Self.address) }
        var t = p.kind == .other ? [] : found.filter { $0.id == m.id }.map { Target.service($0.service) }; guard m.port > 0 else { return t }
        let from: [LinkKind] = switch p.kind { case .thunderbolt: [.thunderbolt]; case .ethernet: [.ethernet, .wifi]; case .wifi: [.wifi, .ethernet]; case .other: [.other] }
        for k in from { let a = (m.addresses[k.rawValue] ?? []).map(Ports.bare); t += (a.filter { !$0.contains(":") } + a.filter { $0.contains(":") }.prefix(2)).map { .address($0, m.port) } }; return t
    }
    private func dial(_ m: PairedMac, _ p: Port, _ to: [Target], _ k: String) {
        let n = tries[k]?.times ?? 0; tries[k] = Try(times: n + 1, next: .now + min(30, 0.5 * pow(2, Double(min(n, 6)))))
        let l = make(wiring.dial(to[n % to.count], by: p.name.isEmpty ? nil : p), starts: true, .join, expected: m.key, port: p.name, kind: p.kind); l.mac = m.id; l.start(); hurry()
    }
    private func make(_ c: any Carrier, starts: Bool, _ purpose: Link.Purpose, expected: Data? = nil, port: String = "", kind: LinkKind = .other) -> Link {
        count += 1; let l = Link(id: count, carrier: c, queue: queue, key: keyring.key, starts: starts, purpose: purpose, expected: expected, port: port, kind: kind); links[l.id] = l
        l.onSecure = { [weak self] in self?.met($0) }; l.onFrame = { [weak self] in self?.hear($0, $1, $2) }; l.onEnd = { [weak self] in self?.left($0, $1) }
        l.onPause = { [weak self] l in l.mac.flatMap { self?.trunks[$0] }?.confirm(on: l) }; l.onWorks = { [weak self] l in l.mac.flatMap { self?.trunks[$0] }?.choose(); self?.touch() }; return l
    }
    /// Strangers get a few seconds and few places at the door.
    private func admit(_ c: any Carrier) { guard links.values.filter({ !$0.starts && !$0.begun }).count < 16 else { c.start(on: queue) { _ in }; c.close(); return }; make(c, starts: false, .join).start(); hurry() }
    private func met(_ l: Link) {
        guard let k = l.theirKey, k != keyring.key.publicKey.rawRepresentation else { if l === desk?.link { fail("That is this Mac.") } else { l.close() }; return }
        if l.purpose == .pair { meetToPair(l); return }
        guard let m = keyring.mac(key: k) else { l.send(.refuse, json: Refusal.unknown); l.close(); return }
        l.mac = m.id; if m.hasLeft == true, !l.starts { keyring.change(m.id) { $0.hasLeft = nil } }
        let t = trunk(m.id); l.send(.hello, json: NetHello(name: name, kind: l.kind, port: port, addresses: addresses, life: t.life, trunk: t.id, got: t.got)); touch()
    }
    private var addresses: [String: [String]] { Dictionary(wiring.ports.map { ($0.kind.rawValue, $0.addresses.map(Ports.bare)) }, uniquingKeysWith: +) }
    private func hear(_ l: Link, _ k: Frame, _ d: Data) {
        if l.purpose == .pair { hearToPair(l, k, d); return }; guard let id = l.mac, let t = trunks[id], keyring.mac(id) != nil else { return }
        switch k {
        case .hello:
            guard !l.begun, let h = try? JSONDecoder().decode(NetHello.self, from: d) else { return }; l.kind = .weaker(l.kind, h.kind); learn(id, h.name, h.port, h.addresses)
            if t.lead { t.meet(l, h); tidy(id, t); hurry() }
        case .begin: guard !l.begun, !t.lead, let b = try? JSONDecoder().decode(NetBegin.self, from: d) else { return }; t.follow(l, b); hurry()
        case .data: t.hear(l, d)
        case .got: if l.begun, let n = d.uint(at: 0) { t.confirmed(n) }
        case .refuse: let r = try? JSONDecoder().decode(Refusal.self, from: d); if r == .unknown || r == .removed { keyring.change(id) { $0.hasLeft = true }; forced.remove(id); note(id, "It removed this Mac"); cut(id) }; l.close()
        default: break
        }
    }
    private func learn(_ id: String, _ name: String, _ port: UInt16, _ a: [String: [String]]) { keyring.change(id) { m in if !name.isEmpty { m.name = String(name.prefix(60)) }; if port > 0 { m.port = port }; let typed = m.addresses["typed"]; m.addresses = a.filter { LinkKind(rawValue: $0.key) != nil }.mapValues { Array($0.prefix(8)) }; m.addresses["typed"] = typed; m.seen = .now } }
    /// Both Macs may have dialed at once. The lead keeps one link of each kind.
    private func tidy(_ id: String, _ t: Trunk) { for k in LinkKind.allCases { let same = t.links.filter { $0.kind == k }.sorted { ($0.starts ? 0 : 1, -$0.id) < ($1.starts ? 0 : 1, -$1.id) }; for l in same.dropFirst() { l.close() } } }
    private func left(_ l: Link, _ why: String?) {
        links[l.id] = nil; if l === desk?.link { fail(Self.pairWords(why, name: desk?.shown.name ?? "")) }
        if let id = l.mac { let was = trunks[id]?.active === l; trunks[id]?.left(l); if l.begun { keyring.change(id) { $0.seen = .now }; tries[id + " " + l.port] = Try(next: .now + (leads(id) ? was ? 0.3 : 1 : 2)) } }
        touch(); hurry()
    }

    // MARK: Asked for by the window or by a session

    public func open(_ mac: String, _ note: Data) -> Channel? { trunks[mac]?.open(note) }
    public func access(_ mac: String) -> Access? { keyring.mac(mac)?.access }
    /// A Mac that has to ask first tried to type.
    public func beg(_ mac: String) { if begged.insert(mac).inserted { touch() } }
    public func setAccess(_ mac: String, _ a: Access) { queue.async { [self] in keyring.change(mac) { $0.access = a }; begged.remove(mac); onAccess?(mac, a); touch() } }
    public func connect(_ mac: String) { queue.async { [self] in forced.insert(mac); keyring.change(mac) { $0.hasLeft = nil }; tries = tries.filter { !$0.key.hasPrefix(mac) }; reach(); touch() } }
    /// Its access ends now, on every link, and it can't come back without new digits.
    public func revoke(_ mac: String) { queue.async { [self] in
        guard let m = keyring.mac(mac) else { return }; do { try keyring.remove(mac) } catch { problem = "The list of Macs could not be saved. \(error)" }
        onAccess?(mac, nil); for l in links.values where l.mac == mac { l.send(.refuse, json: Refusal.removed) }; cut(mac); trunks[mac] = nil; begged.remove(mac); forced.remove(mac); log.removeAll { $0.mac == mac }; tries = tries.filter { !$0.key.hasPrefix(m.id) }; settle(); touch(); hurry()
    } }
    private func cut(_ id: String) { for l in links.values where l.mac == id { l.close() }; trunks[id]?.end() }

    // MARK: Pairing

    private final class Desk { var shown = Pairing(), link: Link?, since = Date.now, mine = Digits.random(), promise = Data(), info: PairInfo?, typed: String?, access = Access.types }
    private struct PairInfo: Codable { var name: String, port: UInt16, addresses: [String: [String]], number: Data }
    private enum Word: UInt8 { case promise = 1, number, proof, yes }
    private var desk: Desk?
    /// Both Macs have to be open for pairing. Until then nobody unknown gets past the handshake.
    public func openPairing() { queue.async { [self] in if desk == nil || desk?.shown.stage == .done || desk?.shown.stage == .failed { desk = Desk() }; settle(); touch(); hurry() } }
    public func closePairing() { queue.async { [self] in guard let d = desk else { return }; desk = nil; if let l = d.link { if d.shown.stage != .done { l.send(.refuse, json: Refusal.cancelled) }; l.close() }; settle(); touch() } }
    /// A Mac from the list, or an address the person typed.
    public func pair(with to: String) { queue.async { [self] in
        guard let d = desk, d.link == nil else { return }; let t: Target
        if let f = found.first(where: { $0.id == to }) { t = .service(f.service); d.shown.name = f.service } else if let a = Self.address(to) { t = a; d.shown.name = to; d.typed = to } else { fail("“\(to)” is not an address. Type a name or a number, such as studio-mac.local or studio-mac.local:47190."); return }
        d.shown.stage = .reaching; d.since = .now; let l = make(wiring.dial(t, by: nil), starts: true, .pair); d.link = l; l.start(); touch(); hurry()
    } }
    static func address(_ s: String) -> Target? {
        var h = s.trimmingCharacters(in: .whitespaces), p = usualPort; guard !h.isEmpty, h.count < 254, !h.contains(" "), !h.contains("/") else { return nil }
        if h.hasPrefix("[") { guard let e = h.firstIndex(of: "]") else { return nil }; let rest = h[h.index(after: e)...]; if rest.hasPrefix(":") { guard let n = UInt16(rest.dropFirst()), n > 0 else { return nil }; p = n } else if !rest.isEmpty { return nil }; h = String(h[h.index(after: h.startIndex)..<e]) }
        else if h.filter({ $0 == ":" }).count == 1 { let x = h.split(separator: ":", omittingEmptySubsequences: false); guard let n = UInt16(x[1]), n > 0, !x[0].isEmpty else { return nil }; h = String(x[0]); p = n }
        else if h.contains(":") { h = h.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }
        return h.isEmpty ? nil : .address(h, p)
    }
    /// Turns a raw network error into something a person can act on.
    static func pairWords(_ why: String?, name: String) -> String {
        let w = why ?? "", who = name.isEmpty ? "the other Mac" : "“\(name)”"
        if w.localizedCaseInsensitiveContains("refused") || w.contains("error 61") { return "Nothing answered at \(who). Open Scintora on that Mac, check the address and the port it shows in Pair a Mac, and try again." }
        if w.localizedCaseInsensitiveContains("timed out") || w.contains("error 60") { return "\(who) did not answer in time. Check that both Macs are on the same network and that the address is right." }
        if w.localizedCaseInsensitiveContains("unreachable") || w.contains("error 65") || w.contains("error 51") { return "\(who) can't be reached from this Mac. Check the address and the network." }
        if w.localizedCaseInsensitiveContains("nodename") || w.localizedCaseInsensitiveContains("hostname") || w.contains("error 8") { return "The name \(who) could not be found. Check the spelling, or type its IP address." }
        return why ?? "The other Mac closed the connection."
    }
    private func fail(_ why: String) { guard let d = desk, d.shown.stage != .done else { return }; let l = d.link; d.link = nil; d.shown.stage = .failed; d.shown.code = ""; d.shown.words = why; l?.close(); touch() }
    private func say(_ l: Link, _ w: Word, _ d: Data = Data()) { l.send(.pair, Data([w.rawValue]) + d) }
    private var info: PairInfo { PairInfo(name: name, port: port, addresses: addresses, number: Data()) }
    private func meetToPair(_ l: Link) {
        if l.starts { return }
        guard let d = desk, d.link == nil, d.shown.stage == .looking else { l.send(.refuse, json: desk == nil ? Refusal.closed : .busy); l.close(); return }
        d.link = l; d.since = .now; d.shown.stage = .reaching; var i = info; i.number = Digits.promise(l.hash, d.mine); say(l, .promise, (try? JSONEncoder().encode(i)) ?? Data()); touch()
    }
    private func hearToPair(_ l: Link, _ k: Frame, _ b: Data) {
        guard let d = desk, d.link === l else { return }
        if k == .refuse { let r = try? JSONDecoder().decode(Refusal.self, from: b); fail(r == .closed ? "Open Pair a Mac on the other Mac as well, then try again." : r == .busy ? "The other Mac is being paired with another one." : "It was cancelled on the other Mac."); return }
        guard k == .pair, let w = b.first.flatMap(Word.init) else { return }; let body = Data(b.dropFirst())
        switch (w, l.starts) {
        case (.promise, true): guard d.info == nil, let i = try? JSONDecoder().decode(PairInfo.self, from: body), i.number.count == 32 else { return }; d.info = i; d.promise = i.number; var mine = info; mine.number = d.mine; say(l, .number, (try? JSONEncoder().encode(mine)) ?? Data())
        case (.number, false): guard d.info == nil, let i = try? JSONDecoder().decode(PairInfo.self, from: body), i.number.count == 32 else { return }; d.info = i; say(l, .proof, d.mine); compare(d, l, Digits.code(l.hash, i.number, d.mine))
        case (.proof, true): guard d.shown.stage == .reaching, !d.promise.isEmpty else { return }; guard body.count == 32, Digits.promise(l.hash, body) == d.promise else { fail("The other Mac did not keep to its number. Somebody may be in between, so nothing was paired."); return }; compare(d, l, Digits.code(l.hash, d.mine, body))
        case (.yes, _): guard d.shown.stage == .comparing else { return }; d.shown.theirs = true; finish()
        default: break }
    }
    private func compare(_ d: Desk, _ l: Link, _ code: String) { d.shown.stage = .comparing; d.shown.code = code; d.shown.name = String((d.info?.name ?? "").prefix(60)); d.shown.id = l.theirKey.map(Keyring.name) ?? ""; d.since = .now; touch() }
    /// The person says that both Macs show the same digits, and what the other one may do here.
    public func confirm(_ a: Access) { queue.async { [self] in guard let d = desk, let l = d.link, d.shown.stage == .comparing, !d.shown.confirmed else { return }; d.access = a; d.shown.confirmed = true; say(l, .yes); finish(); touch() } }
    /// The person says that they differ.
    public func deny() { queue.async { [self] in guard let d = desk, let l = d.link else { return }; l.send(.refuse, json: Refusal.cancelled); fail("The digits were not the same, so nothing was paired. Somebody may be in between.") } }
    private func finish() {
        guard let d = desk, d.shown.confirmed, d.shown.theirs, let l = d.link, let k = l.theirKey, let i = d.info else { return }
        var m = PairedMac(key: k, name: d.shown.name, access: d.access); m.port = i.port; m.addresses = i.addresses.filter { LinkKind(rawValue: $0.key) != nil }; if let t = d.typed { m.addresses["typed"] = [t] }; m.seen = .now
        do { try keyring.add(m) } catch { l.send(.refuse, json: Refusal.cancelled); fail("The other Mac could not be saved. \(error)"); return }
        d.shown.stage = .done; d.shown.code = ""; d.link = nil; trunk(m.id).end(); tries = [:]; note(m.id, "Paired"); onAccess?(m.id, m.access)
        queue.asyncAfter(deadline: .now() + 0.3) { l.close() }; settle(); reach(); touch(); hurry()
    }
}
