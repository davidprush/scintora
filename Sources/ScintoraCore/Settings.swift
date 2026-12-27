// What the person chose. The app keeps it in the system's own preferences; there is no file to edit.
import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var theme: ThemeChoice = .system
    /// Empty means the first installed Nerd Font, otherwise SF Mono.
    public var fontFamily = ""
    public var fontSize = 12.5
    public var ligatures = true
    public init() {}
    public init(from d: any Decoder) throws { // a setting that an older version did not have keeps its default
        let c = try d.container(keyedBy: CodingKeys.self), n = AppSettings()
        theme = (try? c.decode(ThemeChoice.self, forKey: .theme)) ?? n.theme; fontFamily = (try? c.decode(String.self, forKey: .fontFamily)) ?? n.fontFamily
        fontSize = min(48, max(8, (try? c.decode(Double.self, forKey: .fontSize)) ?? n.fontSize)); ligatures = (try? c.decode(Bool.self, forKey: .ligatures)) ?? n.ligatures
    }
}
public struct Preferences: @unchecked Sendable { // UserDefaults is safe on any thread
    private let store: UserDefaults
    public init(_ store: UserDefaults = .standard) { self.store = store }
    public func value<T: Decodable>(_ key: String, _ type: T.Type) -> T? { store.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) } }
    public func set<T: Encodable>(_ key: String, _ value: T) { if let d = try? JSONEncoder().encode(value) { store.set(d, forKey: key) } }
    public var settings: AppSettings { get { value("settings", AppSettings.self) ?? AppSettings() } nonmutating set { set("settings", newValue) } }
}
