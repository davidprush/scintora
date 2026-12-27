// Where the helper keeps its things. All of it is inside the account's own Library and readable only by that account.
import Foundation

public struct HolderError: Error, CustomStringConvertible, LocalizedError { public let description: String; public var errorDescription: String? { description }; public init(_ s: String) { description = s } }

public struct Places: Sendable {
    public let root: URL
    /// The name launchd knows the login item by.
    public let label: String
    public init(root: URL, label: String) { self.root = root; self.label = label }
    /// The usual places. Tests and checks can use a folder of their own through SCINTORA_SUPPORT and SCINTORA_LABEL.
    public static var standard: Places {
        let e = ProcessInfo.processInfo.environment
        let root = e["SCINTORA_SUPPORT"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Scintora", directoryHint: .isDirectory)
        return Places(root: root, label: e["SCINTORA_LABEL"] ?? "app.scintora.holder")
    }
    public var run: URL { root.appending(path: "run", directoryHint: .isDirectory) }
    public var sessions: URL { root.appending(path: "sessions", directoryHint: .isDirectory) }
    public var helpers: URL { root.appending(path: "Helper", directoryHint: .isDirectory) }
    /// Who this Mac is and which Macs it trusts.
    public var network: URL { root.appending(path: "network", directoryHint: .isDirectory) }
    public var agentSocket: URL { run.appending(path: "agent.sock") }
    public var loginItem: URL { FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/LaunchAgents/\(label).plist") }
    public func socket(_ id: String) -> URL { run.appending(path: "\(id).sock") }
    public func record(_ id: String) -> URL { sessions.appending(path: "\(id).json") }
    func last(_ id: String) -> URL { sessions.appending(path: "\(id).last") }
    func screen(_ id: String) -> URL { sessions.appending(path: "\(id).screen") }

    public func prepare() throws {
        for u in [root, run, sessions, helpers] {
            try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var s = stat(); guard lstat(u.path, &s) == 0, s.st_mode & S_IFMT == S_IFDIR, s.st_uid == getuid() else { throw HolderError("\(u.lastPathComponent) is not a folder of this account.") }
            if s.st_mode & 0o077 != 0 { chmod(u.path, 0o700) }
        }
    }
    static func write(_ d: Data, to u: URL) throws { // whole or not at all, and never readable by anyone else
        let t = u.deletingLastPathComponent().appending(path: ".\(u.lastPathComponent).\(getpid())")
        let fd = Darwin.open(t.path, O_CREAT | O_TRUNC | O_WRONLY | O_CLOEXEC, 0o600); guard fd >= 0 else { throw HolderError("\(u.lastPathComponent) could not be written.") }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true); try h.write(contentsOf: d); try h.close()
        guard rename(t.path, u.path) == 0 else { throw HolderError("\(u.lastPathComponent) could not be written.") }
    }
}

enum Socket {
    private static func address<T>(_ path: String, _ use: (UnsafePointer<sockaddr>, socklen_t) -> T) throws -> T {
        var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX); let b = Array(path.utf8)
        guard b.count < MemoryLayout.size(ofValue: a.sun_path) else { throw HolderError("The path of the account's Library folder is too long for a private socket.") }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: b) }
        return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { use($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }
    private static func tune(_ fd: Int32) { _ = fcntl(fd, F_SETFD, FD_CLOEXEC); _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK); var on: Int32 = 1; setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, 4); var size: Int32 = 1 << 20; setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &size, 4); setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, 4) }
    /// Only the same account may be at the other end.
    private static func isOurs(_ fd: Int32) -> Bool { var u = uid_t(), g = gid_t(); return getpeereid(fd, &u, &g) == 0 && u == getuid() }

    static func connect(_ path: String) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { throw HolderError("No socket could be made.") }
        let r = try address(path) { Darwin.connect(fd, $0, $1) }
        guard r == 0, isOurs(fd) else { close(fd); throw HolderError("Nothing answers at \((path as NSString).lastPathComponent).") }
        tune(fd); return fd
    }
    static func listen(_ path: String) throws -> Int32 {
        if let fd = try? connect(path) { close(fd); throw HolderError("\((path as NSString).lastPathComponent) is already in use.") }
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { throw HolderError("No socket could be made.") }
        let old = umask(0o177); let r = try address(path) { Darwin.bind(fd, $0, $1) }; umask(old)
        guard r == 0, chmod(path, 0o600) == 0, Darwin.listen(fd, 16) == 0 else { close(fd); throw HolderError("The private socket could not be opened: \(String(cString: strerror(errno)))") }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC); _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK); return fd
    }
    static func accept(_ l: Int32) -> Int32? { let fd = Darwin.accept(l, nil, nil); guard fd >= 0 else { return nil }; guard isOurs(fd) else { close(fd); return nil }; tune(fd); return fd }
}
