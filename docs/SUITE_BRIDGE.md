# Scintora Suite Bridge (v1)

Scintora includes a versioned local integration contract (`bridge/v1`) so companion native macOS apps and workflows can inspect session state, focus or open terminals, open Settings sections, or place a command into Scintora's prompt bar for human review.

## Safety Guarantees

- **Zero auto-execution.** Neither `scintora://` URLs nor local socket requests can run a command. Forbidden verbs (`run`, `exec`, `execute`, `send`, `type`) are always rejected.
- **Guardrail preserved.** Any command placed with `draft` goes into the prompt bar, trailing newlines are stripped, the source app name is displayed, and risky commands still require `⌘Return`.
- **Read-only metadata only.** `status` returns session IDs, names, states, running program names, working folders, and titles. Terminal scrollback text is never exposed, and private sessions are omitted.
- **Local account only.** The Unix domain socket is created with `0600` permissions and checks `getpeereid` so only processes running under your own macOS user account can connect.
- **User controlled.** Toggle **Enable Suite Bridge**, **Accept scintora:// links**, and **Allow apps to place commands in the prompt bar** live in **Settings › Advanced**.

---

## 1. URL Scheme (`scintora://`)

Registered in `Scintora.app/Contents/Info.plist` under `CFBundleURLTypes`.

| URL | Parameters | Behavior |
| --- | --- | --- |
| `scintora://open` | `session` (optional, ID or name) | Brings Scintora to the front and focuses the named session. |
| `scintora://new` | `folder`, `profile`, `mac` (all optional) | Opens a new session in the given folder, with the given profile, or on a connected paired Mac. |
| `scintora://draft` | `command` (required, ≤ 64 KB), `session` (optional), `app` (optional) | Places `command` into the prompt bar for inspection. Never runs it. |
| `scintora://settings` | `section` (optional: `general`, `profiles`, `window`, `shell`, `keyboard`, `bell`, `restore`, `ai`, `macs`, `privacy`, `advanced`) | Opens Settings directly to that section. |

Example:

```sh
open "scintora://draft?command=git%20status&app=Companion"
```

---

## 2. Private Local Socket (`bridge/v1`)

- **Path:** `~/Library/Application Support/Scintora/run/bridge-v1.sock`
- **Framing:** Newline-delimited JSON (one JSON object terminated by `\n` per request and per response; max 128 KB per line).
- **Security:** `0600` file mode, same-UID peer check via `getpeereid`.

### Request Schema (`BridgeRequest`)

```json
{
  "version": 1,
  "action": "status | open | new | draft | settings",
  "session": "optional session ID or name",
  "folder": "optional folder path for new",
  "profile": "optional profile ID or name for new",
  "mac": "optional paired Mac ID or name for new",
  "command": "required command string for draft (never auto-run)",
  "section": "optional section slug for settings",
  "app": "optional caller app name shown on draft"
}
```

### Response Schema (`BridgeResponse`)

```json
{
  "version": 1,
  "ok": true,
  "message": "optional human-readable detail",
  "sessionID": "optional focused or target session ID",
  "status": {
    "contract": "bridge/v1",
    "version": "1.0.0",
    "app": "Scintora",
    "bridgeEnabled": true,
    "allowsDrafts": true,
    "runningCount": 2,
    "sessions": [
      {
        "id": "abc123def4",
        "name": "Project build",
        "state": "running",
        "program": "zsh",
        "folder": "/tmp",
        "title": "Project build",
        "mac": null
      }
    ],
    "macs": [
      {
        "id": "0123456789abcdef",
        "name": "Desk Mac",
        "connected": true,
        "link": "Thunderbolt",
        "latencyMs": 0.4
      }
    ]
  }
}
```

---

## 3. Headless Self-Check

Verify the packaged app binary without opening a window or touching user sessions:

```sh
/Applications/Scintora.app/Contents/MacOS/Scintora --self-check
/Applications/Scintora.app/Contents/MacOS/Scintora --self-check --json
```
