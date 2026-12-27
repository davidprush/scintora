// The helper. "agent" is the login item; "hold <session>" keeps one session.
import Foundation
import ScintoraCore
import ScintoraHolder

let arguments = Array(CommandLine.arguments.dropFirst())
signal(SIGPIPE, SIG_IGN); signal(SIGHUP, SIG_IGN)
do {
    let places = Places.standard
    switch arguments.first {
    case "agent": let a = try Agent(places: places, launchd: arguments.contains("--launchd")) { exit(0) }; withExtendedLifetime(a) { dispatchMain() }
    case "hold" where arguments.count == 2: let h = try SessionHolder(id: arguments[1], places: places) { exit(0) }
        signal(SIGTERM, SIG_IGN); let down = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated)); down.setEventHandler { h.goDown(); exit(0) }; down.resume(); withExtendedLifetime((h, down)) { dispatchMain() }
    default: print("scintora-holder \(ScintoraVersion.number) keeps Scintora's sessions running. The app starts it; there is nothing to run by hand."); exit(arguments.isEmpty ? 0 : 64)
    }
} catch { FileHandle.standardError.write(Data("scintora-holder: \(error)\n".utf8)); exit(1) }
