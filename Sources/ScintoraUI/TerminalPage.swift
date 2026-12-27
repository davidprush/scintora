// Sessions at the side, grouped by Mac and dragged into any order, and the chosen one beside them.
import SwiftUI
import ScintoraCore
import ScintoraHolder

struct TerminalPage: View {
    let model: AppModel
    @Environment(\.look) private var t
    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model).frame(width: 249).background(Color(hex: t.side)).overlay(alignment: .trailing) { t.line.frame(width: t.hair) }
            VStack(spacing: 0) { strip; screen.padding(.horizontal, 8).padding(.bottom, 8).padding(.top, 8) }
        }.frame(maxHeight: .infinity)
    }
    private var strip: some View {
        let s = model.chosen
        return HStack(spacing: 7) {
            if let s {
                Chip("SESSION · \(s.info.name.uppercased())", t.accent)
                switch s.state { case .running: Chip(s.program.isEmpty ? "RUNNING" : "RUNNING · \(s.program.uppercased())", t.good); case .ended(let c): Chip("ENDED · \(c)", t.warn); case .gone: Chip("NOT RUNNING", t.bad) }
                let n = s.viewers.filter(\.view).count; if n > 1 { Chip("LIVE IN \(n) WINDOWS", t.cyan) }
            }
            Spacer(minLength: 8)
            Button("^C") { model.interrupt() }.help("Interrupt the program").accessibilityLabel("Interrupt").disabled(s?.state != .running)
            Button("Clear") { model.clear() }.help("Clear the screen and its scrollback. Nothing is ended.").disabled(model.feed == nil)
            Button("Reset Display") { model.resetDisplay() }.help("Put a garbled screen right. Nothing is ended.").disabled(model.feed == nil)
            Button("Restart…") { if let s { model.question = .restart(s.id) } }.help("End the program and start a new shell").disabled(s == nil)
        }.buttonStyle(Push()).padding(.horizontal, 10).frame(height: 41).background(Color(hex: t.window)).overlay(alignment: .bottom) { t.line.frame(height: t.hair) }
    }
    private var screen: some View {
        let shape = RoundedRectangle(cornerRadius: t.corner), s = model.chosen
        return VStack(spacing: 0) {
            ZStack { TerminalPane(model: model); if case .failed(let why) = model.helper { note("The helper is not running", why, "Try Again") { model.begin() } } else if let s, s.state == .gone { note("“\(s.info.name)” is not running", "Restarting the Mac or logging out ends every program. The session can start again in the same folder.", "Start Again") { model.reopen(s.id) } } else if model.helper != .starting, model.book.chosen == nil { note("No sessions", "A session keeps running when this window closes.", "New Session") { model.new() } } }
            HStack { Text(s.map { "PTY: \($0.info.command.isEmpty ? "login shell" : $0.info.command.joined(separator: " ")) · UTF-8 · \($0.size.columns) × \($0.size.rows)" } ?? "No session").lineLimit(1); Spacer(); Text("⌘T New · ⌘K Clear · ⌘1–9 Go to").lineLimit(1) }
                .font(.system(size: 10.5, design: t.native ? .default : .monospaced)).foregroundStyle(Color(hex: t.muted)).padding(.horizontal, 11).frame(height: 27).background(Color(hex: t.terminal.back)).overlay(alignment: .top) { t.line.frame(height: t.hair) }
        }.background(Color(hex: t.terminal.back)).clipShape(shape).overlay(shape.strokeBorder(t.line, lineWidth: t.hair))
    }
    private func note(_ a: String, _ b: String, _ button: String, _ f: @escaping () -> Void) -> some View {
        VStack(spacing: 9) { Text(a).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(hex: t.text)); Text(b).font(.system(size: 12)).foregroundStyle(Color(hex: t.text2)).multilineTextAlignment(.center).textSelection(.enabled); Button(button, action: f).buttonStyle(Push(strong: true)) }
            .padding(22).frame(maxWidth: 420).background(Color(hex: t.card), in: RoundedRectangle(cornerRadius: t.corner)).overlay(RoundedRectangle(cornerRadius: t.corner).strokeBorder(t.line, lineWidth: t.hair))
    }
}

struct Sidebar: View {
    let model: AppModel
    @Environment(\.look) private var t
    @State private var over: String?
    @FocusState private var naming: Bool
    @State private var name = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("SESSIONS · \(model.book.groups.reduce(0) { $0 + $1.sessions.count })").font(t.label(10.5)).foregroundStyle(Color(hex: t.muted)).padding(.horizontal, 2).padding(.bottom, 9).accessibilityAddTraits(.isHeader)
            ScrollView { VStack(alignment: .leading, spacing: 6) { ForEach(model.book.groups) { g in group(g) } }.frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.automatic)
            Button("+ Session") { model.new() }.buttonStyle(Push()).padding(.vertical, 10).disabled({ if case .failed = model.helper { true } else { model.helper == .starting } }())
            VStack(alignment: .leading, spacing: 6) {
                Text("SESSIONS STAY ON").font(t.label(10)).foregroundStyle(Color(hex: t.text2))
                Text("Closing, quitting or updating Scintora ends nothing. Only Restart… and Delete… do, and both ask first.").font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) { Chip("local PTY", t.good); Chip("theme synced", t.accent) }
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: t.card).opacity(0.6), in: RoundedRectangle(cornerRadius: t.control)).overlay(RoundedRectangle(cornerRadius: t.control).strokeBorder(t.line, lineWidth: t.hair))
        }.padding(.horizontal, 12).padding(.vertical, 11)
    }
    @ViewBuilder private func group(_ g: MacGroup) -> some View {
        Button { model.book.setOpen(g.id, !g.open) } label: {
            HStack(spacing: 5) { grip; Image(systemName: g.open ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .bold)); Text(g.name.uppercased()).font(t.label(10, .bold)).lineLimit(1); Spacer(); Text(g.id == SessionBook.here ? "this Mac" : "").font(.system(size: 10)) }.foregroundStyle(Color(hex: t.text2)).frame(height: 20).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(g.name), \(g.sessions.count) sessions, \(g.open ? "open" : "closed")")
            .draggable("mac:" + g.id).dropDestination(for: String.self) { s, _ in drop(s.first, before: nil, group: g.id) } isTargeted: { mark("mac:" + g.id, $0) }.overlay(alignment: .top) { edge("mac:" + g.id) }
        if g.open { ForEach(g.sessions, id: \.self) { id in row(id, g) }; Color.clear.frame(height: 6).contentShape(Rectangle()).dropDestination(for: String.self) { s, _ in drop(s.first, before: nil, group: g.id, last: true) } isTargeted: { mark("end:" + g.id, $0) }.overlay(alignment: .top) { edge("end:" + g.id) } }
    }
    private var grip: some View { Text("⠿").font(.system(size: 9)).foregroundStyle(Color(hex: t.muted)).accessibilityHidden(true) }
    private func edge(_ k: String) -> some View { Color(hex: t.accent).frame(height: 2).opacity(over == k ? 1 : 0).offset(y: -3) }
    private func mark(_ k: String, _ on: Bool) { if on { over = k } else if over == k { over = nil } }
    private func drop(_ s: String?, before: String?, group: String, last: Bool = false) -> Bool {
        over = nil; guard let s, let i = s.firstIndex(of: ":") else { return false }; let kind = s[..<i], id = String(s[s.index(after: i)...])
        if kind == "mac" { return model.book.moveGroup(id, before: group) }
        guard kind == "session", model.book.group(of: id)?.id == group else { return false }
        return model.book.move(id, before: last ? nil : before ?? model.book.group(of: id)?.sessions.first)
    }
    private func row(_ id: String, _ g: MacGroup) -> some View {
        let s = model.status[id], on = model.book.chosen == id, shape = RoundedRectangle(cornerRadius: t.control), i = g.sessions.firstIndex(of: id) ?? 0
        let tone: UInt32 = switch s?.state { case .running: t.good; case .ended: t.warn; default: t.muted }, state = switch s?.state { case .running: s?.program ?? ""; case .ended: "ended"; case .gone: "not running"; case nil: "" }
        return HStack(spacing: 8) {
            Circle().fill(Color(hex: tone)).frame(width: 7, height: 7).overlay(Circle().strokeBorder(Color(hex: t.onPrimary).opacity(on ? 0.7 : 0), lineWidth: 1))
            if model.renaming == id { TextField("Name", text: $name).textFieldStyle(.plain).focused($naming).onSubmit { model.rename(id, name) }.onExitCommand { model.renaming = nil }.onAppear { name = s?.info.name ?? ""; naming = true } }
            else { Text(s?.info.name ?? "…").lineLimit(1) }
            Spacer(minLength: 4); Text(state).font(.system(size: 10.5, design: t.native ? .default : .monospaced)).opacity(0.85).lineLimit(1).foregroundStyle(Color(hex: on ? t.onPrimary : t.muted))
        }.font(.system(size: 12.5, weight: on ? .semibold : .regular)).foregroundStyle(Color(hex: on ? t.onPrimary : t.text)).padding(.horizontal, 8).frame(height: 26).background(on ? Color(hex: t.primary) : .clear, in: shape).contentShape(shape)
            .onTapGesture(count: 2) { model.renaming = id }.onTapGesture { model.choose(id) }
            .draggable("session:" + id).dropDestination(for: String.self) { d, _ in drop(d.first, before: id, group: g.id) } isTargeted: { mark(id, $0) }.overlay(alignment: .top) { edge(id) }
            .contextMenu {
                Button("Rename") { model.renaming = id }; Button("Move Up") { model.book.move(id, before: g.sessions[i - 1]) }.disabled(i == 0); Button("Move Down") { model.book.move(id, before: i + 2 < g.sessions.count ? g.sessions[i + 2] : nil) }.disabled(i + 1 >= g.sessions.count)
                Divider(); Button("Restart…") { model.question = .restart(id) }; Button("Delete…", role: .destructive) { model.question = .delete(id) }
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityAction { model.choose(id) }
    }
}
