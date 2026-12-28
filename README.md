# Scintora

> **Scintora is a native terminal for Apple Silicon Macs whose sessions keep running when the app quits, crashes or is updated and come back after a restart, with plain-English commands from a local AI model and live-mirrored sessions on paired Macs.**

![Version](https://img.shields.io/github/v/release/davidprush/scintora?label=version)
![Platform](https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-000000)
![Swift](https://img.shields.io/badge/Swift-6%20%7C%20SwiftUI-F05138)
![License](https://img.shields.io/github/license/davidprush/scintora)

![Scintora 1.2.1 in the Dark theme with blurred glass translucency: the Sessions sidebar, command blocks and the prompt bar](docs/screenshots/scintora-1.2.1-dark-blur.png)

## At a Glance

| Field | Value |
| --- | --- |
| Current Release | `v1.2.1` |
| Platform | macOS 15+ (Apple Silicon / `arm64` only) |
| Stack | Swift 6, SwiftUI, AppKit, Metal glyph atlas, libghostty-vt 1.1.0 (userland, no sudo) |
| CLI Helper | `scintora-holder` (per-session helper that owns the pseudo-terminals); `Scintora --version` and `Scintora --self-check` |
| Local Data | `~/Library/Application Support/Scintora/` |
| License | MIT (see [LICENSE](LICENSE) and [NOTICE](NOTICE)) |

## Why Scintora

Scintora is for people who keep long builds, monitors and remote shells open and do not want to lose them when a terminal window closes or an app updates. A small per-user helper owns each session, a local model can turn plain English into a command you review before it runs, and paired Macs share the same live session over encrypted links. It is not a cloud service: there is no account, no telemetry, and no model is loaded until you ask something.

## Features

- **Native Apple Silicon app.** Swift, SwiftUI and AppKit, with a Metal renderer that keeps glyphs in a GPU
  atlas and rebuilds only the rows that changed. An idle window draws nothing. Terminal behaviour comes from
  [libghostty-vt](https://github.com/ghostty-org/ghostty) 1.1.0.
- **Glass translucency.** Dark and Light use the macOS materials, so the desktop shows softly through the
  window. Four themes: Dark, Light, HUDdy and HUDdy Slate, or follow the system. A profile can make the
  terminal itself see-through, with an optional background picture.
- **100% GUI Settings.** Profiles, text, window, tabs, shell, keyboard, shortcuts, scrollback, AI, network,
  security and advanced options, in searchable sections that apply as you change them. Colours can be
  imported from Terminal, iTerm2 and Ghostty, and profiles can be exported and imported.
- **A prompt bar like a Mac text field.** Click anywhere in the line, move the cursor into the middle of it,
  select, undo, and write several lines. Suggestions for programs, options, files, folders and earlier lines
  appear in a list at the cursor. Programs that use the whole screen get all of it.
- **Plain English.** Say what you want, and the chosen local model writes the command into the prompt bar
  with a short explanation. You can edit it. It never runs by itself. Risky commands (erasing, disks, sudo,
  downloads piped straight into a shell) need **⌘Return**, and the bar says why.
- **Persistent sessions.** A per-user helper keeps every pseudo-terminal while the app is closed, crashes or
  is updated. After the Mac restarts, sessions return with their scrollback in the same folder, and btop,
  top and htop start again. Any other command is placed at the prompt and waits for you to press Return.
- **Live-mirrored sessions across Macs.** Pair with a 6-digit short authentication string (SAS). Both Macs
  see the same screen, scrollback, title, folder and prompt line. Links fail over automatically in the order
  Thunderbolt → Ethernet → Wi-Fi, or an order you choose, with no line lost.
- **Smooth pixel scrolling.** Trackpad gestures scroll the scrollback pixel by pixel, one to one with
  native macOS momentum, at up to 120 Hz on ProMotion displays. Mouse-wheel notches, Page Up / Page Down and
  jumps between command blocks ease smoothly, and snap straight to place when Reduce Motion is on.
  Full-screen programs such as `btop`, `vim` and `less` keep their usual wheel behaviour. In 1.2.1, scrolling
  up to the top of the scrollback with a mouse wheel or trackpad stops cleanly, with no jitter.
- **Discreet command blocks.** Each command and its output form a quiet block, separated by a thin hairline
  in the theme's own border colour. Click a block to select it, move between blocks with **⌘↑** and **⌘↓**,
  and right-click a block to **Copy Command**, **Copy Output**, **Copy Full Block** or **Select Block Text**.
  The shell hooks that mark each command never modify your dotfiles, and blocks stay with the session across
  quits and relaunches.
- **A layout you can shape.** Drag the Sessions sidebar between 170 and 380 pt, hide or show the sidebar
  (`⌥⌘S`) and the top bar (`⌥⌘T`), or use **Expand Terminal / Restore Panes** (`⌥⌘E`). Sidebar width,
  pane visibility, the panes remembered before expanding, the window frame, splits, the active session and
  every setting are saved atomically and restored on the next launch, even after a quick `⌘Q`.
- **Split panes and groups.** Drag sessions into any order, group them, and show several side by side.
- **Suite Bridge v1.** Companion apps can read session status, focus or open a terminal, or place a command
  in the prompt bar through `scintora://` URLs or a private local socket. A placed command is never run
  automatically.

## Screenshots

| Dark theme, blurred glass | Light theme, blurred glass |
| --- | --- |
| ![Scintora in the Dark theme with blurred glass translucency and discreet command blocks](docs/screenshots/scintora-1.2.1-dark-blur.png) | ![Scintora in the Light theme with blurred glass translucency and discreet command blocks](docs/screenshots/scintora-1.2.1-light-blur.png) |
| **Command blocks, Dark** | **Command blocks, Light** |
| ![Dark theme: subtle hairlines separate each command and its output into quiet blocks](docs/screenshots/scintora-1.2.1-dark-blocks.png) | ![Light theme: subtle hairlines separate each command and its output into quiet blocks](docs/screenshots/scintora-1.2.1-light-blocks.png) |
| **Selected command block** | **Right-click to copy a block** |
| ![Dark theme: a clicked command block is selected with a faint accent wash and a left accent bar](docs/screenshots/scintora-1.2.1-dark-block-selected.png) | ![Dark theme: right-clicking a command block offers Copy Command, Copy Output, Copy Full Block and Select Block Text](docs/screenshots/scintora-1.2.1-block-copy-menu.png) |

## Requirements & Installation

- An Apple Silicon Mac (M1 or later).
- macOS 15 or later.
- To build from source: Xcode 26 or later with Swift 6.2. The vendored libghostty-vt library is included, so
  Zig is needed only to rebuild it.

### Download the DMG (Recommended)

1. Download `Scintora-1.2.1.dmg` and `SHA256SUMS-1.2.1.txt` from the
   [Releases](https://github.com/davidprush/scintora/releases) page.
2. Check the download:

   ```sh
   shasum -a 256 -c SHA256SUMS-1.2.1.txt
   ```

3. Open the DMG and drag **Scintora** to **Applications**.
4. Open it. The app is signed ad hoc and not notarized, so macOS stops it the first time. Open
   **System Settings › Privacy & Security**, find Scintora and choose **Open Anyway**.

To update, drag the new version over the old one. Sessions keep running.

To remove it, choose **Settings › End All and Remove…** first. That ends every session, forgets paired Macs
and takes the login item away. Then put the app in the Trash.

### Build from Source

```sh
git clone https://github.com/davidprush/scintora.git
cd scintora
swift build -c release            # build
swift test                        # every test
scripts/bundle.sh                 # Scintora.app in a DMG, in dist/
```

Other scripts: `scripts/build_libghostty.sh` rebuilds the vendored engine from its pinned source,
`scripts/update_gate.sh /tmp/gate` checks quitting, a crash and two updates with real DMGs, and
`scripts/check_private.sh` checks that nothing private is in the files or the history.

## Quick Start & Usage

Check a packaged app without opening a window or touching your sessions:

```sh
/Applications/Scintora.app/Contents/MacOS/Scintora --version
/Applications/Scintora.app/Contents/MacOS/Scintora --self-check
```

Expected output of `--version`:

```text
Scintora 1.2.1
```

`--self-check` (add `--json` for machine-readable output) checks the engine, the Metal renderer, settings, AI
discovery, networking and the bridge in an isolated temporary folder.

Then open Scintora, type a command in the prompt bar and press Return. To ask in plain English, press `⌘I`
or start the line with `#`; the chosen local model writes a command into the prompt bar, and it runs only
when you press Return.

### Keyboard shortcuts

| Key | What it does |
| --- | --- |
| Return | Run the line, or ask when it is plain English |
| ⌘Return | Run a risky line |
| ⌘I, or # first | Ask in plain English |
| Tab | Suggestions |
| ↑ and ↓ | Lines you used before |
| ⌃R | Search those lines |
| Shift-Return | Another line |
| ⌘T | New session |
| ⌘1 to ⌘9 | Go to a session |
| ⇧⌘[ and ⇧⌘] | Previous and next session |
| ⌥⌘S | Hide or show the Sessions sidebar |
| ⌥⌘T | Hide or show the top bar |
| ⌥⌘E | Expand Terminal / Restore Panes |
| ⌘K | Clear the screen and scrollback |
| ⌘. | Interrupt the program |
| ⌘+ ⌘- ⌘0 | Text size |
| Shift-drag | Select text while a program uses the mouse |

Shortcuts can be changed in **Settings › Keyboard**.

### Sessions that stay

A login item for your account only, with no administrator password, starts one small helper process for each
session. That process owns the shell and the screen. The app is a window onto it, so quitting, a crash or
dragging a new version over the old one leaves every session running.

macOS ties an app's bundled login item to the exact signature of its helper, and an ad-hoc signature changes
with every build. So Scintora copies its helper to `~/Library/Application Support/Scintora/Helper`, in a
folder named after its contents, and starts it with a LaunchAgent. An update adds a new copy. Running
sessions stay on the copy they started with, and new sessions use the new one. The sockets are private to
your account.

Only **Restart** and **Delete** end a program. Both name it and ask first.

**After the Mac restarts.** Restarting ends every program, so Scintora saves the text and what was running.
Choose what comes back in **Settings › Scrollback & Restore**: everything, only the text, or every program
started again. The list of programs that may start by themselves is there too; btop, top and htop are on it
by default.

- The text of your sessions is kept in `~/Library/Application Support/Scintora/sessions`, in files only your
  account can read. They are not encrypted beyond FileVault. A private session is never saved, and saving
  can be turned off.
- A redirection such as `> file` in a running command can't be read back, so check the command before you
  press Return.
- The options of `top` can't be read, because macOS hides them. It starts again as plain `top`.

### Local AI and the prompt bar

Open **Settings › AI & Models**. Scintora looks for these and shows what it found:

| Program | How it is found |
| --- | --- |
| MLX models | The Hugging Face cache and folders you add. mlx-lm runs them |
| mlx_lm.server | Its list of models, port 8080 |
| Ollama | Its list of models, port 11434, then its folder |
| LM Studio | Its list of models, port 1234, then its folder |
| llama.cpp | The list of llama-server, port 8080, then GGUF files. llama-server runs them |
| Jan | Its list of models, port 1337, then its folder |
| Apple on-device | macOS says whether it is ready |

Looking reads lists and folders. It loads no model and starts no program. You choose the model that
answers, and until then nothing is asked. A model is loaded only when you ask something, and it is unloaded
again after it has been idle for some minutes.

You can also type in any OpenAI-compatible address. If it is on another computer, Settings says that your
questions leave this Mac.

The model gets your question, the folder, the shell and the version of macOS. It gets the last lines on the
screen only if you turn that on, and what looks like a password or a key is taken out first.

The check for risky commands reads the line in the prompt bar. It can't see what a script does, and it does
not watch what you type straight into a program.

### Networked Macs

1. Open **Macs › Pair a Mac** on both Macs. Each finds the other with Bonjour. If it does not, type the
   address and port.
2. Both show the same six digits. Compare them, and choose **They Match** on both. If the digits differ,
   something is between the two Macs, so choose **They Differ**.
3. The other Mac's sessions are now in the sidebar, and you can type at once.

Scintora listens on every network interface from launch, on port 47190 or the next free port, and shows that port in **Pair a Mac** and in **Settings › Macs & Network**. You can type a host, a host and port, or an IPv6 address, with or without brackets. Both Bonjour discovery and a typed address work while Scintora is open on the other Mac; pairing itself is accepted only while **Pair a Mac** is open there.

macOS may ask on each Mac whether Scintora may use the local network and accept connections. An ad-hoc
signature changes with every build, so it may ask again after an update.

**What each Mac may do here** is set per Mac on the Macs page: type, ask first, or only watch. **Revoke**
ends its access at once, and it can't come back without pairing again. A paired Mac that may type can do
whatever you can do in a terminal, so pair only your own. Private sessions are never shown to other Macs.

**Links.** Every link that both Macs have is open and checked all the time. When one stops, the next one
takes over: at once for a pulled cable, and after about 0.6 seconds for a link that just goes silent.
Messages are numbered and kept until the other Mac has them, so what was on its way is sent again. A better
link is used again when it has proved steady. When no link is left, sessions keep running on their Mac, and
the other shows that it is reconnecting.

**The size** of a shared session follows the Mac you type on. The line in the prompt bar is shared too, as
you type it.

**Encryption.** Everything between Macs is encrypted with keys that only the two Macs have (Noise XX with
Curve25519, ChaCha20-Poly1305 and SHA-256). The six digits are fixed before either Mac can see them, so
someone in between gets one guess in a million. This Mac's key and the list of paired Macs are in
`~/Library/Application Support/Scintora/network`, in files only your account can read. Scintora listens on
port 47190 (with Bonjour discovery when enabled) from launch so your Macs can find and pair with each other,
while accepting a new pairing still requires **Pair a Mac** to be open on both Macs and confirmation of the
matching 6-digit code.

### Suite Bridge

Companion apps can talk to Scintora through `scintora://` URLs (`open`, `new`, `draft`, `settings`) or a
private `0600` Unix socket that speaks newline-delimited JSON (`bridge/v1`) and checks that the caller runs
as the same user. A `draft` only places a command in the prompt bar for you to review. See
[docs/SUITE_BRIDGE.md](docs/SUITE_BRIDGE.md).

## Architecture & Repository Layout

Scintora is a modular SwiftPM package. Each module has one job, and only `ScintoraUI` draws windows.

| Module | Job |
| --- | --- |
| ScintoraCore | Sessions, themes, settings, layout state and the picture of a screen |
| ScintoraEngine | Terminal behaviour behind one protocol, backed by libghostty-vt |
| ScintoraRender | Metal cells, glyph atlas, fonts |
| ScintoraAI | Finds local models and talks to them, suggestions, and the check for risky commands. No windows |
| ScintoraNet | Pairing, encryption, all links to other Macs and what happens when one stops. No windows |
| CScintoraPTY | Starts a program that owns its terminal |
| ScintoraHolder | Pseudo-terminals, the per-session helper, its protocol, the login item, and what other Macs may do |
| ScintoraBridge | Suite Bridge v1 (`scintora://` URLs and the private local JSON socket). No windows |
| ScintoraUI | The window, themes, settings, self-check and the terminal view |
| scintora-holder | The helper executable that owns the sessions |
| GhosttyVt | Vendored libghostty-vt 1.1.0 (binary XCFramework, Apple Silicon) |

Settings are stored as JSON written atomically in `~/Library/Application Support/Scintora`. Saves run on a
background queue, and closing the window or quitting writes any pending change before the app exits.

```text
.
├── README.md              This file
├── CONTRIBUTING.md        How to propose changes
├── GROK_CONTEXT.md        Orientation notes for AI coding agents
├── CHANGELOG.md           Release history
├── LICENSE, NOTICE        MIT license and third-party attribution
├── LICENSES/              Full license texts of libghostty-vt and its components
├── Package.swift          Swift package: modules, products and the vendored engine
├── Sources/
│   ├── ScintoraCore/      Sessions, themes, settings, layout state
│   ├── ScintoraEngine/    Terminal behaviour backed by libghostty-vt
│   ├── ScintoraRender/    Metal cells, glyph atlas, fonts
│   ├── ScintoraAI/        Local model discovery, suggestions, risky-command check
│   ├── ScintoraNet/       Pairing, encryption, links to other Macs
│   ├── ScintoraHolder/    Pseudo-terminals, per-session helper, login item
│   ├── ScintoraBridge/    Suite Bridge v1
│   ├── ScintoraUI/        Window, themes, settings, self-check
│   ├── CScintoraPTY/      Starts a program that owns its terminal
│   ├── scintora-holder/   Helper executable that owns the sessions
│   ├── scintora-gate/     Update and crash gate checks
│   └── scintora-shots/    Screenshot capture tool
├── Tests/                 Unit and integration tests per module
├── Vendor/                libghostty-vt 1.1.0 XCFramework (Apple Silicon)
├── docs/                  SUITE_BRIDGE.md and screenshots/
└── scripts/               Bundle, engine rebuild, update gate and privacy checks
```

### Testing

`swift test` runs the unit and integration tests for every module, including cold-start round trips that
save settings to a temporary folder, start a new store from disk, and check that the layout comes back.
`Scintora --self-check` (and `--self-check --json`) checks the engine, the Metal renderer, settings, AI
discovery, networking and the bridge in an isolated temporary folder.

## Configuration

- Every setting is a control in **Settings**. There is no text config file to edit. Settings are stored as
  JSON in `~/Library/Application Support/Scintora`.
- Session text is kept in `~/Library/Application Support/Scintora/sessions`, and this Mac's key and the list of
  paired Macs are in `~/Library/Application Support/Scintora/network`, in files only your account can read.
- The helper copies live in `~/Library/Application Support/Scintora/Helper`.
- `SCINTORA_SUPPORT` points the helper at another support folder, which the tests use for isolation.

### Privacy

No account and no telemetry. Scintora talks to the model programs on your Mac, and to another address only
if you typed it in. Keys for such servers are in the macOS keychain. When you pair Macs, they talk to each
other directly, encrypted, with no server in between, and each shows its name on the local network. Nothing
else uses the network.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for coding standards, test requirements, and privacy rules. Notes for AI coding agents are in [GROK_CONTEXT.md](GROK_CONTEXT.md).

## Roadmap & Acknowledgments

- **History:** see [CHANGELOG.md](CHANGELOG.md) for releases from 0.1.0 through 1.2.1.
- **Suite Bridge:** see [docs/SUITE_BRIDGE.md](docs/SUITE_BRIDGE.md).
- **Acknowledgments:** Scintora includes **libghostty-vt 1.1.0** from [Ghostty](https://github.com/ghostty-org/ghostty), built without changes, which also contains Highway, simdutf, Wuffs, uucode and the Zig runtime. Scintora is not affiliated with or endorsed by the Ghostty project. No fonts and no AI models are included.

## License

[MIT](LICENSE). Copyright (c) 2026 David P. Rush.

Scintora includes **libghostty-vt 1.1.0** from [Ghostty](https://github.com/ghostty-org/ghostty) (tag
`vt-1.1.0`, commit `58deb5fb92503433c9da25047f9e7932b0ef1a2c`), built without changes. That library also
contains Highway, simdutf, Wuffs, uucode and the Zig runtime. Every included licence is listed in
[NOTICE](NOTICE) and kept in full in [LICENSES/](LICENSES/). Scintora is not affiliated with or endorsed by
the Ghostty project. No fonts and no AI models are included.
