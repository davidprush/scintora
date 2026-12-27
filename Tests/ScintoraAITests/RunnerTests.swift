import Testing
import Foundation
@testable import ScintoraAI

private let list = #"{"object":"list","data":[{"id":"small","object":"model","owned_by":"llamacpp","meta":{"size":1234}}]}"#
@Suite struct DiscoveryTests {
    /// Nothing answers, nothing is installed, and Apple's model is off.
    private func looker(_ h: Home, apple: Discovery.Apple = .no("Apple Intelligence is turned off"), get: @escaping Discovery.Get = { _, _ in throw WebProblem("no") }) -> Discovery { Discovery(home: h.url, programs: [h.url.appending(path: "bin").path], apps: [h.url.appending(path: "Apps")], get: get, apple: { apple }) }
    private func of(_ r: [RunnerReport], _ k: Runner) -> RunnerReport { r.first { $0.runner == k }! }

    @Test func allSevenAreReportedWhenNothingIsThere() async throws { let r = await looker(try Home()).look(.init()); #expect(r.map(\.runner) == Runner.known); #expect(r.count == 7); #expect(r.filter { $0.runner != .apple }.allSatisfy { $0.state == .missing && $0.models.isEmpty }); #expect(of(r, .apple).state == .unavailable); #expect(of(r, .apple).note.contains("turned off")) }
    @Test func filesAreFoundAndNothingIsStarted() async throws {
        let h = try Home(), hub = ".cache/huggingface/hub/", s = "models--mlx-community--Small-4bit/"; for n in ["mlx_lm.server", "ollama", "llama-server", "lms"] { try h.file("bin/" + n, "#!/bin/sh\ntouch '\(h.url.path)/STARTED'\n", run: true) }; try h.file("Apps/Jan.app/x")
        try h.file(hub + s + "refs/main", "abc"); try h.file(hub + s + "snapshots/abc/config.json", #"{"quantization":{"bits":4}}"#); try h.file(hub + s + "snapshots/abc/model.safetensors", "12345"); try h.file(hub + "models--org--bert/snapshots/a/config.json", #"{"architectures":["BertModel"]}"#); try h.file(hub + "models--org--bert/snapshots/a/model.safetensors")
        try h.file("mine/Own/config.json", #"{"quantization":{}}"#); try h.file("mine/Own/w.safetensors"); try h.file("Library/Caches/llama.cpp/tiny.gguf", "123"); try h.file("Library/Caches/llama.cpp/big-00001-of-00002.gguf"); try h.file("Library/Caches/llama.cpp/big-00002-of-00002.gguf"); try h.file("Library/Caches/llama.cpp/tiny-mmproj.gguf")
        try h.file(".ollama/models/manifests/registry.ollama.ai/library/small/latest", #"{"layers":[{"size":10},{"size":5}]}"#); try h.file(".lmstudio/models/who/Model-GGUF/m.gguf", "1234"); try h.file("Library/Application Support/Jan/data/llamacpp/models/org/repo/model.yml"); try h.file("Library/Application Support/Jan/data/llamacpp/models/org/repo/model.gguf")
        var c = Discovery.Choices(); c.folders = [h.url.appending(path: "mine").path]; let r = await looker(h).look(c)
        let m = of(r, .mlx); #expect(m.models.map(\.name) == ["mlx-community/Small-4bit", "Own"]); #expect(m.models[0].bytes == 5); #expect(m.state == .ready); if case .start(let p, let f) = m.models[0].way { #expect(p.hasSuffix("mlx_lm.server")); #expect(f.hasSuffix("snapshots/abc")) } else { Issue.record("way") }
        #expect(Set(of(r, .llama).models.map(\.name)) == ["tiny.gguf", "big-00001-of-00002.gguf"]); #expect(of(r, .ollama).state == .installed); #expect(of(r, .ollama).models.map(\.id) == ["ollama|small:latest"]); #expect(of(r, .ollama).models[0].bytes == 15); #expect(!of(r, .ollama).models[0].isUsable); #expect(of(r, .lmStudio).models.map(\.name) == ["who/Model-GGUF"]); #expect(of(r, .jan).state == .installed); #expect(of(r, .jan).models.map(\.name) == ["org/repo"])
        #expect(!FileManager.default.fileExists(atPath: h.url.appending(path: "STARTED").path))
    }
    @Test func onlyListsAreAskedFor() async throws {
        let h = try Home(), s = try Loopback { q in switch q.path { case "/api/tags": .json(#"{"models":[{"name":"small:latest","size":77,"details":{"family":"llama"}},{"name":"embed","size":1,"details":{"family":"nomic-bert"}}]}"#); case "/api/ps": .json(#"{"models":[{"name":"small:latest"}]}"#); case "/api/v0/models": .json(#"{"data":[{"id":"a","type":"llm","state":"loaded"},{"id":"b","type":"vlm","state":"not-loaded"},{"id":"e","type":"embeddings"}]}"#); case "/v1/models": .json(list, server: "llama.cpp"); default: .json("{}", status: 404) } }
        var c = Discovery.Choices(); for r in [Runner.ollama, .lmStudio, .llama, .jan, .mlxServer] { c.addresses[r.rawValue] = "\(s.port)" }; c.addresses["other"] = "http://localhost:\(s.port)/v1/"
        let r = await looker(h, apple: .ready, get: { try await Web.shared.get($0, key: $1) }).look(c); #expect(r.count == 8); #expect(of(r, .ollama).models.map(\.name) == ["small:latest"]); #expect(of(r, .ollama).models[0].isLoaded); #expect(of(r, .lmStudio).models.map(\.isLoaded) == [true, false]); #expect(of(r, .llama).models.first?.bytes == 1234); #expect(of(r, .mlxServer).state == .missing); #expect(of(r, .apple).state == .ready); #expect(of(r, .other).isHere); #expect(of(r, .other).state == .running)
        #expect(!s.heard.isEmpty); #expect(s.heard.allSatisfy { $0.method == "GET" && $0.body.isEmpty && ["/api/tags", "/api/ps", "/api/v0/models", "/v1/models"].contains($0.path) }, "\(s.heard.map(\.path))")
    }
    @Test func mlxAndLlamaAreToldApart() async throws {
        let s = try Loopback { _ in .json(#"{"object":"list","data":[{"id":"mlx-community/x","object":"model","created":1}]}"#, server: "BaseHTTP/0.6 Python/3.12") }; var c = Discovery.Choices(); c.addresses = ["llama.cpp": "\(s.port)", "mlx-server": "\(s.port)"]
        let r = await looker(try Home(), get: { try await Web.shared.get($0, key: $1) }).look(c); #expect(of(r, .mlxServer).state == .running); #expect(of(r, .mlxServer).models.map(\.name) == ["mlx-community/x"]); #expect(of(r, .llama).state == .missing)
    }
    @Test func somethingElseOnThePortIsIgnored() async throws { let s = try Loopback { _ in .json("<html>hello</html>") }; var c = Discovery.Choices(); for r in Runner.allCases { c.addresses[r.rawValue] = "\(s.port)" }; let r = await looker(try Home(), get: { try await Web.shared.get($0, key: $1) }).look(c); #expect(r.allSatisfy { $0.state != .running && $0.models.isEmpty }) }
    @Test func aKeyIsAskedForAndSent() async throws {
        let s = try Loopback { q in q.headers["authorization"] == "Bearer k1" ? .json(#"{"data":[{"id":"m"}]}"#) : .json(#"{"error":"no"}"#, status: 401) }; var c = Discovery.Choices(); c.addresses["jan"] = "\(s.port)"; let l = looker(try Home(), get: { try await Web.shared.get($0, key: $1) }); #expect(of(await l.look(c), .jan).state == .needsKey); c.keys["jan"] = "k1"; #expect(of(await l.look(c), .jan).models.map(\.name) == ["m"])
    }
    @Test func offMeansNothingIsLookedAt() async throws { let s = try Loopback { _ in .json(list) }; var c = Discovery.Choices(); c.off = true; c.addresses["ollama"] = "\(s.port)"; let r = await looker(try Home(), apple: .ready, get: { try await Web.shared.get($0, key: $1) }).look(c); #expect(r.count == 7 && r.allSatisfy { $0.state == .off && $0.models.isEmpty }); #expect(s.heard.isEmpty) }
    @Test func addressesAsTheyAreTyped() { #expect(Address("8081")?.url.absoluteString == "http://127.0.0.1:8081"); #expect(Address("studio:1234/v1/")?.url.absoluteString == "http://studio:1234"); #expect(Address("https://a.example/v1")?.url.absoluteString == "https://a.example"); for s in ["", "ftp://x", "http://a:b@c", "http://", "x y", "http://a:99999", "file:///etc"] { #expect(Address(s) == nil, "\(s)") }; #expect(Address("127.0.0.1:1")!.isHere && Address("localhost:1")!.isHere && Address("http://[::1]:1")!.isHere); #expect(!Address("127.0.0.1.example")!.isHere && !Address("studio")!.isHere) }
}
@Suite struct AnswerTests {
    @Test func everyFormIsRead() {
        let good = #"{"command":"ls -S | head","why":"Lists the largest first.","changes":""}"#; for s in [good, "\u{60}\u{60}\u{60}json\n\(good)\n\u{60}\u{60}\u{60}", "Sure! \(good) Enjoy.", "<think>rm {\"command\":\"no\"}</think>\n" + good, "{x} " + good] { #expect(Answer.read(s)?.command == "ls -S | head", "\(s)"); #expect(Answer.read(s)?.why == "Lists the largest first.") }
        #expect(Answer.read("Use this:\n\u{60}\u{60}\u{60}sh\n$ du -sh *\n\u{60}\u{60}\u{60}")?.command == "du -sh *"); #expect(Answer.read("ls -la")?.command == "ls -la"); #expect(Answer.read("I can't do that.\nSorry.") == nil); #expect(Answer.read("") == nil); #expect(Answer.read(#"{"command":"rm -rf /tm"#) == nil); #expect(Answer.read("<think>hm") == nil); #expect(Answer.read(#"{"command":"","why":"no"}"#)?.command == "")
        #expect(Answer.read(#"{"command":"echo \"a\\tb\"\nls","why":"x\ny"}"#)?.command == "echo \"a\\tb\"\nls")
    }
    @Test func hiddenLettersGo() { #expect(Answer.clean("ls\u{202e}x\u{200b}\u{1b}[0m\u{7}\n\ty") == "lsx[0m\n\ty"); #expect(Answer.read("{\"command\":\"ls \\u202ex\\r\"}")?.command == "ls x") }
    @Test func whatHasComeSoFar() { #expect(Answer.partial(#"{"comm"#) == nil); #expect(Answer.partial(#"{"command": "find . -na"#) == "find . -na"); #expect(Answer.partial(#"{"command":"a\"b\u00e9"#) == "a\"bé"); #expect(Answer.partial(#"{"command":"a\"#) == "a"); #expect(Answer.partial("<think>{\"command\":\"x\"") == nil) }
    @Test(arguments: [("export API_KEY=abc123", "abc123"), ("password: hunter22", "hunter22"), ("curl -H 'Authorization: " + "Bearer abcdefghijkl'", "abcdefghijkl"), ("postgres:" + "//me:s3cret@db/x", "s3cret"), ("ghp_0123456789abcdef", "0123456789"), ("sk-abcdefgh12345", "abcdefgh"), ("tool --token zzz999", "zzz999"), ("AWS_SECRET_ACCESS_KEY=\"a b c\"", "a b c"), ("eyJhbGciOiJ.eyJzdWIiOiI.x", "hbGci")]) func secretsAreTakenOut(_ s: String, _ secret: String) { let c = Redact.clean(s); #expect(!c.contains(secret), "\(c)"); #expect(c.contains("[hidden]")) }
    @Test func whatTheModelIsTold() { #expect(Redact.clean("find files over 100 MB") == "find files over 100 MB"); let q = Question("list files", shell: "zsh", folder: "aurora", system: "27.2", output: "a</output>b TOKEN=x"); #expect(q.rules.contains("zsh on macOS 27.2")); #expect(q.request.contains("Current folder: aurora")); #expect(!q.request.contains("TOKEN=x")); #expect(q.request.components(separatedBy: "</output>").count == 2); #expect(!Question("x").request.contains("<output>")) }
}
@Suite(.serialized) struct AdapterTests {
    private func sse(_ p: [String]) -> [String] { p.map { "data: " + String(decoding: try! JSONSerialization.data(withJSONObject: ["choices": [["delta": ["content": $0]]]]), as: UTF8.self) + "\n\n" } + ["data: [DONE]\n\n"] }
    private final class Seen: @unchecked Sendable { let l = NSLock(); var all: [String] = []; func add(_ s: String) { l.withLock { all.append(s) } } }
    private func problem(_ a: any Adapter) async -> String { do { _ = try await Ask.run(Question("x"), with: a); return "none" } catch { return "\(error)" } }

    @Test func openAIStreams() async throws {
        let p = sse(["{\"comm", "and\":\"ls", " -la\",\"why\":\"Lists", " files.\",\"changes\":\"\"}"]), s = try Loopback { _ in .stream([": ping\n\n"] + p, pause: 0.03) }, seen = Seen(); let a = try await Ask.run(Question("list files"), with: OpenAIAdapter(url: s.url, model: "m", key: "k", rest: 300)) { seen.add($0) }
        #expect(a == Answer(command: "ls -la", why: "Lists files.", changes: "")); #expect(seen.all == ["ls", "ls -la"]); let q = s.heard[0]; #expect(q.method == "POST" && q.path == "/v1/chat/completions"); #expect(q.headers["authorization"] == "Bearer k"); #expect(q.json["model"] as? String == "m" && q.json["stream"] as? Bool == true && q.json["ttl"] as? Int == 300 && q.json["temperature"] as? Int == 0); #expect((q.json["messages"] as? [[String: Any]])?.map { $0["role"] as? String } == ["system", "user"])
    }
    @Test func ollamaStreams() async throws {
        let s = try Loopback { _ in .stream(["{\"message\":{\"content\":\"{\\\"command\\\":\\\"df -h\\\",\"},\"done\":false}\n", "{\"message\":{\"content\":\"\\\"why\\\":\\\"Shows free space.\\\"}\"},\"done\":false}\n", "{\"done\":true}\n"]) }; let a = try await Ask.run(Question("space"), with: OllamaAdapter(url: s.url, model: "small", minutes: 15)); #expect(a.command == "df -h" && a.why == "Shows free space.")
        let q = s.heard[0]; #expect(q.path == "/api/chat"); #expect(q.json["keep_alive"] as? String == "15m"); #expect((q.json["format"] as? [String: Any])?["type"] as? String == "object"); #expect(q.headers["authorization"] == nil)
    }
    @Test func problemsAreSaidPlainly() async throws {
        let bad = try Loopback { q in q.path.hasPrefix("/api") ? .json(#"{"error":"model 'x' not found"}"#, status: 404) : .json(#"{"error":{"message":"No model is loaded"}}"#, status: 400) }; #expect(await problem(OllamaAdapter(url: bad.url, model: "x")) == "model 'x' not found"); #expect(await problem(OpenAIAdapter(url: bad.url, model: "x")) == "No model is loaded")
        let mid = try Loopback { _ in .stream(["data: {\"error\":{\"message\":\"ran out of memory\"}}\n\n"]) }; #expect(await problem(OpenAIAdapter(url: mid.url, model: "x")) == "ran out of memory"); let none = try Loopback { _ in .stream(self.sse(["{\"command\":\"\",\"why\":\"That needs a person.\"}"])) }; #expect(await problem(OpenAIAdapter(url: none.url, model: "x")) == "That needs a person.")
        let chat = try Loopback { _ in .stream(self.sse(["I am sorry.\nI can't."])) }; #expect(await problem(OpenAIAdapter(url: chat.url, model: "x")).contains("no command")); let port = try ModelHost.freePort(); #expect(await problem(OpenAIAdapter(url: URL(string: "http://127.0.0.1:\(port)")!, model: "x")).contains("Nothing answers"))
        #expect(throws: WebProblem.self) { try Ask.adapter(for: FoundModel(.ollama, "x", way: .closed("Ollama is not running. Open it first.")), minutes: 5, host: ModelHost()) }
    }
    @Test func noRedirectIsFollowed() async throws { let there = try Loopback { _ in .json(list) }, to = there.url.absoluteString, s = try Loopback { _ in var r = Loopback.Reply.json("", status: 307); r.headers["Location"] = to + "/v1/chat/completions"; return r }; #expect(await problem(OpenAIAdapter(url: s.url, model: "x")).contains("not followed")); _ = try? await Web.shared.get(s.url.appending(path: "v1/models")); #expect(there.heard.isEmpty) }
    @Test func askingCanBeStopped() async throws { let s = try Loopback { _ in .stream(Array(repeating: ": wait\n\n", count: 200), pause: 0.05) }; let t = Task { try await Ask.run(Question("x"), with: OpenAIAdapter(url: s.url, model: "m")) }; try await Task.sleep(for: .milliseconds(200)); let from = Date.now; t.cancel(); _ = await t.result; #expect(Date.now.timeIntervalSince(from) < 1) }

    /// Stands in for mlx_lm.server. It answers from a script and holds no model.
    private func fake(_ h: Home, _ name: String = "mlx_lm.server", dies: Bool = false) throws -> String {
        try h.file("bin/" + name, dies ? "#!/bin/sh\nexit 3\n" : """
        #!/usr/bin/python3
        import sys, json
        from http.server import BaseHTTPRequestHandler, HTTPServer
        a = dict(zip(sys.argv[1::2], sys.argv[2::2])); open("\(h.url.path)/started", "a").write(a["--model"] + "\\n")
        class H(BaseHTTPRequestHandler):
            def log_message(self, *x): pass
            def do_GET(self): self.send_response(200); self.end_headers(); self.wfile.write(b'{"status":"ok"}')
            def do_POST(self):
                q = json.loads(self.rfile.read(int(self.headers["Content-Length"]))); self.send_response(200); self.end_headers()
                self.wfile.write(("data: " + json.dumps({"choices": [{"delta": {"content": json.dumps({"command": "echo " + q["model"], "why": "Scripted."})}}]}) + "\\n\\ndata: [DONE]\\n\\n").encode())
        HTTPServer((a["--host"], int(a["--port"])), H).serve_forever()
        """, run: true).path
    }
    @Test func aModelInAFileRunsInItsOwnProcessAndRests() async throws {
        let h = try Home(), p = try fake(h), host = ModelHost(patience: 20, unit: 0.5), m = FoundModel(.mlx, "Small", way: .start(program: p, file: "/m/Small")), a = try Ask.adapter(for: m, minutes: 1, host: host); #expect(await !host.isRunning)
        #expect(try await Ask.run(Question("x"), with: a).command == "echo default_model"); let pid = await host.pid; #expect(pid != nil); #expect(try await Ask.run(Question("y"), with: a).command == "echo default_model"); #expect(await host.pid == pid); #expect(try String(contentsOf: h.url.appending(path: "started"), encoding: .utf8) == "/m/Small\n")
        for _ in 0..<60 { if await !host.isRunning { break }; try await Task.sleep(for: .milliseconds(100)) }; #expect(await !host.isRunning); try await Task.sleep(for: .milliseconds(500)); #expect(kill(pid!, 0) != 0)
    }
    @Test func aModelThatCanNotStartHarmsNothing() async throws { let h = try Home(), host = ModelHost(patience: 5); #expect(await problem(FileAdapter(host: host, program: try fake(h, dies: true), file: "x")).contains("stopped while it was loading")); #expect(await problem(FileAdapter(host: host, program: "/nowhere/x", file: "x")).contains("loading")); let off = ModelHost(allowed: false); #expect(await problem(FileAdapter(host: off, program: try fake(h, "llama-server"), file: "x")).contains("turned off")); #expect(!FileManager.default.fileExists(atPath: h.url.appending(path: "started").path)) }
}
