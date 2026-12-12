# Security

## What hio can do on your Mac

- It drives another app through macOS Accessibility (`osascript` and System Events). The app that runs the command (Terminal, iTerm, or your agent app) needs Accessibility permission, and macOS asks once to let it control System Events. Any program running in that app can then do the same, so grant it only to apps you trust.
- It types only into the dedicated conversation window of the target app, presses only that window's send button, and reads only the one tagged reply. Muse is the exception: when you set `HIO_MUSE_MAIN_CHAT=yes`, it types into your main Muse chat. For each send it brings Muse to the front for about a second, clicks the input box, pastes through the clipboard, presses Return, and then puts back the front app, the pointer, and the clipboard. Its reader drops every message before its own request in code. Pickle is handled the same way when you set `HIO_PICKLE_MAIN_CHAT=yes`, but through Accessibility only: it sets Pickle's input box and presses the Send button next to it, without bringing Pickle to the front or using the clipboard. Pickle can act on your mail; the request asks it to answer only in the chat, but hio cannot enforce that. It refuses buttons marked as an email recipient or draft, and it never clicks approval cards. See `docs/adapters.md`.
- It loads only the adapters bundled in this repository (`adapters/<app>/`), never one from PATH, a setting, or a user folder. Before every send it checks that the app is not frontmost and its input box is empty; anything that goes wrong after send is pressed counts as sent and is never resent automatically. Every call into the app has a time limit.
- It does not limit what the target app does. An app such as Claude Duet can act in your name through its own connectors (for example, sending email). Hand off only what you would ask that app yourself.
- Requests and replies are stored as plain text under `~/.local/share/hio` (or `HIO_WORKDIR`). Do not hand off secrets.
- The config file `~/.config/hio/config` is read as `KEY=VALUE` lines and never executed. It cannot choose what program runs as `osascript` (`HIO_OSASCRIPT` is read from the environment only, for tests).
- If a send may have gone out but could not be confirmed, the command exits with code 5 and refuses `retry` without `--force`, so an agent does not send the same request twice without the user checking first.
- No network access of its own and no telemetry. `update` runs `git fetch` and `git pull --ff-only` in the checkout.

## Permissions you grant

- Accessibility (System Settings > Privacy & Security > Accessibility) for the app that runs hio: Terminal, iTerm, or your agent app.
- Automation of System Events for the same app (macOS asks once; System Settings > Privacy & Security > Automation).
- `hio check` lists what is still missing, in order, and changes nothing.

## Letting Claude Code run it without asking

Claude Code asks before each command. To let it send, wait, and check without asking, while still asking for `update`, `install-skill`, and `retry`, add this to your settings:

```json
{ "permissions": { "allow": ["Bash(hio ask *)", "Bash(hio post *)", "Bash(hio wait *)", "Bash(hio status *)", "Bash(hio check *)"] } }
```

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's private vulnerability reporting on this repository (Security > Report a vulnerability). Include the macOS version, the app and its version, and the steps to reproduce.
