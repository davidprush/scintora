// A small server on this Mac's own address that gives scripted answers. No model is ever loaded in these tests.
import Foundation

final class Loopback: @unchecked Sendable {
    struct Heard: Sendable { var method: String, path: String, headers: [String: String], body: Data; var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:] } }
    struct Reply: Sendable { var status = 200, headers = ["Content-Type": "application/json"], parts: [String] = [], pause = 0.0
        static func json(_ s: String, server: String? = nil, status: Int = 200) -> Reply { var r = Reply(); r.status = status; r.parts = [s]; if let server { r.headers["Server"] = server }; return r }
        static func stream(_ p: [String], pause: Double = 0) -> Reply { var r = Reply(); r.parts = p; r.pause = pause; r.headers["Content-Type"] = "text/event-stream"; return r } }
    let port: Int; var url: URL { URL(string: "http://127.0.0.1:\(port)")! }
    private let fd: Int32, lock = NSLock(), answer: @Sendable (Heard) -> Reply; private var all: [Heard] = []
    var heard: [Heard] { lock.withLock { all } }
    init(_ answer: @escaping @Sendable (Heard) -> Reply) throws {
        self.answer = answer; signal(SIGPIPE, SIG_IGN); let s = socket(AF_INET, SOCK_STREAM, 0); var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1"); var n = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, n) == 0 && getsockname(s, $0, &n) == 0 } }; guard ok, listen(s, 32) == 0 else { throw CocoaError(.fileNoSuchFile) }
        fd = s; port = Int(UInt16(bigEndian: a.sin_port)); Thread.detachNewThread { [weak self] in while true { let c = accept(s, nil, nil); if c < 0 { return }; guard let me = self else { close(c); return }; Thread.detachNewThread { me.serve(c) } } }
    }
    deinit { shutdown(fd, SHUT_RDWR); close(fd) }
    private func serve(_ c: Int32) {
        defer { close(c) }; var got = Data(), b = [UInt8](repeating: 0, count: 65536); var end: Range<Data.Index>?
        while end == nil { let n = read(c, &b, b.count); if n <= 0 { return }; got += b[0..<n]; end = got.range(of: Data("\r\n\r\n".utf8)) }
        let head = String(decoding: got[..<end!.lowerBound], as: UTF8.self).components(separatedBy: "\r\n"), first = head[0].split(separator: " ").map(String.init); var h: [String: String] = [:]; for l in head.dropFirst() { if let k = l.firstIndex(of: ":") { h[l[..<k].lowercased()] = l[l.index(after: k)...].trimmingCharacters(in: .whitespaces) } }
        var body = Data(got[end!.upperBound...]); let size = Int(h["content-length"] ?? "0") ?? 0; while body.count < size { let n = read(c, &b, b.count); if n <= 0 { break }; body += b[0..<n] }
        let q = Heard(method: first[0], path: first[1], headers: h, body: body); lock.withLock { all.append(q) }; let r = answer(q)
        func send(_ s: String) -> Bool { let d = Array(s.utf8); return d.withUnsafeBytes { p in var at = 0; while at < p.count { let n = write(c, p.baseAddress! + at, p.count - at); if n <= 0 { return false }; at += n }; return true } }
        guard send("HTTP/1.1 \(r.status) X\r\n" + r.headers.map { "\($0): \($1)\r\n" }.joined() + "Connection: close\r\n\r\n") else { return }; for p in r.parts { if !send(p) { return }; if r.pause > 0 { usleep(UInt32(r.pause * 1e6)) } }
    }
}
/// A home folder of its own, so that nothing of this Mac is looked at.
final class Home { let url: URL; init() throws { url = FileManager.default.temporaryDirectory.appending(path: "sct-ai-\(UInt32.random(in: 0...UInt32.max))", directoryHint: .isDirectory).resolvingSymlinksInPath(); try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    @discardableResult func file(_ p: String, _ s: String = "x", run: Bool = false) throws -> URL { let u = url.appending(path: p); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(s.utf8).write(to: u); if run { chmod(u.path, 0o755) }; return u } }
