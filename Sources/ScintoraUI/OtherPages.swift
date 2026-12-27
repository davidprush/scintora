// The Macs page. It shows this Mac now, and the choices for links between Macs that a later version uses.
import SwiftUI
import ScintoraCore
import ScintoraHolder
import ScintoraRender

struct MacsPage: View {
    let model: AppModel
    @Environment(\.look) private var t
    var body: some View {
        ScrollView { VStack(spacing: 12) {
            Panel(model.macName, "this Mac") {
                Row("Sessions") { Text("\(model.running) running of \(model.status.count)") }; Row("Helper", "It keeps sessions running while the app is closed.") { Text(model.helperWords) }
                Row("macOS") { Text(ProcessInfo.processInfo.operatingSystemVersion.words) }
            }
            Panel("Other Macs", "a later version") { Words("This version works with this Mac only. Sessions shared live between Macs come in a later version.") }
        }.frame(maxWidth: 720).frame(maxWidth: .infinity) }
    }
}
extension OperatingSystemVersion { var words: String { "\(majorVersion).\(minorVersion)" + (patchVersion > 0 ? ".\(patchVersion)" : "") } }
extension AppModel { var helperWords: String { switch helper { case .starting: "Starting"; case .loginItem: "Running as a login item"; case .direct: "Running until the Mac restarts"; case .failed(let s): s } } }
extension TerminalFont { @MainActor static let automatic = TerminalFont().name }
