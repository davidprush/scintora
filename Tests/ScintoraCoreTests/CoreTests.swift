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
@Suite struct GroupTests {
    @Test func sessionsMoveBetweenGroupsOfOneMac() {
        var b = SessionBook(macName: "Desk"); for s in ["a", "b", "c"] { b.add(s) }; let g = b.newGroup(); #expect(b.groups.map(\.id) == [SessionBook.here, g]); let in1 = b.move("b", before: nil, to: g), in2 = b.move("c", before: "b"); #expect(in1 && in2); #expect(b.groups[1].sessions == ["c", "b"]); #expect(b.groups[0].sessions == ["a"])
        b.match(["a", "b", "new"]); #expect(b.groups[0].sessions == ["a", "new"]); #expect(b.groups[1].sessions == ["b"]); let own = b.deleteGroup(SessionBook.here), other = b.deleteGroup(g); #expect(!own && other); #expect(b.groups[0].sessions == ["a", "new", "b"])
    }
    @Test func theMacsNameFollowsUntilThePersonGivesOne() { var b = SessionBook(macName: "Old"); b.follow(macName: "New"); #expect(b.groups[0].name == "New"); b.rename(group: SessionBook.here, "Mine"); b.follow(macName: "Newer"); #expect(b.groups[0].name == "Mine") }
}
@Suite struct PaneTests {
    @Test func splittingAndClosing() {
        let a = Pane.one("a").splitting("a", with: "b", down: false).splitting("b", with: "c", down: true); #expect(a.sessions == ["a", "b", "c"]); #expect(a.removing("b") == .split(down: false, parts: [.one("a"), .one("c")], shares: [0.5, 0.5])); #expect(a.removing("a") == .split(down: true, parts: [.one("b"), .one("c")], shares: [0.5, 0.5])); #expect(Pane.one("a").removing("a") == nil)
        guard case .split(_, _, let s) = Pane.one("a").splitting("a", with: "b", down: false).moving(0, by: 0.9) else { Issue.record("no split"); return }; #expect(abs(s[0] - 0.9) < 0.001 && abs(s[1] - 0.1) < 0.001)
    }
    @Test func aSavedLayoutLosesWhatIsGone() { let p = Pane.split(down: false, parts: [.one("a"), .one("x"), .one("a")], shares: [0.4, 0.3, 0.3]); #expect(p.tidy(["a"]) == .one("a")); #expect(p.tidy([]) == nil) }
}
@Suite struct SettingsTests {
    private func folder() -> URL { let u = FileManager.default.temporaryDirectory.appending(path: "sct-\(UUID().uuidString)"); try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
    @Test func wholePrivateAndTheSameAgain() throws {
        let f = folder(), st = SettingsStore(folder: f); defer { try? FileManager.default.removeItem(at: f) }; #expect(st.load().1 == .fresh); var s = ScintoraSettings(); s.profiles[0].fontSize = 15; s.profiles[0].ansi[4] = 0x123456; s.profiles[0].environment = [EnvPair(name: "A", value: "b")]; s.set(Shortcut("k", [.control, .command]), for: .clear); s.recovery.programs.append("lazygit"); s.book = SessionBook(macName: "x"); s.layout = .one("a"); try st.save(s)
        let (r, how) = st.load(); #expect(how == .read); #expect(r == s); let mode = try FileManager.default.attributesOfItem(atPath: st.file.path)[.posixPermissions] as! NSNumber; #expect(mode.intValue & 0o777 == 0o600); #expect(try FileManager.default.contentsOfDirectory(atPath: f.path) == ["settings.json"])
    }
    @Test func aWrongValueHarmsNoOther() throws {
        let f = folder(), st = SettingsStore(folder: f); defer { try? FileManager.default.removeItem(at: f) }
        try Data(#"{"schema":2,"general":{"theme":"huddy","start":"never heard of","numberKeys":false},"profiles":[{"id":"p","name":"Mine","fontSize":900,"cursor":"triangle","ligatures":false}],"defaultProfile":"gone","recovery":"no","unknown":1}"#.utf8).write(to: st.file)
        let (s, how) = st.load(); #expect(how == .read); #expect(s.general.theme == .huddy); #expect(s.general.start == .last); #expect(!s.general.numberKeys); #expect(s.profiles[0].fontSize == 48); #expect(s.profiles[0].cursor == .block); #expect(!s.profiles[0].ligatures); #expect(s.defaultProfile == "p"); #expect(s.recovery == RecoverySettings())
    }
    @Test func damagedAndNewerFilesArePutAside() throws {
        let f = folder(), st = SettingsStore(folder: f); defer { try? FileManager.default.removeItem(at: f) }; try Data("{ not json".utf8).write(to: st.file); guard case .damaged(let n) = st.load().1 else { Issue.record("not damaged"); return }; #expect(FileManager.default.fileExists(atPath: f.appending(path: n).path))
        try Data(#"{"schema":99,"general":{"theme":"light"}}"#.utf8).write(to: st.file); let (s, how) = st.load(); #expect(s.general.theme == .light); guard case .newer = how else { Issue.record("not newer"); return }
    }
    @Test func onlyPlainListedCommandsAreSafe() {
        let r = RecoverySettings(); for l in ["btop", "top -o cpu", "htop -d 20"] { #expect(r.plan(for: l) == .run(l)) }; for l in ["btop; rm x", "top > /tmp/x", "vim a", "/tmp/btop", "btop | tee x", "btop $(x)", "btop\nls"] { #expect(r.plan(for: l) == .place(l), "\(l)") }; #expect(r.plan(for: "  ") == .nothing)
        var t = r; t.choice = .textOnly; #expect(t.plan(for: "btop") == .nothing); t.choice = .all; #expect(t.plan(for: "make && x") == .run("make && x")); t = r; t.programs = []; #expect(t.plan(for: "btop") == .place("btop"))
    }
    @Test func profiles() {
        var s = ScintoraSettings(); let last = s.deleteProfile("standard"); #expect(!last); let c = s.copyProfile("standard"), n = s.addProfile(); #expect(s.profiles.map(\.name) == ["Standard", "Standard copy", "New profile"]); s.defaultProfile = c; let gone = s.deleteProfile(c); #expect(gone); #expect(s.defaultProfile == "standard"); #expect(s.profile("missing").id == "standard"); #expect(s.profile(n).name == "New profile")
        var p = Profile(); p.textColor = 0x111111; p.ansi[1] = 0x222222; let k = p.colors(.light); #expect(k.text == 0x111111); #expect(k.ansi[1] == 0x222222); #expect(k.back == 0xffffff); p.useThemeColors(); #expect(p.colors(.light) == Theme.light.terminal)
    }
    @Test func shortcuts() { var all = Set<Shortcut>(); for c in AppCommand.allCases where !c.usual.isEmpty { #expect(all.insert(c.usual).inserted, "\(c)") }; var s = ScintoraSettings(); s.set(Shortcut("t", .command), for: .find); #expect(s.owner(of: Shortcut("t", .command), except: .find) == .newSession); s.set(AppCommand.find.usual, for: .find); #expect(s.shortcuts.isEmpty); #expect(Shortcut("d", [.command, .shift]).sign == "⇧⌘D"); #expect(Shortcut("up", .option).sign == "⌥↑") }
    @Test func keyRules() { #expect(KeyRule(text: #"\e[A\n\x03\\é"#).bytes == Data([27, 91, 65, 10, 3, 92] + Array("é".utf8))) }
    @Test func aBackupLeavesSessionsAlone() throws { var now = ScintoraSettings(); now.book = SessionBook(macName: "here"); var b = ScintoraSettings(); b.general.theme = .slate; let r = SettingsStore.restore(try SettingsStore.data(b), over: now); #expect(r?.general.theme == .slate); #expect(r?.book == now.book); #expect(SettingsStore.restore(Data("x".utf8), over: now) == nil); #expect(SettingsStore.profile(try JSONEncoder().encode(Profile(name: "One")))?.name == "One") }
    @Test func colorsFromOtherTerminals() {
        let g = ColorFiles.read(Data("palette = 1=#ff0000\nbackground = 101010\nforeground=#eeeeee\nfont-size = 3".utf8), name: "Night", into: Profile()) { _ in nil }; #expect(g?.ansi[1] == 0xff0000); #expect(g?.backColor == 0x101010); #expect(g?.textColor == 0xeeeeee); #expect(ColorFiles.read(Data("hello".utf8), name: "x", into: Profile()) { _ in nil } == nil)
        let c = ["Red Component": 1.0, "Green Component": 0.5, "Blue Component": 0.0], i = try! PropertyListSerialization.data(fromPropertyList: ["Ansi 2 Color": c, "Background Color": c], format: .xml, options: 0); #expect(ColorFiles.read(i, name: "i", into: Profile()) { _ in nil }?.ansi[2] == 0xff8000)
    }
    @Test func ids() { #expect(SessionInfo.isID(SessionInfo.newID())); #expect(!SessionInfo.isID("../x")); #expect(!SessionInfo.isID("")) }
}
@Suite struct DimTests { @Test func dimTextStaysReadable() { for t in Theme.all { for i in [7, 8] { #expect(Shade.contrast(t.terminal.ansi[i], t.terminal.back) >= (t.dark ? 4.5 : 6), "\(t.name) \(i)") }; #expect(Shade.contrast(Shade.faint(t.terminal.text, on: t.terminal.back), t.terminal.back) >= 5) } } }
