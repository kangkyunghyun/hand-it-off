# Adapters

`bin/hio` is app-neutral. Everything that depends on one agent app lives in an adapter:
`adapters/<app>/adapter.sh`, an executable that the core calls once per step.
`<app>` is lowercase letters, digits, and `-`; the user picks it with `--app <app>` or `HIO_APP`.

The core loads only adapters bundled in this repository: a real folder `adapters/<app>/` with a real,
executable `adapter.sh` inside the checkout. It never loads an adapter from PATH, from a setting, from a
user folder, or through a symlink. Adding an adapter therefore means a reviewed change to this repository.

## How it works

The user (or an agent) runs `hio ask --app <app>`. The core checks the app's setup (`preflight`), saves the request under `inbox/`, takes a reservation, opens the dedicated window (`open`), checks the app's state (`status`), types and sends the message (`send`), and then polls the reply (`read`) until it is complete. It checks the reply's markers itself and saves the body under `outbox/`, and any text files the reply carries under `outbox/<id>/` (see [Files](#files)).

## What the core does

Before anything is sent or read, it runs `preflight` and stops with exit code 6 and the missing steps if any check fails. A full pass is cached for a short time (`HIO_PREFLIGHT_TTL`) per version, app, and app settings.

Request ids and per-attempt tags (`<id>-<attempt>`, from a counter in `outbox/<id>.attempt` that only
grows), the work folder and state files (`inbox/`, `outbox/`, `.sending`, `.sent`, `.done`, `.failed`),
duplicate-send protection, waiting while the app is busy, polling the reply with a time limit, saving the
result, loading settings, and help text.

The core does not take an adapter's word for the safety rules it can check itself:

- Right before every `send`, it calls `status` and sends only if the window is `ready`, `frontmost=no`, and `input=empty`. `frontmost=yes` makes it wait; `input=text` or a missing line stops it.
- After a `read`, it checks the raw reply again: the first non-blank line is exactly this attempt's start marker, the last non-blank line is exactly its end marker, no marker of this tag stands on any other line, and no marker line is another tag's marker (`[result:`, `[failed:`, `[end:`) or a file section line (`[file:`, `[end-file:`) whose name is not this attempt's. A marker line is told the same way as for files: the marker alone on its line once spaces, tabs, and table pipes around it are dropped, so also indented, as a table row, or inside a code fence. Only then does it strip the markers and save. An empty or blank body is saved as a failure, never as a result.
- Any `send` answer other than `sent`, `busy:<reason>`, or `error:<code>` (including no answer) is treated as `uncertain`.

Before calling an adapter the core exports every `HIO_*` setting from the config file that is not
already set in the environment, so an adapter reads its settings (`HIO_<APP>_<KEY>`) from the
environment only. Adapters keep no state of their own.

## Commands

Every command prints its result on standard output and exits 0, even on failure. The first line is a
result code from the table below. Anything an adapter cannot do yet answers `error:not-implemented`.

| Command | Does | Output |
|---|---|---|
| `about` | one line: app name and support status | free text |
| `template` | print the message template. The core replaces the line `{{BODY}}` with the request and every `{{TAG}}` with the tag | the template, or `error:<code>` |
| `status` | look only; change nothing | `ready` followed by `frontmost=yes\|no` and `input=empty\|text\|unknown` lines; or `not-open`, `error:<code>` |
| `open` | make the dedicated conversation window ready, opening it only if it is missing, and reusing it otherwise. Never close it | `ready`, `opened`, `busy:<reason>`, `error:<code>` |
| `send <file>` | type the file's text into the dedicated window's input and press its send button | `sent` (optionally followed by a `by=<what showed it went out>` line, kept in `outbox/<id>.sent`), `uncertain[:<reason>]`, `busy:<reason>`, `error:<code>` |
| `read <tag>` | read the one reply carrying this tag. Never click or type. Scroll only the dedicated window's message list, only when the reply does not fit on screen and the app is not frontmost, and put it back at the bottom afterwards | `waiting`, `waiting:<reason>`, `partial`, `reply` (optionally followed on the same line by tab-separated `key=value` fields) followed by the raw reply, `error:<code>` |
| `preflight` | look only; check everything the app needs, in order | one line per check: `ok <check>` or `fail <check> <the step a person takes>`; or `error:<code>`. Stop at a failure that later checks depend on |
| `explain <code> [read]` | one line telling the user what to do about `error:<code>` or `busy:<reason>`. With `read`, the error came while reading a request that was already sent: never say nothing was sent, and never ask to send again | free text |

Result codes:

- `ready` / `opened`: the dedicated window is usable (`opened` means the adapter just opened it).
- `not-open`: the dedicated window is not open (from `status`).
- `sent`: the message went out and the input box is empty again.
- `busy:<reason>`: the app is in use (for example it is the frontmost app) or too slow to press with time to spare. Nothing was pressed, and any text the adapter typed was cleared. The core retries only the reasons on its list (`busy:frontmost`, `busy:slow`) every few seconds, up to `HIO_BUSY_WAIT`; any other reason stops at once. An adapter that gives up before pressing must read the input again: if it no longer holds exactly the typed text, someone may have sent it, so the answer is `uncertain`, not `busy`.
- `error:<code>` from `send`: **only before the send button was pressed**. The core releases the reservation, so the same id can be posted again.
- `uncertain` or `uncertain:<reason>`: the send button was pressed (or pressing was attempted), and then anything went wrong, including a timeout or a crash. The message may have gone out. The reason is for the log. The core records the id as sent with `uncertain=1` and the answer, exits with code 5, shows it in `status`, and refuses `retry` without `--force`.
- `waiting`, `waiting:<reason>`, `partial`: no complete reply yet; the core keeps polling.
- `reply` then the raw reply on the following lines, from the start marker line (`[result:<tag>]` or `[failed:<tag>]`) to the end marker line (`[end:<tag>]`). The end marker counts only as a line of its own that closes the message. The `reply` line may carry tab-separated `key=value` fields about the read (Duet: `messages=<n>`, one `message=<header>` per message joined, `scroll-steps=<n>`); the core keeps them, with the result's size (`chars=`, `lines=`), in `outbox/<id>.read`. Any other answer may carry such fields too; after an error the core writes `error=<code>` and the fields to `outbox/<id>.read`.
- `error:<code>`: stop. The core prints `explain <code>` and exits 2 (from `read` it prints `explain <code> read`: exit 7, because the request already went out and must not be sent again). The core never retries an error.

## Files

An app cannot hand over a file directly without touching the user's windows, so a file comes back as text inside the reply. The template asks for it in this form, and the core, not the adapter, takes it out of the saved reply:

- A text file is a section: a line `[file:<name>]`, the file's contents, and a line `[end-file:<name>]`. Blank lines around the contents, and one code fence around all of them, are dropped. The end line also counts as the last row of a table, where Markdown puts a line written right under a table.
- An image is a section too, with `;base64` after the name (`[file:<name>;base64]` ... `[end-file:<name>;base64]`) and the file's base64 as its contents (spaces and line breaks are ignored). It is saved only if it is valid base64, starts like its type (the PNG or JPEG signature, or an `<svg` or `<?xml` tag), and is at most `HIO_MAX_IMAGE_BYTES` (default 524288) after decoding; otherwise the list says why. A section longer than the base64 of that size is dropped while it is read, so it is never held whole or decoded. An `.svg` can also come as plain text, but Duet's chat refuses raw SVG markup, so the template asks for base64.
- The core saves a section only if `<name>` is `<stem>-<tag>.<ext>` for this attempt's tag, with only letters, digits, `.`, `_`, and `-` (no folders), and the extension is `md`, `csv`, or `svg` (plain), or `svg`, `png`, `jpg`, or `jpeg` (`;base64`). An id never starts with `.`, and files are written only if `outbox/<id>` really is a folder inside `outbox/` (not a link). A section line of an older attempt or another request makes the whole reply fail the core's marker check, so nothing is saved; a section of this attempt with another extension or name stays in the result as text. A section without its end line stays too.
- A saved `.svg` is kept as it is, but the list warns, telling the user to check it in an image viewer and not to open it in a browser, if it holds `<script>`, an `on...=` event handler, `<foreignObject>`, `<iframe>`, `<embed>`, `<object>`, `@import`, or an external `href`, `xlink:href`, `src`, or `url()` target. The check decodes XML entities first (`&#x68;`, `&#104;`, `&amp;#x68;`, `&colon;`, ...), ignores case, and drops tabs and line breaks. A fragment (`#id`) and an embedded PNG, JPEG, GIF, or WebP `data:` URL are internal and not reported; anything else is external, including `http:`, `https:`, `//`, relative paths, `javascript:`, and other `data:` URLs. The check is a warning, not a guarantee.
- Files go to `outbox/<id>/<name>`. An existing file is never overwritten, and a second section with the same name in one reply is not saved.
- A line `[attachment:<name>]` names a file the app attached in its own window (for example a PDF). The core cannot receive it and only lists it.
- The sections and attachment lines leave `outbox/<id>.md`, and a `## Files` list at its end says what was saved (path and size), kept, or left in the app.

A reply without these lines is saved as before.

## Rules every adapter keeps

- Use only one dedicated conversation, channel, or window per app. If it is missing or cannot be told apart from the user's own conversations, answer `error:<code>`. Never fall back to the user's main conversation, and never take the app's main window as the dedicated window, even when it shows the same conversation (Duet: the window with identifier `main` or a sidebar outline is excluded; titles compare case-sensitively). If a check of the window fails, answer an error (`unknown` is not `ready`).
- The one exception is Muse, which has no conversation an outside tool can have to itself. Its adapter works in the user's main Muse chat, and only after the user sets `HIO_MUSE_MAIN_CHAT=yes`; until then every command answers `error:main-chat-off` and `preflight` says why. Its reader finds the user message carrying this attempt's request line (`[hio request <tag>]`), drops everything before it in code, and turns only the one assistant message with this attempt's start marker into text. No other message's text goes into any output, record, or error message. See [Muse](#muse) below. Pickle is handled the same way (`HIO_PICKLE_MAIN_CHAT`), with its own rules: see [Pickle](#pickle).
- Open the dedicated window only when it is missing, and reuse it. Do not change what the user sees in other windows (selection, scroll, view, focus). Do not close the dedicated window.
- If the app is the frontmost app, answer `busy:frontmost`. If the input box already has text, answer an error and never overwrite it.
- Find the send button by something stable (an accessibility identifier) inside the input's composer, and press it only if exactly one matches. Refuse buttons that would act outside the conversation (for example an email draft's send button).
- Right before pressing, check again that the app is not frontmost and that the input holds exactly the typed text. If not, do not press.
- Mark the moment of pressing, so that every failure after it becomes `uncertain`, never `error:<code>`.
- Give every call into the app a time limit; on the limit, stop the call and answer `error:timeout` (or `uncertain` after pressing). Press only with time to spare, so the limit does not cut off the check after the press, and give the app a few seconds to take the message before answering `uncertain`. Look for positive signs that it went out (for Duet: the input is empty again, found afresh, or a new user message with the request's tag shows up, counted against a baseline taken right before the press, so an older message with the same marker never counts) rather than one read of an element the app may have rebuilt.
- In `read`, return only the one reply that starts with the start marker for this tag and ends with the end marker line. If the app splits one reply into several messages (Duet puts each code block, and sometimes each table or file section, into a message of its own), join them in order, but only messages shown to follow each other directly (Duet: the header's place in the channel, the same total and the next number). If a message from someone else, a message out of order or whose place cannot be read, another tag's marker (including another attempt of the same request) on any line, or an element whose boundary cannot be told comes between the markers, the end marker is not the last line, or the tag appears twice, answer an error instead of a partial result. If the reply does not fit on screen, scroll only the dedicated window's message list, take only what was on screen, and answer an error unless everything between the markers was seen. Before every scroll, check that the app is not the frontmost app; if it is, stop moving at once and answer `waiting:<reason>`. An error from `read` never asks to send the request again: it already went out.
- If text was typed but could not be sent, clear the input again, but only while it still holds exactly the typed text.

## Merging a new adapter

A new adapter is not merged without this checklist filled in and a record of a live run in the pull
request. Fake-`osascript` tests alone are not enough, because they cannot show what the real app does.

- [ ] `tests/adapters.sh` passes (output format of every command).
- [ ] `preflight` covers everything the app needs, in order, with one concrete step per failure, and never changes anything.
- [ ] App tests with a fake `osascript` (like `tests/duet.sh`) cover every result code the adapter maps, including errors before and after pressing, and timeouts.
- [ ] `status` reports `frontmost=` and `input=` from the real app.
- [ ] The dedicated window: how it is found, what happens when it is missing, a tab, or ambiguous, and that the main window is never selected, scrolled, or closed.
- [ ] The send button: the identifier used, and which buttons are refused (anything that acts outside the conversation).
- [ ] The press marker and the `uncertain` path.
- [ ] `read`: how the reply's messages are told apart from other messages and joined, how a reply that does not fit on screen is read, and that the end marker must be its last line.
- [ ] A live run on a real Mac: app version, macOS version and UI language, one request sent and its reply saved, the time it took, and what the user's main window looked like before and after.

## Muse

`adapters/muse/` is the one adapter that does not have a conversation of its own, so it differs from the rules above in these ways. Everything else holds.

- **Off by default.** Until `HIO_MUSE_MAIN_CHAT` is exactly `yes` (not `1`, `true`, `YES`, or `on`), `status`, `open`, `send`, and `read` answer `error:main-chat-off` without running anything, and `preflight` fails with the reason.
- **The window.** The main Muse window (accessibility identifier `hatch-full`). `open` only checks it and never opens or changes anything.
- **The input box.** Muse's input box, its Send and Stop buttons, and its Attach button sit inside one element that the accessibility tree shows as a button with no children (classes `rounded-32`, `backdrop-blur-elevation-01`, `cursor-text`). Its value cannot be set, and pressing it opens the file picker, so it is never pressed. Its title lists the labels inside it, and `status` reads the box's state from the last label: Attach file (`파일 첨부`) means empty, Send (`보내기`) means text, Stop (`중지`) means Muse is answering (`busy:slow`). Other UI languages answer `input=unknown`.
- **Sending** (`muse.js send`). Starts only if Muse is not frontmost, the box is empty, and the keyboard and mouse have been idle for 2 s. It brings Muse to the front (`open -b`), clicks the middle of the box, checks that the focus is in the box, and pastes the message from the clipboard. Then it waits until the box shows text. It writes the press marker, then makes the last check with nothing else before Return (`send-rules.js` `gate`): Muse is frontmost, the focus is in the box, the box shows text, no key or mouse event came after the paste, and there is time to spare. If the check fails, it empties the press marker, clears the box (select all, delete; only while the focus is in it), and answers an error or `busy:slow` without pressing. The clipboard is saved first with every item and type; if any type cannot be read or an item has no types, send stops before touching anything (`clipboard-unsaveable`), and if the clipboard's change count moves while it is saved, it stops too (`clipboard-changed`). The paste happens only while the clipboard still holds hio's text (same change count). From the moment hio clears the clipboard, every way out restores it, unless someone copied something after hio's write (`clipboard=newer-kept`). Putting back the clipboard and the front app are each tried on their own. The send counts as done when the box shows empty again (`by=input-cleared`). Afterwards it puts back the clipboard (every item and type, checked byte for byte), the app that was in front, and the pointer position. It reports `clipboard=restored|not-restored`, `front=restored|not-restored`, and `focus-ms=<n>`, which the core keeps in `outbox/<id>.sent`. With `HIO_MUSE_DRY_RUN=1`, `send` does everything except pressing Return, clears the box, and answers `error:dry-run`, for checking a Mac without sending anything.
- **Reading** (`muse.js read`, `reply.js`). Reads the message log (subrole `AXApplicationLog`) without clicking, typing, or scrolling. For each log child it only tells user, assistant, or other apart, and takes the text of user messages to find the one with this attempt's request line. Everything before that message is dropped and never turned into text. After it, the one assistant message whose lines include `[result:<tag>]` or `[failed:<tag>]` is turned into Markdown: from Muse's own text when Muse shows the message as text (off screen), else rebuilt from what it drew: headings with their level; paragraphs, whose line breaks and spaces come from the paragraph's drawn text (read through text markers), with inline code in backticks; lists (Muse draws them as groups with the class `list-disc` or `list-decimal`); tables; code blocks (preformatted groups, read as one string through text markers, with the language label Muse shows above them); and link addresses when they differ from the link text. Other assistant messages are counted (`skipped=<n>`), never copied. A second reply with the start marker, the end marker in a later message (`reply-split`), or text after the end marker (`end-not-last`) is an error. Every answer other than `reply` is a code and counts only. `tests/muse-read.js` checks on made-up trees that no text from before the request, or from any other message, ever shows up in a result.

## Pickle

`adapters/pickle/` works in the user's main Pickle chat. It differs from the rules above in these ways; everything else holds.

- **Off by default.** Until `HIO_PICKLE_MAIN_CHAT` is exactly `yes` (not `1`, `true`, `YES`, or `on`), `status`, `open`, `send`, and `read` answer `error:main-chat-off` without running anything, and `preflight` fails with the reason.
- **The window and the main chat.** Pickle's standard window that holds a settable text area and the message list (an `AXTable`). The main chat must be the conversation shown: the sidebar button labeled `기본 채팅` (`Main chat`) has `AXSelected` true. hio never selects it; if another conversation is shown, `send` stops with `main-chat-not-shown` and `read` waits (`waiting:main-chat-not-shown`).
- **Sending** (`pickle.js send`). Accessibility only: Pickle is not brought to the front, and the clipboard, keyboard, and pointer are not used.
  - It starts only if Pickle is not frontmost and the input box (the one settable text area outside the message list) is empty.
  - It sets the box's value to the message and waits until it reads back exactly.
  - It finds the one button labeled `보내기` (`Send`) whose parent is the input box's container. Buttons inside the message list, such as a mail card's, are never searched.
  - It writes the press marker and makes the last check (`send-rules.js` `gate`) with nothing else before the press: Pickle not frontmost, main chat shown, box holds exactly the message, the button found, time to spare.
  - If the check fails, it empties the marker and clears the box, only while the box still holds exactly the message.
  - The send counts as done when the box is empty again (`by=input-cleared`).
- **Reading** (`pickle.js read`, `reply.js`). Reads the rows of the message list without clicking, typing, or scrolling.
  - A row on screen is a bubble with a text area; who wrote it is told by the bubble's side (right: the user, left: Pickle). A row off screen is one text (identifier `ChatRowView`) without a side.
  - The start is the user row (or a row without a side) whose lines include this attempt's request line. Everything before it is dropped.
  - After it, only the one row from Pickle (or without a side) whose lines include `[result:<tag>]` or `[failed:<tag>]` is returned, from that line to the end marker. Other rows are counted (`skipped=<n>`), never copied.
  - `tests/pickle-read.js` checks on made-up rows that no text from before the request, or from any other row, ever shows up in a result.

## Adding an app

1. Create `adapters/<app>/adapter.sh` (executable) and answer every command above. Anything not done yet answers `error:not-implemented`.
2. Add tests: `tests/adapters.sh` checks the output format of every adapter automatically; add app tests like `tests/duet.sh` with a fake `osascript`.
3. Fill in the checklist above in the pull request, with the live run.
4. Add the app to the table in README.md.
