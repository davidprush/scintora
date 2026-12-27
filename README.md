# Scintora

A native terminal for Apple Silicon Macs whose sessions keep running when the app closes.

Swift, SwiftUI and Metal. MIT licence. macOS 15 or later.

> This is version 0.1.0, the foundation. Local AI at the prompt, suggestions and sessions shared live between Macs are planned and are not in it yet.

## What it does

- **Sessions stay.** Quit, crash or update the app and your shells, builds and monitors go on. Open it again and the same screen and scrollback are there. Restarting the Mac or logging out does end programs.
- **Nothing ends by accident.** Only Restart and Delete end a program. Both name it and ask first.
- **Fast drawing.** Text comes from a glyph atlas on the GPU, and only rows that changed are built again. An idle window draws nothing.
- **Standard terminal behaviour** from [libghostty-vt](https://github.com/ghostty-org/ghostty), Ghostty's own engine.
- **Settings are in the app.** There is no config file.
- **Four themes:** Dark, Light, HUDdy and HUDdy Slate, or follow the system.

## Install

1. Open the DMG and drag Scintora to Applications.
2. Open it. The app is signed ad hoc and not notarized, so macOS stops it the first time. Open **System Settings › Privacy & Security**, find Scintora and choose **Open Anyway**.

To update, drag the new version over the old one. Sessions keep running.

To remove it, choose **Settings › End All and Remove…** first. That ends every session and takes the login item away. Then put the app in the Trash.

## Keys

| Key | What it does |
| --- | --- |
| ⌘T | New session |
| ⌘1 to ⌘9 | Go to a session |
| ⇧⌘[ and ⇧⌘] | Previous and next session |
| ⌘K | Clear the screen and scrollback |
| ⌘. | Interrupt the program |
| ⌘+ ⌘- ⌘0 | Text size |
| Shift-drag | Select text while a program uses the mouse |

## How sessions stay

A login item for your account only, with no administrator password, starts one small process for each session. That process owns the shell and the screen. The app is a window onto it.

macOS ties an app's bundled login item to the exact signature of its helper, and an ad-hoc signature changes with every build. So Scintora copies its helper to `~/Library/Application Support/Scintora/Helper`, in a folder named after its contents, and starts it with a LaunchAgent. An update adds a new copy. Running sessions stay on the copy they started with, and new sessions use the new one. The sockets are private to your account.

## Build

Needs Xcode 26 or later with Swift 6.2.

```sh
swift test                       # every test
scripts/bundle.sh                # Scintora.app in a DMG, in dist/
scripts/build_libghostty.sh      # only to rebuild the vendored engine from source
scripts/update_gate.sh /tmp/gate # quitting, a crash and two updates with real DMGs
scripts/check_private.sh         # nothing private in the files or history
```

| Module | Job |
| --- | --- |
| ScintoraCore | Sessions, themes, settings and the picture of a screen |
| ScintoraEngine | Terminal behaviour behind one protocol |
| ScintoraRender | Metal cells, glyph atlas, fonts |
| ScintoraHolder | Pseudo-terminals, the per-session process, its protocol and the login item |
| ScintoraUI | The window and the terminal view |

## Privacy

No account, telemetry or network traffic.

## Licence

MIT. Included parts and their licences are listed in [NOTICE](NOTICE).
