// Versioned v1 Suite Bridge JSON contract (bridge/v1).
// Exposes read-only session metadata (never terminal scrollback or private sessions)
// and safe focus/new/draft/settings requests. Never auto-executes commands.
import Foundation
import ScintoraCore

public enum BridgeContract {
    public static let version = 1
    public static let name = "bridge/v1"
    public static let socketName = "bridge-v1.sock"
}

public struct BridgeSession: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var state: String
    public var program: String
    public var folder: String
    public var title: String
    public var mac: String?
    public init(id: String, name: String, state: String, program: String, folder: String, title: String, mac: String? = nil) {
        self.id = id; self.name = name; self.state = state; self.program = program; self.folder = folder; self.title = title; self.mac = mac
    }
}

public struct BridgeMac: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var connected: Bool
    public var link: String?
    public var latencyMs: Double?
    public init(id: String, name: String, connected: Bool, link: String? = nil, latencyMs: Double? = nil) {
        self.id = id; self.name = name; self.connected = connected; self.link = link; self.latencyMs = latencyMs
    }
}

public struct BridgeStatus: Codable, Equatable, Sendable {
    public var contract: String
    public var version: String
    public var app: String
    public var bridgeEnabled: Bool
    public var allowsDrafts: Bool
    public var runningCount: Int
    public var sessions: [BridgeSession]
    public var macs: [BridgeMac]
    public init(
        contract: String = BridgeContract.name,
        version: String = ScintoraVersion.number,
        app: String = "Scintora",
        bridgeEnabled: Bool = true,
        allowsDrafts: Bool = true,
        runningCount: Int = 0,
        sessions: [BridgeSession] = [],
        macs: [BridgeMac] = []
    ) {
        self.contract = contract; self.version = version; self.app = app
        self.bridgeEnabled = bridgeEnabled; self.allowsDrafts = allowsDrafts
        self.runningCount = runningCount; self.sessions = sessions; self.macs = macs
    }
}

public struct BridgeRequest: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Equatable, Sendable {
        case status, open, new, draft, settings
    }
    public var version: Int
    public var action: Action
    public var session: String?
    public var folder: String?
    public var profile: String?
    public var mac: String?
    public var command: String?
    public var section: String?
    public var app: String?

    public init(
        version: Int = BridgeContract.version,
        action: Action,
        session: String? = nil,
        folder: String? = nil,
        profile: String? = nil,
        mac: String? = nil,
        command: String? = nil,
        section: String? = nil,
        app: String? = nil
    ) {
        self.version = version; self.action = action; self.session = session
        self.folder = folder; self.profile = profile; self.mac = mac
        self.command = command; self.section = section; self.app = app
    }

    public static func from(_ action: BridgeAction) -> BridgeRequest {
        switch action {
        case .open(let s): return .init(action: .open, session: s)
        case .new(let f, let p, let m): return .init(action: .new, folder: f, profile: p, mac: m)
        case .draft(let c, let s, let a): return .init(action: .draft, session: s, command: c, app: a)
        case .settings(let s): return .init(action: .settings, section: s)
        }
    }

    /// Decodes a raw JSON request, giving an explicit refusal if a caller asks for run/exec/execute.
    public static func decode(_ data: Data) throws -> BridgeRequest {
        if let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let verb = (raw["action"] as? String)?.lowercased(),
           ["run", "exec", "execute", "send", "type"].contains(verb) {
            throw BridgeError("Scintora never runs commands from other apps. Use \"draft\" to place a command in the prompt bar.")
        }
        do {
            return try JSONDecoder().decode(BridgeRequest.self, from: data)
        } catch {
            throw BridgeError("Invalid bridge/v1 request JSON.")
        }
    }

    public func validate(settings: BridgeSettings) throws -> BridgeRequest {
        guard version == BridgeContract.version else {
            throw BridgeError("Unsupported bridge version \(version). Expected \(BridgeContract.version).")
        }
        guard settings.enabled else {
            throw BridgeError("Suite Bridge is turned off in Scintora Settings › Advanced.")
        }
        var copy = self
        if action == .draft {
            guard settings.allowsDrafts else {
                throw BridgeError("Placing commands from other apps is turned off in Scintora Settings › Advanced.")
            }
            let cleaned = BridgeURL.sanitizeDraft(command ?? "")
            guard !cleaned.isEmpty else { throw BridgeError("draft requires a non-empty command.") }
            guard cleaned.utf8.count <= BridgeURL.maxCommandBytes else { throw BridgeError("draft command is too large.") }
            copy.command = cleaned
        }
        return copy
    }
}

public struct BridgeResponse: Codable, Equatable, Sendable {
    public var version: Int
    public var ok: Bool
    public var message: String?
    public var status: BridgeStatus?
    public var sessionID: String?

    public init(version: Int = BridgeContract.version, ok: Bool, message: String? = nil, status: BridgeStatus? = nil, sessionID: String? = nil) {
        self.version = version; self.ok = ok; self.message = message; self.status = status; self.sessionID = sessionID
    }

    public static func success(_ message: String? = nil, status: BridgeStatus? = nil, sessionID: String? = nil) -> BridgeResponse {
        .init(ok: true, message: message, status: status, sessionID: sessionID)
    }

    public static func fail(_ message: String) -> BridgeResponse {
        .init(ok: false, message: message)
    }
}
