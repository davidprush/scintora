# GROK_CONTEXT.md — Scintora

Public-safe orientation notes for AI coding agents and future maintainers. Start with [README.md](README.md).

## What this is

Scintora is a native terminal for macOS 15+ on Apple Silicon whose sessions survive quits, crashes, updates and restarts. It adds plain-English commands from a local model and live-mirrored sessions across paired Macs. Current public release: `v1.2.1`. Since 1.2.0 the terminal scrolls pixel-smoothly (up to 120 Hz on ProMotion displays) and groups each command and its output into discreet command blocks; 1.2.1 fixes jitter when scrolling up to the top of the scrollback. Repository: https://github.com/davidprush/scintora

## Entrypoints

| Entrypoint | Path | Notes |
| --- | --- | --- |
| App | `Sources/ScintoraApp/main.swift` | Product `Scintora`; supports `--version`, `--self-check`, `--self-check --json` |
| Session helper | `Sources/scintora-holder/` | Per-session helper that owns the pseudo-terminals |
| Gate tool | `Sources/scintora-gate/` | Update and crash checks |
| Screenshot tool | `Sources/scintora-shots/` | Captures review pictures |
| DMG | `scripts/bundle.sh` | Writes the DMG in `dist/` |
| Suite Bridge | `docs/SUITE_BRIDGE.md` | `scintora://` URLs and the private local JSON socket |

## Module map

| Module | Job |
| --- | --- |
| `ScintoraCore` | Sessions, themes, settings, layout state |
| `ScintoraEngine` | Terminal behaviour backed by libghostty-vt |
| `ScintoraRender` | Metal cells, glyph atlas, fonts |
| `ScintoraAI` | Local model discovery, suggestions, risky-command check |
| `ScintoraNet` | Pairing, encryption, links to other Macs |
| `CScintoraPTY` | Starts a program that owns its terminal |
| `ScintoraHolder` | Pseudo-terminals, per-session helper, login item |
| `ScintoraBridge` | Suite Bridge v1 |
| `ScintoraUI` | Window, themes, settings, self-check |
| `GhosttyVt` | Vendored libghostty-vt 1.1.0 XCFramework |

## Build and test

```sh
swift build -c release
swift test
scripts/bundle.sh
scripts/check_private.sh
```

## Invariants

- Sessions belong to `scintora-holder`, not the window. Quitting, crashing or updating the app must not end sessions. Only Restart and Delete end a program, and both ask first.
- A command suggested by a model, or placed through Suite Bridge, is never run automatically.
- Model discovery reads lists and folders and loads no model until the user asks something.
- Links between Macs are encrypted and fail over Thunderbolt, Ethernet, then Wi-Fi. Private sessions are never shown to other Macs and never saved.
- Settings are JSON written atomically. There is no text config file.
- No account and no telemetry.

## Theme lock

The interface design, including blurred glass translucency, is established. Rearranging elements for logical flow is allowed. Do not change the color palette, which sections and elements are displayed, or the interface background. Themes: Dark, Light, HUDdy, HUDdy Slate, or follow the system.

## Local data

- `~/Library/Application Support/Scintora/` settings, `sessions/`, `network/`, `Helper/`.
- `SCINTORA_SUPPORT` overrides the support folder for tests.

## Non-goals

- No cloud sync, accounts or telemetry.
- No bundled fonts or AI models.
- No sudo. The login item is per user.

## Documentation rules

- README follows Unified Native macOS README Standard v2. Keep 4 to 6 curated screenshots.
- Never publish private paths, account names, real hostnames, addresses, tokens or real pairing digits.
- Keep [LICENSE](LICENSE), [NOTICE](NOTICE) and [LICENSES/](LICENSES/) intact, including libghostty-vt attribution.
