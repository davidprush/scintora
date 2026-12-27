# Scintora

A native terminal for Apple Silicon Macs whose sessions keep running when the app closes.

Swift, SwiftUI and Metal. MIT licence. macOS 15 or later.

> This is version 0.3.0. Sessions shared live between Macs are planned and are not in it yet. Their page in Settings says so.

## What it does

- **Sessions stay.** Quit, crash or update the app and your shells, builds and monitors go on. Open it again and the same screen and scrollback are there.
- **They come back after a restart of the Mac.** Restarting ends every program, so Scintora saves the text and what was running. Sessions return with their scrollback in the same folder. btop, top and htop start again. Any other command is put at the prompt and waits for you to press Return.
- **Nothing ends by accident.** Only Restart and Delete end a program. Both name it and ask first.
- **A prompt bar like any Mac text field.** Click anywhere in the line, select, undo, and write several lines. Programs that use the whole screen get all of it, and what you type goes straight to them.
- **Suggestions** for programs, options, files, folders and lines you used before, in a list at the cursor.
- **Plain English, answered on your Mac.** Say what you want, and a model on your own Mac writes the command into the prompt bar with a short explanation. You can change it. It never runs by itself.
- **A second look at risky commands.** Erasing, disks, sudo and downloads that run at once need ⌘Return, and the bar says why.
- **Fast drawing.** Text comes from a glyph atlas on the GPU, and only rows that changed are built again. An idle window draws nothing.
- **Standard terminal behaviour** from [libghostty-vt](https://github.com/ghostty-org/ghostty), Ghostty's own engine.
- **Settings are in the app.** Profiles, text, window, tabs, shell, keyboard, shortcuts and more, applied as you change them. There is no config file to edit. Colours can be imported from Terminal, iTerm2 and Ghostty.
- **Split panes and groups.** Drag sessions into any order, group them, and show several side by side.
- **Four themes:** Dark, Light, HUDdy and HUDdy Slate, or follow the system. Dark and Light use the macOS materials, so what is behind the window shows softly through.

## Install

1. Open the DMG and drag Scintora to Applications.
2. Open it. The app is signed ad hoc and not notarized, so macOS stops it the first time. Open **System Settings › Privacy & Security**, find Scintora and choose **Open Anyway**.

To update, drag the new version over the old one. Sessions keep running.

To remove it, choose **Settings › End All and Remove…** first. That ends every session and takes the login item away. Then put the app in the Trash.

## Keys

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
| ⌘K | Clear the screen and scrollback |
| ⌘. | Interrupt the program |
| ⌘+ ⌘- ⌘0 | Text size |
| Shift-drag | Select text while a program uses the mouse |

## Models on your Mac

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

Looking reads lists and folders. It loads no model and starts no program. You choose the model that answers, and until then nothing is asked. A model is loaded only when you ask something, and it is unloaded again when it was idle for some minutes.

You can also type in any OpenAI-compatible address. If it is on another computer, Settings says that your questions leave this Mac.

The model gets your question, the folder, the shell and the version of macOS. It gets the last lines on the screen only if you turn that on, and what looks like a password or a key is taken out first.

The check for risky commands reads the line in the prompt bar. It can't see what a script does, and it does not watch what you type straight into a program.

## How sessions stay

A login item for your account only, with no administrator password, starts one small process for each session. That process owns the shell and the screen. The app is a window onto it.

macOS ties an app's bundled login item to the exact signature of its helper, and an ad-hoc signature changes with every build. So Scintora copies its helper to `~/Library/Application Support/Scintora/Helper`, in a folder named after its contents, and starts it with a LaunchAgent. An update adds a new copy. Running sessions stay on the copy they started with, and new sessions use the new one. The sockets are private to your account.

## After the Mac restarts

Choose what comes back in **Settings › Scrollback & Restore**: everything, only the text, or every program started again. The list of programs that may start by themselves is there too.

The text of your sessions is kept in `~/Library/Application Support/Scintora/sessions`, in files only your account can read. They are not encrypted beyond FileVault. A private session is never saved, and saving can be turned off.

- A redirection such as `> file` in a running command can't be read back, so check the command before you press Return.
- The options of `top` can't be read, because macOS hides them. It starts again as plain `top`.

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
| ScintoraAI | Finds local models and talks to them, suggestions, and the check for risky commands. No windows |
| CScintoraPTY | Starts a program that owns its terminal |
| ScintoraHolder | Pseudo-terminals, the per-session process, its protocol and the login item |
| ScintoraUI | The window and the terminal view |

## Privacy

No account and no telemetry. Scintora talks to the model programs on your Mac, and to another address only if you typed it in. Keys for such servers are in the macOS keychain. Nothing else uses the network.

## Licence

MIT. Included parts and their licences are listed in [NOTICE](NOTICE).
