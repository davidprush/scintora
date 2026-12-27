// AI & Models in Settings: what was found on this Mac, which model answers, and how careful the prompt bar is.
import SwiftUI
import ScintoraAI
import ScintoraCore

struct ModelsPage: View {
    @Bindable var model: AppModel
    @Environment(\.look) private var t
    @State private var opened: Runner?
    private var ai: Binding<AISettings> { $model.settings.ai }
    private var usable: [RunnerReport] { model.reports.filter { !$0.models.isEmpty } }
    var body: some View {
        let a = model.settings.ai
        Panel("Models on this Mac", looked) {
            if a.noModelsHere { Words("Models are turned off on this Mac. Scintora does not look for them, and starts none.") } else {
                ForEach(model.reports) { r in runner(r) }
                if !model.reports.isEmpty, !model.reports.contains(where: { $0.runner == .other }) { runner(RunnerReport(.other, .off, "Any OpenAI-compatible address that you type in")) }
                if model.reports.isEmpty { Words(model.isLooking ? "Looking…" : "Nothing was looked for yet.") }
                Row("Look again", "Reads lists and folders only. No model is loaded, and no program is started.") { HStack(spacing: 8) { if model.isLooking { ProgressView().controlSize(.mini) }; Button("Refresh") { model.lookForModels() }.buttonStyle(Push()).disabled(model.isLooking) } }
            }
        }
        Panel("The model that answers") {
            Row("Model", chosenNote) { menu }.disabled(a.noModelsHere)
            Pick("Unload it when idle for", "For models that Scintora starts, and for Ollama and LM Studio.", [1, 5, 15, 60].map { ($0, "\($0) min") }, ai.idleMinutes)
            Switch("Share what is on the screen", "The last 40 lines of the session go with the question. What looks like a password or a key is taken out first.", ai.sharesOutput)
            Switch("No models on this Mac", "Nothing is looked for and nothing is started.", ai.noModelsHere)
            HStack(alignment: .firstTextBaseline, spacing: 7) { Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(Color(hex: t.good)); Text("100% local — no cloud telemetry or external API calls unless you explicitly configure one.").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color(hex: t.text2)).fixedSize(horizontal: false, vertical: true) }.padding(.vertical, 8).accessibilityElement(children: .combine)
        }
        Panel("Prompt bar") {
            Switch("Show the prompt bar", "Without it you type straight into the shell. A program that uses the whole screen always gets all of it.", ai.promptBar)
            Pick("Ask in plain English", a.spotsPlainEnglish ? "The ASK tag shows that Return will ask the model." : "Return always runs the line as a command.", [(true, "When I type plain English"), (false, "Only with \(model.settings.shortcut(.ask).sign) or #")], ai.spotsPlainEnglish)
            Switch("Suggest while I type", "Programs, options, files, folders and lines you used before. Tab always works.", ai.suggests)
        }
        Panel("Before a risky command runs") {
            Switch("Ask for ⌘Return", "Return alone does not run a command that can erase, that uses sudo, or that runs something it downloads.", ai.guards)
            Pick("How careful", a.strict ? "Also shutting down, force pushes, throwing away Git changes, and the like." : "Erasing, disks, sudo, open permissions, and downloads that run at once.", [(false, "Usual"), (true, "Strict")], ai.strict).disabled(!a.guards)
            Words("The check reads the line in the prompt bar. It cannot see what a script does, and it does not watch what you type straight into a program.")
        }
        Panel("Folders with models", "for MLX and GGUF files that are not in the usual places") {
            ForEach(a.folders, id: \.self) { f in Row((f as NSString).abbreviatingWithTildeInPath) { Button("Remove") { model.settings.ai.folders.removeAll { $0 == f } }.buttonStyle(Push()) } }
            Row("Add a folder") { Button("Choose…") { Files.open(folder: true) { u in if !model.settings.ai.folders.contains(u.path) { model.settings.ai.folders.append(u.path) } } }.buttonStyle(Push()) }
        }
    }
    private var looked: String { guard !model.settings.ai.noModelsHere else { return "" }; let n = model.reports.filter { [.running, .ready].contains($0.state) }.count; return model.reports.isEmpty ? "" : "\(n) ready · \(model.models.count) \(model.models.count == 1 ? "model" : "models")" + (model.lookedAt.map { " · looked at " + $0.formatted(date: .omitted, time: .shortened) } ?? "") }
    private var chosenNote: String {
        let a = model.settings.ai; if a.model.isEmpty { return "None is chosen, so nothing can be asked yet." }; guard let m = model.model else { return "It was not found. Its program may be closed." }
        if case .closed(let why) = m.way { return why }; let r = model.reports.first { $0.runner == m.runner }
        return m.runner.title + (m.size.map { " · " + $0 } ?? "") + (r?.isHere == false ? " · on another computer: what you ask leaves this Mac" : "")
    }
    private var menu: some View {
        Menu { ForEach(usable) { r in Section(r.runner.title) { ForEach(r.models) { m in Button { model.settings.ai.model = m.id } label: { Text((m.id == model.settings.ai.model ? "✓ " : "") + m.title + (m.size.map { " — " + $0 } ?? "")) }.disabled(!m.isUsable) } } }; if !model.settings.ai.model.isEmpty { Divider(); Button("None") { model.settings.ai.model = "" } } }
            label: { Text(model.settings.ai.model.isEmpty ? "Choose…" : model.model?.title ?? (model.settings.ai.model.split(separator: "|").last.map(String.init) ?? "")).lineLimit(1) }.menuStyle(.button).controlSize(.small).fixedSize().accessibilityLabel("Model")
    }

    // MARK: One runner

    private func state(_ s: RunnerReport.State) -> (String, UInt32) { switch s { case .running: ("RUNNING", t.good); case .ready: ("READY", t.good); case .installed: ("INSTALLED", t.accent); case .onDisk: ("MODELS ONLY", t.cyan); case .needsKey: ("NEEDS A KEY", t.warn); case .unavailable: ("NOT AVAILABLE", t.warn); case .missing: ("NOT FOUND", t.muted); case .off: ("OFF", t.muted) } }
    @ViewBuilder private func runner(_ r: RunnerReport) -> some View {
        let (word, tone) = state(r.state), can = r.runner.usual != nil || r.runner == .other, open = opened == r.runner
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(Color(hex: tone)).frame(width: 7, height: 7).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) { Text(r.runner.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color(hex: t.text)); Text([r.note, r.models.isEmpty ? "" : r.models.prefix(3).map(\.title).joined(separator: ", ") + (r.models.count > 3 ? " and \(r.models.count - 3) more" : "")].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Color(hex: t.muted)).lineLimit(1).truncationMode(.middle) }
                Spacer(minLength: 8); if let a = r.address { Text(a.replacingOccurrences(of: "http://", with: "")).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(hex: t.muted)).lineLimit(1) }
                Chip(word, tone); if can { Button(open ? "Done" : "Address…") { opened = open ? nil : r.runner }.buttonStyle(Push()) }
            }.frame(minHeight: 38).accessibilityElement(children: .contain).accessibilityLabel("\(r.runner.title), \(word.lowercased())")
            if open { ServerFields(model: model, r: r.runner).padding(.leading, 17).padding(.bottom, 8) }
        }.overlay(alignment: .bottom) { t.line.opacity(0.65).frame(height: t.hair) }
    }
}
/// The address of a server, and its key if it wants one.
struct ServerFields: View {
    let model: AppModel, r: Runner
    @Environment(\.look) private var t
    @State private var key = ""
    private var address: Binding<String> { let m = model, k = r.rawValue; return Binding { m.settings.ai.addresses[k] ?? "" } set: { m.settings.ai.addresses[k] = $0.isEmpty ? nil : $0 } }
    var body: some View {
        let typed = address.wrappedValue, a = Address(typed), has = model.settings.ai.keyed.contains(r.rawValue)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) { Text("Address or port").frame(width: 104, alignment: .leading); Entry(r.usual ?? "http://127.0.0.1:8000", address, mono: true, width: 260); if !typed.isEmpty { Button("Usual") { address.wrappedValue = "" }.buttonStyle(Push()) } }
            HStack(spacing: 8) { Text("Key, if it wants one").frame(width: 104, alignment: .leading); SecureField(has ? "saved in the keychain" : "none", text: $key).textFieldStyle(.plain).font(.system(size: 12)).padding(.horizontal, 8).frame(width: 260, height: 24).background(t.well, in: RoundedRectangle(cornerRadius: t.control)).onSubmit(save); Button("Save", action: save).buttonStyle(Push()).disabled(key.isEmpty); if has { Button("Remove") { key = ""; save() }.buttonStyle(Push()) } }
            if !typed.isEmpty, a == nil { note("This is not an address.") } else if let a, !a.isHere { note("This is another computer. What you ask it leaves this Mac" + (a.url.scheme == "http" ? ", and without https it is not encrypted." : ".")) }
        }.font(.system(size: 11.5)).foregroundStyle(Color(hex: t.text2))
    }
    private func note(_ s: String) -> some View { HStack(spacing: 6) { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)); Text(s) }.foregroundStyle(Color(hex: t.warn)) }
    private func save() { let k = r.rawValue; guard KeyChest.write(k, key) else { model.problem = "The key could not be saved in the keychain."; return }; let on = !key.isEmpty; key = ""; model.settings.ai.keyed.removeAll { $0 == k }; if on { model.settings.ai.keyed.append(k) }; model.lookForModels() }
}
