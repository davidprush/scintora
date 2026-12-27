// Looks for models. It reads folders and asks servers that are running for their lists. It starts no program, loads no model and downloads nothing.
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

public struct Discovery: Sendable {
    public struct Choices: Sendable, Equatable {
        /// Nothing at all is looked for.
        public var off = false
        /// Addresses other than the usual ones, by runner.
        public var addresses: [String: String] = [:]
        public var keys: [String: String] = [:]
        public var folders: [String] = []
        public init() {}
        public func address(_ r: Runner) -> Address? { (addresses[r.rawValue].flatMap { $0.isEmpty ? nil : $0 } ?? r.usual).flatMap(Address.init) }
    }
    public enum Apple: Equatable, Sendable { case ready, no(String) }
    public typealias Get = @Sendable (URL, String?) async throws -> (body: Data, server: String)

    let home: URL, programs: [String], apps: [URL], get: Get, apple: @Sendable () -> Apple
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, programs: [String]? = nil, apps: [URL]? = nil, get: @escaping Get = { try await Web.shared.get($0, key: $1) }, apple: @escaping @Sendable () -> Apple = Discovery.appleSays) {
        self.home = home; self.programs = programs ?? CommandIndex.folders(home: home); self.apps = apps ?? [URL(fileURLWithPath: "/Applications"), home.appending(path: "Applications")]; self.get = get; self.apple = apple
    }
    /// macOS keeps this state itself. Reading it loads nothing.
    @Sendable public static func appleSays() -> Apple {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .ready
            case .unavailable(let why): switch why { case .deviceNotEligible: return .no("This Mac can't run it"); case .appleIntelligenceNotEnabled: return .no("Apple Intelligence is turned off"); case .modelNotReady: return .no("macOS is still getting it ready"); @unknown default: return .no("Not available now") }
            }
        }
        #endif
        return .no("Needs macOS 26 or later")
    }

    public func look(_ c: Choices) async -> [RunnerReport] {
        guard !c.off else { return Runner.known.map { RunnerReport($0, .off, "Models are turned off on this Mac") } }
        async let o = ollama(c), l = lmStudio(c), j = jan(c), s = shared(c), x = other(c)
        let (llama, server) = await s; var out = [mlx(c, but: server), server, await o, await l, llama, await j, fromApple()]; if let x = await x { out.append(x) }; return out
    }

    // MARK: Programs

    func program(_ names: [String]) -> String? { for n in names { for f in programs where FileManager.default.isExecutableFile(atPath: f + "/" + n) { return f + "/" + n } }; return nil }
    private func isInstalled(_ r: Runner) -> Bool { program(r.programs) != nil || r.app.map { a in apps.contains { FileManager.default.fileExists(atPath: $0.appending(path: a).path) } } ?? false }
    private func report(_ r: Runner, _ m: [FoundModel], _ a: Address?) -> RunnerReport { let i = isInstalled(r); return RunnerReport(r, i ? .installed : m.isEmpty ? .missing : .onDisk, i ? "Installed, not running. " + r.help : m.isEmpty ? "Not found" : "Models found, but not the app that runs them", address: a?.url.absoluteString, models: m) }

    // MARK: Servers

    struct Listed { var name: String, bytes: Int64?, loaded: Bool, owner: String }
    private enum Heard { case list([Listed], server: String), key, nothing }
    /// The usual list of an OpenAI-compatible server. Anything else that happens to listen there is ignored.
    private func ask(_ a: Address?, _ path: String, _ key: String?) async -> Heard {
        guard let a else { return .nothing }
        do {
            let r = try await get(a.url.appending(path: path), key); guard let o = try? JSONSerialization.jsonObject(with: r.body) as? [String: Any], let d = o["data"] as? [[String: Any]] else { return .nothing }
            return .list(d.compactMap { m in guard let n = m["id"] as? String, !n.isEmpty, n.count < 400, !["embeddings", "embedding"].contains(m["type"] as? String ?? "") else { return nil }
                return Listed(name: n, bytes: ((m["meta"] as? [String: Any])?["size"] as? NSNumber)?.int64Value, loaded: m["state"] as? String == "loaded" || ((m["status"] as? [String: Any])?["value"] as? String) == "loaded", owner: m["owned_by"] as? String ?? "") }, server: r.server)
        } catch let e as WebProblem where e.status == 401 || e.status == 403 { return .key } catch { return .nothing }
    }
    private func served(_ r: Runner, _ l: [Listed], _ a: Address) -> RunnerReport { RunnerReport(r, .running, l.isEmpty ? "Running, but it has no model" : a.isHere ? "Running" : "Running on another computer", address: a.url.absoluteString, models: l.map { FoundModel(r, $0.name, bytes: $0.bytes, isLoaded: $0.loaded, way: .openAI(a.url)) }) }

    private func ollama(_ c: Choices) async -> RunnerReport {
        let a = c.address(.ollama)
        if let a, let r = try? await get(a.url.appending(path: "api/tags"), c.keys[Runner.ollama.rawValue]), let o = try? JSONSerialization.jsonObject(with: r.body) as? [String: Any], let m = o["models"] as? [[String: Any]] {
            var loaded = Set<String>(); if !m.isEmpty, let p = try? await get(a.url.appending(path: "api/ps"), c.keys[Runner.ollama.rawValue]), let o = try? JSONSerialization.jsonObject(with: p.body) as? [String: Any] { loaded = Set((o["models"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }) }
            let all = m.compactMap { x -> FoundModel? in guard let n = x["name"] as? String else { return nil }; let f = (x["details"] as? [String: Any])?["family"] as? String ?? ""; return f.contains("bert") ? nil : FoundModel(.ollama, n, bytes: (x["size"] as? NSNumber)?.int64Value, isLoaded: loaded.contains(n), way: .ollama(a.url)) }
            return RunnerReport(.ollama, .running, all.isEmpty ? "Running, but it has no model" : a.isHere ? "Running" : "Running on another computer", address: a.url.absoluteString, models: all)
        }
        // Its folder names every model, also while Ollama is closed.
        let root = home.appending(path: ".ollama/models/manifests"); var m: [FoundModel] = []
        for host in Self.inside(root) { for org in Self.inside(host) { for name in Self.inside(org) { for tag in Self.inside(name, files: true) {
            let o = (try? Data(contentsOf: tag)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }, n = (org.lastPathComponent == "library" ? "" : org.lastPathComponent + "/") + name.lastPathComponent + ":" + tag.lastPathComponent
            m.append(FoundModel(.ollama, (host.lastPathComponent == "registry.ollama.ai" ? "" : host.lastPathComponent + "/") + n, bytes: (o?["layers"] as? [[String: Any]])?.reduce(0) { $0 + (($1["size"] as? NSNumber)?.int64Value ?? 0) }, way: .closed("Ollama is not running. Open it first."))) } } } }
        return report(.ollama, m, a)
    }
    private func lmStudio(_ c: Choices) async -> RunnerReport {
        let a = c.address(.lmStudio), k = c.keys[Runner.lmStudio.rawValue]; var h = await ask(a, "api/v0/models", k); if case .nothing = h { h = await ask(a, "v1/models", k) }
        if case .list(let l, _) = h, let a { return served(.lmStudio, l, a) }; if case .key = h { return RunnerReport(.lmStudio, .needsKey, "Running. It wants a key", address: a?.url.absoluteString) }
        var m: [FoundModel] = []; for root in [".lmstudio/models", ".cache/lm-studio/models"].map({ home.appending(path: $0) }) { for who in Self.inside(root) { for f in Self.inside(who) { let b = Self.weight(f); if b > 0 { m.append(FoundModel(.lmStudio, who.lastPathComponent + "/" + f.lastPathComponent, bytes: b, way: .closed("LM Studio's server is not running. Start it in LM Studio › Developer."))) } } } }
        return report(.lmStudio, m, a)
    }
    private func jan(_ c: Choices) async -> RunnerReport {
        let a = c.address(.jan), h = await ask(a, "v1/models", c.keys[Runner.jan.rawValue]); if case .list(let l, _) = h, let a { return served(.jan, l, a) }; if case .key = h { return RunnerReport(.jan, .needsKey, "Running. It wants the key from its settings", address: a?.url.absoluteString) }
        let own = home.appending(path: "Library/Application Support/Jan"), moved = (try? Data(contentsOf: own.appending(path: "settings.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["data_folder"] as? String
        var m: [FoundModel] = [], seen = Set<String>()
        for data in [moved.map { URL(fileURLWithPath: $0, isDirectory: true) }, own.appending(path: "data"), home.appending(path: "jan")].compactMap({ $0 }) { for root in ["llamacpp/models", "mlx/models", "models"].map({ data.appending(path: $0) }) {
            func dig(_ f: URL, _ name: String, _ deep: Int) { let b = Self.weight(f); if b > 0 || FileManager.default.fileExists(atPath: f.appending(path: "model.yml").path) { if seen.insert(name).inserted { m.append(FoundModel(.jan, name, bytes: b > 0 ? b : nil, way: .closed("Jan's server is not running. Start it in Jan › Settings › Local API Server."))) } } else if deep < 3 { for x in Self.inside(f) { dig(x, name + "/" + x.lastPathComponent, deep + 1) } } }
            for f in Self.inside(root) { dig(f, f.lastPathComponent, 0) } } }
        return report(.jan, m, a)
    }
    /// llama-server and mlx_lm.server use the same address. llama-server says its name in the list, and mlx_lm answers as a Python server.
    private func shared(_ c: Choices) async -> (llama: RunnerReport, mlx: RunnerReport) {
        let la = c.address(.llama), ma = c.address(.mlxServer), lh = await ask(la, "v1/models", c.keys[Runner.llama.rawValue]), mh = la == ma && c.keys[Runner.mlxServer.rawValue] == c.keys[Runner.llama.rawValue] ? lh : await ask(ma, "v1/models", c.keys[Runner.mlxServer.rawValue])
        func isLlama(_ l: [Listed], _ s: String) -> Bool { l.contains { $0.owner == "llamacpp" } || s.lowercased().contains("llama") }
        func isPython(_ s: String) -> Bool { s.contains("BaseHTTP") || s.contains("Python") }
        var llama = report(.llama, ggufs(c), la), mlx: RunnerReport = report(.mlxServer, [], ma)
        if case .list(let l, let s) = lh, let la, isLlama(l, s) || la != ma && !isPython(s) { llama = served(.llama, l, la) } else if case .key = lh { llama = RunnerReport(.llama, .needsKey, "A server is running there. It wants a key", address: la?.url.absoluteString, models: llama.models) }
        if case .list(let l, let s) = mh, let ma, !isLlama(l, s), isPython(s) || la != ma { mlx = served(.mlxServer, l, ma) } else if case .key = mh, la != ma { mlx = RunnerReport(.mlxServer, .needsKey, "Running. It wants a key", address: ma?.url.absoluteString) }
        return (llama, mlx)
    }
    private func other(_ c: Choices) async -> RunnerReport? {
        guard let t = c.addresses[Runner.other.rawValue], !t.isEmpty else { return nil }; guard let a = Address(t) else { return RunnerReport(.other, .unavailable, "That is not an address", address: t) }
        switch await ask(a, "v1/models", c.keys[Runner.other.rawValue]) { case .list(let l, _): return served(.other, l, a); case .key: return RunnerReport(.other, .needsKey, "Running. It wants a key", address: a.url.absoluteString); case .nothing: return RunnerReport(.other, .unavailable, "No list of models there", address: a.url.absoluteString) }
    }
    private func fromApple() -> RunnerReport { switch apple() { case .ready: RunnerReport(.apple, .ready, "Ready", models: [FoundModel(.apple, "Apple Intelligence", way: .apple)]); case .no(let w): RunnerReport(.apple, .unavailable, w) } }

    // MARK: Files

    private func mlx(_ c: Choices, but server: RunnerReport) -> RunnerReport {
        let run = program(["mlx_lm.server"]); var m: [FoundModel] = [], seen = Set(server.state == .running ? server.models.map(\.name) : [])
        func add(_ f: URL, _ name: String) { guard Self.isMLX(f), seen.insert(name).inserted else { return }; m.append(FoundModel(.mlx, name, bytes: Self.weight(f), way: run.map { .start(program: $0, file: f.path) } ?? .closed("mlx-lm is not installed. brew install mlx-lm"))) }
        for r in Self.inside(home.appending(path: ".cache/huggingface/hub")) where r.lastPathComponent.hasPrefix("models--") {
            let main = (try? String(contentsOf: r.appending(path: "refs/main"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines), all = Self.inside(r.appending(path: "snapshots")); if let f = all.first(where: { $0.lastPathComponent == main }) ?? all.first { add(f, r.lastPathComponent.dropFirst(8).replacingOccurrences(of: "--", with: "/")) }
        }
        for p in c.folders { let f = URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true); if FileManager.default.fileExists(atPath: f.appending(path: "config.json").path) { add(f, f.lastPathComponent) } else { for x in Self.inside(f) { if FileManager.default.fileExists(atPath: x.appending(path: "config.json").path) { add(x, x.lastPathComponent) } else { for y in Self.inside(x) { add(y, x.lastPathComponent + "/" + y.lastPathComponent) } } } } }
        if m.isEmpty { return RunnerReport(.mlx, isInstalled(.mlx) ? .installed : .missing, isInstalled(.mlx) ? "mlx-lm is installed. No model was found" : "Not found") }
        return RunnerReport(.mlx, run == nil ? .onDisk : .ready, run == nil ? "Models found. brew install mlx-lm to run them" : "Starts when you ask something", models: m)
    }
    private func ggufs(_ c: Choices) -> [FoundModel] {
        let run = program(["llama-server"]); var m: [FoundModel] = [], seen = Set<String>()
        func add(_ f: URL) { guard f.pathExtension.lowercased() == "gguf" else { return }; let n = f.lastPathComponent; if n.contains("mmproj") || n.range(of: #"-0*([2-9]|[1-9]\d+)-of-\d+"#, options: .regularExpression) != nil { return }; guard seen.insert(n).inserted else { return }
            m.append(FoundModel(.llama, n, bytes: Self.size(f), way: run.map { .start(program: $0, file: f.path) } ?? .closed("llama-server is not installed. brew install llama.cpp"))) }
        for root in [home.appending(path: "Library/Caches/llama.cpp"), home.appending(path: "models")] + c.folders.map({ URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }) { for f in Self.inside(root, files: true) { add(f) }; for d in Self.inside(root) { for f in Self.inside(d, files: true) { add(f) } } }
        for r in Self.inside(home.appending(path: ".cache/huggingface/hub")) where r.lastPathComponent.lowercased().contains("gguf") { for s in Self.inside(r.appending(path: "snapshots")) { for f in Self.inside(s, files: true) { add(f) } } }
        return m
    }
    /// Folders, or with files the things that are not folders, by name.
    static func inside(_ u: URL, files: Bool = false) -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []).filter { f in var b: ObjCBool = false; return FileManager.default.fileExists(atPath: f.path, isDirectory: &b) && b.boolValue != files }.sorted { $0.lastPathComponent < $1.lastPathComponent }.prefix(2000).map { $0 } }
    static func size(_ f: URL) -> Int64 { Int64((try? f.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    static func weight(_ f: URL) -> Int64 { inside(f, files: true).filter { ["safetensors", "gguf"].contains($0.pathExtension.lowercased()) }.reduce(0) { $0 + size($1) } }
    /// A model for text that mlx-lm can read, told from its config.json. The weights are not opened.
    static func isMLX(_ f: URL) -> Bool {
        guard let d = try? Data(contentsOf: f.appending(path: "config.json")), d.count < 4 << 20, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], weight(f) > 0 else { return false }
        if o["quantization"] != nil { return true }; return (o["architectures"] as? [String] ?? []).contains { $0.hasSuffix("ForCausalLM") || $0.hasSuffix("ForConditionalGeneration") } && f.path.lowercased().contains("mlx")
    }
}
