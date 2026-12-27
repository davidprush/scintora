import Foundation
import ScintoraCore
import ScintoraUI

let args = CommandLine.arguments
if args.contains("--self-check") {
    exit(SelfCheck.run(json: args.contains("--json")))
}
if args.contains("--version") {
    print("Scintora \(ScintoraVersion.number)")
    exit(0)
}
AppDelegate.run()
