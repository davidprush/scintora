// What holders, the agent and the app say to each other. Fields are only ever added, so an old holder and a new app still understand each other.
import Foundation
import ScintoraCore
import ScintoraNet

public enum HolderProtocol { public static let version = 1 }

public struct Hello: Codable, Sendable {
    public var version = HolderProtocol.version, app: String, pid: Int32
    /// False for the list at the side, which needs the state but not the picture.
    public var view: Bool
    /// The form of screen copy this app can read. Any other gets the same screen as ordinary output.
    public var engine: String
    /// The name of the other Mac it comes from. Only the helper writes this, after the two Macs have proved who they are.
    public var mac: String?
    public init(app: String, view: Bool, engine: String) { self.app = app; pid = getpid(); self.view = view; self.engine = engine }
}
public struct Viewer: Codable, Equatable, Sendable { public var app: String, pid: Int32, view: Bool, mac: String?; public init(app: String, pid: Int32, view: Bool, mac: String? = nil) { self.app = app; self.pid = pid; self.view = view; self.mac = mac } }
/// The line in the prompt bar while it is being typed, so that every window on the session shows it.
public struct Draft: Codable, Equatable, Sendable { public var text: String, caret: Int, mac: String?; public init(_ text: String, caret: Int, mac: String? = nil) { self.text = text; self.caret = caret; self.mac = mac } }
public struct GridSize: Codable, Equatable, Sendable {
    public var columns: Int, rows: Int, cellWidth: Int, cellHeight: Int
    public init(columns: Int, rows: Int, cellWidth: Int = 8, cellHeight: Int = 17) { self.columns = min(1000, max(2, columns)); self.rows = min(1000, max(1, rows)); self.cellWidth = cellWidth; self.cellHeight = cellHeight }
}
public struct SessionStatus: Codable, Equatable, Sendable, Identifiable {
    public enum State: Codable, Equatable, Sendable { case running, ended(Int32), gone }
    public var info: SessionInfo
    public var id: String { info.id }
    public var state: State
    public var holderPID: Int32 = 0, childPID: Int32 = 0
    /// The program in front, such as zsh or btop.
    public var program = "", folder = "", title = ""
    public var size = GridSize(columns: 80, rows: 24)
    /// All bytes the session has written since its holder started.
    public var written: UInt64 = 0
    public var restarts = 0
    public var viewers: [Viewer] = []
    public var helper = "", protocolVersion = HolderProtocol.version
    /// When its text was saved, if the session came back after the Mac restarted.
    public var restored: Date?
    /// A command from before the restart that was put at the prompt and still waits for Return.
    public var placed: String?
    /// The shell itself is in front and no program it started. Nil from a holder that is older than this.
    public var atPrompt: Bool?
    public init(info: SessionInfo, state: State) { self.info = info; self.state = state }
    /// True when all UI-visible fields match (ignoring the high-frequency `written` byte counter).
    public func sameDisplay(as other: SessionStatus) -> Bool {
        info == other.info && state == other.state && holderPID == other.holderPID && childPID == other.childPID &&
        program == other.program && folder == other.folder && title == other.title && size == other.size &&
        restarts == other.restarts && viewers == other.viewers && helper == other.helper &&
        protocolVersion == other.protocolVersion && restored == other.restored && placed == other.placed &&
        atPrompt == other.atPrompt
    }
}
public struct AgentAsk: Codable, Sendable {
    public enum What: String, Codable, Sendable { case hello, list, open, remove, rename, change, stop }
    public var what: What, session: SessionInfo?, id: String?, name: String?, size: GridSize?
    public init(_ what: What, session: SessionInfo? = nil, id: String? = nil, name: String? = nil, size: GridSize? = nil) { self.what = what; self.session = session; self.id = id; self.name = name; self.size = size }
}
public struct AgentAnswer: Codable, Sendable {
    public var problem: String?
    public var pid: Int32 = 0, helper = "", launchd = false, version = HolderProtocol.version
    public var sessions: [SessionStatus] = []
    /// What this Mac may do on the one that answers. Nil for the account's own app.
    public var access: Access?
    public init() {}
}
/// What the window asks of the helper about other Macs.
public struct NetAsk: Codable, Sendable {
    public enum What: String, Codable, Sendable { case watch, openPairing, closePairing, pair, confirm, deny, revoke, access, connect, settings }
    public var what: What, mac: String?, address: String?, access: Access?
    public init(_ what: What, mac: String? = nil, address: String? = nil, access: Access? = nil) { self.what = what; self.mac = mac; self.address = address; self.access = access }
}
/// Where a stream to another Mac goes: to one of its sessions, or to its helper.
struct Through: Codable { var mac: String, session: String? }
struct Record: Codable { var info: SessionInfo, size: GridSize? }
