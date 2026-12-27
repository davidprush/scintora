// Connects AppModel to the cross-app v1 Suite Bridge (scintora:// URLs and private local Unix socket).
// Companion apps can list sessions (names and state only, never text), focus or open a session,
// open a Settings section, or place a command in the prompt bar. Nothing ever runs automatically.
import AppKit
import Foundation
import ScintoraBridge
import ScintoraCore
import ScintoraHolder

extension AppModel {
    public var bridgeSocketPath: String {
        places.run.appending(path: BridgeContract.socketName).path
    }

    func syncBridge() {
        guard !still else { return }
        if settings.bridge.enabled {
            guard bridgeServer == nil else { return }
            let box = BridgeBox(self)
            let server = BridgeServer(path: bridgeSocketPath) { req in
                box.handle(req)
            }
            do {
                try server.start()
                bridgeServer = server
            } catch {
                // Non-fatal: the app still works without the bridge socket.
            }
        } else {
            stopBridge()
        }
    }

    public func stopBridge() {
        bridgeServer?.stop()
        bridgeServer = nil
    }

    /// Handles a scintora:// URL opened by macOS or another app.
    @discardableResult
    public func handle(url: URL) -> BridgeResponse {
        guard settings.bridge.enabled else {
            let msg = "Suite Bridge is turned off in Settings › Advanced."
            notice = msg
            return .fail(msg)
        }
        guard settings.bridge.acceptsLinks else {
            let msg = "scintora:// links are turned off in Settings › Advanced."
            notice = msg
            return .fail(msg)
        }
        do {
            let action = try BridgeURL.parse(url)
            return handle(bridgeRequest: .from(action))
        } catch {
            let msg = "\(error)"
            notice = msg
            return .fail(msg)
        }
    }

    /// Handles a validated bridge/v1 request on the main actor. Never executes any command.
    public func handle(bridgeRequest raw: BridgeRequest) -> BridgeResponse {
        let req: BridgeRequest
        do {
            req = try raw.validate(settings: settings.bridge)
        } catch {
            return .fail("\(error)")
        }

        switch req.action {
        case .status:
            return .success(status: bridgeStatus())

        case .open:
            onBringToFront?()
            page = .terminal
            if let target = req.session, !target.isEmpty {
                guard let id = findSession(target) else {
                    return .fail("No session named \"\(target)\" was found.")
                }
                choose(id)
                return .success("Focused session.", sessionID: id)
            }
            return .success("Focused Scintora.", sessionID: book.chosen)

        case .new:
            onBringToFront?()
            page = .terminal
            var groupID: String?
            if let macQuery = req.mac, !macQuery.isEmpty {
                guard let mac = net.macs.first(where: {
                    $0.id.caseInsensitiveCompare(macQuery) == .orderedSame ||
                    $0.name.caseInsensitiveCompare(macQuery) == .orderedSame
                }) else {
                    return .fail("No paired Mac named \"\(macQuery)\" was found.")
                }
                guard mac.presence == .here else {
                    return .fail("\(mac.name) is not connected right now.")
                }
                groupID = mac.id
            }
            new(group: groupID, folderOverride: req.folder, profileOverride: req.profile)
            return .success("Opening new session.", sessionID: book.chosen)

        case .draft:
            onBringToFront?()
            page = .terminal
            let targetID: String
            if let target = req.session, !target.isEmpty {
                guard let found = findSession(target) else {
                    return .fail("No session named \"\(target)\" was found.")
                }
                choose(found)
                targetID = found
            } else if let current = book.chosen {
                targetID = current
            } else {
                return .fail("No open session is available for a command draft.")
            }
            if !settings.ai.promptBar { settings.ai.promptBar = true }
            let p = prompt(for: targetID)
            let cmd = req.command ?? ""
            p.placeFromApp(cmd, app: req.app)
            return .success("Placed command in prompt bar for review. Press Return (or ⌘Return if risky) to run.", sessionID: targetID)

        case .settings:
            onBringToFront?()
            page = .settings
            if let sec = req.section, !sec.isEmpty {
                section = Self.settingsSection(for: sec) ?? section
            }
            return .success("Opened Settings › \(section.rawValue).")
        }
    }

    /// Read-only session & Mac metadata for companion apps. Never exposes private sessions or terminal text.
    public func bridgeStatus() -> BridgeStatus {
        let publicSessions: [BridgeSession] = order.compactMap { id in
            guard let s = status[id], s.info.isPrivate != true else { return nil }
            let mac = SessionBook.parts(id).mac.map { name(of: $0) }
            return BridgeSession(
                id: id,
                name: s.info.name,
                state: { switch s.state { case .running: return "running"; case .ended: return "ended"; case .gone: return "gone" } }(),
                program: s.program,
                folder: s.folder,
                title: s.title,
                mac: mac
            )
        }
        let macs = net.macs.map { m in
            BridgeMac(
                id: m.id,
                name: m.name,
                connected: m.presence == .here,
                link: m.carrying?.kind.title,
                latencyMs: m.carrying?.delay
            )
        }
        return BridgeStatus(
            contract: BridgeContract.name,
            version: ScintoraVersion.number,
            app: "Scintora",
            bridgeEnabled: settings.bridge.enabled,
            allowsDrafts: settings.bridge.allowsDrafts,
            runningCount: publicSessions.filter { $0.state == "running" }.count,
            sessions: publicSessions,
            macs: macs
        )
    }

    private func findSession(_ query: String) -> String? {
        if let s = status[query], s.info.isPrivate != true { return query }
        return order.first { id in
            guard let s = status[id], s.info.isPrivate != true else { return false }
            return s.info.name.caseInsensitiveCompare(query) == .orderedSame
        }
    }

    public static func settingsSection(for raw: String) -> SettingsSection? {
        let k = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = SettingsSection.allCases.first(where: { $0.rawValue.lowercased() == k }) { return exact }
        switch k {
        case "general": return .general
        case "profiles", "profile", "colors", "fonts": return .profiles
        case "window", "splits", "window-splits": return .window
        case "shell", "startup", "shell-startup": return .shell
        case "keyboard", "shortcuts", "keys": return .keyboard
        case "bell", "alerts", "bell-alerts": return .bell
        case "restore", "scrollback", "scrollback-restore": return .restore
        case "ai", "models", "ai-models": return .ai
        case "macs", "network", "macs-network": return .macs
        case "privacy", "security", "security-privacy": return .privacy
        case "advanced", "bridge", "suite-bridge": return .advanced
        default: return nil
        }
    }
}

private final class BridgeBox: @unchecked Sendable {
    @MainActor weak var model: AppModel?
    @MainActor init(_ m: AppModel) { model = m }
    func handle(_ req: BridgeRequest) -> BridgeResponse {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { model?.handle(bridgeRequest: req) ?? .fail("Scintora is closing.") }
        }
        return DispatchQueue.main.sync {
            MainActor.assumeIsolated { model?.handle(bridgeRequest: req) ?? .fail("Scintora is closing.") }
        }
    }
}
