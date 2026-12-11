# hand-it-off

An unofficial skill that hands tasks to the Claude Duet Mac app and brings the reply back to your coding agent. Not affiliated with Anthropic.

**macOS only.** Works with Claude Code, Codex, and other agents that read `SKILL.md` and run shell commands.

You ask your agent to "hand this to Duet". The agent types the request into a dedicated Duet channel window, waits for Duet's chat reply, saves it to a local file, and summarizes it for you. Your main Duet conversation is not touched.

Duet can act in your name through its own connectors (for example, email). This skill only carries the request and the reply; it does not limit what Duet does.

## Requirements

- macOS with the Claude Duet app, signed in
- Accessibility permission for the app that runs the commands (Terminal, iTerm, or your agent app)
- A Duet channel used only for this skill (default name `hand-it-off`)

## Install

```bash
git clone https://github.com/kangkyunghyun/hand-it-off ~/hand-it-off && ~/hand-it-off/install.sh
```

`install.sh` links `skills/hand-it-off` into `~/.claude/skills` (Claude Code) and `~/.agents/skills` (Codex and others). It only creates symlinks, never overwrites real folders, and does not use the network. `./install.sh --uninstall` removes the links. To install by hand, copy or link `skills/hand-it-off` into your agent's skills folder.

## Set up once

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
   $H init    # create the work folder (~/.local/share/hand-it-off)
   $H open    # open the channel in its own window; it stays open, minimize it if you like
   $H check   # exits 0 when ready
   ```

## Use

Ask your agent: "Hand this to Duet: compare the free tiers of three public weather APIs." Or run it yourself:

```bash
echo "Compare the free tiers of three public weather APIs. Table with limits and links." | $H ask
```

The result is printed and saved to `~/.local/share/hand-it-off/outbox/<id>.md`.

Exit codes: 0 done, 1 Duet said it could not do it, 2 error (the message says what to do next), 3 timeout (`$H wait <id>` continues), 4 done marker without a result.

## How it works

- Requests go only to the window titled exactly the channel name. If that window is missing, is a tab, or is ambiguous, nothing is sent; it never falls back to the main conversation, and the main window's view is never changed.
- The channel window is opened once (Duet's "Open in New Window") and reused. The scripts never close it.
- While Duet is the frontmost app or its input box has text, the scripts wait instead of typing.
- The Send button is chosen by accessibility identifier inside the channel window's composer. Buttons marked as an email recipient or draft are refused, so an email draft is never sent by this skill. Approval cards are never clicked.
- Each send gets a new tag. Duet is asked to reply in one message between `[result:<tag>]` and `[end:<tag>]`, and only that message is read. Reading never clicks, types, or scrolls.
- State files in the work folder stop the same request from being sent twice.

Settings (`HAND_IT_OFF_CHANNEL`, `HAND_IT_OFF_WORKDIR`, `HAND_IT_OFF_APP_ID`, `HAND_IT_OFF_BUSY_WAIT`) are environment variables or `KEY=VALUE` lines in `~/.config/hand-it-off/config`. See [SKILL.md](skills/hand-it-off/SKILL.md).

## Known limitations

- Tested on one Mac with Korean UI. English UI names ("Open in New Window", the "Messages" list) are accepted but untested.
- Tab detection was measured only for a separate window; a channel window attached as a tab is detected by its tab bar, which was not reproduced.
- Whether requests show up in Duet's memory or briefings is not verified.
- The error path for missing Accessibility permission was tested only with a fake `osascript`.
- If a long reply's start scrolls out of the window, it cannot be read (`error:start-not-visible`). Split large results into several requests.
- Link addresses cannot be read from Duet's window (the accessibility URL attribute is not readable), so a source written as linked text comes back as its text only. The message asks Duet for plain-text URLs; with that instruction the sources came back as full URLs in testing.
- Duet splits replies that contain code blocks into several messages; those are rejected, not saved partially.
- Not supported yet: attachments, Duet's connected-computer mode, recurring Duet tasks.

## Development

```bash
shellcheck install.sh skills/hand-it-off/scripts/hand-it-off.sh tests/*.sh
bash tests/run.sh        # uses a fake osascript; runs on macOS or Linux
bash tests/install.sh    # installs into a temporary HOME
for f in skills/hand-it-off/scripts/*.applescript; do osacompile -o /tmp/x.scpt "$f"; done   # macOS
```

## License

TBD.
