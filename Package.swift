// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Scintora",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Scintora", targets: ["ScintoraApp"]),
        .executable(name: "scintora-holder", targets: ["scintora-holder"]),
    ],
    targets: [
        // Ghostty's terminal library, built by scripts/build_libghostty.sh from pinned source.
        .binaryTarget(name: "GhosttyVt", path: "Vendor/GhosttyVt.xcframework"),
        // Sessions, Macs, themes, settings and the picture of a screen. No windows, network or AI.
        .target(name: "ScintoraCore"),
        // Terminal behaviour behind one protocol. No Metal and no SwiftUI.
        .target(name: "ScintoraEngine", dependencies: ["ScintoraCore", "GhosttyVt"]),
        // Glyph atlas and the instanced Metal cell renderer. Knows nothing of shells or network.
        .target(name: "ScintoraRender", dependencies: ["ScintoraCore"]),
        // Starts a program that owns its terminal. Swift has no call for that.
        .target(name: "CScintoraPTY"),
        // Pseudo-terminals, the per-session holder, its protocol and the login item. No SwiftUI and no AI.
        .target(name: "ScintoraHolder", dependencies: ["ScintoraCore", "ScintoraEngine", "ScintoraNet", "CScintoraPTY"]),
        // Links to other Macs: pairing, encryption, every port at once, and numbered messages that outlive a cable. No windows, no Metal, no pseudo-terminals.
        .target(name: "ScintoraNet", dependencies: ["ScintoraCore"]),
        // Finds local models and talks to them, tells English from commands, completes, and says what is risky. No windows, no Metal, no pseudo-terminals.
        .target(name: "ScintoraAI"),
        // Cross-app v1 Suite Bridge: scintora:// URLs and private local JSON socket. Never auto-runs commands.
        .target(name: "ScintoraBridge", dependencies: ["ScintoraCore"]),
        // The window, themes and the AppKit terminal view.
        .target(name: "ScintoraUI", dependencies: ["ScintoraCore", "ScintoraAI", "ScintoraEngine", "ScintoraRender", "ScintoraNet", "ScintoraHolder", "ScintoraBridge"]),
        .executableTarget(name: "ScintoraApp", dependencies: ["ScintoraUI"]),
        // Its Info.plist is part of the program, so that macOS can say why it asks for the local network.
        .executableTarget(name: "scintora-holder", dependencies: ["ScintoraCore", "ScintoraHolder"], exclude: ["Info.plist"], linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist", "-Xlinker", Context.packageDirectory + "/Sources/scintora-holder/Info.plist"])]),
        // Drives the update gate from scripts. It is never put in the app.
        .executableTarget(name: "scintora-gate", dependencies: ["ScintoraHolder"]),
        // Makes the pictures and the icon from invented sessions. It is never put in the app either.
        .executableTarget(name: "scintora-shots", dependencies: ["ScintoraUI"]),
        .testTarget(name: "ScintoraCoreTests", dependencies: ["ScintoraCore"]),
        .testTarget(name: "ScintoraEngineTests", dependencies: ["ScintoraEngine"]),
        .testTarget(name: "ScintoraRenderTests", dependencies: ["ScintoraRender", "ScintoraEngine"]),
        .testTarget(name: "ScintoraHolderTests", dependencies: ["ScintoraHolder", "scintora-holder"]),
        .testTarget(name: "ScintoraNetTests", dependencies: ["ScintoraNet", "ScintoraHolder", "scintora-holder"]),
        .testTarget(name: "ScintoraAITests", dependencies: ["ScintoraAI"]),
        .testTarget(name: "ScintoraBridgeTests", dependencies: ["ScintoraBridge", "ScintoraCore"]),
        .testTarget(name: "ScintoraUITests", dependencies: ["ScintoraUI", "ScintoraAI", "ScintoraEngine", "ScintoraBridge", "scintora-holder"]),
    ],
    swiftLanguageModes: [.v6]
)

