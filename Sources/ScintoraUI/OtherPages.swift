// The Macs page: this Mac, every paired Mac with its links, and the sheet that pairs two Macs with six digits.
import SwiftUI
import ScintoraCore
import ScintoraHolder
import ScintoraNet
import ScintoraRender

extension LinkKind { func tone(_ t: Theme) -> UInt32 { switch self { case .thunderbolt: t.native ? t.accent : t.cyan; case .ethernet: t.good; case .wifi: t.warn; case .other: t.plum } }
    var sign: String { switch self { case .thunderbolt: "bolt.fill"; case .ethernet: "cable.connector"; case .wifi: "wifi"; case .other: "network" } } }
extension LinkState {
    var time: String { delay.map { $0 < 10 ? "\($0.formatted(.number.precision(.fractionLength(1)))) ms" : "\(Int($0.rounded())) ms" } ?? "" }
    func words(_ better: Bool) -> String { if carries { return "CARRYING" }; return switch shape { case .opening: "CONNECTING"; case .checking: "CHECKING"; case .ready: better ? "GOING BACK" : "READY"; case .silent: "NOT ANSWERING" } }
}
extension MacState {
    /// What it is doing, in words anyone knows.
    var words: String { switch presence { case .here: carrying.map { $0.kind.title + ($0.time.isEmpty ? "" : " · " + $0.time) } ?? "Connected"; case .coming: "Reconnecting…"; case .away: seen.map { "Away · last seen " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "Away"; case .left: "It removed this Mac" } }
    func tone(_ t: Theme) -> UInt32 { switch presence { case .here: t.good; case .coming: t.warn; case .away: t.muted; case .left: t.bad } }
    /// It carries over a link that is not the best one it knows.
    var fellBack: Bool { presence == .here && !links.isEmpty && carrying?.kind != links.first?.kind }
}
/// Which way a Mac is connected just now.
struct LinkChip: View {
    @Environment(\.look) private var t; let mac: MacState, long: Bool
    init(_ m: MacState, long: Bool = false) { mac = m; self.long = long }
    var body: some View {
        switch mac.presence {
        case .here: let l = mac.carrying; Chip((l.map { t.native ? $0.kind.title : $0.kind.title.uppercased() } ?? "…") + (long && l?.time.isEmpty == false ? " · " + l!.time : ""), l?.kind.tone(t) ?? t.muted)
        case .coming: Chip(t.native ? "Reconnecting" : "RECONNECTING", t.warn); case .away: Chip(t.native ? "Away" : "AWAY", t.muted); case .left: Chip(t.native ? "Removed" : "REMOVED", t.bad)
        }
    }
}
struct MacsPage: View {
    let model: AppModel
    @Environment(\.look) private var t
    private var order: [String] { let n = LinkOrder(model.settings.network.links).kinds.dropLast().map(\.title); return Array(n) }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Chip("MACS · \(model.net.macs.count) PAIRED", t.accent); Chip("\(model.macs) CONNECTED", model.macs > 0 ? t.good : t.muted); if model.net.staysAwake { Chip("KEPT AWAKE ON POWER", t.cyan) }
                Spacer(minLength: 8); Button("Network Settings") { model.page = .settings; model.section = .macs }.buttonStyle(Push()); Button("Pair a Mac…") { model.openPairing() }.buttonStyle(Push(strong: true)).help("Connect another Mac with six digits").disabled(!model.still && model.line == nil)
            }
            if let p = model.net.problem { Text(p).font(.system(size: 12)).foregroundStyle(Color(hex: t.warn)).textSelection(.enabled) }
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 10) { here; if model.net.macs.isEmpty { empty }; ForEach(half(0)) { card($0) } }.frame(maxWidth: .infinity, alignment: .top)
                VStack(spacing: 10) { ForEach(half(1)) { card($0) }; if !model.net.log.isEmpty { log } }.frame(maxWidth: .infinity, alignment: .top)
            }
        }.padding(.bottom, 16).frame(maxWidth: 1180).frame(maxWidth: .infinity) }
    }
    private func half(_ n: Int) -> [MacState] { model.net.macs.enumerated().filter { ($0.offset + 1) % 2 == n }.map(\.element) }
    private var here: some View {
        Panel(model.macName, "this Mac") {
            let mine = model.book.sessions(on: SessionBook.here).compactMap { model.status[$0] }
            Row("Sessions", "They keep running here while the app is closed.") { Text("\(mine.filter { $0.state == .running }.count) running of \(mine.count)") }; Row("Helper", "It holds the sessions and the links to other Macs.") { Text(model.helperWords) }
            Row("Other Macs reach it", model.net.isOn ? "Encrypted, and for paired Macs only." : "Nothing listens until a Mac is paired.") { Text(model.net.isOn ? "on port \(String(model.net.port))" : "closed") }; Row("macOS") { Text(ProcessInfo.processInfo.operatingSystemVersion.words) }
        }
    }
    private var empty: some View { Panel("Other Macs") { VStack(alignment: .leading, spacing: 8) { Words("Pair another Mac to see its sessions here and type in them, and to see yours there. Both Macs show the same picture, over \(order.joined(separator: ", then ")), whichever is there."); Button("Pair a Mac…") { model.openPairing() }.buttonStyle(Push(strong: true)).padding(.bottom, 8) } } }
    private func card(_ m: MacState) -> some View {
        let n = model.book.sessions(on: m.id).count
        return Panel(m.name, m.presence == .here ? "connected" : m.words) {
            HStack(spacing: 7) { Circle().fill(Color(hex: m.tone(t))).frame(width: 7, height: 7); LinkChip(m, long: true); if m.fellBack, let k = m.links.first?.kind { Chip(t.native ? "\(k.title) stopped" : "\(k.title.uppercased()) STOPPED", t.warn) }; if model.far[m.id] == .watches { Chip(t.native ? "Watch only there" : "WATCH ONLY THERE", t.plum) } else if model.far[m.id] == .asks { Chip(t.native ? "It asks first" : "IT ASKS FIRST", t.plum) }; Spacer(minLength: 0); Text("\(n) \(n == 1 ? "session" : "sessions")").font(.system(size: 11.5)).foregroundStyle(Color(hex: t.muted)) }.padding(.vertical, 7).accessibilityElement(children: .combine)
            if !m.links.isEmpty { VStack(spacing: 6) { ForEach(Array(m.links.enumerated()), id: \.element.kind) { i, l in lane(i + 1, l, m) } }.padding(.bottom, 8) }
            Row("Here it may", m.wantsToType ? "It wants to type and waits for you." : "What this Mac allows it.") { AccessPick(model: model, mac: m) }
            HStack(spacing: 7) {
                if m.presence == .here { Button("New Session on \(m.name)") { model.newSession(on: m.id) }.disabled(model.far[m.id] == .watches) } else if m.presence == .left { Text("Pair it again to connect.").font(.system(size: 11.5)).foregroundStyle(Color(hex: t.muted)) } else { Button("Connect Now") { model.connect(m.id) } }
                Spacer(minLength: 0); Button("Revoke…") { model.propose(.revoke(m.id)) }.buttonStyle(Push(bad: true)).help("End its access at once")
            }.buttonStyle(Push()).padding(.vertical, 8)
        }
    }
    /// One link: which it is, a line that is solid while it carries, and how it does.
    private func lane(_ n: Int, _ l: LinkState, _ m: MacState) -> some View {
        let tone = l.shape == .silent ? t.bad : l.kind.tone(t), better = m.carrying.map { c in (m.links.firstIndex { $0.kind == l.kind } ?? 9) < (m.links.firstIndex { $0.kind == c.kind } ?? 0) } ?? false, shape = RoundedRectangle(cornerRadius: t.control)
        return HStack(spacing: 9) {
            Text("\(n)").font(t.label(10, .bold)).foregroundStyle(Color(hex: t.muted)).frame(width: 10); Image(systemName: l.kind.sign).font(.system(size: 11)).foregroundStyle(Color(hex: tone)).frame(width: 16); Text(l.kind.title).font(.system(size: 12.5, weight: l.carries ? .semibold : .regular)).foregroundStyle(Color(hex: t.text)).lineLimit(1).fixedSize().frame(width: 82, alignment: .leading)
            GeometryReader { g in Path { p in p.move(to: CGPoint(x: 0, y: g.size.height / 2)); p.addLine(to: CGPoint(x: g.size.width, y: g.size.height / 2)) }.stroke(Color(hex: tone).opacity(l.carries ? 1 : 0.5), style: StrokeStyle(lineWidth: l.carries ? 3 : 1.5, lineCap: .round, dash: l.carries ? [] : l.shape == .silent ? [1, 7] : [5, 5])) }.frame(height: 12).accessibilityHidden(true)
            Text(l.shape == .silent ? "—" : l.time).font(.system(size: 11)).monospacedDigit().foregroundStyle(Color(hex: t.text2)).frame(width: 46, alignment: .trailing); if l.loss >= 0.01, l.shape != .silent { Text("\(Int((l.loss * 100).rounded())) % lost").font(.system(size: 11)).foregroundStyle(Color(hex: t.warn)) }
            Chip(t.native ? l.words(better).capitalized(first: true) : l.words(better), tone).frame(width: 118, alignment: .trailing)
        }.padding(.horizontal, 9).frame(height: 30).background(l.carries ? Color(hex: tone).opacity(t.dark ? 0.10 : 0.07) : .clear, in: shape).overlay(shape.strokeBorder(l.carries ? Color(hex: tone).opacity(0.4) : t.line, lineWidth: t.hair)).accessibilityElement(children: .combine)
    }
    private var log: some View { Panel("What happened", "changes of link end nothing") { ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(Array(model.net.log.suffix(8).reversed().enumerated()), id: \.offset) { _, x in HStack(alignment: .firstTextBaseline, spacing: 10) { Text(x.at.formatted(date: .omitted, time: .standard)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Color(hex: t.muted)).frame(width: 78, alignment: .leading); Text(model.name(of: x.mac)).fontWeight(.semibold).foregroundStyle(Color(hex: t.text2)).lineLimit(1); Text(x.words).foregroundStyle(Color(hex: t.text2)).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }.font(.system(size: 11.5)).padding(.vertical, 2.5) } } }.frame(maxHeight: 96).padding(.bottom, 8) } }
}
extension String { func capitalized(first: Bool) -> String { prefix(1).uppercased() + dropFirst().lowercased() } }
struct AccessPick: View {
    let model: AppModel, mac: MacState
    var body: some View { Picker("What \(mac.name) may do here", selection: Binding { mac.access } set: { model.allow(mac.id, $0) }) { ForEach(Access.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden().controlSize(.small).fixedSize() }
}

/// Pairing in three steps: find the other Mac, compare six digits, and say what it may do.
struct PairSheet: View {
    let model: AppModel
    @Environment(\.look) private var t
    @State private var address = ""
    @State private var access: Access?
    private var p: Pairing { model.net.pairing ?? Pairing() }
    private var may: Access { access ?? (model.settings.network.asksFirst ? .asks : .types) }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: t.native ? 12 : t.corner)
        ZStack {
            Color.black.opacity(t.dark ? 0.45 : 0.25).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) { Image(systemName: "link").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: t.accent)); Text("Pair a Mac").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(hex: t.text)).accessibilityAddTraits(.isHeader); Spacer(); steps }.padding(.horizontal, 18).frame(height: 48); t.line.frame(height: t.hair)
                VStack(alignment: .leading, spacing: 12) { content }.padding(18).frame(maxWidth: .infinity, alignment: .leading); t.line.frame(height: t.hair)
                HStack(spacing: 8) { buttons }.buttonStyle(Push()).padding(.horizontal, 18).frame(height: 50)
            }.frame(width: 500).background(Color(hex: t.card)).clipShape(shape).overlay(shape.strokeBorder(t.line, lineWidth: 1)).shadow(color: .black.opacity(0.35), radius: 24, y: 10).accessibilityElement(children: .contain).accessibilityLabel("Pair a Mac").accessibilityAddTraits(.isModal)
        }
    }
    private var steps: some View { let now = switch p.stage { case .looking, .reaching, .failed: 1; case .comparing: p.confirmed ? 3 : 2; case .done: 4 }
        return HStack(spacing: 6) { ForEach(1...3, id: \.self) { i in Text("\(i) \(["Find", "Compare", "Allow"][i - 1])").font(.system(size: 11, weight: i == now ? .semibold : .regular)).foregroundStyle(Color(hex: i == now ? t.accent : i < now ? t.good : t.muted)); if i < 3 { Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(Color(hex: t.muted)) } } }.accessibilityElement(children: .combine) }
    @ViewBuilder private var content: some View {
        switch p.stage {
        case .looking, .failed:
            if p.stage == .failed { HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: t.warn)); Text(p.words).fixedSize(horizontal: false, vertical: true) }.font(.system(size: 12.5)).foregroundStyle(Color(hex: t.text)) }
            else {
                Text("Open Scintora on the other Mac and choose Pair a Mac there as well. Then pick it here.").font(.system(size: 12.5)).foregroundStyle(Color(hex: t.text2)).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 6) {
                    let near = model.net.nearby.filter { !$0.isPaired }; if near.isEmpty { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(model.settings.network.discovers ? "Looking for Macs on this network…" : "Finding Macs by themselves is turned off. Type an address.") }.font(.system(size: 12)).foregroundStyle(Color(hex: t.muted)).frame(maxWidth: .infinity).frame(height: 44) }
                    ForEach(near) { m in HStack(spacing: 9) { Image(systemName: "laptopcomputer").foregroundStyle(Color(hex: m.isOpen ? t.accent : t.muted)); VStack(alignment: .leading, spacing: 1) { Text(m.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: t.text)); Text(m.isOpen ? "Ready to pair" : "Choose Pair a Mac there").font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)) }.lineLimit(1); Spacer(); Button("Connect") { model.pair(m.id) }.buttonStyle(Push(strong: m.isOpen)).disabled(!m.isOpen) }.padding(.horizontal, 11).frame(height: 46).background(t.track, in: RoundedRectangle(cornerRadius: t.control)) }
                }
                HStack(spacing: 8) { Entry("Or an address, such as studio-mac.local", $address, mono: true).onSubmit { go() }; Button("Connect") { go() }.buttonStyle(Push()).disabled(address.trimmingCharacters(in: .whitespaces).isEmpty) }
                if model.net.isOn { Text("The other Mac can also type this Mac's address with port \(String(model.net.port)).").font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)) }
            }
        case .reaching: HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Connecting to \(p.name.isEmpty ? "the other Mac" : p.name)…") }.font(.system(size: 13)).foregroundStyle(Color(hex: t.text2)).frame(maxWidth: .infinity).frame(height: 90)
        case .comparing:
            Text("“\(p.name)” should show the same six digits. If they differ, somebody may be in between.").font(.system(size: 12.5)).foregroundStyle(Color(hex: t.text2)).fixedSize(horizontal: false, vertical: true)
            Text(p.code.prefix(3) + " " + p.code.suffix(3)).font(.system(size: 46, weight: .bold, design: .monospaced)).foregroundStyle(Color(hex: t.accent)).textSelection(.enabled).frame(maxWidth: .infinity).frame(height: 84).background(t.track, in: RoundedRectangle(cornerRadius: t.control)).accessibilityLabel("Digits " + p.code.map(String.init).joined(separator: " "))
            if p.confirmed { HStack(spacing: 9) { ProgressView().controlSize(.small); Text("Waiting for “\(p.name)” to say the same.") }.font(.system(size: 12.5)).foregroundStyle(Color(hex: t.text2)).frame(height: 32) }
            else { VStack(alignment: .leading, spacing: 5) { Text("On this Mac it may").font(.system(size: 12)).foregroundStyle(Color(hex: t.text2)); Segments(Access.allCases.map { ($0, $0.title) }, Binding { may } set: { access = $0 }) } }
        case .done:
            HStack(spacing: 11) { Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).foregroundStyle(Color(hex: t.good)); VStack(alignment: .leading, spacing: 2) { Text("“\(p.name)” is paired").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(hex: t.text)); Text("Its sessions are in the list at the side, and you can type in them now. It connects by itself from here on.").font(.system(size: 12)).foregroundStyle(Color(hex: t.text2)).fixedSize(horizontal: false, vertical: true) } }.frame(minHeight: 60)
        }
    }
    private func go() { let a = address.trimmingCharacters(in: .whitespaces); if !a.isEmpty { model.pair(a) } }
    @ViewBuilder private var buttons: some View {
        switch p.stage {
        case .comparing where !p.confirmed: Button("They Differ") { model.deny() }.buttonStyle(Push(bad: true)); Spacer(); Button("Cancel") { model.closePairing() }.keyboardShortcut(.cancelAction); Button("They Match") { model.confirm(may) }.buttonStyle(Push(strong: true)).help("Say that both Macs show the same digits")
        case .done: Spacer(); Button("Done") { model.closePairing() }.keyboardShortcut(.cancelAction); Button("Show Its Sessions") { let id = p.id; model.closePairing(); model.show(id) }.buttonStyle(Push(strong: true)).keyboardShortcut(.defaultAction)
        case .failed: Spacer(); Button("Cancel") { model.closePairing() }.keyboardShortcut(.cancelAction); Button("Try Again") { model.openPairing() }.buttonStyle(Push(strong: true))
        default: Text("Digits, names and sessions are encrypted between the two Macs.").font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)); Spacer(); Button("Cancel") { model.closePairing() }.keyboardShortcut(.cancelAction)
        }
    }
}
extension AppModel { /// Goes to a Mac's first session, or makes one there.
    public func show(_ mac: String) { if let s = book.sessions(on: mac).first { book.setOpen(mac, true); choose(s) } else if access(to: mac + "/") == .types { newSession(on: mac) } else { page = .terminal } }
}
extension OperatingSystemVersion { var words: String { "\(majorVersion).\(minorVersion)" + (patchVersion > 0 ? ".\(patchVersion)" : "") } }
extension AppModel { var helperWords: String { switch helper { case .starting: "Starting"; case .loginItem: "Running as a login item"; case .direct: "Running until the Mac restarts"; case .failed(let s): s } } }
extension TerminalFont { @MainActor static let automatic = TerminalFont().name }

