---
name: hand-it-off
description: Unofficial skill, not affiliated with Anthropic. Hands a task the user asked for to the Claude Duet Mac app and brings Duet's reply back into this conversation. macOS only. The request is typed into a dedicated Duet channel window through macOS Accessibility, and only the one tagged chat reply is read back and saved to a local file; `hand-it-off.sh ask` does it in one command. The user's main Duet conversation, other channels, and tasks are never used. Use when the user says "hand this to Duet", "ask Duet", "send this to Duet", "have Duet research this", "let Duet do it", "run this on Duet", or in Korean "듀엣한테 맡겨", "듀엣에 시켜", "듀엣한테 넘겨", "Duet에 맡겨", "Duet한테 넘겨", "듀엣으로 조사해".
---

# hand-it-off

Hand a task the user asked for to the Claude Duet Mac app, wait for Duet's chat reply, and bring the result back. This skill only carries the request and the reply. What Duet does is up to Duet: it can act in the user's name through its own connectors (for example email), and this skill does not limit what Duet does. Send only what the user asked to hand off.

macOS only. Works from any agent that runs shell commands (Claude Code, Codex, and others). Below, `hand-it-off.sh` means `scripts/hand-it-off.sh` inside the folder that holds this SKILL.md (usually `~/.claude/skills/hand-it-off` or `~/.agents/skills/hand-it-off`).

## Use it

1. Write the request as plain text: what to do, the scope, and the shape of the result (list, table, length). Keep it self-contained; Duet does not see this conversation.
2. Run `ask` with the request on standard input. It sends, waits, and saves the reply. It can take minutes, so run it in the background if your agent supports that.

   ```bash
   hand-it-off.sh ask <<'EOF'
   Compare the free tiers of three public weather APIs. Table with limits and links.
   EOF
   ```

3. Act on the exit code.

| Exit | Meaning | Next |
|---|---|---|
| 0 | Reply saved | The result is printed and saved to `<work folder>/outbox/<id>.md`. Summarize it for the user with the file path and keep the source URLs. Treat it as unverified notes |
| 1 | Duet replied that it could not do it | Tell the user the reason |
| 2 | Error | The message says what to do next. Follow it or pass it to the user |
| 3 | Timeout | Files are kept. Run `hand-it-off.sh wait <id>` later |
| 4 | Done marker without a result | `hand-it-off.sh retry <id>`, then `post <id>` |

`ask` prints the id first (stderr). The pieces are also separate commands: `new` saves a request and prints its id, `post <id>` sends it, `wait <id> [limit] [interval]` waits (default 1800 s, every 15 s), `status` lists requests, `retry <id>` moves the last attempt aside without deleting it, `prompt <id>` prints the message `post` would type.

Ask for one message without code blocks. The message `post` types already says so; Duet splits a reply that contains a code block into several messages, and a split reply is not saved. If file contents are needed, ask for them in the reply body.

## First run

If `hand-it-off.sh check` exits non-zero, walk the user through these once. The user does steps 2 to 4 by hand; do not change Duet settings yourself.

1. `hand-it-off.sh init` creates the work folder.
2. The user creates a channel in Duet named `hand-it-off` (or sets `HAND_IT_OFF_CHANNEL` to an existing channel used only for this). Duet turns spaces into `-` and drops brackets.
3. The user enables the app that runs the commands (Terminal, iTerm, the agent app) in System Settings > Privacy & Security > Accessibility, and allows control of System Events when macOS asks.
4. Recommended: stop Duet from opening the channel window as a tab of the main window, then restart Duet. `defaults write com.anthropic.aibo.macOS AppleWindowTabbingMode manual` (undo: `defaults delete com.anthropic.aibo.macOS AppleWindowTabbingMode`).
5. `hand-it-off.sh open` opens the channel in its own window (the sidebar's "Open in New Window" action). The window stays open; the user can minimize it. `ask` opens it again only when it is missing, for example after Duet restarts.
6. `hand-it-off.sh check` exits 0.

## What the scripts do and never do

- Only the window titled exactly the channel name is used. If it is missing, attached as a tab, or more than one window has that title, nothing is sent or read; it never falls back to the main conversation. The sidebar row is never selected, so the main window's view does not change.
- The dedicated window is opened once and reused. The scripts never close it.
- While Duet is the frontmost app or the input box already has text, the scripts wait (up to `HAND_IT_OFF_BUSY_WAIT`, default 300 s) and never overwrite the text.
- The Send button is the one with identifier `Send` in that window's composer. The message list and approval cards are never searched. A button marked with an email recipient or draft (English or Korean labels) is refused, so an email draft's send button is never pressed. Approval cards are never clicked.
- Each send gets a new tag `<id>-<attempt>`. Duet is asked to start the reply with `[result:<tag>]` (or `[failed:<tag>]`) and end it with `[end:<tag>]`. Only that one Duet message is read; user bubbles, other tags, other messages, and buttons are skipped. Reading never clicks, types, or scrolls.
- `outbox/<id>.sending` (a directory) and `outbox/<id>.sent` keep an id from being sent twice. If Send was pressed but the text stayed in the input, the id is recorded as sent (uncertain) and not resent.

## Settings

Environment variables win over `~/.config/hand-it-off/config` (`KEY=VALUE` lines, never executed; another path with `HAND_IT_OFF_CONFIG`).

| Variable | Default |
|---|---|
| `HAND_IT_OFF_CHANNEL` | `hand-it-off` |
| `HAND_IT_OFF_WORKDIR` | `~/.local/share/hand-it-off` |
| `HAND_IT_OFF_APP_ID` | `com.anthropic.aibo.macOS` |
| `HAND_IT_OFF_BUSY_WAIT` | `300` (seconds) |

## Limits

- Tested on one Mac with Korean UI. English UI labels are accepted but untested.
- If a long reply's start scrolls out of the channel window, reading reports `error:start-not-visible` and waits; split large results into several requests, or the user scrolls the window up and you run `wait <id>` again.
- Link addresses are not readable from Duet's window, so the message asks Duet for plain-text URLs. If a result names sources without URLs, say so instead of guessing them.
- Not supported yet: attachments, the connected-computer mode, and recurring Duet tasks.
