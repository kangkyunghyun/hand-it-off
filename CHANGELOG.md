# Changelog

All notable changes are listed here. Versions follow [Semantic Versioning](https://semver.org/). The version number lives only in `VERSION`; CI checks that `gemini-extension.json` and this file agree with it.

When you change README.md, change README.ko.md in the same commit (see AGENTS.md).

## Unreleased

### Added

- Muse by Meta adapter (`--app muse`). Muse has no conversation of its own for hio, so this adapter types into the user's main Muse chat and reads it, and only after the user sets `HIO_MUSE_MAIN_CHAT=yes` (exactly `yes`). Each send brings Muse to the front for about a second, pastes through the clipboard, presses Return, and puts back the front app, the pointer, and the clipboard. The reader drops every message before hio's own request in code and turns only the tagged reply into text. See README and `docs/adapters.md`.
- The core keeps the adapter's `key=value` lines after a send in `outbox/<id>.sent` (for Muse: whether the clipboard and the front app came back, and how long Muse was in front), and says so when the clipboard could not be put back.

- Pickle adapter (`--app pickle`). Pickle has no conversation of its own for hio, so this adapter types into the user's main Pickle chat and reads it, and only after the user sets `HIO_PICKLE_MAIN_CHAT=yes` (exactly `yes`). It works through Accessibility only: it sets the input box, presses the Send button next to it, and reads the chat; Pickle is not brought to the front and the clipboard is not used. The reader drops every message before hio's own request in code and returns only the tagged reply.

### Changed

- AGENTS.md and `docs/adapters.md` state the Muse and Pickle exceptions to the dedicated-conversation rule. Duet is unchanged.

## 0.2.0 (2026-12-12)

### Changed

- Renamed to hio (hio, hand it off). The command is `hio`, the skill is `hio`, settings are `HIO_*`, the config file is `~/.config/hio/config`, the work folder is `~/.local/share/hio`, and the suggested clone folder is `~/.hio`. The repository moved to `kangkyunghyun/hio`; the old address redirects.
- The Claude Code plugin and the Gemini CLI extension are named `hio`.

### Fixed

- Duet: headings keep their level. The reader takes it from the heading's `AXHeadingLevel` and writes `#` to `######`; before, every heading came back as `##`. A heading without a known level still comes back as `##`.
- Numbered list items came back with their tabs (`<tab>1. <tab>item`) because Duet puts a space after the number. List items with a bullet or a number, with or without that space, now become Markdown list items (`- item`, `1. item`). Lines inside code fences are left as they are; a fence closes only on a line of the same character (backticks or tildes), at least as long as the one that opened it, with nothing after it.

### Kept for existing installs

- `hand-it-off` still runs `hio` with the same arguments and prints one line saying so. It will be removed in a later release.
- `HAND_IT_OFF_*` settings still work, in the environment and in the config file; `HIO_*` wins.
- The first run moves `~/.config/hand-it-off/config` and `~/.local/share/hand-it-off` to the new paths if those do not exist yet. A failed move leaves the old files in place and uses them.
- `install.sh` removes skill links under the old name that point into the checkout; `uninstall.sh` also removes the old command link.
- The default Duet channel stays `hand-it-off`, and the request line Duet sees still starts with `[hand-it-off request`, so existing channels and requests sent before the update keep working.

## 0.1.3 (2026-12-12)

### Fixed

- Duet: a reply with a code block that has no language label (for example a terminal session in a plain ```` ``` ```` fence) failed with `reply-boundary`. Duet shows such a block as a text area right in the message list, not inside a scroll area like a labelled block, and the reader took it for an unknown element. It now comes back inside a plain code fence; a marker inside it is still an error.

## 0.1.2 (2026-12-12)

### Added

- Files from the reply. The message asks the app to put a requested `.md` or `.csv` file into the reply between `[file:<name>]` and `[end-file:<name>]` lines, with the attempt's tag in the name, and to list other attached files as `[attachment:<name>]`. The core saves this attempt's files to `outbox/<id>/<name>`, never over an existing file, refuses a reply that holds another attempt's file section, and ends `outbox/<id>.md` with a `## Files` list. PDFs and other attachments are listed but not received.
- Images from the reply, as base64 (`[file:<name>;base64]`): `.svg` (preferred for charts and diagrams), `.png`, `.jpg`, and `.jpeg`. An image is saved only if it decodes, starts like its type, and is at most `HAND_IT_OFF_MAX_IMAGE_BYTES` (default 524288). A longer base64 section is dropped while it is read, so it is never held whole or decoded. A saved SVG with a script, an event handler, `<foreignObject>`, `<iframe>`, `<embed>`, `<object>`, `@import`, or an external `href`, `src`, or `url()` gets a warning in the list (checked after decoding XML entities, ignoring case).
- An id may no longer start with `.` (so `.` and `..` are refused), and files are written only if `outbox/<id>` really is a folder inside `outbox/`.
- Duet: long replies. A reply whose start is above the visible part of the dedicated window, or whose end is below it, is read by scrolling that window's message list through Accessibility (`adapters/duet/collect.js`), never the main window. Whether Duet is frontmost is asked before every scroll, and if it is, scrolling stops at once (`waiting:frontmost`). Only elements on screen are taken; each step's shift needs at least two elements that agree (otherwise the walk starts again with half steps, then fails), and the reply is rejected unless the views and elements read cover everything between the markers (`reply-gap-up` while looking for the start, `reply-gap-down` on the way down to the end). Scrolling through stops early enough to leave time to scroll the list back to the bottom; whether that worked is recorded (`scroll-restore=`). Errors say whether the start or the end was being looked for (`start-too-far`, `end-too-far`, `scroll-up-failed`, `scroll-down-failed`).
- Duet: replies split over several messages (code blocks, and in live runs also tables and file sections) are joined in order, only while each message directly follows the one before by the place in its header ("N개 중 M번째": the same N, the next M). A user message, a message out of that order or with a header that cannot be read, or a marker of another tag or attempt on any line of an element is an error. Code blocks come back inside code fences, with the language label Duet shows.
- `outbox/<id>.read`: an adapter may add tab-separated `key=value` fields to the first line of its `read` answer; the core keeps them there with the result's size, or after a failed read with the error. Duet records the number of messages joined, each message's header, the scroll steps, and whether the window went back to the bottom.

### Changed

- Duet: the message no longer forbids code blocks; it asks for fenced code blocks and no markers inside them.
- The core rejects a reply that has a line holding another tag's marker (`[result:`, `[failed:`, `[end:`) or a file section line (`[file:`, `[end-file:`) whose name is not this attempt's. A marker line is told the same way as the file saver tells it (one shared function): alone, indented, as a Markdown table row, or inside a code fence. Such a section used to stay in the result as text.

### Fixed

- Duet: reading while Duet is still writing could fail with -1719 (an element vanished), which was reported as missing Accessibility and ended `ask` with exit 7. Reading now checks the permission itself and, if it is granted, tries again at the next poll (`waiting:read-interrupted`).
- Duet: a reply followed by a date line ("Today 22:01") before the next request was rejected as `end-not-last`.

## 0.1.1 (2026-12-11)

### Fixed

- Duet: a reply that ends with a table was not saved. Duet's Markdown takes the end marker line written right under a table into the table, as its last row, and the reader rejected an end marker inside a table. A last row holding only the end marker now counts as the end; anywhere else in a table it is still an error. The message also asks for an empty line before the end marker.
- Duet: the explanation for `reply-boundary` no longer says Duet split the reply, which it had not.
- A reply that could not be read or saved after the request went out now exits with code 7 and says not to send the request again (it used to exit 2 and suggest `retry` and `post`, which made the app do the same work twice). The skill's exit code table, `docs/cli.md`, `GEMINI.md`, and the AGENTS.md snippet list code 7.
- Duet: fewer false "uncertain" sends. After pressing Send the adapter waits up to 5 s for the input to clear (it was 1 s), and it presses only with at least 10 s of the AppleScript time limit left, so the limit no longer stops the script right after a press. With less time left nothing is pressed and the core tries again (`busy:slow`).
- After an uncertain send (exit 5), the message suggests `wait <id> 300`, which only reads, before asking the user to check the window.

- The core retries only `busy:frontmost` and `busy:slow`; any other busy answer stops at once. Duet's send script reads the input again before giving up with a busy answer: if it no longer holds exactly the typed text (someone may have sent it), the answer is `uncertain` instead, so an automatic retry can never send the request twice.
- Duet: `HAND_IT_OFF_OSA_TIMEOUT` is at least 20 seconds, so the send script always has 10 seconds to spare after pressing. A smaller value is raised to 20, and `check` says so.
- Duet: the reader rejects anything with text after the end marker inside its message, including a second table, an element whose value is empty but that holds text, and a described element.
- Duet: after pressing Send, the input is found again on every check (Duet may rebuild it, and a stale reference failed to read), and a new user message carrying the attempt's tag also counts as sent. Only messages beyond those counted right before the press count, so an older message with the same marker (the same id posted again) never makes a failed send look sent; if the list cannot be read before the press, only the input check is used. An uncertain answer now carries its reason (`uncertain:<reason>`), and a sent answer says what showed it went out (`by=input-cleared` or `by=new-message`); the core keeps both in `outbox/<id>.sent`.
- Duet: a reply whose end marker line came alone as Duet's next message (seen after a table) is read. Only a message that is exactly the end marker counts; anything else is still a split.
- Exit code 4 (done marker without a result) no longer suggests `retry` and `post`: the app already finished the work, so the guidance is the outbox and the user.
- Explanations for errors while reading say the request was already sent and must not be sent again (`explain <code> read`); before, a closed window during reading said nothing was sent.

### Added

- `tests/duet-read.sh`: tests the Duet reader's boundary rules with made-up message-list elements (macOS only).
- `tests/duet-send.sh`: tests the Duet send script's decision after pressing Send (macOS only).

## 0.1.0 (2026-12-11)

First public version.

### Added

- `hand-it-off` command (`bin/hand-it-off`): `ask`, `new`, `post`, `wait`, `status`, `retry`, `prompt`, `check` (also `setup`), `init`, `open`, each taking `--app <app>`; plus `install-skill`, `update`, `version`. See `docs/cli.md`.
- Setup check before every command that sends or reads: macOS, the app installed and running, Automation and Accessibility permissions, the app's main window, window tabbing, the dedicated channel, and its window. Anything missing stops the command with exit code 6 and numbered steps for the user; a full pass is cached for 10 minutes.
- App-neutral core plus one adapter per app (`adapters/<app>/`, interface in `docs/adapters.md`). Only adapters bundled in the repository are loaded.
- Claude Duet adapter: types into one dedicated channel window (never Duet's main window), presses its composer's Send button only when exactly one exists and never an email-draft button, reads back one tagged reply, and never closes the window. Every AppleScript call has a time limit.
- Muse by Meta adapter placeholder: answers "not implemented yet".
- Safety: the core checks the app's state before every send and the reply markers before saving; anything that goes wrong after pressing send is "uncertain" (exit code 5) and is never resent without `retry --force`; per-request attempt counter for tags; empty replies are failures.
- Install: `install.sh`, `uninstall.sh`, `update.sh` (thin wrappers around `hand-it-off install-skill` and `update`), a Claude Code plugin marketplace, a Gemini CLI extension manifest, and `npx skills add`. See `docs/install.md`.
- Docs: `docs/install.md`, `docs/cli.md`, `docs/support.md`, `docs/limitations.md`, `docs/adapters.md`, `SECURITY.md`, `AGENTS.md`, `RELEASING.md`, README in English and Korean.
- MIT license.
