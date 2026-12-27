import Darwin
import Foundation
import ScintoraCore
import Testing
@testable import ScintoraNet

/// Addresses of this Mac, found while the test runs. Nothing here names a particular Mac.
private func localAddresses() -> [String] {
    var out: [String] = [], list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return out }; defer { freeifaddrs(list) }
    var p = list
    while let q = p {
        let f = q.pointee
        if let a = f.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), (f.ifa_flags & UInt32(IFF_UP)) != 0, (f.ifa_flags & UInt32(IFF_LOOPBACK)) == 0 {
            var h = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &h, socklen_t(h.count), nil, 0, NI_NUMERICHOST) == 0 { out.append(String(decoding: h.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)) }
        }
        p = f.ifa_next
    }
    return out
}

private func reaches(_ host: String, _ port: UInt16) -> Bool {
    let fd = socket(AF_INET, SOCK_STREAM, 0); guard fd >= 0 else { return false }; defer { close(fd) }
    var addr = sockaddr_in(); addr.sin_family = sa_family_t(AF_INET); addr.sin_port = port.bigEndian
    guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return false }
    return withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 } }
}

@Suite(.serialized) struct ListenTests {
    func hub(_ n: String, root: URL, port: UInt16 = Hub.usualPort) throws -> Hub {
        let h = try Hub(folder: root.appending(path: n), name: "Test \(n) \(SessionInfo.newID())", wiring: RealWiring()) { var s = NetworkSettings(); s.port = port; return s }
        h.start(); return h
    }
    func state(_ h: Hub) -> NetState { h.queue.sync { h.state } }

    @Test func listensOnTheDefaultPortOnEveryInterfaceFromLaunch() throws {
        let root = URL(fileURLWithPath: "/tmp/sct-listen-\(SessionInfo.newID())"); defer { try? FileManager.default.removeItem(at: root) }
        let a = try hub("one", root: root); defer { a.stop() }
        try until("listening", 8) { self.state(a).isOn && self.state(a).port > 0 }
        let port = state(a).port
        #expect(port == Hub.usualPort || port > Hub.usualPort) // the default, or the next free one when it is busy
        #expect(reaches("127.0.0.1", port))
        let lan = localAddresses()
        for ip in lan { #expect(reaches(ip, port), "not listening on a non-loopback address") }
    }

    @Test func aManualAddressPairsByNameAndByNumber() throws {
        let root = URL(fileURLWithPath: "/tmp/sct-listen-\(SessionInfo.newID())"); defer { try? FileManager.default.removeItem(at: root) }
        let b = try hub("two", root: root); defer { b.stop() }
        try until("b listens", 8) { self.state(b).isOn }
        let port = state(b).port
        var hosts = ["127.0.0.1", "localhost"]
        let name = ProcessInfo.processInfo.hostName
        if !name.isEmpty { let n = name.hasSuffix(".") ? String(name.dropLast()) : name; hosts.append(n.contains(".") ? n : n + ".local") }
        if let lan = localAddresses().first { hosts.append(lan) }
        for host in hosts {
            let a = try hub("one-\(SessionInfo.newID())", root: root, port: port == 65535 ? 47191 : port + 1); defer { a.stop() }
            a.openPairing(); b.openPairing()
            let typed = host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
            a.pair(with: typed)
            try until("digits from \(host)", 12) { self.state(a).pairing?.stage == .comparing && self.state(b).pairing?.stage == .comparing }
            #expect(state(a).pairing?.code.count == 6)
            #expect(state(a).pairing?.code == state(b).pairing?.code)
            a.closePairing(); b.closePairing()
        }
        #expect(Hub.address("localhost") == .address("localhost", 47190))
        #expect(Hub.address("localhost:\(port)") == .address("localhost", port))
        #expect(Hub.address("[::1]:\(port)") == .address("::1", port))
        #expect(Hub.address("::1") == .address("::1", 47190))
    }

    @Test func aRefusedConnectionIsExplained() throws {
        #expect(!Hub.pairWords("The operation couldn't be completed. (Network.NWError error 61 - Connection refused)", name: "studio-mac.local").contains("NWError"))
        let root = URL(fileURLWithPath: "/tmp/sct-listen-\(SessionInfo.newID())"); defer { try? FileManager.default.removeItem(at: root) }
        let a = try hub("one", root: root); defer { a.stop() }
        a.openPairing()
        // A port on this Mac where nothing listens.
        let probe = socket(AF_INET, SOCK_STREAM, 0); var addr = sockaddr_in(); addr.sin_family = sa_family_t(AF_INET); addr.sin_addr.s_addr = inet_addr("127.0.0.1"); addr.sin_port = 0
        _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(probe, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size); _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(probe, $0, &len) } }
        let closed = UInt16(bigEndian: addr.sin_port); close(probe)
        a.pair(with: "127.0.0.1:\(closed)")
        try until("failed", 12) { self.state(a).pairing?.stage == .failed }
        let words = state(a).pairing?.words ?? ""
        #expect(!words.contains("NWError"))
        #expect(words.contains("Nothing answered") || words.contains("did not answer") || words.contains("can't be reached") || words.contains("closed"))
    }
}
