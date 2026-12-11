# hand-it-off

An unofficial skill that hands tasks from your coding agent to an agent app on your Mac and brings the reply back.

**macOS only.** Works with Claude Code, Codex, and other agents that read `SKILL.md` and run shell commands.

| App | `--app` | Status |
|---|---|---|
| Claude Duet | `duet` | supported (default) |
| Muse by Meta | `muse` | planned |

hand-it-off is not affiliated with, endorsed by, or sponsored by Anthropic or Meta. Claude Duet and Muse are named only as the apps it works with.

You ask your agent to "hand this off to Duet". The agent types the request into a dedicated conversation window of that app, waits for the reply, saves it to a local file, and summarizes it for you. Your main conversation in the app is not touched.

An app like Duet can act in your name through its own connectors (for example, email). This skill only carries the request and the reply; it does not limit what the app does.

## Requirements

- macOS, and the app you hand tasks to (today: the Claude Duet app, signed in)
- Accessibility permission for the app that runs the commands (Terminal, iTerm, or your agent app)
- For Duet: a channel used only for this skill (default name `hand-it-off`)

## Install

```bash
git clone https://github.com/kangkyunghyun/hand-it-off ~/hand-it-off && ~/hand-it-off/install.sh
```

`install.sh` links `skills/hand-it-off` into `~/.claude/skills` (Claude Code) and `~/.agents/skills` (Codex and others). It only creates symlinks, never overwrites real folders, and does not use the network. `./install.sh --uninstall` removes the links. To install by hand, copy or link `skills/hand-it-off` into your agent's skills folder.

## Set up once (Duet)

1. In Duet, create a channel named `hand-it-off`.
2. In System Settings > Privacy & Security > Accessibility, enable the app that runs the commands. Allow control of System Events when macOS asks.
3. Recommended: keep Duet from opening the channel window as a tab of the main window, then restart Duet.

   ```bash
   defaults write com.anthropic.aibo.macOS AppleWindowTabbingMode manual
   # undo: defaults delete com.anthropic.aibo.macOS AppleWindowTabbingMode
   ```

4. Open the channel window and check:

   ```bash
   H=~/.claude/skills/hand-it-off/scripts/hand-it-off.sh
   $H init               # create the work folder (~/.local/share/hand-it-off)
   $H open --app duet    # open the channel in its own window; it stays open, minimize it if you like
   $H check --app duet   # exits 0 when ready
   ```

## Use

Ask your agent: "Hand this off to Duet: compare the free tiers of three public weather APIs." Or run it yourself:

```bash
echo "Compare the free tiers of three public weather APIs. Table with limits and links." | $H ask --app duet
```

The result is printed and saved to `~/.local/share/hand-it-off/outbox/<id>.md`. `--app` defaults to `HAND_IT_OFF_APP`, else `duet`.

Exit codes: 0 done, 1 the app said it could not do it, 2 error (the message says what to do next), 3 timeout (`$H wait <id>` continues), 4 done marker without a result.

## How it works

The core script (`scripts/hand-it-off.sh`) is app-neutral: request ids, per-attempt tags, state files, duplicate-send protection, waiting, polling, and settings. Each app has an adapter in `skills/hand-it-off/adapters/<app>/` that finds the app's dedicated window, types, presses send, and reads the tagged reply. The adapter interface is in [docs/adapters.md](docs/adapters.md).

What every adapter keeps, as the Duet adapter does today:

- Requests go only to the app's dedicated window (for Duet, the window titled exactly the channel name). If that window is missing, is a tab, or is ambiguous, nothing is sent; it never falls back to the main conversation, and the main window's view is never changed.
- The dedicated window is opened once (Duet: "Open in New Window") and reused. The scripts never close it.
- While the app is the frontmost app, the scripts wait. If its input box has text, they stop instead of overwriting it.
- The send button is chosen by accessibility identifier inside the dedicated window's composer. For Duet, buttons marked as an email recipient or draft are refused, so an email draft is never sent by this skill. Approval cards are never clicked.
- Each send gets a new tag. The app is asked to reply in one message between `[result:<tag>]` and `[end:<tag>]`, and only that message is read. Reading never clicks, types, or scrolls.
- State files in the work folder stop the same request from being sent twice.

Settings are environment variables or `KEY=VALUE` lines in `~/.config/hand-it-off/config` (read, never executed): `HAND_IT_OFF_APP`, `HAND_IT_OFF_WORKDIR`, `HAND_IT_OFF_BUSY_WAIT`, and per app `HAND_IT_OFF_DUET_CHANNEL`, `HAND_IT_OFF_DUET_APP_ID`. See [SKILL.md](skills/hand-it-off/SKILL.md).

## Known limitations

- Duet was tested on one Mac with Korean UI. English UI names ("Open in New Window", the "Messages" list) are accepted but untested.
- Tab detection was measured only for a separate window; a channel window attached as a tab is detected by its tab bar, which was not reproduced.
- Whether requests show up in Duet's memory or briefings is not verified.
- The error path for missing Accessibility permission was tested only with a fake `osascript`.
- If a long reply's start scrolls out of the window, it cannot be read (`waiting:start-not-visible`). Split large results into several requests.
- Link addresses cannot be read from Duet's window (the accessibility URL attribute is not readable), so a source written as linked text comes back as its text only. The message asks Duet for plain-text URLs; with that instruction the sources came back as full URLs in testing.
- Duet splits replies that contain code blocks into several messages; those are rejected, not saved partially.
- Not supported yet: Muse, attachments, Duet's connected-computer mode, recurring Duet tasks.

## Development

```bash
shellcheck install.sh skills/hand-it-off/scripts/hand-it-off.sh skills/hand-it-off/adapters/*/adapter.sh tests/*.sh
bash tests/run.sh        # core, with a fake adapter; macOS or Linux
bash tests/adapters.sh   # every adapter against docs/adapters.md
bash tests/duet.sh       # Duet adapter, with a fake osascript
bash tests/install.sh    # installs into a temporary HOME
for f in skills/hand-it-off/adapters/*/*.applescript; do osacompile -o /tmp/x.scpt "$f"; done   # macOS
```

To add an app, see [docs/adapters.md](docs/adapters.md).

## License

TBD.
