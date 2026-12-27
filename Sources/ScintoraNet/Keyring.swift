// Who this Mac is and which Macs it trusts, in files that only this account can read. The secret key never leaves this Mac.
// The macOS keychain ties an entry to an app's exact signature, and an ad-hoc signature changes with every build, so after an update it would ask again.
import CryptoKit
import Foundation
import ScintoraCore

/// What another Mac may do here.
public enum Access: String, Codable, CaseIterable, Sendable { case types, asks, watches
    public var title: String { switch self { case .types: "Type and run"; case .asks: "Ask the first time"; case .watches: "Watch only" } }
}
public struct PairedMac: Codable, Equatable, Sendable, Identifiable {
    public var id: String, key: Data, name: String, since: Date, access: Access
    /// Its own addresses, by the kind of port they belong to.
    public var addresses: [String: [String]] = [:], port: UInt16 = 0, seen: Date?
    /// It said that it no longer knows this Mac.
    public var hasLeft: Bool?
    init(key: Data, name: String, access: Access) { id = Keyring.name(of: key); self.key = key; self.name = name; since = .now; self.access = access }
}
public final class Keyring: @unchecked Sendable {
    let folder: URL, key: Handshake.Own
    public let id: String
    public private(set) var macs: [PairedMac] = []
    /// A short name for a key: 80 bits of its fingerprint.
    static func name(of key: Data) -> String {
        let letters = Array("abcdefghjkmnpqrstuvwxyz234567890"), h = Array(SHA256.hash(data: key)); var bits = 0, n = 0, out = ""
        for b in h { bits = (bits << 8 | Int(b)) & 0xffff; n += 8; while n >= 5, out.count < 16 { n -= 5; out.append(letters[(bits >> n) & 31]) } }
        return out
    }
    public init(folder: URL) throws {
        self.folder = folder; try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var s = stat(); guard lstat(folder.path, &s) == 0, s.st_mode & S_IFMT == S_IFDIR, s.st_uid == getuid() else { throw NoiseError("\(folder.lastPathComponent) is not a folder of this account.") }; if s.st_mode & 0o077 != 0 { chmod(folder.path, 0o700) }
        let f = folder.appending(path: "identity")
        if let d = try? Data(contentsOf: f) { chmod(f.path, 0o600); guard let k = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: d) else { throw NoiseError("This Mac's own key can't be read.") }; key = k }
        else { guard !FileManager.default.fileExists(atPath: f.path) else { throw NoiseError("This Mac's own key can't be read.") }; key = .init(); try Private.write(key.rawRepresentation, to: f) }
        id = Self.name(of: key.publicKey.rawRepresentation)
        let m = folder.appending(path: "macs.json"); if let d = try? Data(contentsOf: m) { chmod(m.path, 0o600); macs = ((try? JSONDecoder().decode([PairedMac].self, from: d)) ?? []).filter { $0.id == Self.name(of: $0.key) } }
    }
    public func mac(_ id: String) -> PairedMac? { macs.first { $0.id == id } }
    func mac(key: Data) -> PairedMac? { macs.first { $0.key == key } }
    private func save() throws { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; try Private.write(e.encode(macs), to: folder.appending(path: "macs.json")) }
    func add(_ m: PairedMac) throws { macs.removeAll { $0.key == m.key }; macs.append(m); try save() }
    func change(_ id: String, _ f: (inout PairedMac) -> Void) { guard let i = macs.firstIndex(where: { $0.id == id }) else { return }; let was = macs[i]; f(&macs[i]); if macs[i] != was { try? save() } }
    func remove(_ id: String) throws { macs.removeAll { $0.id == id }; try save() }
}
