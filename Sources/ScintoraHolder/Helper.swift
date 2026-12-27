// Putting the helper in place and keeping it running, for this account only and without an administrator.
//
// macOS ties an app's own login item to the exact signature of its helper. Without a Developer ID that signature changes with
// every build, and after an update macOS refuses to start it (OS_REASON_CODESIGNING). So the helper is copied to a folder named
// after its contents, in the account's Library, and an ordinary login item file there starts it. A copy is never changed once
// written; an update adds a new one, and sessions stay on the copy they were started with.
import Foundation
import CryptoKit
import ScintoraCore

public enum Helper {
    static let length = 16
    public static var executable: URL { var n: UInt32 = 4096, b = [CChar](repeating: 0, count: 4096); _ = _NSGetExecutablePath(&b, &n); return URL(fileURLWithPath: b.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }).resolvingSymlinksInPath() }
    /// A short name made from the helper's contents.
    public static func identity(of u: URL) -> String? { (try? Data(contentsOf: u, options: .mappedIfSafe)).map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined().prefix(length).lowercased() } }

    static func spawn(_ arguments: [String], path: URL = executable, places: Places) throws {
        var fa: posix_spawn_file_actions_t?, at: posix_spawnattr_t?; posix_spawn_file_actions_init(&fa); posix_spawnattr_init(&at); defer { posix_spawn_file_actions_destroy(&fa); posix_spawnattr_destroy(&at) }
        posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0); posix_spawn_file_actions_addopen(&fa, 1, "/dev/null", O_WRONLY, 0); posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0); posix_spawn_file_actions_addchdir_np(&fa, "/")
        var none = sigset_t(), all = sigset_t(); sigemptyset(&none); sigfillset(&all); posix_spawnattr_setsigmask(&at, &none); posix_spawnattr_setsigdefault(&at, &all)
        // A session of its own, so nothing that ends the starter reaches it.
        posix_spawnattr_setflags(&at, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        var env = ProcessInfo.processInfo.environment; env["SCINTORA_SUPPORT"] = places.root.path; env["SCINTORA_LABEL"] = places.label
        let a = ([path.path] + arguments).map { strdup($0) } + [nil], e = env.map { strdup("\($0.key)=\($0.value)") } + [nil]; defer { a.forEach { free($0) }; e.forEach { free($0) } }
        var pid: pid_t = 0; let r = posix_spawn(&pid, path.path, &fa, &at, a, e); guard r == 0 else { throw HolderError("The helper could not start: \(String(cString: strerror(r)))") }
    }

    // MARK: Install

    public enum Way: String, Sendable { case alreadyRunning, loginItem, direct }
    /// Makes sure the helper that came with this app is the one that answers. Running sessions are not touched.
    @discardableResult public static func ensure(bundled: URL, places: Places) throws -> Way {
        guard let id = identity(of: bundled) else { throw HolderError("The helper is missing from the app.") }
        try places.prepare()
        if let a = try? AgentClient(places).ask(.init(.hello), wait: 2), a.helper == id { return .alreadyRunning }
        let folder = places.helpers.appending(path: id, directoryHint: .isDirectory), copy = folder.appending(path: "scintora-holder")
        if identity(of: copy) != id {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let t = folder.appending(path: ".new-\(getpid())"); try? FileManager.default.removeItem(at: t); try FileManager.default.copyItem(at: bundled, to: t); chmod(t.path, 0o700); removexattr(t.path, "com.apple.quarantine", 0)
            guard rename(t.path, copy.path) == 0 else { throw HolderError("The helper could not be put in place.") }
        }
        let item: [String: Any] = ["Label": places.label, "ProgramArguments": [copy.path, "agent", "--launchd"], "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false], "ProcessType": "Interactive", "AbandonProcessGroup": true,
            "AssociatedBundleIdentifiers": ["app.scintora.Scintora"], "EnvironmentVariables": ["SCINTORA_SUPPORT": places.root.path, "SCINTORA_LABEL": places.label]]
        try FileManager.default.createDirectory(at: places.loginItem.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: item, format: .xml, options: 0).write(to: places.loginItem, options: .atomic)
        stop(places)
        func up() -> Bool { (try? AgentClient(places).ask(.init(.hello), wait: 1))?.helper == id }
        for _ in 0..<20 { // launchd may still be putting the old one away
            if launchctl("bootstrap", "gui/\(getuid())", places.loginItem.path) == 0 { for _ in 0..<60 { if up() { return .loginItem }; usleep(50_000) }; break }
            if launchctl("print", "gui/\(getuid())/\(places.label)") == 0 { launchctl("bootout", "gui/\(getuid())/\(places.label)") }
            usleep(200_000)
        }
        // The login item was turned off in System Settings, or there is no login session. The helper still runs until the Mac restarts.
        launchctl("bootout", "gui/\(getuid())/\(places.label)"); try spawn(["agent"], path: copy, places: places)
        for _ in 0..<60 { if up() { return .direct }; usleep(50_000) }
        throw HolderError("The helper did not answer.")
    }
    private static func stop(_ p: Places) {
        launchctl("bootout", "gui/\(getuid())/\(p.label)"); _ = try? AgentClient(p).ask(.init(.stop), wait: 1)
        for _ in 0..<60 { guard (try? AgentClient(p)) != nil else { return }; usleep(50_000) }
    }
    /// Puts the login item in place again. Sessions have processes of their own and go on meanwhile.
    public static func restart(bundled: URL?, places: Places) throws { stop(places); if let bundled { try ensure(bundled: bundled, places: places) } else { throw HolderError("The helper is missing from the app.") } }
    /// Ends every session and takes the login item and the helper away. Only for the button that says so.
    public static func remove(_ p: Places) {
        if let c = try? AgentClient(p), let l = try? c.ask(.init(.list)) { for s in l.sessions { _ = try? AgentClient(p).ask(.init(.remove, id: s.id)) } }
        stop(p); try? FileManager.default.removeItem(at: p.loginItem); for u in [p.run, p.sessions, p.helpers, p.network] { try? FileManager.default.removeItem(at: u) }
    }
    @discardableResult private static func launchctl(_ a: String...) -> Int32 {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = a; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }; p.waitUntilExit(); return p.terminationStatus
    }
}
/// Asks the agent one thing at a time. Blocks, so it is used away from the main thread.
public final class AgentClient: @unchecked Sendable {
    private let queue = DispatchQueue(label: "scintora.agent.client"), wire: Wire
    /// With a Mac it is that Mac's helper that answers.
    public init(_ p: Places, on mac: String? = nil) throws { wire = Wire(try Socket.connect(p.agentSocket.path), queue); wire.start(); if let mac { wire.send(.through, json: Through(mac: mac, session: nil)) } }
    deinit { let w = wire; queue.async { w.close() } }
    public func ask(_ a: AgentAsk, wait: TimeInterval = 12) throws -> AgentAnswer {
        let box = Box<AgentAnswer?>(nil), done = DispatchSemaphore(value: 0)
        queue.sync { wire.onPacket = { k, d in if k == .answer, let r = try? JSONDecoder().decode(AgentAnswer.self, from: d) { box.change { $0 = r }; done.signal() } }; wire.onClose = { done.signal() }; wire.send(.ask, json: a) }
        guard done.wait(timeout: .now() + wait) == .success, let r = box.value else { throw HolderError("The helper did not answer.") }
        if let p = r.problem { throw HolderError(p) }; return r
    }
}
