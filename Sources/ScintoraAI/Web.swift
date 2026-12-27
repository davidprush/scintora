// The only network code of the app. It talks to the addresses it is given and to no other: no proxy, no cookies, no cache, and it follows no redirect.
import Foundation

public struct WebProblem: Error, Equatable, CustomStringConvertible, LocalizedError { public let description: String, status: Int; public init(_ s: String, status: Int = 0) { description = s; self.status = status }; public var errorDescription: String? { description } }

public final class Web: NSObject, URLSessionTaskDelegate, Sendable {
    public static let shared = Web()
    private var session: URLSession { Self.session }
    private static let session: URLSession = { let c = URLSessionConfiguration.ephemeral; c.connectionProxyDictionary = [:]; c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCache = nil; c.urlCredentialStorage = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData; c.timeoutIntervalForRequest = 180; c.waitsForConnectivity = false; return URLSession(configuration: c) }()

    public func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
    private func request(_ u: URL, key: String?, seconds: Double) -> URLRequest { var r = URLRequest(url: u, timeoutInterval: seconds); r.setValue("application/json", forHTTPHeaderField: "Accept"); if let key, !key.isEmpty { r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }; return r }

    /// Reads a list. It is the only thing that looking for models ever sends.
    public func get(_ u: URL, key: String? = nil, seconds: Double = 1.5) async throws -> (body: Data, server: String) {
        let (d, r) = try await session.data(for: request(u, key: key, seconds: seconds), delegate: self); guard let h = r as? HTTPURLResponse else { throw WebProblem("No answer") }
        guard h.statusCode == 200 else { throw WebProblem(Self.words(h.statusCode, d), status: h.statusCode) }; guard d.count < 8 << 20 else { throw WebProblem("The answer is too long") }; return (d, h.value(forHTTPHeaderField: "Server") ?? "")
    }
    /// Sends a question and gives the answer line by line as it comes.
    public func lines(_ u: URL, body: Data, key: String? = nil, seconds: Double = 180) -> AsyncThrowingStream<String, any Error> {
        var r = request(u, key: key, seconds: seconds); r.httpMethod = "POST"; r.httpBody = body; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); let q = r
        return AsyncThrowingStream { out in
            let t = Task {
                do {
                    let (b, a) = try await self.session.bytes(for: q, delegate: self); guard let h = a as? HTTPURLResponse else { throw WebProblem("No answer") }
                    if h.statusCode != 200 { var d = Data(); for try await x in b { d.append(x); if d.count > 4000 { break } }; throw WebProblem(Self.words(h.statusCode, d), status: h.statusCode) }
                    var n = 0; for try await l in b.lines { n += l.utf8.count; guard n < 2 << 20 else { throw WebProblem("The answer is too long") }; out.yield(l) }; out.finish()
                } catch let e as URLError where e.code != .cancelled { out.finish(throwing: WebProblem(e.code == .timedOut ? "The model took too long to answer" : e.code == .cannotConnectToHost ? "Nothing answers at \(u.host() ?? "")\(u.port.map { ":\($0)" } ?? "")" : e.localizedDescription)) } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in t.cancel() }
        }
    }
    /// What the server itself says is wrong, if it says anything.
    static func words(_ code: Int, _ d: Data) -> String {
        let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], m = (o?["error"] as? [String: Any])?["message"] as? String ?? o?["error"] as? String ?? o?["message"] as? String
        return m.map { String($0.prefix(200)) } ?? (code == 401 || code == 403 ? "The server wants a key" : (300..<400).contains(code) ? "The server sends to another address, which is not followed" : "The server answered with error \(code)")
    }
}
