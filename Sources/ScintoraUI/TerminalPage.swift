// Sessions at the side in groups that can be dragged into any order, and beside them the chosen one, or several that share the window.
import SwiftUI
import ScintoraCore
import ScintoraHolder

struct TerminalStrip: View {
    let model: AppModel
    @Environment(\.look) private var t
    var body: some View {
        let s = model.chosen, near = s.map { model.reach($0.id) == .here && model.access(to: $0.id) != .watches } ?? false
        HStack(spacing: 7) {
            if let s {
                Chip("SESSION · " + model.title(model.profile(of: s.id).titleParts, s.id).uppercased(), t.accent)
                if model.reach(s.id) == .here { switch s.state { case .running: Chip(s.program.isEmpty ? "RUNNING" : "RUNNING · \(s.program.uppercased())", t.good); case .ended(let c): Chip("ENDED · \(c)", t.warn); case .gone: Chip("NOT RUNNING", t.bad) } }
                if s.info.isPrivate == true { Chip("PRIVATE", t.plum) }
                if s.restored != nil { Chip("BACK AFTER RESTART", t.cyan) }
                if let m = model.mac(of: s.id) { Chip("LIVE FROM \(m.name.uppercased())", t.cyan); LinkChip(m, long: true); if model.access(to: s.id) == .watches { Chip("WATCH ONLY", t.plum) } }
                else { let far = Array(Set(s.viewers.filter(\.view).compactMap(\.mac))).sorted(), n = s.viewers.filter { $0.view && $0.mac == nil }.count; if !far.isEmpty { Chip("LIVE ON " + far.joined(separator: ", ").uppercased(), t.cyan) }; if n > 1 { Chip("LIVE IN \(n) WINDOWS", t.cyan) } }
            }
            Spacer(minLength: 8)
            Button("^C") { model.interrupt() }.help("Interrupt the program").accessibilityLabel("Interrupt").disabled(s?.state != .running || !near)
            Button("Clear") { model.clear() }.help("Clear the screen and its scrollback. Nothing is ended.").disabled(model.feed == nil || !near)
            Button("Reset Display") { model.resetDisplay() }.help("Put a garbled screen right. Nothing is ended.").disabled(model.feed == nil || !near)
            Button { model.split(down: false) } label: { Image(systemName: "rectangle.split.2x1") }.help("Open a new session beside this one").accessibilityLabel("Split right").disabled(model.feed == nil)
            Button("Restart…") { if let s { model.propose(.restart(s.id)) } }.help("End the program and start a new shell").disabled(!near)
            t.line.frame(width: t.hair, height: 16).padding(.horizontal, 1)
            Button { model.toggleSidebar() } label: { Image(systemName: "sidebar.left") }
                .help(model.chrome.showsSidebar ? "Hide Sessions Sidebar (⌥⌘S)" : "Show Sessions Sidebar (⌥⌘S)")
                .accessibilityLabel(model.chrome.showsSidebar ? "Hide Sessions Sidebar" : "Show Sessions Sidebar")
            Button { model.toggleTopBar() } label: { Image(systemName: "menubar.rectangle") }
                .help(model.chrome.showsTopBar ? "Hide Top Bar (⌥⌘T)" : "Show Top Bar (⌥⌘T)")
                .accessibilityLabel(model.chrome.showsTopBar ? "Hide Top Bar" : "Show Top Bar")
            Button { model.toggleExpandTerminal() } label: { Image(systemName: model.chrome.isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }
                .help(model.chrome.isExpanded ? "Restore Panes (⌥⌘E)" : "Expand Terminal (⌥⌘E)")
                .accessibilityLabel(model.chrome.isExpanded ? "Restore Panes" : "Expand Terminal")
        }.buttonStyle(Push())
    }
}
struct TerminalPage: View {
    let model: AppModel
    @Environment(\.look) private var t
    var body: some View {
        if case .failed(let why) = model.helper { note("The helper is not running", why, "Try Again") { model.begin() } }
        else if let l = model.layout { PaneView(model: model, pane: l, path: []) }
        else if model.helper != .starting { note("No sessions", "A session keeps running when this window closes.", "New Session") { model.new() } } else { Color.clear }
    }
    private func note(_ a: String, _ b: String, _ button: String, _ f: @escaping () -> Void) -> some View { Notice(a, b, button, f).frame(maxWidth: .infinity, maxHeight: .infinity) }
}
struct Notice: View {
    @Environment(\.look) private var t; let a: String, b: String, button: String, f: () -> Void
    init(_ a: String, _ b: String, _ button: String, _ f: @escaping () -> Void) { self.a = a; self.b = b; self.button = button; self.f = f }
    var body: some View {
        VStack(spacing: 9) { Text(a).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(hex: t.text)); Text(b).font(.system(size: 12)).foregroundStyle(Color(hex: t.text2)).multilineTextAlignment(.center).textSelection(.enabled); Button(button, action: f).buttonStyle(Push(strong: true)) }
            .padding(22).frame(maxWidth: 420).background(Backing(.panel)).clipShape(RoundedRectangle(cornerRadius: t.corner)).overlay(RoundedRectangle(cornerRadius: t.corner).strokeBorder(t.line, lineWidth: t.hair))
    }
}
/// A session, or several side by side or below each other. The space between them can be dragged.
struct PaneView: View {
    let model: AppModel, pane: Pane, path: [Int]
    @State private var from: Pane?
    var body: some View {
        switch pane {
        case .one(let id): SessionCard(model: model, id: id).id(id)
        case .split(let down, let parts, let shares):
            GeometryReader { g in
                let gap = 9.0, room = max(1, (down ? g.size.height : g.size.width) - gap * Double(parts.count - 1)), all = down ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                all { ForEach(parts.indices, id: \.self) { i in
                    PaneView(model: model, pane: parts[i], path: path + [i]).frame(width: down ? nil : room * shares[i], height: down ? room * shares[i] : nil)
                    if i + 1 < parts.count { Color.clear.frame(width: down ? nil : gap, height: down ? gap : nil).contentShape(Rectangle()).pointerStyle(down ? .rowResize : .columnResize)
                        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { d in let base = from ?? pane; if from == nil { from = base }; let new = base.moving(i, by: (down ? d.translation.height : d.translation.width) / room); model.layout = model.layout?.changing(path[...]) { _ in new } }.onEnded { _ in from = nil }) }
                } }
            }
        }
    }
}
struct SessionCard: View {
    let model: AppModel, id: String
    @Environment(\.look) private var t
    @Environment(\.awake) private var awake
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: t.corner), s = model.status[id], p = model.profile(of: id), back = Color(hex: model.colors(of: p).back), many = (model.layout?.sessions.count ?? 1) > 1, on = model.book.chosen == id, solid = model.inFront ? p.opacity : min(p.opacity, p.inactiveOpacity), through = solid < 1 || !p.image.isEmpty, bar = model.showsPrompt(id), low = 27 + (bar ? PromptBar.height : 0)
        VStack(spacing: 0) {
            if many { HStack(spacing: 7) { Circle().fill(Color(hex: on ? t.accent : t.muted)).frame(width: 6, height: 6); Text(model.title(p.titleParts, id)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Color(hex: on ? t.text : t.text2)).lineLimit(1); Spacer(minLength: 4); Text(s?.program ?? "").font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)); Button { model.choose(id); model.closePane() } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }.buttonStyle(.plain).foregroundStyle(Color(hex: t.muted)).help("Close this pane. The session goes on.").accessibilityLabel("Close pane") }.padding(.horizontal, 11).frame(height: 27).contentShape(Rectangle()).onTapGesture { model.choose(id) }; t.line.frame(height: t.hair) }
            if let c = s?.placed { placed(c); t.line.frame(height: t.hair) }
            if on, model.finding { FindBar(model: model); t.line.frame(height: t.hair) }
            ZStack(alignment: .bottom) { VStack(spacing: 0) { ZStack { TerminalSurface(model: model, id: id); if let s, s.state == .gone { Notice("“\(s.info.name)” is not running", "It can start again in the same folder.", "Start Again") { model.reopen(id) } }; away }; if bar { Color.clear.frame(height: PromptBar.height) } }; if bar { PromptBar(model: model, id: id, p: model.prompt(for: id)) } }.opacity(many && !on && model.settings.general.dimPanes ? 0.62 : 1)
            if case .ended(let c) = s?.state { HStack(spacing: 9) { Text(c == 0 ? "The program has ended." : "The program has ended with status \(c)."); Spacer(); Button("Start Again") { model.answer(.restart(id)) }.buttonStyle(Push()) }.font(.system(size: 12)).foregroundStyle(Color(hex: t.text2)).padding(.horizontal, 12).frame(height: 38) }
            t.line.frame(height: t.hair)
            HStack { Text(s.map { (model.mac(of: id).map { "\($0.name) · \($0.words) · " } ?? "") + "PTY: \(words($0)) · UTF-8 · \($0.size.columns) × \($0.size.rows)" } ?? "No session").lineLimit(1); Spacer(); if !many { Text(AppCommand.hints(model.settings)).lineLimit(1) } }
                .font(.system(size: 10.5, design: t.native ? .default : .monospaced)).foregroundStyle(Color(hex: t.muted)).padding(.horizontal, 11).frame(height: 27)
        }.background { ZStack {
            if through { if p.blur || !p.image.isEmpty { Glass(material: .underWindowBackground, dark: t.dark, awake: awake) } else { Color(hex: t.window) } }
            if !p.image.isEmpty, let i = model.backgroundImage(at: p.image) { GeometryReader { g in Image(nsImage: i).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped() } }
            // The terminal draws its own background, so only the bars around it are coloured here.
            VStack(spacing: 0) { back.opacity(through ? solid : 1).frame(height: many ? 27 : 0); if through { Color.clear } else { back }; back.opacity(through ? solid : 1).frame(height: low) }
        } }.clipShape(shape).overlay(shape.strokeBorder(many && on ? Color(hex: t.accent).opacity(t.native ? 0.55 : 1) : t.line, lineWidth: many && on ? 1 : t.hair)).overlay { if !t.native { Corners().fill(Color(hex: t.accent)).allowsHitTesting(false) } }.accessibilityElement(children: .contain)
    }
    /// Over the last picture there is of it. The session itself goes on where it runs.
    @ViewBuilder private var away: some View {
        if let m = SessionBook.parts(id).mac, model.reach(id) != .here {
            let n = model.name(of: m), gone = model.mac(m)?.presence == .left
            if model.reach(id) == .coming, model.feeds[id] != nil || model.still { VStack { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Reconnecting to \(n)…").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: t.text)) }.padding(.horizontal, 13).frame(height: 32).background(Color(hex: t.card)).clipShape(Capsule()).overlay(Capsule().strokeBorder(t.line, lineWidth: t.hair)).padding(.top, 14); Spacer() } }
            else { Notice(gone ? "\(n) removed this Mac" : "\(n) is away", gone ? "Pair the two Macs again to see its sessions." : "Its sessions go on there. They come back here by themselves when it can be reached.", gone ? "Open Macs" : "Connect Now") { if gone { model.page = .macs } else { model.connect(m) } } }
        }
    }
    private func words(_ s: SessionStatus) -> String { !s.info.command.isEmpty ? s.info.command.joined(separator: " ") : s.info.start.flatMap { $0.line.isEmpty ? nil : $0.line } ?? "login shell" }
    private func placed(_ c: String) -> some View {
        HStack(spacing: 9) {
            (Text("From before the restart: ") + Text(c).font(.system(size: 12, design: .monospaced)).fontWeight(.semibold) + Text(" — nothing runs until you press Return")).font(.system(size: 12.5)).foregroundStyle(Color(hex: t.text)).lineLimit(1).truncationMode(.middle); Spacer(minLength: 8)
            if model.showsPrompt(id) { Button("Edit") { model.takeOver(id) }.help("Take the command into the prompt bar to change it") }; Button("Run") { model.runPlaced(id) }.help("Run the command now"); Button("Clear Prompt") { model.feeds[id]?.send(Data([21])) }.help("Take the command off the prompt. Nothing is run.")
        }.buttonStyle(Push()).padding(.leading, 12).padding(.trailing, 7).frame(height: 38).background(Color(hex: t.accent).opacity(t.dark ? 0.15 : 0.09)).accessibilityElement(children: .contain)
    }
}
extension AppCommand { @MainActor static func hints(_ s: ScintoraSettings) -> String { ((s.ai.promptBar ? ["↩ Run"] : []) + [AppCommand.ask, .clear, .find].filter { $0 != .ask || s.ai.promptBar }.compactMap { c in let k = s.shortcut(c); return k.isEmpty ? nil : k.sign + " " + (c == .ask ? "Ask" : c == .find ? "Find" : "Clear") } + (s.general.numberKeys ? ["⌘1–9 Go to"] : [])).joined(separator: " · ") } }
struct FindBar: View {
    @Bindable var model: AppModel
    @Environment(\.look) private var t
    @FocusState private var typing: Bool
    var body: some View {
        HStack(spacing: 8) {
            Entry("Find in this session", $model.needle).focused($typing).onSubmit { model.findAgain(back: true) }.onExitCommand { model.endFind() }.onAppear { typing = true }.onChange(of: model.needle) { model.findAgain(back: true) }
            Text(model.needle.isEmpty ? "" : model.found.map { "\($0.number) of \($0.of)" } ?? "Not found").font(.system(size: 11)).monospacedDigit().foregroundStyle(Color(hex: t.muted))
            Button { model.findAgain(back: true) } label: { Image(systemName: "chevron.up") }.accessibilityLabel("Previous"); Button { model.findAgain(back: false) } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Next"); Button("Done") { model.endFind() }
        }.buttonStyle(Push()).padding(.horizontal, 8).frame(height: 36)
    }
}

struct Sidebar: View {
    let model: AppModel
    @Environment(\.look) private var t
    @State private var over: String?
    @FocusState private var naming: Bool
    @State private var name = ""
    private var off: Bool { if case .failed = model.helper { true } else { model.helper == .starting } }
    var body: some View {
        let narrow = model.sidebarWidth < 210
        return VStack(alignment: .leading, spacing: 0) {
            Text("SESSIONS · \(model.book.count)").font(t.label(10.5)).foregroundStyle(Color(hex: t.muted)).padding(.horizontal, 2).padding(.bottom, 9).accessibilityAddTraits(.isHeader)
            ScrollView { VStack(alignment: .leading, spacing: 6) { ForEach(model.book.groups) { g in group(g) } }.frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.automatic)
            HStack(spacing: narrow ? 4 : 7) {
                Button(narrow ? "+ New" : "+ Session") { model.new() }.help("Start a new session").lineLimit(1)
                Button(narrow ? "+ Grp" : "+ Group") { model.newGroup(on: model.book.chosen.flatMap { model.book.group(of: $0)?.host } ?? SessionBook.here) }.help("Make a group to drag sessions into").lineLimit(1)
                Spacer(minLength: 0)
                Menu { if let c = model.book.chosen, let g = model.book.group(of: c) { actions(c, g) } } label: { Image(systemName: "ellipsis") }.menuStyle(.button).menuIndicator(.hidden).fixedSize().disabled(model.chosen == nil).help("Rename, move, restart or delete the chosen session").accessibilityLabel("Chosen session")
            }.buttonStyle(Push()).padding(.vertical, 10).disabled(off)
            VStack(alignment: .leading, spacing: 6) {
                Text("REVIEW & SAFETY").font(t.label(10)).foregroundStyle(Color(hex: t.text2))
                Text("What a model writes is put in the prompt bar. Nothing runs until you press Return. Sessions stay on when Scintora quits.").font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) { Chip("local PTY", t.good); if model.macs > 0 { Chip("encrypted links", t.cyan) } else { Chip(model.settings.recovery.saves ? "text saved" : "text not saved", t.accent) } }
            }.padding(10).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).background(t.native ? AnyShapeStyle(t.track) : AnyShapeStyle(Color(hex: t.card)), in: RoundedRectangle(cornerRadius: t.control)).overlay(RoundedRectangle(cornerRadius: t.control).strokeBorder(t.line, lineWidth: t.hair))
        }
    }
    private func field(_ id: String, _ now: String) -> some View { TextField("Name", text: $name).textFieldStyle(.plain).focused($naming).onSubmit { model.rename(id, name) }.onExitCommand { model.renaming = nil }.onAppear { name = now; naming = true }.onChange(of: naming) { if !naming, model.renaming == id { model.rename(id, name) } } }
    @ViewBuilder private func group(_ g: MacGroup) -> some View {
        let i = model.book.groups.firstIndex { $0.id == g.id } ?? 0, all = model.book.groups
        HStack(spacing: 6) {
            grip; Button { model.book.setOpen(g.id, !g.open) } label: { Image(systemName: g.open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold)).frame(width: 12, height: 18).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(g.open ? "Close group" : "Open group")
            if model.renaming == g.id { field(g.id, g.name) } else { Text(g.name.uppercased()).lineLimit(1) }
            Spacer(minLength: 4); if let m = model.mac(g.host), m.id == g.id { if let l = m.carrying, m.presence == .here { Image(systemName: l.kind.sign).font(.system(size: 9)); Text(l.time.isEmpty ? l.kind.title : l.time) } else { Text(m.presence == .coming ? "reconnecting" : m.presence == .left ? "removed" : "away") } } else { Text(g.id == SessionBook.here ? "this Mac" : "\(g.sessions.count)") }
        }.font(t.label(10.5)).foregroundStyle(Color(hex: t.text2)).padding(.horizontal, 2).frame(height: 22).contentShape(Rectangle()).help(model.mac(g.host).map { "\($0.name): \($0.words)" } ?? "").accessibilityElement(children: .contain).accessibilityLabel("\(g.name), \(model.mac(g.host).map { $0.words + ", " } ?? "")\(g.sessions.count) sessions, \(g.open ? "open" : "closed")")
            .onTapGesture(count: 2) { model.renaming = g.id }
            .draggable("mac:" + g.id).dropDestination(for: String.self) { s, _ in drop(s.first, before: nil, group: g.id) } isTargeted: { mark("mac:" + g.id, $0) }.overlay(alignment: .top) { edge("mac:" + g.id) }
            .contextMenu {
                Button(g.host == SessionBook.here ? "New Session Here" : "New Session on \(model.name(of: g.host))") { model.new(group: g.id) }.disabled(model.mac(g.host).map { $0.presence != .here || model.far[$0.id] == .watches } ?? false); Button("New Group") { model.newGroup(on: g.host) }; Button("Rename") { model.renaming = g.id }
                Button("Move Up") { model.book.moveGroup(g.id, before: all[i - 1].id) }.disabled(i == 0); Button("Move Down") { model.book.moveGroup(g.id, before: i + 2 < all.count ? all[i + 2].id : nil) }.disabled(i + 1 >= all.count)
                if g.host != SessionBook.here { Divider(); Button("Show on the Macs Page") { model.page = .macs } }
                if g.mac != nil { Divider(); Button("Delete Group…", role: .destructive) { model.propose(.deleteGroup(g.id)) } }
            }
        if g.open {
            if g.sessions.isEmpty, g.mac != nil { Text("Drag sessions here").font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)).padding(.leading, 20).frame(height: 20) }
            ForEach(g.sessions, id: \.self) { id in row(id, g) }; Color.clear.frame(height: 6).contentShape(Rectangle()).dropDestination(for: String.self) { s, _ in drop(s.first, before: nil, group: g.id) } isTargeted: { mark("end:" + g.id, $0) }.overlay(alignment: .top) { edge("end:" + g.id) }
        }
    }
    private var grip: some View { Text("⠿").font(.system(size: 9)).foregroundStyle(Color(hex: t.muted)).accessibilityHidden(true) }
    private func edge(_ k: String) -> some View { Color(hex: t.accent).frame(height: 2).opacity(over == k ? 1 : 0).offset(y: -3) }
    private func mark(_ k: String, _ on: Bool) { if on { over = k } else if over == k { over = nil } }
    /// A session goes before the one it was dropped on, or to the end of a group. A group goes before another group.
    private func drop(_ s: String?, before: String?, group: String) -> Bool {
        over = nil; guard let s, let i = s.firstIndex(of: ":") else { return false }; let kind = s[..<i], id = String(s[s.index(after: i)...])
        if kind == "mac" { return model.book.moveGroup(id, before: group) }; return kind == "session" && model.book.move(id, before: before, to: group)
    }
    @ViewBuilder private func actions(_ id: String, _ g: MacGroup) -> some View {
        let i = g.sessions.firstIndex(of: id) ?? 0
        Button("Rename") { model.renaming = id }; Button("Move Up") { model.book.move(id, before: g.sessions[i - 1]) }.disabled(i == 0); Button("Move Down") { model.book.move(id, before: i + 2 < g.sessions.count ? g.sessions[i + 2] : nil, to: g.id) }.disabled(i + 1 >= g.sessions.count)
        Menu("Move to Group") { ForEach(model.book.groups.filter { $0.id != g.id && $0.host == g.host }) { x in Button(x.name) { model.book.move(id, before: nil, to: x.id) } }; Divider(); Button("New Group") { let n = model.book.newGroup(on: g.host); model.book.move(id, before: nil, to: n); model.renaming = n } }
        Menu("Profile") { ForEach(model.settings.profiles) { p in Button((model.profile(of: id).id == p.id ? "✓ " : "") + p.name) { model.setProfile(p.id, for: id) } } }
        Divider(); Button("Restart…") { model.propose(.restart(id)) }; Button("Delete…", role: .destructive) { model.propose(.delete(id)) }
    }
    private func row(_ id: String, _ g: MacGroup) -> some View {
        let s = model.status[id], on = model.book.chosen == id, shown = model.layout?.sessions.contains(id) == true, shape = RoundedRectangle(cornerRadius: t.control)
        let near = model.reach(id), tone: UInt32, state: String
        switch (near, s?.state) {
        case (.away, _): tone = t.muted; state = "away"
        case (.coming, _): tone = t.warn; state = "reconnecting"
        case (_, .running): tone = t.good; state = model.title(model.profile(of: id).rowParts, id)
        case (_, .ended): tone = t.warn; state = "ended"
        case (_, .gone): tone = t.muted; state = "not running"
        default: tone = t.muted; state = "…"
        }
        return HStack(spacing: 8) {
            Circle().fill(Color(hex: tone)).frame(width: 7, height: 7).overlay(Circle().strokeBorder(Color(hex: t.onPrimary).opacity(on ? 0.7 : 0), lineWidth: 1))
            if model.renaming == id { field(id, s?.info.name ?? "") } else { Text(s?.info.name ?? model.book.far?[id]?.name ?? "…").lineLimit(1) }
            if model.rang.contains(id) { Image(systemName: "bell.fill").font(.system(size: 9)).foregroundStyle(Color(hex: t.warn)).accessibilityLabel("Rang") } else if model.news.contains(id) { Circle().fill(Color(hex: t.accent)).frame(width: 5, height: 5).accessibilityLabel("New output") }
            if s?.info.isPrivate == true { Image(systemName: "eye.slash").font(.system(size: 9)).accessibilityLabel("Private") }
            Spacer(minLength: 4); Text(state).font(.system(size: 10.5, design: t.native ? .default : .monospaced)).lineLimit(1).foregroundStyle(Color(hex: on ? t.onPrimary : t.muted))
        }.font(.system(size: 12.5, weight: on ? .semibold : .regular)).foregroundStyle(Color(hex: on ? t.onPrimary : t.text)).padding(.horizontal, 8).frame(height: 26).background(on ? Color(hex: t.primary) : shown ? t.track : .clear, in: shape).contentShape(shape)
            .onTapGesture(count: 2) { model.renaming = id }.onTapGesture { model.choose(id) }
            .draggable("session:" + id).dropDestination(for: String.self) { d, _ in drop(d.first, before: id, group: g.id) } isTargeted: { mark(id, $0) }.overlay(alignment: .top) { edge(id) }
            .contextMenu { actions(id, g) }
            .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityAction { model.choose(id) }
    }
}
