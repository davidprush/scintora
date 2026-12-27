// The window: title bar, header with the three pages, side list, action row, the page, and the bar at the bottom.
import SwiftUI
import ScintoraCore

public struct MainView: View {
    @Bindable var model: AppModel
    public init(_ m: AppModel) { model = m }
    public var body: some View {
        let t = model.theme
        VStack(spacing: 0) {
            if model.chrome.showsTopBar || model.page != .terminal {
                VStack(spacing: 0) { Text("Scintora — \(model.page.rawValue)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: t.text2)).frame(maxWidth: .infinity).frame(height: 31); header }.background(Backing(.bar))
            }
            HStack(spacing: 0) {
                if model.page == .terminal, model.chrome.showsSidebar {
                    Sidebar(model: model)
                        .padding(.horizontal, 12)
                        .padding(.top, model.chrome.showsTopBar ? 11 : 32)
                        .padding(.bottom, 11)
                        .frame(width: model.sidebarWidth)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .background(Backing(.side))
                    SidebarDivider(model: model)
                } else if model.page == .settings {
                    SettingsSide(model: model)
                        .padding(.horizontal, 12).padding(.vertical, 11)
                        .frame(width: 240).frame(maxHeight: .infinity, alignment: .top)
                        .background(Backing(.side))
                    t.line.frame(width: t.hair)
                }
                VStack(spacing: 0) {
                    if model.page != .macs {
                        Group { if model.page == .terminal { TerminalStrip(model: model) } else { SettingsStrip(model: model) } }
                            .padding(.leading, (model.page == .terminal && !model.chrome.showsTopBar && !model.chrome.showsSidebar) ? 80 : 13)
                            .padding(.trailing, 13)
                            .frame(height: 41)
                        t.line.frame(height: t.hair)
                    }
                    Group { switch model.page { case .terminal: TerminalPage(model: model); case .macs: MacsPage(model: model); case .settings: SettingsPage(model: model) } }.padding(.horizontal, 13).padding(.vertical, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            bottom
        }
        .animation(.easeInOut(duration: 0.16), value: model.chrome)
        .background(Backing(.window)).background(WindowLook(dark: t.dark))
        .overlay { if model.pairing { PairSheet(model: model) } }.environment(\.look, t).environment(\.awake, model.still).environment(\.colorScheme, t.dark ? .dark : .light).tint(Color(hex: t.accent)).ignoresSafeArea().transformEnvironment(\.controlActiveState) { if model.still { $0 = .key } }
        .alert(model.question.map { model.words($0).title } ?? "", isPresented: Binding { model.question != nil } set: { if !$0 { model.question = nil } }, presenting: model.question) { q in
            Button(model.words(q).button, role: .destructive) { model.answer(q) }; Button("Cancel", role: .cancel) {}
        } message: { Text(model.words($0).text) }
        .alert("Let “\(model.asking?.name ?? "")” type here?", isPresented: Binding { model.asking != nil && !model.still } set: { _ in }, presenting: model.asking) { m in
            Button("Allow") { model.allow(m.id, .types) }; Button("Watch Only", role: .cancel) { model.allow(m.id, .watches) }
        } message: { _ in Text("It can then type and run commands in the sessions of this Mac. What was typed so far waits for your answer. You can change this on the Macs page at any time.") }
        .alert("That did not work", isPresented: Binding { model.problem != nil } set: { if !$0 { model.problem = nil } }, presenting: model.problem) { _ in Button("OK") {} } message: { Text($0) }
        .alert("Settings", isPresented: Binding { model.notice != nil } set: { if !$0 { model.notice = nil } }, presenting: model.notice) { _ in Button("OK") {} } message: { Text($0) }
    }
    private var header: some View {
        let t = model.theme
        return ZStack {
            HStack(spacing: 10) {
                Mark().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 0) { Text(t.native ? "Scintora" : "SCINTORA").font(.system(size: 17, weight: .bold, design: t.native ? .default : .monospaced)).foregroundStyle(Color(hex: t.text)); Text("terminal sessions that stay").font(.system(size: 10.5)).foregroundStyle(Color(hex: t.muted)) }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    if model.page == .settings { HStack(spacing: 6) { Circle().fill(Color(hex: t.good)).frame(width: 7, height: 7); Text("SAVED AUTOMATICALLY") }; Text("NO CONFIG FILE") }
                    else { HStack(spacing: 6) { Circle().fill(Color(hex: helper.tone(t))).frame(width: 7, height: 7); Text(helper.text) }.accessibilityElement(children: .combine); Text("THIS MAC · \(model.macName.uppercased())").lineLimit(1) }
                }.font(t.label(10)).foregroundStyle(Color(hex: t.muted))
            }
            HStack(spacing: 4) { ForEach(AppModel.Page.allCases, id: \.self) { p in
                let on = model.page == p, shape = RoundedRectangle(cornerRadius: t.control)
                Button { model.page = p } label: { Text(t.native ? p.rawValue : p.rawValue.uppercased()).font(.system(size: 12, weight: .semibold, design: t.native ? .default : .monospaced)).foregroundStyle(Color(hex: on ? t.onPrimary : t.text2)).padding(.horizontal, 11).frame(height: 26).background(on ? Color(hex: t.primary) : .clear, in: shape).contentShape(shape) }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            } }
        }.padding(.horizontal, 14).frame(height: 55).overlay(alignment: .bottom) { t.line.frame(height: t.hair) }
    }
    private var helper: (text: String, tone: (Theme) -> UInt32) {
        switch model.helper { case .starting: ("STARTING", { $0.warn }); case .loginItem, .direct: ("SESSIONS STAY ON", { $0.good }); case .failed: ("HELPER NOT RUNNING", { $0.bad }) }
    }
    private var bottom: some View {
        let t = model.theme, p = model.profile(of: model.book.chosen), f = model.font(of: p)
        func item(_ a: String, _ b: String) -> some View { HStack(spacing: 5) { Text(a).font(t.label(10, .bold)).foregroundStyle(Color(hex: t.text2)); Text(b).font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)) }.lineLimit(1).accessibilityElement(children: .combine) }
        return HStack(spacing: 18) {
            item("SESSIONS", "\(model.running) running"); item("HELPER", { switch model.helper { case .starting: "starting"; case .loginItem: "login item"; case .direct: "until restart"; case .failed: "stopped" } }())
            if !model.net.macs.isEmpty { item("MACS", "\(model.macs) of \(model.net.macs.count) connected") }
            item("PROFILE", p.name); item("FONT", "\(f.name) \(f.size.formatted()) pt"); item("MODEL", model.modelWords); Spacer(); item("THEME", model.settings.general.theme == .system ? "System · macOS \(model.macIsDark ? "dark" : "light")" : model.theme.name)
        }.padding(.horizontal, 14).frame(height: 29).background(Backing(.bar)).overlay(alignment: .top) { t.line.frame(height: t.hair) }
    }
}

/// Crisp 1 pt vertical sidebar divider with a comfortable 8 pt hit target, NSCursor.resizeLeftRight on hover,
/// smooth clamped dragging (170–380 pt), and double-click to reset to the default width.
private struct SidebarDivider: View {
    let model: AppModel
    @Environment(\.look) private var t
    @State private var dragStart: Double?
    @State private var hovered = false

    var body: some View {
        ZStack {
            t.line.frame(width: hovered || dragStart != nil ? max(t.hair, 1.5) : t.hair)
                .overlay(hovered || dragStart != nil ? Color(hex: t.accent).opacity(0.55) : .clear)
        }
        .frame(width: t.hair)
        .overlay {
            ZStack {
                Color.clear
                ResizeCursorView()
            }
            .frame(width: 8)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .onHover { on in
                hovered = on
                if on { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .onTapGesture(count: 2) {
                model.resetSidebarWidth()
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { d in
                        let base = dragStart ?? model.sidebarWidth
                        if dragStart == nil { dragStart = base }
                        model.previewSidebarWidth(base + d.translation.width)
                    }
                    .onEnded { d in
                        let base = dragStart ?? model.sidebarWidth
                        dragStart = nil
                        model.commitSidebarWidth(base + d.translation.width)
                    }
            )
            .accessibilityLabel("Resize Sessions Sidebar")
            .help("Drag to resize Sessions sidebar. Double-click to reset.")
        }
        .zIndex(10)
    }
}
