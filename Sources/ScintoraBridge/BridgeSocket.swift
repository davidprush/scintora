// Private per-user Unix domain socket (0600, same-UID getpeereid check) for bridge/v1 NDJSON IPC.
import Darwin
import Foundation

private enum UnixIO {
    static let maxLine = 128 * 1024

    static func address(_ path: String, _ call: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let cap = MemoryLayout.size(ofValue: addr.sun_path)
        guard bytes.count < cap else { throw BridgeError("Bridge socket path is too long.") }
        withUnsafeMutablePointer(to: &addr.sun_path.0) { p in
            for (i, b) in bytes.enumerated() { p[i] = CChar(bitPattern: b) }
            p[bytes.count] = 0
        }
        return withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { call($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    static func isSameUser(_ fd: Int32) -> Bool {
        var u = uid_t(), g = gid_t()
        return getpeereid(fd, &u, &g) == 0 && u == getuid()
    }

    static func setTimeout(_ fd: Int32, seconds: Int = 2) {
        var tv = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func readLine(_ fd: Int32) -> Data? {
        var buf = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while buf.count < maxLine {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0 { if errno == EINTR { continue }; return nil }
            if n == 0 { break }
            if let nl = chunk[0..<n].firstIndex(of: 10) {
                buf.append(contentsOf: chunk[0..<nl])
                return buf
            }
            buf.append(contentsOf: chunk[0..<n])
        }
        return buf.isEmpty ? nil : buf
    }

    static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        var sent = 0
        return data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return true }
            while sent < data.count {
                let n = Darwin.write(fd, base.advanced(by: sent), data.count - sent)
                if n < 0 { if errno == EINTR { continue }; return false }
                if n == 0 { return false }
                sent += n
            }
            return true
        }
    }
}

/// Listens on a private 0600 Unix socket and serves bridge/v1 requests.
public final class BridgeServer: @unchecked Sendable {
    public let path: String
    private let queue = DispatchQueue(label: "scintora.bridge.server", qos: .userInitiated)
    private let workers = DispatchQueue(label: "scintora.bridge.workers", qos: .userInitiated, attributes: .concurrent)
    private let handle: @Sendable (BridgeRequest) -> BridgeResponse
    private var fd: Int32 = -1
    private var source: (any DispatchSourceRead)?

    public init(path: String, handle: @escaping @Sendable (BridgeRequest) -> BridgeResponse) {
        self.path = path
        self.handle = handle
    }

    public func start() throws {
        stop()
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(path)
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { throw BridgeError("Could not create bridge socket.") }
        let old = umask(0o177)
        let bound = try UnixIO.address(path) { Darwin.bind(s, $0, $1) }
        umask(old)
        guard bound == 0, chmod(path, 0o600) == 0, Darwin.listen(s, 16) == 0 else {
            let msg = String(cString: strerror(errno))
            close(s)
            throw BridgeError("Could not listen on bridge socket: \(msg)")
        }
        _ = fcntl(s, F_SETFD, FD_CLOEXEC)
        _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) | O_NONBLOCK)
        fd = s
        let src = DispatchSource.makeReadSource(fileDescriptor: s, queue: queue)
        src.setEventHandler { [weak self] in self?.acceptAll() }
        src.setCancelHandler { close(s) }
        source = src
        src.resume()
    }

    public func stop() {
        source?.cancel()
        source = nil
        fd = -1
        unlink(path)
    }

    deinit { stop() }

    private func acceptAll() {
        guard fd >= 0 else { return }
        while true {
            let c = Darwin.accept(fd, nil, nil)
            if c < 0 { break }
            _ = fcntl(c, F_SETFD, FD_CLOEXEC); _ = fcntl(c, F_SETFL, fcntl(c, F_GETFL) & ~O_NONBLOCK)
            guard UnixIO.isSameUser(c) else { close(c); continue }
            let h = handle
            workers.async {
                defer { close(c) }
                UnixIO.setTimeout(c, seconds: 2)
                guard let line = UnixIO.readLine(c) else { return }
                let response: BridgeResponse
                do {
                    let req = try BridgeRequest.decode(line)
                    response = h(req)
                } catch {
                    response = .fail("\(error)")
                }
                if var out = try? JSONEncoder().encode(response) {
                    out.append(10)
                    _ = UnixIO.writeAll(c, out)
                }
            }
        }
    }
}

/// Companion-app client for bridge/v1 over the private Unix socket.
public enum BridgeClient {
    public static func send(_ request: BridgeRequest, to path: String) throws -> BridgeResponse {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw BridgeError("Could not create client socket.") }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        UnixIO.setTimeout(fd, seconds: 2)
        let rc = try UnixIO.address(path) { Darwin.connect(fd, $0, $1) }
        guard rc == 0, UnixIO.isSameUser(fd) else {
            throw BridgeError("Scintora Suite Bridge is not listening at \((path as NSString).lastPathComponent).")
        }
        var payload = try JSONEncoder().encode(request)
        payload.append(10)
        guard UnixIO.writeAll(fd, payload) else { throw BridgeError("Could not send bridge request.") }
        guard let reply = UnixIO.readLine(fd) else { throw BridgeError("No reply from Scintora Suite Bridge.") }
        return try JSONDecoder().decode(BridgeResponse.self, from: reply)
    }

    public static func status(at path: String) throws -> BridgeStatus {
        let r = try send(.init(action: .status), to: path)
        guard r.ok, let s = r.status else { throw BridgeError(r.message ?? "Status request failed.") }
        return s
    }
}
