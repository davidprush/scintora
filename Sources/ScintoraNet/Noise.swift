// The handshake of every connection between two Macs: Noise XX with Curve25519, ChaCha20-Poly1305 and SHA-256, as in the Noise specification, revision 34.
// Both ends prove who they are, their long-lived keys are not shown to anyone listening, and every connection has fresh keys.
import CryptoKit
import Foundation

public struct NoiseError: Error, CustomStringConvertible { public let description: String; init(_ s: String) { description = s } }

struct Cipher {
    private var key: SymmetricKey?, count: UInt64 = 0
    init(_ k: Data? = nil) { key = k.map { SymmetricKey(data: $0) } }
    private static func nonce(_ n: UInt64) -> ChaChaPoly.Nonce { var d = Data(count: 4); withUnsafeBytes(of: n.littleEndian) { d.append(contentsOf: $0) }; return try! ChaChaPoly.Nonce(data: d) }
    mutating func seal(_ d: Data, _ also: Data = Data()) throws -> Data {
        guard let key else { return d }; guard count < .max else { throw NoiseError("The keys are used up.") }
        let b = try ChaChaPoly.seal(d, using: key, nonce: Self.nonce(count), authenticating: also); count += 1; return b.ciphertext + b.tag
    }
    mutating func open(_ d: Data, _ also: Data = Data()) throws -> Data {
        guard let key else { return d }; guard d.count >= 16, count < .max else { throw NoiseError("A message is too short.") }
        let b = try ChaChaPoly.SealedBox(nonce: Self.nonce(count), ciphertext: d.dropLast(16), tag: d.suffix(16)), p = try ChaChaPoly.open(b, using: key, authenticating: also); count += 1; return p
    }
}
struct Handshake {
    typealias Own = Curve25519.KeyAgreement.PrivateKey
    typealias Shown = Curve25519.KeyAgreement.PublicKey
    static let name = Data("Noise_XX_25519_ChaChaPoly_SHA256".utf8)
    let starts: Bool
    private let mine: Own, fresh: Own
    private(set) var theirs: Data?
    private var theirFresh: Data?, chain: Data, cipher = Cipher(), step = 0
    /// Names this one conversation. Both ends have the same only if nobody sits between them.
    private(set) var hash: Data

    init(starts: Bool, mine: Own, fresh: Own = Own(), prologue: Data) { self.starts = starts; self.mine = mine; self.fresh = fresh; hash = Self.name; chain = Self.name; mix(prologue) }
    private mutating func mix(_ d: Data) { hash = Data(SHA256.hash(data: hash + d)) }
    private static func derive(_ chain: Data, _ d: Data) -> (Data, Data) {
        func mac(_ k: Data, _ m: Data) -> Data { Data(HMAC<SHA256>.authenticationCode(for: m, using: SymmetricKey(data: k))) }
        let t = mac(chain, d), a = mac(t, Data([1])); return (a, mac(t, a + [2]))
    }
    private mutating func key(_ mine: Own, _ theirs: Data?) throws {
        guard let theirs else { throw NoiseError("A key is missing.") }
        let s = try mine.sharedSecretFromKeyAgreement(with: Shown(rawRepresentation: theirs)).withUnsafeBytes { Data($0) }
        let (c, k) = Self.derive(chain, s); chain = c; cipher = Cipher(k)
    }
    private mutating func seal(_ d: Data) throws -> Data { let c = try cipher.seal(d, hash); mix(c); return c }
    private mutating func open(_ d: Data) throws -> Data { let p = try cipher.open(d, hash); mix(d); return p }
    var isDone: Bool { step == 3 }
    var writes: Bool { !isDone && (step % 2 == 0) == starts }

    mutating func write(_ payload: Data = Data()) throws -> Data {
        guard writes else { throw NoiseError("It is the other end's turn.") }; var out = Data()
        switch step {
        case 0: let e = fresh.publicKey.rawRepresentation; out += e; mix(e)
        case 1: let e = fresh.publicKey.rawRepresentation; out += e; mix(e); try key(fresh, theirFresh); out += try seal(mine.publicKey.rawRepresentation); try key(mine, theirFresh)
        default: out += try seal(mine.publicKey.rawRepresentation); try key(mine, theirFresh)
        }
        out += try seal(payload); step += 1; return out
    }
    mutating func read(_ message: Data) throws -> Data {
        guard !isDone, !writes else { throw NoiseError("It is this end's turn.") }; var m = Data(message)
        func take(_ n: Int) throws -> Data { guard m.count >= n else { throw NoiseError("A message is too short.") }; let d = Data(m.prefix(n)); m = Data(m.dropFirst(n)); return d }
        switch step {
        case 0: let e = try take(32); theirFresh = e; mix(e)
        case 1: let e = try take(32); theirFresh = e; mix(e); try key(fresh, e); let s = try open(try take(48)); theirs = s; try key(fresh, s)
        default: let s = try open(try take(48)); theirs = s; try key(fresh, s)
        }
        let p = try open(m); step += 1; return p
    }
    /// The keys for everything after the handshake: one to send with and one to receive with.
    func split() -> (send: Cipher, receive: Cipher) { let (a, b) = Self.derive(chain, Data()); return starts ? (Cipher(a), Cipher(b)) : (Cipher(b), Cipher(a)) }
}

/// Six digits that both Macs show. Each end adds a random number, and one end has to promise its number before it sees the other's,
/// so whoever sits between the Macs gets a single guess in a million and can't try numbers until the digits agree.
enum Digits {
    static func promise(_ hash: Data, _ number: Data) -> Data { Data(SHA256.hash(data: Data("scintora promise 1".utf8) + hash + number)) }
    static func code(_ hash: Data, _ starter: Data, _ answerer: Data) -> String {
        let d = SHA256.hash(data: Data("scintora digits 1".utf8) + hash + starter + answerer), n = d.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) } % 1_000_000
        return String(format: "%06d", Int(n))
    }
    static func random() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }
}
