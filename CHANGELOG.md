# Changelog

## 1.1.2 — 2026-12-27

### Fixed
- **Pairing by address and Bonjour from launch:** Scintora now listens on all interfaces on its default port (47190, or the next free port) as soon as it starts, and advertises and looks for other Macs with Bonjour whenever finding Macs is on. Before, nothing listened and nothing was advertised until Pair a Mac was open or a Mac was already paired, so a manual IP address or .local name failed with Connection refused, and other Macs did not appear.
- **Clear connection errors:** A refused, timed-out or unreachable address now shows what to check, instead of the raw network error.
- **Addresses:** Manual entry accepts a host, host:port, a bracketed IPv6 address with or without a port, and a bare IPv6 address.
- **Peer-to-peer:** Local connections allow peer-to-peer paths.
- The listening port is shown on the Macs page and in Settings > Macs & Network.


## 1.1.1 — 2026-12-27

### Fixed
- **Full UI & Layout State Persistence:** Persisted `ChromeState` (Sessions sidebar visibility, Top header bar visibility, Expand Terminal state, and remembered pre-expand pane visibility) and main window frame (`WindowFrame`) inside `ScintoraSettings` with 100% backward-compatible loading for existing `1.0.0` / `1.1.0` `settings.json` files.
- **Immediate Flush on Close & Quick `⌘Q`:** Added synchronous `flushPendingSaves()` on `AppModel` called in both `windowWillClose` and `applicationWillTerminate` so quitting immediately after toggling panes or resizing the sidebar never loses state.
- **Cold-Launch View Menu Sync:** Initialized dynamic View menu titles (`Hide/Show Sessions Sidebar`, `Hide/Show Top Bar`, `Expand Terminal` / `Restore Panes`) directly from restored chrome state at launch.

## 1.1.0 — 2026-12-27

### Added
- **Resizable Sessions Sidebar:** Drag the sidebar border smoothly with `NSCursor.resizeLeftRight` hover feedback, clamped between `170–380 pt` (default `240 pt`), persisted in `ScintoraSettings` (also adjustable via **Settings › Window & Splits**), and double-click the divider to reset to default width.
- **Quick Chrome Toggles & Expand Terminal:** Added **Toggle Sessions Sidebar** (`⌥⌘S`), **Toggle Top Bar** (`⌥⌘T`), and **Expand Terminal / Restore Panes** (`⌥⌘E`) buttons in the terminal action bar and dynamic items in the **View** menu.
- **High-Precision Scroll Accumulator:** Added `ScrollAccumulator` with smooth fractional trackpad delta accumulation (`hasPreciseScrollingDeltas`), discrete wheel support, instant direction-reversal reset, and clean gesture/momentum phase handling.

### Performance & Responsiveness
- **Off-main-thread settings persistence:** Moved `SettingsStore` atomic `fsync` saves to a dedicated serial background queue so clicking sessions, resizing panes, and adjusting sliders never stall the main thread.
- **Eliminated PTY status SwiftUI redraw churn:** Filtered high-frequency `SessionStatus.written` byte-counter ticks out of `@Observable` `AppModel.status` mutations so active terminal output only dirties the Metal canvas.
- **Non-blocking mode tracking & single-lock scroll path:** Cached alternate-screen and bracketed-paste modes on `SessionMirror` to eliminate `queue.sync` main-thread stalls during output bursts, and collapsed `scrollWheel` from up to 4 `feed?.use` acquisitions into 1.
- **Backdrop blur & image caching:** Guarded `NSVisualEffectView` (`Glass`) property updates to avoid WindowServer blur-cache invalidations, cached background `NSImage` instances off `SessionCard.body`, and moved Keychain runner lookups off the main thread.

## 1.0.0

First complete standalone macOS Apple Silicon release.

- **Suite Bridge (v1):** new `ScintoraBridge` module with `scintora://` URLs (`open`, `new`, `draft`, `settings`) and a private `0600` same-user Unix domain socket (`bridge/v1`). Companion apps can list read-only session metadata, focus or open sessions, or place commands into the prompt bar for review — never auto-executing. Managed live in **Settings › Advanced** and documented in `docs/SUITE_BRIDGE.md`.
- **Headless `--self-check` CLI mode:** `Scintora --self-check` (and `--self-check --json`) verifies `libghostty-vt`, Metal `CellRenderer`, `ScintoraCore` settings round-trip, passive `ScintoraAI` runner discovery + `⌘Return` guardrail, `ScintoraNet` Noise XX + SAS + link order, and `ScintoraBridge` v1 in an isolated temporary workspace.
- **Macs tab polish:** fixed bottom clipping of the **What happened** log card at standard window sizes.
- Complete standalone MIT repository and third-party attribution (`LICENSE`, `NOTICE`, `LICENSES/`).

## 0.4.0

The same sessions on all your Macs. Not a public release.

- Pair two Macs with six digits, found with Bonjour or by address. Typing works right after both agree.
- Sessions of a paired Mac are in the sidebar with the same screen, scrollback, title, folder and prompt line, live on both.
- Every link between two Macs stays open. When one stops, the next one takes over with no line lost, and a better one is used again when it is steady. The order is yours.
- Each Mac may type, ask first or only watch. Revoke ends its access at once.
- The Macs page shows links, delay and access. Settings › Macs & Network has the order of links, finding Macs, reconnecting, staying awake, the port and the keys.
- The command beside a risk warning is easier to read.

## 0.3.0

A prompt bar, suggestions and local models. Not a public release.

- A prompt bar in every terminal with full editing, several lines, undo and the lines you used before. Programs that use the whole screen get all of it.
- Suggestions at the cursor for programs, aliases, options, files, folders, hosts, branches and earlier lines.
- Plain English is spotted as you type. A model on your Mac writes the command into the bar, and nothing runs until you press Return.
- Finds MLX, mlx_lm.server, Ollama, LM Studio, llama.cpp, Jan and Apple's on-device model without loading any of them.
- Risky commands need ⌘Return, and the bar says why.
- Fixed: ⌃C and job control did not work in zsh sessions.
- Fixed: the helper crashed when the Mac shut down, so the newest text of a session was not saved.

## 0.2.0

Settings, and sessions that come back after the Mac restarts. Not a public release.

- Every setting is in the app, in eleven searchable sections, and applies at once. Profiles cover text, window, tab, shell, keyboard and advanced options.
- Colours can be imported from Terminal, iTerm2 and Ghostty, and profiles can be exported and imported.
- After a restart of the Mac, sessions return with their scrollback and folder. btop, top and htop start again. Other commands wait at the prompt.
- Split panes, groups, find, private sessions and shortcuts you can change.
- Dark and Light use the macOS materials for the window, bars, sidebar and panels. A profile can make the terminal itself see-through.
- Dim and bright black text is darker in Light.

## 0.1.0

The foundation. Not a public release.

- Terminal behaviour by libghostty-vt, drawn with Metal.
- A window with Terminal, Macs and Settings, sessions that can be dragged into any order, and four themes.
- A helper for each account keeps every session running while the app is closed, crashes or is updated.
- Restart, Clear, Reset Display and Delete are separate. Restart and Delete name the running program and ask first.

