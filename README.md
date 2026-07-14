<p align="center">
  <img src="assets/logo.png" width="128" alt="claude-code-notifier logo">
</p>

# claude-code-notifier

macOS notifications for [Claude Code](https://claude.com/claude-code) — get notified when Claude **finishes** or is **waiting for your input**, and **click the notification to jump back to the right project** in your editor (Zed by default; any editor CLI via `--editor`).

Modern replacement for `terminal-notifier`-style hacks, which silently stopped working on recent macOS (the deprecated `NSUserNotification` API can no longer register with Notification Center). This app uses the current `UNUserNotificationCenter` API.

## How it works

```
Claude Code hook (Stop / Notification event)
  → claude-code-notifier --title ... --open <project path>   # posts notification, exits
  → you click the banner
  → macOS relaunches the app (no args)
  → reads the project path + editor stored inside the notification
  → runs `zed <path>` (or your --editor) → your project window comes to front
```

The project path travels *inside* the notification, so clicks work even hours later or after a reboot. No daemon, no background process.

## Installation

Prerequisites: macOS 13+, [`jq`](https://jqlang.org) (`brew install jq`), and your editor's CLI installed (Zed: run `zed: install cli` from the command palette).

### Option A — Homebrew (recommended)

```sh
brew install simantaturja/tap/claude-code-notifier
```

The app lands at `$(brew --prefix)/opt/claude-code-notifier/ClaudeCodeNotifier.app`; a `claude-code-notifier` shim is added to your PATH.

### Option B — from source

Requires Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/simantaturja/claude-code-notifier.git
cd claude-code-notifier
./build.sh    # produces ClaudeCodeNotifier.app in the repo directory
```

With this option, use the cloned repo's `ClaudeCodeNotifier.app` path wherever the steps below reference the Homebrew one — and don't move the directory afterwards (notification clicks relaunch the app from its registered path).

> **Signing:** the app is built on your machine and ad-hoc signed (`codesign --sign -`), not notarized — it's not distributed as a prebuilt download, so Gatekeeper doesn't quarantine it and no Apple Developer ID is needed. If you copy the `.app` to another Mac instead of building it there, macOS will block it; build from source on each machine.

### Step 1 — grant notification permission (once)

```sh
open "$(brew --prefix)/opt/claude-code-notifier/ClaudeCodeNotifier.app" --args --title "Setup"
```

This registers the app with Notification Center. Then: System Settings → Notifications → **Claude Code Notifier** → Allow Notifications. Style **Alerts** recommended (banners auto-dismiss; alerts stay until clicked). If no permission prompt appeared, the entry still shows up in the list — enable it manually.

### Step 2 — add Claude Code hooks

Merge into `~/.claude/settings.json` (create `hooks` key if missing). Replace `NOTIFIER` with the binary path — Homebrew Apple Silicon: `/opt/homebrew/opt/claude-code-notifier/ClaudeCodeNotifier.app/Contents/MacOS/claude-code-notifier`, Intel: `/usr/local/opt/...`.

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "{ in=$(cat); d=$(jq -r '.cwd // \"\"' <<<\"$in\"); NOTIFIER --title \"Claude Code — done\" --message \"${d##*/}\" --open \"$d\"; } 2>/dev/null || true",
            "timeout": 10
          }
        ]
      }
    ],
    "Notification": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "{ in=$(cat); d=$(jq -r '.cwd // \"\"' <<<\"$in\"); m=$(jq -r '.message // \"Awaiting input\"' <<<\"$in\"); NOTIFIER --title \"Claude Code — needs input\" --subtitle \"${d##*/}\" --message \"$m\" --open \"$d\"; } 2>/dev/null || true",
            "timeout": 10
          }
        ]
      }
    ]
  }
}
```

New Claude Code sessions pick the hooks up automatically; running sessions need a restart or one visit to `/hooks`.

### Step 3 — verify

Ask Claude Code anything; when it finishes, a "Claude Code — done" banner appears. Click it — your editor focuses that project's window.

## Using other editors

> **Tested editors:** built and primarily tested with **Zed**. **IntelliJ IDEA** works. **VS Code** and **Cursor** should work but aren't tested yet — reports welcome.

The click action runs `<editor CLI> <project path>`. Zed is the default; switch by adding `--editor <cmd>` right after `--open "$d"` in **each** hook command from Step 2. For VS Code (`--editor code`):

```jsonc
// Stop hook
"command": "{ in=$(cat); d=$(jq -r '.cwd // \"\"' <<<\"$in\"); NOTIFIER --title \"Claude Code — done\" --message \"${d##*/}\" --open \"$d\" --editor code; } 2>/dev/null || true"

// Notification hook
"command": "{ in=$(cat); d=$(jq -r '.cwd // \"\"' <<<\"$in\"); m=$(jq -r '.message // \"Awaiting input\"' <<<\"$in\"); NOTIFIER --title \"Claude Code — needs input\" --subtitle \"${d##*/}\" --message \"$m\" --open \"$d\" --editor code; } 2>/dev/null || true"
```

Swap `code` for any CLI in the table below. Both hooks must carry the flag, or clicks from that hook fall back to Zed.

| Editor | Flag | Notes |
|---|---|---|
| Zed | *(default)* or `--editor zed` | `zed: install cli` from command palette |
| VS Code | `--editor code` | `Shell Command: Install 'code' command in PATH` |
| Cursor | `--editor cursor` | same as VS Code |
| Sublime Text | `--editor subl` | |
| JetBrains IDEs | `--editor idea` (or `pycharm`, `webstorm`, …) | requires the IDE's shell launcher |
| Anything else | `--editor /absolute/path/to/cli` | must accept a directory as its argument |

How resolution works: at post time the editor name is looked up on the hook shell's PATH (with `/opt/homebrew/bin` and `/usr/local/bin` fallbacks) and the resolved absolute path is stored **inside the notification** — so clicks work even though macOS launches the click handler with a minimal PATH.

Notes:

- **GUI editors only.** The click handler runs without a terminal, so `--editor vim` and other TTY editors won't work.
- **Per-project editors:** hooks in a project's `.claude/settings.json` override your global ones — a VS Code project and a Zed project can each notify with their own `--editor`.
- Editor choice is frozen into each notification at post time; changing the flag doesn't affect already-posted notifications.

### Auto-detect the editor per session

Rather than hardcoding one editor, pick it at post time from the app whose terminal Claude is running in — macOS sets `$__CFBundleIdentifier` to that app's bundle id, and the hook inherits it. One global hook then opens whichever editor you launched Claude from.

Find your editor's bundle id — run this in its integrated terminal:

```sh
echo "$__CFBundleIdentifier"
```

Verified values:

| Editor | `$__CFBundleIdentifier` | CLI |
|---|---|---|
| Zed | `dev.zed.Zed` | `zed` |
| VS Code | `com.microsoft.VSCode` | `code` |
| Cursor | `com.todesktop.*` | `cursor` |
| IntelliJ IDEA | `com.jetbrains.intellij` | `idea` |

Map bundle id → CLI in a `case` and pass `--editor "$ed"`. Example (IntelliJ → `idea`, everything else → Zed) — apply the same `case` to **both** hooks:

```jsonc
"command": "{ in=$(cat); d=$(jq -r '.cwd // \"\"' <<<\"$in\"); case \"$__CFBundleIdentifier\" in com.jetbrains.intellij) ed=idea;; *) ed=zed;; esac; NOTIFIER --title \"Claude Code — done\" --message \"${d##*/}\" --open \"$d\" --editor \"$ed\"; } 2>/dev/null || true"
```

Add editors as `<bundle-id>) ed=<cli>;;` cases; `*)` is the fallback. `$TERM_PROGRAM` (`vscode`/`zed`) is a coarser alternative but can't distinguish Cursor from VS Code and isn't set by JetBrains — bundle id is more reliable.

## CLI

```
claude-code-notifier --title <text> [--subtitle <text>] [--message <text>]
                     [--open <path>] [--editor <cmd>] [--verbose]
```

`--open` stores the path in the notification; clicking opens it with `--editor` (a name on PATH or an absolute path, default `zed`, resolved with `/opt/homebrew/bin` and `/usr/local/bin` fallbacks). Exit codes: 0 success, 1 invalid arguments / post failure.

## Testing

```sh
./test.sh                    # CLI contract + bundle checks (CI-safe)
ZCN_TEST_POST=1 ./test.sh    # also posts a real notification (needs permission)
```

## Known limitations

- **Click focuses the project window, not a specific terminal.** Clicking a notification runs `<editor> <project path>`, which brings that project's window to the front. If you have multiple terminals open in the same project, the editor focuses whichever one was last active — not necessarily the one that Claude ran in. This is a hard limit: editor CLIs (`zed`, `code`, `idea`) and URL schemes address files/folders only, never an individual terminal tab, and the Claude Code hook provides just the project path — no terminal identifier to target. Applies to every supported editor.

## Troubleshooting

- **No notification, hook exits 0** — permission denied or never granted. Run the binary with `--verbose`: `authorizationStatus=1` means denied → enable in System Settings → Notifications.
- **Notification never appears on a fresh machine** — the app must be registered with LaunchServices once; the `open ... --args --title "Setup"` step above does this.
- **Click does nothing** — editor CLI not installed (Zed → `zed: install CLI`) or not in a standard location. Check `log show --last 5m --predicate 'eventMessage CONTAINS "claude-code-notifier"'`.

## License

MIT
