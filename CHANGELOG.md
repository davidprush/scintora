# Changelog

## 1.2.2-beta.3 — 2027-01-02

### Fixed
- **Clear sequences split inside a CSI:** `GhosttyEngine.write(_:)` now carries a small ESC / CSI scanner across PTY reads, so `ESC [ H ESC [ 2 J ESC [ 3 J` still drops the previous blocks when a read splits inside `CSI 2 J` or `CSI 3 J`. Only an exact `CSI 2 J` arms the clear, and only a following exact `CSI 3 J` wipes blocks, so other CSIs do not. `CSI 2 J` alone and `CSI 3 J` alone keep their previous behaviour. The scan is linear in the bytes written and does not rescan the screen.
- **Block menu after every prompt mark has scrolled off:** `reanchorSemanticBlocks()` no longer returns without updating blocks when no prompt marks remain. If output is still present, the newest block is kept across the remaining non-blank rows so a right-click there still finds it.

## 1.2.2-beta.2 — 2027-01-02

### Fixed
- **Deterministic input-focus routing (independent of key window / screen lock):** Separated the pure focus-routing target (`PromptModel.InputFocusTarget` / `AppModel.desiredFocusTarget(for:)`) from the AppKit `makeFirstResponder` handoff. Explicit non-shell foreground programs (`ssh`, `sudo`, `read`, `vim`, `btop`, `less`) now hand focus to `TerminalView` immediately rather than waiting on a 250 ms timer, stale handoff tasks are cancelled on state transitions, and `BlockMenuAndSSHFocusMatrixTests` is serialized and checks both the pure focus state and AppKit responder deterministically. Kept the `DIRECT · <program>` indicator chip unchanged.
- **Non-resize block-tracking hardening:** Added stateful cross-chunk detection for split `ESC c` (RIS) and split `CSI 2 J` + `CSI 3 J` (`clear`) sequences; fixed `scrollbackLimit` eviction to re-anchor on the first write crossing the limit and preserve a top clipped block when its prompt scrolls off while its output remains visible; extended blocks when real non-blank output arrives after a premature remote `OSC 133;D`; and re-anchored restored blocks in `restoreBlocks(_:)` when a mirror has a smaller scrollback limit than the holder.
- **Network pairing test race (`Tests/ScintoraNetTests/Cables.swift`):** Synchronized `TestWiring`'s `real` port and `advert` state and gated `adverts()` on `real != 0` (matching real Bonjour `NWListener`), eliminating the race where `pair(with:)` dialed port `0` before the peer's listener finished binding and failed with `Waited too long for digits`.

## 1.2.2-beta.1 — 2027-01-02

### Fixed
- **Block context menu & block tracking across resize, clear, reset and complex blocks:** `GhosttyEngine` now re-anchors semantic command blocks against `libghostty-vt`'s reflowed `GHOSTTY_ROW_DATA_SEMANTIC_PROMPT` / `GHOSTTY_CELL_DATA_SEMANTIC_CONTENT` metadata whenever the terminal resizes or reflows wrapped lines (such as long 100+ line pastes, heredocs, subshells, and split panes), and re-scans heuristic blocks after resize. Full clears (`CSI 2 J` + `CSI 3 J`) and `Reset Display` (`ESC c`) now wipe stale phantom blocks cleanly and sync the updated block list to mirrors. `OSC 133;C` arriving after a completed block opens a new block instead of mutating the previous one, `OSC 133;D` preserves partial final output lines without a trailing newline, and `Copy Command` / heuristic detection strip Powerlevel10k two-line `❯` prompts cleanly.
- **Consistent input focus during SSH & interactive programs:** Formalized and hardened the input-focus rule: the bottom `PromptBar` holds focus whenever the local shell is at its prompt, and focus moves directly to `TerminalView` while an interactive, remote, or full-screen foreground program (`ssh`, `sudo`, `read`, `vim`, `btop`, `less`) runs. Added a `DIRECT · <program>` indicator chip (using the existing `Chip` style) in `PromptBar` while direct terminal input is active. Fixed automatic focus return to `PromptBar` after exiting SSH or alternate-screen apps—including retrying when SwiftUI is remounting the bar, notifying mirrors immediately on alternate-screen exit, and recovering automatically if an abnormal SSH exit leaves bracketed paste disabled.

## 1.2.1 — 2026-12-28

### Fixed
- **Top-of-scrollback jitter:** Scrolling up to the top of the scrollback with a trackpad, including momentum, no longer makes the terminal text jitter. An upward scroll that crossed the top wrapped the leftover pixels into the fractional offset, and because the top clamp only cleared that leftover while a wheel ease was still running, each later upward sample walked the leftover back and wrapped again. The top edge now drops that wrapped leftover once, the same way the bottom edge already clamps, and keeps a real sub-pixel remainder when the viewport lands on the first row from below. Scrolling back down from the top stays smooth. Discrete mouse-wheel easing was already clamped at the top and is unchanged.


## 1.2.0 — 2026-12-28

### Added
- **Ultra-Smooth 120 Hz Sub-Pixel Scrolling:** Upgraded `ScrollAccumulator`, `ScreenFrame`, `GhosttyEngine`, `CellRenderer`, and `MetalCanvas` to scroll pixel-smoothly at up to 120 Hz on ProMotion displays. Trackpad gestures track 1:1 with native macOS momentum; discrete mouse-wheel notches, Page Up / Page Down, and Jump-to-Block ease smoothly over ~120 ms (snapping cleanly when macOS Reduce Motion is enabled). Sub-pixel rendering fetches 1 guard row above and 1 guard row below the visible viewport and clips cleanly to the padded viewport bounds in the Metal vertex/scissor stage. Alternate-screen and mouse-reporting TUI apps (`btop`, `vim`, `less`) keep their existing wheel behavior untouched.
- **Discreet Warp-Style Command Blocks:** Enabled `libghostty-vt` OSC 133 semantic prompt tracking (`GHOSTTY_TERMINAL_OPT_SEMANTIC_PROMPT`) with automatic opt-out zsh (`ZDOTDIR` wrapper) and bash (`--rcfile`) shell integration hooks that never modify user dotfiles (controllable in **Settings › Profiles › Advanced** or `SCINTORA_NO_SHELL_INTEGRATION=1`), plus a heuristic prompt fallback for SSH and legacy shells. Blocks persist across `scintora-holder` snapshots, app quits, and relaunches, and shift cleanly on scrollback trim.
- **Theme-Token-Only Block Styling & Interaction:** Subtle 0.5 pt hairline separators appear strictly between completed blocks using the active theme's existing border token (zero changes to theming, colors, blur, transparency, or layout). Clicking a block selects it with a faint ~7% accent wash and 2 pt left accent bar; **Previous Block** (`⌘↑`) and **Next Block** (`⌘↓`) jump cleanly between blocks from the keyboard or View menu; right-clicking a block offers **Copy Command**, **Copy Output**, **Copy Full Block**, and **Select Block Text** (while continuing to pass right-clicks straight to mouse-reporting TUI apps).

### Performance
- **Lock-Free Render & Scroll Hot Path:** Replaced blocking `queue.sync` calls on `SessionMirror`'s terminal engine access with a lightweight `OSAllocatedUnfairLock` and non-blocking `tryUse` for the 120 Hz `CADisplayLink` render thread, keeping idle CPU near 0% by pausing the display link whenever no frame or scroll ease is active.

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

