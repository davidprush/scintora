import Testing
import Foundation
@testable import ScintoraCore

@Suite struct ThemeTests {
    @Test func everyThemeHasSixteenColoursAndReadableText() {
        #expect(Theme.all.map(\.id) == ["dark", "light", "huddy", "huddy-slate"])
        for t in Theme.all {
            #expect(t.terminal.ansi.count == 16)
            #expect(Shade.contrast(t.terminal.text, t.terminal.back) >= 7, "\(t.name)")
            #expect(Shade.contrast(t.text, t.window) >= 7); #expect(Shade.contrast(t.muted, t.window) >= 4.5, "\(t.name)")
        }
    }
    @Test func exactReferenceColours() {
        #expect(Theme.dark.terminal.back == 0x1b1b1d); #expect(Theme.dark.terminal.cursor == 0x0a84ff); #expect(Theme.light.terminal.ansi[1] == 0xc41a16)
        #expect(Theme.huddy.terminal.back == 0x050b14); #expect(Theme.huddy.terminal.ansi[4] == 0x38bdf8); #expect(Theme.slate.terminal.back == 0x0a0e14); #expect(Theme.slate.primary == 0x2a74d8)
        #expect(Theme.dark.corner == 12 && Theme.dark.control == 7 && Theme.huddy.corner == 4 && Theme.huddy.control == 6 && Theme.light.hair == 0.5 && Theme.slate.hair == 1)
    }
    @Test func systemFollowsTheMacAndNothingElseDoes() {
        #expect(ThemeChoice.system.theme(macIsDark: true) == .dark); #expect(ThemeChoice.system.theme(macIsDark: false) == .light)
        for c in ThemeChoice.allCases where c != .system { #expect(c.theme(macIsDark: true) == c.theme(macIsDark: false)) }
    }
    @Test func readableRule() {
        #expect(Shade.readable(0x222222, on: 0x1b1b1d) == 0xffffff); #expect(Shade.readable(0xffffff, on: 0xffe066) == 0x101012)
        #expect(Shade.readable(0x5dd879, on: 0x1b1b1d) == 0x5dd879); #expect(Shade.readable(0x123456, on: 0x123456) == 0x123456)
        #expect(Shade.mix(0xffffff, over: 0, 0.5) == 0x808080)
    }
}
@Suite struct BookTests {
    private func book() -> SessionBook { var b = SessionBook(macName: "This Mac"); for s in ["a", "b", "c"] { b.add(s) }; return b }
    @Test func startsEmptyWithNothingPinned() { let b = SessionBook(macName: "X"); #expect(b.count == 0); #expect(b.chosen == nil) }
    @Test func dragToReorder() {
        var b = book(); let one = b.move("c", before: "a"); #expect(one); #expect(b.groups[0].sessions == ["c", "a", "b"]); let two = b.move("c", before: nil); #expect(two); #expect(b.groups[0].sessions == ["a", "b", "c"])
        let same = b.move("a", before: "a"), missing = b.move("nope", before: nil); #expect(!same && !missing); #expect(b.count == 3)
    }
    @Test func sessionsStayOnTheirMac() {
        var b = book(); b.addGroup(MacGroup(id: "m2", name: "Other")); b.add("z", to: "m2"); let across = b.move("a", before: "z"); #expect(!across); #expect(b.group(of: "a")?.id == SessionBook.here)
        let moved = b.moveGroup("m2", before: SessionBook.here); #expect(moved); #expect(b.groups.map(\.id) == ["m2", SessionBook.here])
    }
    @Test func anySessionCanGoAndTheNextOneIsChosen() {
        var b = book(); b.chosen = "b"; b.remove("b"); #expect(b.chosen == "c"); b.remove("c"); #expect(b.chosen == "a"); b.remove("a"); #expect(b.chosen == nil)
    }
    @Test func matchKeepsTheOrder() { var b = book(); b.move("c", before: "a"); b.match(["a", "c", "d"]); #expect(b.groups[0].sessions == ["c", "a", "d"]) }
    @Test func survivesStorage() throws { let b = book(); #expect(try JSONDecoder().decode(SessionBook.self, from: JSONEncoder().encode(b)) == b) }
}
@Suite struct SettingsTests {
    @Test func missingAndWildValuesAreSafe() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"theme":"huddy","fontSize":900}"#.utf8)); #expect(s.theme == .huddy); #expect(s.fontSize == 48); #expect(s.ligatures)
    }
    @Test func keptInPreferences() { let n = "scintora-test-\(UUID().uuidString)", d = UserDefaults(suiteName: n)!; defer { d.removePersistentDomain(forName: n) }; let p = Preferences(d); var s = p.settings; #expect(s == AppSettings()); s.theme = .slate; p.settings = s; #expect(Preferences(d).settings.theme == .slate) }
    @Test func ids() { #expect(SessionInfo.isID(SessionInfo.newID())); #expect(!SessionInfo.isID("../x")); #expect(!SessionInfo.isID("")) }
}
