import CryptoKit
import Foundation
import ScintoraCore
import Testing
@testable import ScintoraNet

/// Two Macs that exist only here, with three cables between them.
final class Two: @unchecked Sendable {
    let cables = Cables(), root = URL(fileURLWithPath: "/tmp/sct-net-\(SessionInfo.newID())"), a: Hub, b: Hub, wa: TestWiring, wb: TestWiring, choice = Held(NetworkSettings())
    init(_ x: String = "Studio Mac", _ y: String = "Desk Mac") throws {
        wa = TestWiring(x, cables); wb = TestWiring(y, cables); let c = choice
        a = try Hub(folder: root.appending(path: "a"), name: x, wiring: wa) { c.value }; b = try Hub(folder: root.appending(path: "b"), name: y, wiring: wb) { c.value }; a.start(); b.start()
    }
    func state(_ h: Hub) -> NetState { h.queue.sync { h.state } }
    func mac(_ h: Hub) -> MacState? { state(h).macs.first }
    /// Both people open the sheet, compare the digits and say yes.
    func pair(_ first: Access = .types, _ second: Access = .types) throws {
        a.openPairing(); b.openPairing(); try until("found") { self.state(self.a).nearby.contains { $0.id == self.b.keyring.id && $0.isOpen } }; a.pair(with: b.keyring.id)
        try until("digits") { self.state(self.a).pairing?.code.isEmpty == false && self.state(self.b).pairing?.code.isEmpty == false }; #expect(state(a).pairing?.code == state(b).pairing?.code)
        a.confirm(first); b.confirm(second); try until("paired") { self.state(self.a).pairing?.stage == .done && self.state(self.b).pairing?.stage == .done }; a.closePairing(); b.closePairing()
    }
    func carries(_ k: LinkKind, _ limit: TimeInterval = 15) throws { try until("\(k.title) carries", limit) { [a, b].allSatisfy { self.mac($0)?.carrying?.kind == k } } }
    func finish() { a.stop(); b.stop(); try? FileManager.default.removeItem(at: root) }
}

@Suite struct SecretTests {
    /// From the published test vectors of the cacophony project, which other implementations of Noise use as well.
    @Test func theHandshakeIsExactlyNoise() throws {
        func key(_ s: String) throws -> Curve25519.KeyAgreement.PrivateKey { try .init(rawRepresentation: hex(s)) }
        let first = try key("e61ef9919cde45dd5f82166404bd08e38bceb5dfdfded0a34c8df7ed542214d1"), firstFresh = try key("893e28b9dc6ca8d611ab664754b8ceb7bac5117349a4439a6b0569da977c464a")
        let second = try key("4a3acbfdb163dec651dfa3194dece676d437029c62a408b4c5ea9114246e4893"), secondFresh = try key("bbdb4cdbd309f1a1f2e1456967fe288cadd6f712d65dc7b7793d5e63da6b375b")
        var a = Handshake(starts: true, mine: first, fresh: firstFresh, prologue: hex("4a6f686e2047616c74")), b = Handshake(starts: false, mine: second, fresh: secondFresh, prologue: hex("4a6f686e2047616c74"))
        let shake = [
            ("4c756477696720766f6e204d69736573", "ca35def5ae56cec33dc2036731ab14896bc4c75dbb07a61f879f8e3afa4c79444c756477696720766f6e204d69736573"),
            ("4d757272617920526f746862617264", "95ebc60d2b1fa672c1f46a8aa265ef51bfe38e7ccb39ec5be34069f14480884381cbad1f276e038c48378ffce2b65285e08d6b68aaa3629a5a8639392490e5b9bd5269c2f1e4f488ed8831161f19b7815528f8982ffe09be9b5c412f8a0db50f8814c7194e83f23dbd8d162c9326ad"),
            ("462e20412e20486179656b", "c7195ffacac1307ff99046f219750fc47693e23c3cb08b89c2af808b444850a80ae475b9df0f169ae80a89be0865b57f58c9fea0d4ec82a286427402f113e4b6ae769a1d95941d49b25030"),
        ]
        for (i, m) in shake.enumerated() { if i % 2 == 0 { #expect(try a.write(hex(m.0)) == hex(m.1)); #expect(try b.read(hex(m.1)) == hex(m.0)) } else { #expect(try b.write(hex(m.0)) == hex(m.1)); #expect(try a.read(hex(m.1)) == hex(m.0)) } }
        #expect(a.isDone && b.isDone); #expect(a.hash == hex("c8e5f64e846193be2a834104c2a009868d6c9f3bd3c186299888b488b2f1f58e")); #expect(a.hash == b.hash); #expect(a.theirs == second.publicKey.rawRepresentation); #expect(b.theirs == first.publicKey.rawRepresentation)
        var (sa, ra) = a.split(), (sb, rb) = b.split()
        let after = [
            ("4361726c204d656e676572", "96763ed773f8e47bb3712f0e29b3060ffc956ffc146cee53d5e1df"),
            ("4a65616e2d426170746973746520536179", "3e40f15f6f3a46ae446b253bf8b1d9ffb6ed9b174d272328ff91a7e2e5c79c07f5"),
            ("457567656e2042f6686d20766f6e2042617765726b", "eb3f3515110702e047a6c9da4478b6ead94873c11c0f2d710ddb3f09fce024b3a58502ae3f"),
        ]
        // In these vectors the answering end speaks first after the handshake.
        for (i, m) in after.enumerated() { if i % 2 == 0 { #expect(try sb.seal(hex(m.0)) == hex(m.1)); #expect(try ra.open(hex(m.1)) == hex(m.0)) } else { #expect(try sa.seal(hex(m.0)) == hex(m.1)); #expect(try rb.open(hex(m.1)) == hex(m.0)) } }
    }
    @Test func aChangedMessageIsRefused() throws {
        var a = Handshake(starts: true, mine: .init(), prologue: Data()), b = Handshake(starts: false, mine: .init(), prologue: Data()); _ = try b.read(try a.write()); var m = try b.write(); m[40] ^= 1; #expect(throws: (any Error).self) { try a.read(m) }
        var x = Cipher(Data(repeating: 1, count: 32)), y = Cipher(Data(repeating: 1, count: 32)); let one = try x.seal(Data("one".utf8)), two = try x.seal(Data("two".utf8)); #expect(throws: (any Error).self) { try y.open(two) }; #expect(try y.open(one) == Data("one".utf8)); #expect(throws: (any Error).self) { try y.open(one) }
    }
    @Test func theDigitsBelongToOneConversation() {
        let h = Digits.random(), a = Digits.random(), b = Digits.random(), c = Digits.code(h, a, b); #expect(c.count == 6 && c.allSatisfy(\.isNumber)); #expect(c == Digits.code(h, a, b)); #expect(Set((0..<200).map { _ in Digits.code(Digits.random(), a, b) }).count > 190); #expect(Digits.promise(h, a) != Digits.promise(h, b))
    }
    @Test func theKeyIsPrivateAndStays() throws {
        let f = URL(fileURLWithPath: "/tmp/sct-key-\(SessionInfo.newID())"); defer { try? FileManager.default.removeItem(at: f) }
        let k = try Keyring(folder: f); try k.add(PairedMac(key: Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation, name: "Desk Mac", access: .asks)); let again = try Keyring(folder: f); #expect(again.id == k.id && k.id.count == 16); #expect(again.macs == k.macs)
        for x in ["identity", "macs.json"] { #expect((try FileManager.default.attributesOfItem(atPath: f.appending(path: x).path)[.posixPermissions] as? Int) == 0o600) }; #expect((try FileManager.default.attributesOfItem(atPath: f.path)[.posixPermissions] as? Int) == 0o700)
        let text = try String(contentsOf: f.appending(path: "macs.json"), encoding: .utf8); #expect(!text.contains(k.key.rawRepresentation.base64EncodedString()))
        try Data("x".utf8).write(to: f.appending(path: "identity")); #expect(throws: (any Error).self) { try Keyring(folder: f) } // never quietly someone else
    }
}

@Suite struct PickerTests {
    typealias C = LinkPicker.Check
    let tb = C(id: 1, kind: .thunderbolt), en = C(id: 2, kind: .ethernet), wf = C(id: 3, kind: .wifi), order = LinkOrder()
    func with(_ c: C, _ f: (inout C) -> Void) -> C { var c = c; f(&c); return c }
    @Test func theBestLinkCarries() { #expect(LinkPicker.pick(now: nil, [wf, en, tb], order) == 1); #expect(LinkPicker.pick(now: nil, [wf, en], order) == 2); #expect(LinkPicker.pick(now: nil, [], order) == nil) }
    @Test func aStoppedLinkIsLeftAtOnce() { #expect(LinkPicker.pick(now: 1, [with(tb) { $0.silent = 0.6 }, en, wf], order) == 2); #expect(LinkPicker.pick(now: 1, [with(tb) { $0.works = false }, wf], order) == 3); #expect(LinkPicker.pick(now: 1, [with(tb) { $0.silent = 0.5 }, en], order) == 1) }
    @Test func aBetterLinkHasToProveItself() { #expect(LinkPicker.pick(now: 2, [with(tb) { $0.good = 1 }, en], order) == 2); #expect(LinkPicker.pick(now: 2, [tb, en], order) == 1); #expect(LinkPicker.pick(now: 2, [with(tb) { $0.needed = 8; $0.good = 7 }, en], order) == 2) }
    @Test func thePersonsOrderCounts() { let o = LinkOrder(["wifi", "ethernet"]); #expect(o.kinds == [.wifi, .ethernet, .thunderbolt, .other]); #expect(LinkPicker.pick(now: 1, [tb, en, wf], o) == 3) }
    @Test func aSilentLinkIsKeptWhenThereIsNoOther() { #expect(LinkPicker.pick(now: 3, [with(wf) { $0.silent = 2 }], order) == 3); #expect(LinkPicker.pick(now: 3, [with(wf) { $0.works = false }], order) == nil) }
    @Test func portsAreKnownByTheirJob() {
        #expect(Ports.kind(type: "IEEE80211", title: "Wi-Fi") == .wifi); #expect(Ports.kind(type: "Bridge", title: "Thunderbolt Bridge") == .thunderbolt); #expect(Ports.kind(type: "Ethernet", title: "Thunderbolt 1") == .thunderbolt)
        #expect(Ports.kind(type: "Ethernet", title: "Thunderbolt Ethernet Slot 1") == .ethernet); #expect(Ports.kind(type: "Ethernet", title: "USB 10/100/1000 LAN") == .ethernet); #expect(LinkKind.weaker(.thunderbolt, .wifi) == .wifi)
    }
    @Test func addressesAreRead() {
        #expect(Hub.address("studio-mac.local") == .address("studio-mac.local", 47190)); #expect(Hub.address(" desk.local:5000 ") == .address("desk.local", 5000)); #expect(Hub.address("[fe80::1]:5000") == .address("fe80::1", 5000)); #expect(Hub.address("fe80::1") == .address("fe80::1", 47190))
        for x in ["", "a b", "http://x", "x:0", "x:99999", ":5", "[fe80::1"] { #expect(Hub.address(x) == nil, "\(x)") }
    }
}

@Suite(.serialized) struct PairingTests {
    @Test func bothMacsShowTheSameDigitsAndTrustEachOther() throws {
        let t = try Two(); defer { t.finish() }; try t.pair(.types, .asks)
        #expect(t.mac(t.a)?.name == "Desk Mac"); #expect(t.mac(t.b)?.name == "Studio Mac"); #expect(t.mac(t.a)?.access == .types); #expect(t.mac(t.b)?.access == .asks); try t.carries(.thunderbolt)
        try until("all ports") { t.mac(t.a)?.links.map(\.kind) == [.thunderbolt, .ethernet, .wifi] && t.mac(t.a)?.links.allSatisfy { $0.shape == .ready && $0.delay != nil } == true }
        #expect(!String(decoding: t.cables.seen, as: UTF8.self).contains("Studio Mac")) // names, addresses and all else are encrypted
    }
    @Test func differentDigitsPairNothing() throws {
        let t = try Two(); defer { t.finish() }; t.a.openPairing(); t.b.openPairing(); try until("found") { t.state(t.a).nearby.contains { $0.isOpen } }; t.a.pair(with: t.b.keyring.id); try until("digits") { t.state(t.b).pairing?.stage == .comparing && t.state(t.a).pairing?.stage == .comparing }
        t.a.confirm(.types); usleep(200_000); #expect(t.state(t.a).macs.isEmpty) // one yes is not enough
        t.b.deny(); try until("refused") { t.state(t.a).pairing?.stage == .failed && t.state(t.b).pairing?.stage == .failed }; #expect(t.state(t.a).macs.isEmpty && t.state(t.b).macs.isEmpty); #expect(t.state(t.a).pairing?.code == "")
    }
    @Test func oneYesIsNotEnoughOnTheOtherSideEither() throws {
        let t = try Two(); defer { t.finish() }; t.a.openPairing(); t.b.openPairing(); try until("found") { t.state(t.a).nearby.contains { $0.isOpen } }; t.a.pair(with: t.b.keyring.id); try until("digits") { t.state(t.b).pairing?.stage == .comparing && t.state(t.a).pairing?.stage == .comparing }
        t.b.confirm(.types); try until("one yes") { t.state(t.a).pairing?.theirs == true }; #expect(t.state(t.b).macs.isEmpty); t.a.closePairing(); try until("cancelled") { t.state(t.b).pairing?.stage == .failed }; #expect(t.state(t.a).macs.isEmpty && t.state(t.b).macs.isEmpty)
    }
    @Test func nobodyPairsWithAClosedSheet() throws {
        let t = try Two(); defer { t.finish() }; t.a.openPairing(); t.b.openPairing(); try until("found") { t.state(t.a).nearby.contains { $0.isOpen } }; t.b.closePairing(); t.a.pair(with: t.b.keyring.id); try until("refused") { t.state(t.a).pairing?.stage == .failed }; #expect(t.state(t.b).pairing == nil); #expect(t.state(t.b).macs.isEmpty)
    }
    /// Somebody between the Macs has to hold a conversation of their own with each, and then the digits differ.
    @Test func somebodyInTheMiddleGetsOtherDigits() throws {
        let one = try Two("Studio Mac", "Middle"), two = try Two("Middle", "Desk Mac"); defer { one.finish(); two.finish() }
        for t in [one, two] { t.a.openPairing(); t.b.openPairing(); try until("found") { t.state(t.a).nearby.contains { $0.isOpen } }; t.a.pair(with: t.b.keyring.id) }
        try until("digits") { one.state(one.a).pairing?.stage == .comparing && two.state(two.b).pairing?.stage == .comparing }; #expect(one.state(one.a).pairing?.code != two.state(two.b).pairing?.code)
    }
    @Test func changedBytesEndTheConversation() throws {
        let t = try Two(); defer { t.finish() }; let n = Held(0); t.cables.meddle = { d in n.change { $0 += 1; if $0 == 2, d.count > 60 { var x = d; x[x.startIndex + 50] ^= 4; return x }; return d } }
        t.a.openPairing(); t.b.openPairing(); try until("found") { t.state(t.a).nearby.contains { $0.isOpen } }; t.a.pair(with: t.b.keyring.id); try until("failed") { t.state(t.a).pairing?.stage == .failed }; #expect(t.state(t.a).macs.isEmpty && t.state(t.b).macs.isEmpty)
    }
    @Test func aStrangerIsTurnedAway() throws {
        let t = try Two(); defer { t.finish() }; try t.pair(); try t.carries(.thunderbolt)
        let w = TestWiring("Stranger", t.cables), c = t.choice, s = try Hub(folder: t.root.appending(path: "s"), name: "Stranger", wiring: w) { c.value }; defer { s.stop() }
        s.queue.sync { try! s.keyring.add({ var m = PairedMac(key: t.a.keyring.key.publicKey.rawRepresentation, name: "Studio Mac", access: .types); m.port = 47190; m.addresses = ["ethernet": ["Studio Mac-ethernet"]]; return m }()) }; s.start()
        try until("turned away") { s.queue.sync { s.state.macs.first?.presence } == .left }; #expect(t.state(t.a).macs.count == 1); #expect(t.mac(t.a)?.presence == .here)
    }
}

@Suite(.serialized) struct LinkTests {
    /// Sends numbered lines both ways while cables go, and expects each line once and in order.
    @Test func nothingIsLostOrRepeatedWhateverHappensToTheCables() throws {
        let t = try Two(); defer { t.finish() }; try t.pair(); try t.carries(.thunderbolt)
        let atB = Held(Data()), atA = Held(Data()), far = Held<Channel?>(nil)
        t.b.queue.sync { t.b.onChannel = { c, m, note in #expect(m.name == "Studio Mac"); #expect(note == Data("hello".utf8)); far.change { $0 = c }; c.onData = { d in atB.change { $0.append(d) }; c.took(d.count) } } }
        let near = try #require(t.a.queue.sync { t.a.open(t.b.keyring.id, Data("hello".utf8)) }); t.a.queue.sync { near.onData = { d in atA.change { $0.append(d) }; near.took(d.count) } }; try until("channel") { far.value != nil }
        let lines = 2500, q = DispatchQueue(label: "writer"); q.async { for i in 1...lines { t.a.queue.async { near.send(Data("a\(i)\n".utf8)) }; t.b.queue.async { far.value!.send(Data("b\(i) \(String(repeating: "x", count: 200))\n".utf8)) }; usleep(500) } }
        func here() -> Int { atA.value.count }
        usleep(300_000); t.cables.set(.thunderbolt, .cut); try t.carries(.ethernet); usleep(200_000); t.cables.set(.ethernet, .silent); try t.carries(.wifi); usleep(200_000); t.cables.set(.thunderbolt, .on); try t.carries(.thunderbolt)
        t.cables.set(.ethernet, .on); t.cables.set(.thunderbolt, .silent); usleep(900_000); t.cables.set(.thunderbolt, .on); usleep(200_000); for k in LinkKind.allCases { t.cables.set(k, .cut) }; usleep(400_000); for k in LinkKind.allCases { t.cables.set(k, .on) }
        q.sync {}; let wantA = (1...lines).map { "b\($0) \(String(repeating: "x", count: 200))\n" }.joined(), wantB = (1...lines).map { "a\($0)\n" }.joined()
        try until("everything", 30) { atA.value.count >= wantA.utf8.count && atB.value.count >= wantB.utf8.count }; #expect(atA.value == Data(wantA.utf8)); #expect(atB.value == Data(wantB.utf8)); #expect(here() == wantA.utf8.count)
    }
    @Test func aFullStreamWaitsForItsReader() throws {
        let t = try Two(); defer { t.finish() }; try t.pair(); try t.carries(.thunderbolt); let got = Held(0), far = Held<Channel?>(nil)
        t.b.queue.sync { t.b.onChannel = { c, _, _ in far.change { $0 = c }; c.onData = { d in got.change { $0 += d.count } } } }; let near = try #require(t.a.queue.sync { t.a.open(t.b.keyring.id, Data()) }); let room = Held(false); t.a.queue.sync { near.onRoom = { room.change { $0 = true } }; near.send(Data(count: 6 << 20)); #expect(near.isFull) }
        try until("credit used") { got.value == 2 << 20 }; usleep(200_000); #expect(got.value == 2 << 20); #expect(!room.value) // not a byte more until it is read
        let other = Held(Data()); t.b.queue.sync { t.b.onChannel = { c, _, _ in c.onData = { d in other.change { $0 += d } } } }; t.a.queue.sync { t.a.open(t.b.keyring.id, Data())!.send(Data("key".utf8)) }; try until("another stream") { other.value == Data("key".utf8) }
        t.b.queue.async { far.value!.onData = { d in got.change { $0 += d.count }; far.value!.took(d.count) }; far.value!.took(2 << 20) }; try until("rest") { got.value == 6 << 20 && room.value }
    }
    @Test func theOrderCanBeChangedWhileItRuns() throws { let t = try Two(); defer { t.finish() }; try t.pair(); try t.carries(.thunderbolt); t.choice.change { $0.links = ["wifi", "ethernet", "thunderbolt"] }; t.a.settingsChanged(); t.b.settingsChanged(); try t.carries(.wifi); #expect(t.mac(t.a)?.links.map(\.kind) == [.wifi, .ethernet, .thunderbolt]) }
    @Test func removingAMacEndsItAtOnce() throws {
        let t = try Two(); defer { t.finish() }; try t.pair(); try t.carries(.thunderbolt); let closed = Held(false), told = Held<[String]>([])
        t.b.queue.sync { t.b.onChannel = { c, _, _ in c.onClose = { closed.change { $0 = true } } }; t.a.onAccess = { _, a in told.change { $0.append("\(a?.rawValue ?? "none")") } } }; let near = try #require(t.a.queue.sync { t.a.open(t.b.keyring.id, Data()) }); let mine = Held(false); t.a.queue.sync { near.onClose = { mine.change { $0 = true } } }; usleep(100_000)
        let id = t.b.keyring.id; t.a.revoke(id); try until("gone", 2) { t.state(t.a).macs.isEmpty && closed.value && mine.value }; #expect(told.value == ["none"]); try until("told") { t.mac(t.b)?.presence == .left }
        t.b.connect(t.a.keyring.id); usleep(1_500_000); #expect(t.mac(t.b)?.presence != .here); #expect(t.state(t.a).macs.isEmpty); #expect(t.a.queue.sync { t.a.open(id, Data()) } == nil)
        try t.pair(); try t.carries(.thunderbolt) // with new digits it may come back
    }
    /// Bonjour, listening and connections tied to one port, as the app uses them, but on this machine's inner network only.
    @Test func macsFindEachOtherWithBonjour() throws {
        let root = URL(fileURLWithPath: "/tmp/sct-net-\(SessionInfo.newID())"), port = UInt16.random(in: 52_100...56_000), tag = SessionInfo.newID(); defer { try? FileManager.default.removeItem(at: root) }
        func make(_ n: String, _ p: UInt16) throws -> Hub { let h = try Hub(folder: root.appending(path: n), name: "Test \(n) \(tag)", wiring: RealWiring(alone: true)) { var s = NetworkSettings(); s.port = p; return s }; h.start(); return h }
        let a = try make("one", port), b = try make("two", port + 1); defer { a.stop(); b.stop() }; func state(_ h: Hub) -> NetState { h.queue.sync { h.state } }; a.openPairing(); b.openPairing()
        try until("found") { state(a).nearby.contains { $0.id == b.keyring.id && $0.isOpen && $0.name.contains(tag) } }; a.pair(with: b.keyring.id); try until("digits") { state(a).pairing?.code.count == 6 && state(a).pairing?.code == state(b).pairing?.code }
        a.confirm(.types); b.confirm(.types); try until("connected") { state(a).macs.first?.presence == .here && state(b).macs.first?.presence == .here }; try until("measured") { state(a).macs[0].carrying?.delay != nil }; #expect(state(a).macs[0].carrying!.delay! < 50)
    }
    @Test func aRestartedHelperComesBackByItself() throws {
        let t = try Two(); defer { t.finish() }; try t.pair(); try t.carries(.thunderbolt); let closed = Held(false); t.a.queue.sync { t.a.open(t.b.keyring.id, Data())?.onClose = { closed.change { $0 = true } } }; t.b.stop(); t.cables.remove(t.wb); try until("noticed") { t.mac(t.a)?.presence == .coming }
        let c = t.choice, w = TestWiring("Desk Mac", t.cables), b = try Hub(folder: t.root.appending(path: "b"), name: "Desk Mac", wiring: w) { c.value }; defer { b.stop() }; b.start(); try until("back") { b.queue.sync { b.state.macs.first?.presence } == .here && t.mac(t.a)?.presence == .here }; try until("old stream ended") { closed.value } // whoever used it opens a new one, with a whole screen
    }
}
