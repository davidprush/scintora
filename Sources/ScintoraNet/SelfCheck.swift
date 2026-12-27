// Self-contained check for --self-check: verifies Noise XX handshake, SAS match, encrypted round-trip and link order.
import CryptoKit
import Foundation

public enum NetSelfCheck {
    public static func verify() throws -> String {
        let aKey = Handshake.Own(), bKey = Handshake.Own()
        let prologue = Data("scintora-selfcheck".utf8)
        var a = Handshake(starts: true, mine: aKey, prologue: prologue)
        var b = Handshake(starts: false, mine: bKey, prologue: prologue)
        let m1 = try a.write(Data()), _ = try b.read(m1)
        let m2 = try b.write(Data()), _ = try a.read(m2)
        let m3 = try a.write(Data()), _ = try b.read(m3)
        guard a.isDone, b.isDone, a.hash == b.hash else { throw NoiseError("Handshake did not complete with matching hashes.") }
        var (aOut, aIn) = a.split()
        var (bOut, bIn) = b.split()
        let rA = Digits.random(), rB = Digits.random()
        let codeA = Digits.code(a.hash, rA, rB)
        let codeB = Digits.code(b.hash, rA, rB)
        guard codeA.count == 6, codeA == codeB else { throw NoiseError("SAS codes did not match.") }
        let probe = Data("scintora-noise-roundtrip".utf8)
        let sealed = try aOut.seal(probe)
        let opened = try bIn.open(sealed)
        guard opened == probe else { throw NoiseError("Decrypted payload mismatch.") }
        let reply = try bOut.seal(Data("ok".utf8))
        guard try aIn.open(reply) == Data("ok".utf8) else { throw NoiseError("Reply mismatch.") }
        let order = LinkOrder(["thunderbolt", "ethernet", "wifi"])
        guard order.rank(.thunderbolt) < order.rank(.ethernet), order.rank(.ethernet) < order.rank(.wifi) else {
            throw NoiseError("Link order check failed.")
        }
        return "Noise XX + 6-digit SAS (\(codeA)) + link order ok"
    }
}
