// Parses and builds scintora:// URLs for companion apps and links.
// No URL can ever run a command automatically; "draft" only places text in the prompt bar.
import Foundation

public struct BridgeError: Error, CustomStringConvertible, LocalizedError, Equatable, Sendable {
    public let description: String
    public var errorDescription: String? { description }
    public init(_ message: String) { description = message }
}

public enum BridgeAction: Equatable, Sendable {
    case open(session: String?)
    case new(folder: String?, profile: String?, mac: String?)
    case draft(command: String, session: String?, app: String?)
    case settings(section: String?)
}

public enum BridgeURL {
    public static let scheme = "scintora"
    public static let maxCommandBytes = 64 * 1024

    /// Cleans a drafted command so a URL or IPC message can never smuggle a Return/Enter keystroke.
    public static func sanitizeDraft(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        while s.hasSuffix("\n") { s.removeLast() }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func parse(_ url: URL) throws -> BridgeAction {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              comps.scheme?.lowercased() == scheme else {
            throw BridgeError("URL must use the scintora:// scheme.")
        }
        let host = (comps.host ?? "").lowercased()
        let pathHead = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let verb = host.isEmpty ? pathHead : host
        func q(_ names: String...) -> String? {
            for n in names {
                if let v = comps.queryItems?.first(where: { $0.name.lowercased() == n })?.value {
                    let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { return t }
                }
            }
            return nil
        }

        switch verb {
        case "", "open":
            return .open(session: q("session", "id", "name"))
        case "new":
            return .new(folder: q("folder", "cwd", "dir"), profile: q("profile"), mac: q("mac", "host"))
        case "draft":
            guard let raw = comps.queryItems?.first(where: { $0.name.lowercased() == "command" || $0.name.lowercased() == "cmd" || $0.name.lowercased() == "text" })?.value else {
                throw BridgeError("draft requires a command parameter.")
            }
            let cmd = sanitizeDraft(raw)
            guard !cmd.isEmpty else { throw BridgeError("draft command cannot be empty.") }
            guard cmd.utf8.count <= maxCommandBytes else { throw BridgeError("draft command is too large.") }
            return .draft(command: cmd, session: q("session", "id", "name"), app: q("app", "from", "source"))
        case "settings":
            return .settings(section: q("section", "tab", "page"))
        case "run", "exec", "execute", "send", "type":
            throw BridgeError("Scintora never runs commands from links or other apps. Use scintora://draft to place a command in the prompt bar.")
        default:
            throw BridgeError("Unknown scintora:// action \"\(verb)\". Supported actions: open, new, draft, settings.")
        }
    }

    public static func url(for action: BridgeAction) -> URL {
        var c = URLComponents()
        c.scheme = scheme
        var items: [URLQueryItem] = []
        switch action {
        case .open(let session):
            c.host = "open"
            if let session, !session.isEmpty { items.append(.init(name: "session", value: session)) }
        case .new(let folder, let profile, let mac):
            c.host = "new"
            if let folder, !folder.isEmpty { items.append(.init(name: "folder", value: folder)) }
            if let profile, !profile.isEmpty { items.append(.init(name: "profile", value: profile)) }
            if let mac, !mac.isEmpty { items.append(.init(name: "mac", value: mac)) }
        case .draft(let command, let session, let app):
            c.host = "draft"
            items.append(.init(name: "command", value: sanitizeDraft(command)))
            if let session, !session.isEmpty { items.append(.init(name: "session", value: session)) }
            if let app, !app.isEmpty { items.append(.init(name: "app", value: app)) }
        case .settings(let section):
            c.host = "settings"
            if let section, !section.isEmpty { items.append(.init(name: "section", value: section)) }
        }
        if !items.isEmpty { c.queryItems = items }
        return c.url!
    }
}
