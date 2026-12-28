# Scintora

A native terminal for Apple Silicon Macs whose sessions keep running when the app quits, crashes or is
updated, and come back after the Mac restarts. It is written in Swift and SwiftUI, draws with a Metal glyph
atlas, and parses VT/xterm output with Ghostty's MIT-licensed **libghostty-vt**. Plain-English requests are
answered by a model **on your own Mac**, and paired Macs share live, mirrored sessions over encrypted links.

![Scintora in the Dark theme: the Sessions sidebar, a running build, and the plain-English prompt bar](docs/screenshots/scintora-dark.png)

- **Sessions stay.** Each session lives in a small per-user helper (`scintora-holder`), so shells, builds and
  monitors go on when the window closes. Open Scintora again and the same screen and scrollback are there.
- **Local AI, never loaded behind your back.** Scintora finds MLX, Ollama, LM Studio, llama.cpp, Jan and
  Apple's on-device model by reading lists and folders. It loads no model until you ask something.
- **Your Macs, one set of sessions.** Pair two Macs with six digits and see and type in the same session on
  both. Every link stays open, and traffic moves from Thunderbolt to Ethernet to Wi-Fi when a cable stops.
- **Settings are in the app.** Every setting is a control in Settings, with the choices macOS Terminal.app
  users expect. There is no text config file to edit.
- **No account, no telemetry.** Nothing leaves your Mac except traffic to a model server you typed in
  yourself and the encrypted links to Macs you paired.

---

## Contents

- [Features](#features)
- [Screenshots](#screenshots)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Sessions that stay](#sessions-that-stay)
- [Local AI and the prompt bar](#local-ai-and-the-prompt-bar)
- [Networked Macs](#networked-macs)
- [Suite Bridge](#suite-bridge)
- [Requirements](#requirements)
- [Install](#install)
  - [Download the DMG](#download-the-dmg)
  - [Build from source](#build-from-source)
- [Architecture](#architecture)
- [Testing](#testing)
- [Privacy](#privacy)
- [License and third-party attribution](#license-and-third-party-attribution)

---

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
- **A layout you can shape.** Drag the Sessions sidebar between 170 and 380 pt, hide or show the sidebar
  (`⌥⌘S`) and the top bar (`⌥⌘T`), or use **Expand Terminal / Restore Panes** (`⌥⌘E`). Sidebar width,
  pane visibility, the panes remembered before expanding, the window frame, splits, the active session and
  every setting are saved atomically and restored on the next launch, even after a quick `⌘Q`.
- **Split panes and groups.** Drag sessions into any order, group them, and show several side by side.
- **Suite Bridge v1.** Companion apps can read session status, focus or open a terminal, or place a command
  in the prompt bar through `scintora://` URLs or a private local socket. A placed command is never run
  automatically.

## Screenshots

| | |
| --- | --- |
| ![Dark theme](docs/screenshots/scintora-dark.png) | ![Light theme](docs/screenshots/scintora-light.png) |
| ![Blurred glass translucency](docs/screenshots/scintora-blur-glass.png) | ![Expand Terminal focus mode](docs/screenshots/scintora-expand-terminal.png) |
| ![A session mirrored live from another Mac](docs/screenshots/scintora-remote-mirror.png) | ![The Macs page with Thunderbolt, Ethernet and Wi-Fi links](docs/screenshots/scintora-macs.png) |
| ![Settings: AI & Models finds local runners without loading a model](docs/screenshots/scintora-ai-models.png) | ![Settings: General, with the four themes](docs/screenshots/scintora-settings.png) |
![Pair a Mac: nearby Macs and a typed address](docs/screenshots/scintora-pair.png)

## Keyboard shortcuts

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

## Sessions that stay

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

## Local AI and the prompt bar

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

## Networked Macs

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

## Suite Bridge

Companion apps can talk to Scintora through `scintora://` URLs (`open`, `new`, `draft`, `settings`) or a
private `0600` Unix socket that speaks newline-delimited JSON (`bridge/v1`) and checks that the caller runs
as the same user. A `draft` only places a command in the prompt bar for you to review. See
[docs/SUITE_BRIDGE.md](docs/SUITE_BRIDGE.md).

## Requirements

- An Apple Silicon Mac (M1 or later).
- macOS 15 or later.
- To build from source: Xcode 26 or later with Swift 6.2. The vendored libghostty-vt library is included, so
  Zig is needed only to rebuild it.

## Install

### Download the DMG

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

To check a packaged app without opening a window or touching your sessions:

```sh
/Applications/Scintora.app/Contents/MacOS/Scintora --version
/Applications/Scintora.app/Contents/MacOS/Scintora --self-check
```

### Build from source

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

## Architecture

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

## Testing

`swift test` runs the unit and integration tests for every module, including cold-start round trips that
save settings to a temporary folder, start a new store from disk, and check that the layout comes back.
`Scintora --self-check` (and `--self-check --json`) checks the engine, the Metal renderer, settings, AI
discovery, networking and the bridge in an isolated temporary folder.

## Privacy

No account and no telemetry. Scintora talks to the model programs on your Mac, and to another address only
if you typed it in. Keys for such servers are in the macOS keychain. When you pair Macs, they talk to each
other directly, encrypted, with no server in between, and each shows its name on the local network. Nothing
else uses the network.

## License and third-party attribution

[MIT](LICENSE). Copyright (c) 2026 David P. Rush.

Scintora includes **libghostty-vt 1.1.0** from [Ghostty](https://github.com/ghostty-org/ghostty) (tag
`vt-1.1.0`, commit `58deb5fb92503433c9da25047f9e7932b0ef1a2c`), built without changes. That library also
contains Highway, simdutf, Wuffs, uucode and the Zig runtime. Every included licence is listed in
[NOTICE](NOTICE) and kept in full in [LICENSES/](LICENSES/). Scintora is not affiliated with or endorsed by
the Ghostty project. No fonts and no AI models are included.
