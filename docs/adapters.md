# Adapters

`scripts/hand-it-off.sh` is app-neutral. Everything that depends on one agent app lives in an adapter:
`skills/hand-it-off/adapters/<app>/adapter.sh`, an executable that the core calls once per step.
`<app>` is lowercase letters, digits, and `-`; the user picks it with `--app <app>` or `HAND_IT_OFF_APP`.

## What the core does

Request ids and per-attempt tags (`<id>-<attempt>`), the work folder and state files (`inbox/`, `outbox/`,
`.sending`, `.sent`, `.done`, `.failed`), duplicate-send protection, waiting while the app is busy,
polling the reply with a time limit, saving the result, loading settings, and help text.

Before calling an adapter the core exports every `HAND_IT_OFF_*` setting from the config file that is not
already set in the environment, so an adapter reads its settings (`HAND_IT_OFF_<APP>_<KEY>`) from the
environment only. Adapters keep no state of their own.

## Commands

Every command prints its result on standard output and exits 0, even on failure. The first line is a
result code from the table below. Anything an adapter cannot do yet answers `error:not-implemented`.

| Command | Does | First line |
|---|---|---|
| `about` | one line: app name and support status | free text |
| `template` | print the message template. The core replaces the line `{{BODY}}` with the request and every `{{TAG}}` with the tag | the template, or `error:<code>` |
| `status` | look only; change nothing | `ready`, `not-open`, `error:<code>` |
| `open` | make the dedicated conversation window ready, opening it if it is missing. Never close it | `ready`, `opened`, `busy:<reason>`, `error:<code>` |
| `send <file>` | type the file's text into the dedicated window's input and press its send button | `sent`, `uncertain`, `busy:<reason>`, `error:<code>` |
| `read <tag>` | read the one reply carrying this tag. Never click, type, or scroll | `waiting`, `waiting:<reason>`, `partial`, `done`, `failed`, `error:<code>` |
| `check` | lines for `hand-it-off.sh check` | free text; exit 0 when ready, 1 otherwise |
| `explain <code>` | one line telling the user what to do about `error:<code>` or `busy:<reason>` | free text |

Result codes:

- `ready` / `opened`: the dedicated window is usable (`opened` means the adapter just opened it).
- `not-open`: the dedicated window is not open (from `status`).
- `sent`: the message went out and the input box is empty again.
- `uncertain`: send was pressed but the core cannot tell whether the message went out. The core records it as sent and never resends it.
- `busy:<reason>`: the app is in use (for example it is the frontmost app). The core retries every few seconds, up to `HAND_IT_OFF_BUSY_WAIT`. Nothing was typed.
- `waiting`, `waiting:<reason>`, `partial`: no complete reply yet; the core keeps polling.
- `done` then the body on the following lines: the reply, without the start and end markers.
- `failed` then one line: the app said it could not do the request.
- `error:<code>`: stop. The core prints `explain <code>` and exits 2. The core never retries an error.

## Rules every adapter keeps

- Use only one dedicated conversation, channel, or window per app. If it is missing or cannot be told apart from the user's own conversations, answer `error:<code>`. Never fall back to the user's main conversation.
- Do not change what the user sees in other windows (selection, scroll, view, focus). Do not close the dedicated window.
- If the app is the frontmost app, answer `busy:frontmost`. If the input box already has text, answer an error and never overwrite it.
- Find the send button by something stable (an accessibility identifier) inside the input's composer. Refuse buttons that would act outside the conversation (for example an email draft's send button).
- In `read`, return only the one reply that starts with the start marker for this tag and ends with the end marker, inside one message. If the reply is split, mixed with other messages, or the tag appears twice, answer an error instead of a partial result.
- If text was typed but could not be sent, clear the input again.

## Adding an app

1. Create `adapters/<app>/adapter.sh` (executable) and answer every command above. Start from `adapters/muse/adapter.sh`, which answers `error:not-implemented`.
2. Add tests: `tests/adapters.sh` checks the output format of every adapter automatically; add app tests like `tests/duet.sh` with a fake `osascript`.
3. Add the app to the table in README.md.
