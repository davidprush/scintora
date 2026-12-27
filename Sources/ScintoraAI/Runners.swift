// The programs that can run a model on this Mac, and what is known about each.
import Foundation

public enum Runner: String, Codable, CaseIterable, Sendable, Identifiable {
    case mlx, mlxServer = "mlx-server", ollama, lmStudio = "lm-studio", llama = "llama.cpp", jan, apple, other
    public var id: String { rawValue }
    /// The seven that are looked for. The eighth is an address the person types in.
    public static let known: [Runner] = [.mlx, .mlxServer, .ollama, .lmStudio, .llama, .jan, .apple]
    public var title: String { switch self { case .mlx: "MLX models"; case .mlxServer: "mlx_lm.server"; case .ollama: "Ollama"; case .lmStudio: "LM Studio"; case .llama: "llama.cpp"; case .jan: "Jan"; case .apple: "Apple on-device"; case .other: "Other server" } }
    /// Nil when it has no address.
    public var usual: String? { switch self { case .mlxServer, .llama: "http://127.0.0.1:8080"; case .ollama: "http://127.0.0.1:11434"; case .lmStudio: "http://127.0.0.1:1234"; case .jan: "http://127.0.0.1:1337"; default: nil } }
    public var how: String { switch self { case .mlx: "Hugging Face cache and folders you add"; case .mlxServer: "Its list of models"; case .ollama: "Its list of models, then its folder"; case .lmStudio: "Its list of models, then its folder"; case .llama: "llama-server's list, then GGUF files"; case .jan: "Its list of models, then its folder"; case .apple: "macOS says whether it is ready"; case .other: "Any OpenAI-compatible address" } }
    public var help: String { switch self { case .mlx: "Models in MLX form are run by mlx-lm."; case .mlxServer: "brew install mlx-lm, then mlx_lm.server"; case .ollama: "Open Ollama to use its models."; case .lmStudio: "Start the server in LM Studio › Developer."; case .llama: "brew install llama.cpp"; case .jan: "Start it in Jan › Settings › Local API Server."; case .apple: "Turn on Apple Intelligence in System Settings."; case .other: "" } }
    var programs: [String] { switch self { case .mlx: ["mlx_lm", "mlx_lm.generate", "mlx_lm.server"]; case .mlxServer: ["mlx_lm.server"]; case .ollama: ["ollama"]; case .lmStudio: ["lms"]; case .llama: ["llama-server", "llama-cli"]; case .jan: ["jan"]; default: [] } }
    var app: String? { switch self { case .ollama: "Ollama.app"; case .lmStudio: "LM Studio.app"; case .jan: "Jan.app"; default: nil } }
}
/// How a model is reached when it is asked something. Finding a model never does any of this.
public enum Way: Equatable, Sendable { case openAI(URL), ollama(URL), start(program: String, file: String), apple, closed(String) }

public struct FoundModel: Equatable, Sendable, Identifiable {
    public var runner: Runner, name: String, bytes: Int64?, isLoaded: Bool, way: Way
    public var id: String { runner.rawValue + "|" + name }
    public init(_ runner: Runner, _ name: String, bytes: Int64? = nil, isLoaded: Bool = false, way: Way) { self.runner = runner; self.name = name; self.bytes = bytes; self.isLoaded = isLoaded; self.way = way }
    /// A path is too long for a list.
    public var title: String { name.hasPrefix("/") ? (name as NSString).lastPathComponent : name }
    public var size: String? { bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } }
    public var isUsable: Bool { if case .closed = way { false } else { true } }
}
public struct RunnerReport: Equatable, Sendable, Identifiable {
    public enum State: String, Sendable { case running, ready, installed, onDisk, needsKey, unavailable, missing, off }
    public var runner: Runner, state: State, note: String, address: String?, models: [FoundModel]
    public var id: String { runner.rawValue }
    public init(_ runner: Runner, _ state: State, _ note: String = "", address: String? = nil, models: [FoundModel] = []) { self.runner = runner; self.state = state; self.note = note; self.address = address; self.models = models }
    /// Whether what is typed stays on this Mac.
    public var isHere: Bool { address.flatMap(Address.init)?.isHere ?? true }
}

/// An address as a person types it: a port, a host with a port, or a whole address.
public struct Address: Equatable, Sendable {
    public let url: URL
    public init?(_ typed: String) {
        var s = typed.trimmingCharacters(in: .whitespacesAndNewlines); guard !s.isEmpty else { return nil }
        if s.allSatisfy(\.isNumber) { s = "127.0.0.1:" + s }; if !s.contains("://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }; if s.hasSuffix("/v1") { s.removeLast(3) }; while s.hasSuffix("/") { s.removeLast() }
        guard let c = URLComponents(string: s), ["http", "https"].contains(c.scheme?.lowercased()), let h = c.host, !h.isEmpty, c.user == nil, c.password == nil, c.query == nil, c.fragment == nil, c.port.map({ (1...65535).contains($0) }) ?? true, let u = c.url else { return nil }; url = u
    }
    public var isHere: Bool { let h = (url.host() ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased(), p = h.split(separator: "."); return h == "localhost" || h == "::1" || p.count == 4 && p[0] == "127" && p.allSatisfy { UInt8($0) != nil } }
}
