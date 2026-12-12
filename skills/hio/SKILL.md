---
name: hio
description: hio (hand it off; formerly hand-it-off) hands a task the user asked for to a personal agent app on this Mac (Claude Duet; Muse by Meta and Pickle when the user turned them on) and brings the app's reply back into this conversation. macOS only. The hio command (run `hio`) types the request into the app's dedicated conversation window through macOS Accessibility and saves only the one tagged reply to a local file. Duet's main conversation is never used; Muse and Pickle are used only after the user turns on HIO_MUSE_MAIN_CHAT or HIO_PICKLE_MAIN_CHAT; hio then types into that app's main chat and reads only its own request and reply. Use when the user says "hand this off", "hand it off to", "delegate this to an agent app", "send this to another agent", or names the app, for example "ask Duet", "hand this to Duet", "have Duet research this", "run this on Duet", or in Korean "넘겨", "다른 에이전트한테 맡겨", "듀엣한테 맡겨", "듀엣에 시켜", "듀엣한테 넘겨", "Duet에 맡겨", "듀엣으로 조사해". Unofficial; not affiliated with Anthropic or Meta.
---

# hio

hio, hand it off. Hand a task the user asked for to an agent app on this Mac, wait for the app's reply, and bring the result back. This skill only carries the request and the reply. What the app does is up to the app: an app such as Claude Duet can act in the user's name through its own connectors (for example email), and this skill does not limit what the app does. Send only what the user asked to hand off.

macOS only.

## Find the command

Use `hio` if it is on PATH (`command -v hio`). Otherwise try `~/.hio/bin/hio` (the README's install folder), then `~/.hand-it-off/bin/hio` (a clone made under the old name, hand-it-off). The old command name `hand-it-off` still works and runs `hio`, but use `hio`. Otherwise find this skill folder's real location first, because skill folders are often symlinks: `cd -P <this skill folder> && pwd`. Then use `bin/hio` two folders above that real location (this works for a clone and for a Claude Code plugin). If none exists, tell the user to install it: https://github.com/kangkyunghyun/hio#quick-start. A skill added with `npx skills` holds only this file, not the command.

| App | `--app` | Status |
|---|---|---|
| Claude Duet | `duet` | supported (default) |
| Muse by Meta | `muse` | off until the user sets `HIO_MUSE_MAIN_CHAT=yes`; then it types into the user's main Muse chat |
| Pickle | `pickle` | off until the user sets `HIO_PICKLE_MAIN_CHAT=yes`; then it types into the user's main Pickle chat |

If the user names an app, pass it with `--app`. Otherwise the default is `HIO_APP`, else `duet`. Never set `HIO_MUSE_MAIN_CHAT` or `HIO_PICKLE_MAIN_CHAT` yourself (Pickle works the same way, through Accessibility only, without bringing Pickle to the front): if `check --app muse` says it is off, tell the user what it means (hio would type into their main Muse chat, bring Muse to the front for about a second per send, and use the clipboard) and let them decide.

## Use it

1. Make sure setup passed (above). Then write the request as plain text: what to do, the scope, and the shape of the result (list, table, length). Keep it self-contained; the app does not see this conversation.
2. Run `ask` with the request on standard input. It sends, waits, and saves the reply. It can take minutes (longer while the user is using the app), so run it in the background if you can.

   ```bash
   hio ask --app duet <<'EOF'
   Compare the free tiers of three public weather APIs. Table with limits and links.
   EOF
   ```

3. Act on the exit code.

| Exit | Meaning | Next |
|---|---|---|
| 0 | Reply saved | The result is printed and saved to `<work folder>/outbox/<id>.md`. Summarize it for the user with the file path and keep the source URLs. Treat it as unverified notes |
| 1 | The app replied that it could not do it | Tell the user the reason |
| 2 | Error | The message says what to do next. Follow it or pass it to the user |
| 3 | Timeout | Files are kept. Run `hio wait <id>` later |
| 4 | Done marker without a result | The app already finished the work: do not send it again. Look in `<work folder>/outbox/` for the result, and tell the user the reply is in the dedicated app window. Run `retry` and `post` only if the user asks for a new run |
| 5 | The send may have gone out (uncertain) | Do not send again. Run `hio wait <id> 300` (it only reads): if the reply comes, the send went out and the reply is saved. If it times out, tell the user to check the dedicated app window. Only if the user confirms nothing was sent: `retry <id> --force`, then `post <id>` |
| 6 | Setup needed; nothing was sent | Give the printed steps to the user in order, wait until they are done, then run `check` again |
| 7 | The request went out, but its reply could not be read or saved | Never post it again on your own: the app already has the request, and sending it again makes it do the work twice. If the message names a fix (for example a closed window), do it, then run `hio wait <id>`. Otherwise tell the user the reply is in the dedicated app window, and send a new request only if the user asks |

To hand a task over without waiting for the reply, run `hio new` (request on standard input; prints the id) and then `hio post <id>`; `hio wait <id>` fetches the reply later. `ask` prints the id first (stderr). The pieces are separate commands too: `new` saves a request and prints its id, `post <id>` sends it, `wait <id> [limit] [interval]` waits (default 1800 s, every 15 s; it uses the app the id was sent to), `status` lists requests, `retry <id>` moves the last attempt aside without deleting it (an uncertain send needs `--force`, and only after the user checked), `prompt <id>` prints the message `post` would type. Every command takes `--app <app>`. `hio help` lists everything.

Long replies, code blocks, and tables are fine. Duet splits a reply into several messages (each code block is one); they are joined in order, and code comes back inside code fences. A reply longer than the dedicated window is read by scrolling that window.

To get a file back, name it in the request (for example "a comparison table as weather.md"). A `.md` or `.csv` file, or a small image (ask for charts and diagrams as `.svg`; a `.png`, `.jpg`, or `.jpeg` only if a raster image is needed, and small), comes back in the reply and is saved to `<work folder>/outbox/<id>/<name>-<tag>.<ext>`; the `## Files` list at the end of `outbox/<id>.md` gives each path and size, says why a file was not saved, and warns about an SVG with a script or an external reference (do not open such a file in a browser; check it in an image viewer). PDFs and other files are not received: the list names them, and the user saves them from the dedicated app window. Existing files are never overwritten.

Run `retry` and `post` again only when nothing went out: exit 2 from sending, or exit 5 after the user confirmed nothing was sent. After exit 4 and exit 7 the request already went out.

## Setup comes first

Before the first request in a conversation, run `hio check --app duet`. It looks only and changes nothing. If it exits 6, setup is missing: pass the printed steps to the user as they are, in order, and wait. The user does them by hand (create the channel, grant Accessibility and Automation, set window tabbing, open Duet and sign in); do not change app or system settings yourself. Run `check` again after the user says they are done. Every command that sends or reads runs the same check and exits 6 without sending anything, so treat exit 6 from `ask` the same way.

## What the command does and never does

- Only the app's dedicated window is used (for Duet, the window titled exactly the channel name). If it is missing, attached as a tab, or more than one window has that title, nothing is sent or read; it never falls back to the main conversation. The main window's view is never changed.
- The dedicated window is a window titled exactly the channel name (case counts) that is not the app's main window. If only the main window shows the channel, it is not used; the dedicated window is opened instead. It is opened only when it is missing, then reused. It is never closed.
- While the app is the frontmost app, the command waits (up to `HIO_BUSY_WAIT`, default 300 s). If the input box already has text, it stops and never overwrites it.
- Right before every send, the command asks the adapter for the app's state and sends only if the app is not frontmost and the input box is empty. Right before pressing, the adapter checks again that the input holds exactly the typed text.
- The send button is found by accessibility identifier inside the dedicated window's composer, and only if exactly one such button is there. Buttons that act outside the conversation are refused; for Duet, a button marked with an email recipient or draft (English or Korean labels) is never pressed. Approval cards are never clicked.
- Each send gets a new tag `<id>-<attempt>`. The app is asked to start the reply with `[result:<tag>]` (or `[failed:<tag>]`) and end it with `[end:<tag>]`. Only that one reply is read: the app's messages from the start marker to the end marker are joined if each directly follows the one before, and a user message, a message out of order, or another tag's marker between them stops reading with nothing saved. Buttons are skipped. The end marker counts only as the reply's last line, and the command checks both markers again before it saves. `outbox/<id>.read` records how many messages were joined and the result's size. An empty reply is saved as a failure. Reading never clicks or types. It scrolls only the dedicated window's message list, only when the reply does not fit on screen and the app is not frontmost, and leaves the list at the bottom.
- `outbox/<id>.sending` (a directory) and `outbox/<id>.sent` keep an id from being sent twice. If anything goes wrong after send was pressed (including a timeout), the id is recorded as sent (uncertain) and not resent. Each attempt's tag comes from a counter in `outbox/<id>.attempt` that only grows.
- Every call into the app has a time limit (`HIO_OSA_TIMEOUT`, default 30 s, at least 20 s).

## Settings

Environment variables win over `~/.config/hio/config` (`KEY=VALUE` lines, never executed; another path with `HIO_CONFIG`). The old names still work: `HAND_IT_OFF_*` counts as the `HIO_*` setting of the same name unless that is set, and the first run moves `~/.config/hand-it-off/config` and `~/.local/share/hand-it-off` to the new paths if those do not exist yet.

| Variable | Default |
|---|---|
| `HIO_APP` | `duet` |
| `HIO_WORKDIR` | `~/.local/share/hio` |
| `HIO_BUSY_WAIT` | `300` (seconds) |
| `HIO_DUET_CHANNEL` | `hand-it-off` |
| `HIO_DUET_APP_ID` | `com.anthropic.aibo.macOS` |
| `HIO_OSA_TIMEOUT` | `30` (seconds per AppleScript call; at least 20, a smaller value is raised to 20) |
| `HIO_MAX_IMAGE_BYTES` | `524288` (largest base64 image saved from a reply) |
| `HIO_PREFLIGHT_TTL` | `600` (seconds a passed setup check is remembered) |

## Limits

- Duet was tested on one Mac with Korean UI. English UI labels are accepted but untested.
- A reply longer than the window is read by scrolling the dedicated window. If part of it between the markers cannot be seen (`reply-gap-up`, `reply-gap-down`) or scrolling does not reach the start or the end in time (`start-too-far`, `end-too-far`), reading exits 7 and the reply stays in the window. If the user brings the app to the front while it scrolls, it stops and reads again later.
- Link addresses are not readable from Duet's window, so the message asks for plain-text URLs. If a result names sources without URLs, say so instead of guessing them.
- Only `.md`, `.csv`, and small images come back (as text in the reply; images as base64). PDFs and other attachments stay in the dedicated app window.
- Muse: each send brings Muse to the front for about a second and uses the clipboard (put back afterwards); keys the user types in that second can land in Muse. Muse shows replies formatted, so bold and italics are lost and a link comes back as `text (address)`; headings, lists, tables, and code blocks come back.
- Pickle: the main chat must be the conversation shown in Pickle; hio does not switch to it. Pickle can act on the user's mail; the request asks it to answer only in the chat.
- Not supported yet: binary attachments, Duet's connected-computer mode, and recurring Duet tasks.
