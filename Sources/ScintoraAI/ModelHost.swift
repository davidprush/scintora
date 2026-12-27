// Runs a model that is only a file, with the runner that is installed, as a process of its own. It starts when something is asked and never before.
import Foundation

public actor ModelHost {
    /// On a Mac that must not run models this stays false, and nothing can be started.
    private var allowed: Bool
    private var process: Process?, line: Pipe?, now: (program: String, file: String, url: URL)?, minutes = 5, busy = 0, sleeper: Task<Void, Never>?
    let patience: Double, unit: Double
    /// patience is how many seconds a model may take to load. unit is the length of a minute, shorter in tests.
    public init(allowed: Bool = true, patience: Double = 180, unit: Double = 60) { self.allowed = allowed; self.patience = patience; self.unit = unit }
    public func allow(_ on: Bool) { allowed = on; if !on { stop() } }
    public var isRunning: Bool { process?.isRunning == true }
    public var pid: Int32? { process?.isRunning == true ? process?.processIdentifier : nil }

    static func arguments(_ program: String, _ file: String, _ port: Int) -> [String] { ["--model", file, "--host", "127.0.0.1", "--port", "\(port)"] }
    /// The address of the model, once it answers.
    func open(program: String, file: String, minutes: Int) async throws -> URL {
        guard allowed else { throw WebProblem("Models are turned off on this Mac") }; self.minutes = minutes; busy += 1; sleeper?.cancel()
        do {
            if let n = now, n.program == program, n.file == file, process?.isRunning == true { try await answers(n.url); return n.url }
            stop(); let port = try Self.freePort(), u = URL(string: "http://127.0.0.1:\(port)")!, p = Process(), hold = Pipe()
            // The runner ends with this app, even if the app crashes: the shell sees that the other end of its input is gone.
            p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", "exec 3<&0; \"$@\" </dev/null 3<&- & p=$!; (cat <&3 >/dev/null; kill $p 2>/dev/null) & w=$!; wait $p; kill $w 2>/dev/null", "scintora-model", program] + Self.arguments(program, file, port)
            var e = ProcessInfo.processInfo.environment.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "PATH"].contains($0.key) }; e["HF_HUB_OFFLINE"] = "1"; e["PATH"] = ((program as NSString).deletingLastPathComponent) + ":" + (e["PATH"] ?? "/usr/bin:/bin"); p.environment = e
            p.standardInput = hold; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; do { try p.run() } catch { throw WebProblem("\((program as NSString).lastPathComponent) could not start") }
            process = p; line = hold; now = (program, file, u); try await answers(u); return u
        } catch { busy -= 1; if !(error is CancellationError) || busy == 0 { stop() }; throw error }
    }
    private func answers(_ u: URL) async throws {
        let end = Date.now.addingTimeInterval(patience)
        while Date.now < end { try Task.checkCancellation(); guard process?.isRunning == true else { throw WebProblem("The model stopped while it was loading") }; if (try? await Web.shared.get(u.appending(path: "health"), seconds: 2)) != nil { return }; try await Task.sleep(for: .milliseconds(150)) }
        throw WebProblem("The model took too long to load")
    }
    /// Called after every answer. The model is put away when nothing is asked for the time the person chose.
    func rest() { busy = max(0, busy - 1); guard busy == 0 else { return }; sleeper?.cancel(); let s = Double(minutes) * unit; sleeper = Task { try? await Task.sleep(for: .seconds(s)); if !Task.isCancelled { self.sleep() } } }
    private func sleep() { if busy == 0 { stop() } }
    public func stop() { sleeper?.cancel(); try? line?.fileHandleForWriting.close(); line = nil; process = nil; now = nil }

    static func freePort() throws -> Int {
        let s = socket(AF_INET, SOCK_STREAM, 0); guard s >= 0 else { throw WebProblem("No port is free") }; defer { Darwin.close(s) }
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1"); var n = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, n) == 0 && getsockname(s, $0, &n) == 0 } }; guard ok else { throw WebProblem("No port is free") }; return Int(UInt16(bigEndian: a.sin_port))
    }
}
