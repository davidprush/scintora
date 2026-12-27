// One adapter for each way of talking to a model. All of them give the answer piece by piece.
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

public protocol Adapter: Sendable { func pieces(_ q: Question) -> AsyncThrowingStream<String, any Error> }

/// LM Studio, llama-server, Jan, mlx_lm.server and every other server that speaks as OpenAI's does.
public struct OpenAIAdapter: Adapter {
    let url: URL, model: String, key: String?, rest: Int?, web: Web
    /// rest is after how many idle seconds LM Studio puts the model away.
    public init(url: URL, model: String, key: String? = nil, rest: Int? = nil, web: Web = .shared) { self.url = url; self.model = model; self.key = key; self.rest = rest; self.web = web }
    func body(_ q: Question) -> Data {
        var o: [String: Any] = ["model": model, "stream": true, "temperature": 0, "max_tokens": 1200, "messages": [["role": "system", "content": q.rules], ["role": "user", "content": q.request]]]; if let rest { o["ttl"] = rest }
        return try! JSONSerialization.data(withJSONObject: o, options: .sortedKeys)
    }
    public func pieces(_ q: Question) -> AsyncThrowingStream<String, any Error> {
        let lines = web.lines(url.appending(path: "v1/chat/completions"), body: body(q), key: key)
        return stream { out in for try await l in lines { guard l.hasPrefix("data:") else { if l.hasPrefix("{") { try Self.fail(l); if let t = Self.text(l, "message") { out.yield(t) } }; continue }; let d = l.dropFirst(5).trimmingCharacters(in: .whitespaces); if d == "[DONE]" { return }; try Self.fail(d); if let t = Self.text(d, "delta") { out.yield(t) } } }
    }
    private static func object(_ s: String) -> [String: Any]? { try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] }
    private static func fail(_ s: String) throws { if let e = object(s)?["error"], !(e is NSNull) { throw WebProblem(((e as? [String: Any])?["message"] as? String ?? e as? String ?? "The model gave an error").prefix(200).description) } }
    private static func text(_ s: String, _ k: String) -> String? { (((object(s)?["choices"] as? [[String: Any]])?.first?[k]) as? [String: Any])?["content"] as? String }
}
public struct OllamaAdapter: Adapter {
    let url: URL, model: String, minutes: Int, key: String?, web: Web
    public init(url: URL, model: String, minutes: Int = 5, key: String? = nil, web: Web = .shared) { self.url = url; self.model = model; self.minutes = minutes; self.key = key; self.web = web }
    func body(_ q: Question) -> Data {
        let form: [String: Any] = ["type": "object", "properties": ["command": ["type": "string"], "why": ["type": "string"], "changes": ["type": "string"]], "required": ["command", "why", "changes"]]
        return try! JSONSerialization.data(withJSONObject: ["model": model, "stream": true, "keep_alive": "\(minutes)m", "format": form, "options": ["temperature": 0, "num_predict": 1200], "messages": [["role": "system", "content": q.rules], ["role": "user", "content": q.request]]] as [String: Any], options: .sortedKeys)
    }
    public func pieces(_ q: Question) -> AsyncThrowingStream<String, any Error> {
        let lines = web.lines(url.appending(path: "api/chat"), body: body(q), key: key)
        return stream { out in for try await l in lines { guard let o = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any] else { continue }; if let e = o["error"] as? String { throw WebProblem(String(e.prefix(200))) }; if let t = (o["message"] as? [String: Any])?["content"] as? String, !t.isEmpty { out.yield(t) }; if o["done"] as? Bool == true { return } } }
    }
}
/// A model in a file. A helper process runs it, so a model that fails can't touch a session.
public struct FileAdapter: Adapter {
    let host: ModelHost, program: String, file: String, minutes: Int
    public init(host: ModelHost, program: String, file: String, minutes: Int = 5) { self.host = host; self.program = program; self.file = file; self.minutes = minutes }
    public func pieces(_ q: Question) -> AsyncThrowingStream<String, any Error> {
        stream { out in
            let u = try await host.open(program: program, file: file, minutes: minutes)
            do { for try await t in OpenAIAdapter(url: u, model: program.hasSuffix("mlx_lm.server") ? "default_model" : file).pieces(q) { out.yield(t) } } catch { await host.rest(); throw error }; await host.rest()
        }
    }
}
/// Apple's own model. macOS holds and loads it.
public struct AppleAdapter: Adapter {
    public init() {}
    public func pieces(_ q: Question) -> AsyncThrowingStream<String, any Error> {
        stream { out in
            #if canImport(FoundationModels)
            if #available(macOS 26, *) {
                guard case .ready = Discovery.appleSays() else { throw WebProblem("Apple's model is not available now") }
                let s = LanguageModelSession(instructions: q.rules); var sent = 0
                for try await p in s.streamResponse(to: q.request) { let t = p.content; guard t.count > sent else { continue }; out.yield(String(t.dropFirst(sent))); sent = t.count }
                return
            }
            #endif
            throw WebProblem("Apple's model needs macOS 26 or later")
        }
    }
}
private func stream(_ f: @escaping @Sendable (AsyncThrowingStream<String, any Error>.Continuation) async throws -> Void) -> AsyncThrowingStream<String, any Error> {
    AsyncThrowingStream { out in let t = Task { do { try await f(out); try Task.checkCancellation(); out.finish() } catch { out.finish(throwing: error) } }; out.onTermination = { _ in t.cancel() } }
}
public enum Ask {
    public static func adapter(for m: FoundModel, key: String? = nil, minutes: Int, host: ModelHost) throws -> any Adapter {
        switch m.way {
        case .openAI(let u): OpenAIAdapter(url: u, model: m.name, key: key, rest: m.runner == .lmStudio ? minutes * 60 : nil)
        case .ollama(let u): OllamaAdapter(url: u, model: m.name, minutes: minutes, key: key)
        case .start(let p, let f): FileAdapter(host: host, program: p, file: f, minutes: minutes)
        case .apple: AppleAdapter()
        case .closed(let why): throw WebProblem(why)
        }
    }
    /// The whole answer. so_far gets the command while it is still being written.
    public static func run(_ q: Question, with a: any Adapter, soFar: @Sendable (String) async -> Void = { _ in }) async throws -> Answer {
        var all = "", shown = ""; for try await p in a.pieces(q) { all += p; guard all.utf8.count < 200_000 else { throw WebProblem("The answer is too long") }; if let c = Answer.partial(all), c != shown { shown = c; await soFar(c) } }
        try Task.checkCancellation(); guard let r = Answer.read(all) else { throw WebProblem(all.isEmpty ? "The model gave no answer" : "The model's answer held no command") }; guard !r.command.isEmpty else { throw WebProblem(r.why.isEmpty ? "The model knows no command for that" : r.why) }; return r
    }
}
