hand-it-off: Hand tasks from your coding agent to personal agent apps (Claude Duet now, more later). Unofficial, not affiliated with Anthropic or Meta.

<!-- Hero image and demo GIF go here (demo coming). -->
> Demo coming.

[한국어](README.ko.md)

You ask your coding agent to "hand this off to Duet". The agent runs `hand-it-off`, which types the request into a dedicated conversation window of the app, waits for the reply, saves it to a local file, and gives it back to your agent. Your main conversation in the app is not touched.

## Install

**Recommended: the command plus skill links for every agent found on your Mac.**

```bash
git clone https://github.com/kangkyunghyun/hand-it-off ~/.hand-it-off && ~/.hand-it-off/install.sh
```

The command goes into `~/.local/bin`, which is not on the default macOS PATH. Add it once, so that you and your agents can run `hand-it-off` from any folder:

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc
```

This links `hand-it-off` into `~/.local/bin` and the skill into the skill folder of each coding agent it finds (table below). It only creates symlinks and never overwrites anything already there. Options: `--claude-only`, `--codex-only`, `--gemini-only`, `--agy-only`, `--grok-only`, `--copilot-only` (combinable), `--all`, `--dry-run`, `--no-bin`. Update with `~/.hand-it-off/update.sh` (`--check` to only look), remove with `~/.hand-it-off/uninstall.sh`. The same logic is `hand-it-off install-skill`.

Other ways to install the skill (the `hand-it-off` command is still needed, so run the lines above first):

Claude Code plugin:

```text
/plugin marketplace add kangkyunghyun/hand-it-off
/plugin install hand-it-off@hand-it-off
```

[skills CLI](https://github.com/vercel-labs/skills) (copies the skill folder to the agents you pick):

```bash
npx skills add kangkyunghyun/hand-it-off -g -a claude-code -a codex
```

Gemini CLI extension (Gemini CLI's docs say that for unpaid and Google One users it was replaced by Antigravity CLI on June 18, 2026; see [the banner on its extensions page](https://geminicli.com/docs/extensions/)):

```bash
gemini extensions install https://github.com/kangkyunghyun/hand-it-off
```

Agents without skills: paste [docs/snippets/AGENTS.md](docs/snippets/AGENTS.md) into your `AGENTS.md`, `GEMINI.md`, or other instruction file.

## Set up Duet once

1. In Duet, create a channel named `hand-it-off` (or set `HAND_IT_OFF_DUET_CHANNEL` to a channel you use only for this).
2. In System Settings > Privacy & Security > Accessibility, enable the app that runs your agent (Terminal, iTerm, or the agent app). Allow control of System Events when macOS asks.
3. Recommended: keep Duet from opening the channel as a tab of its main window, then restart Duet.

   ```bash
   defaults write com.anthropic.aibo.macOS AppleWindowTabbingMode manual   # undo: defaults delete com.anthropic.aibo.macOS AppleWindowTabbingMode
   ```

4. `hand-it-off init && hand-it-off open --app duet && hand-it-off check --app duet`. The channel window stays open; minimize it if you like.

## Use

Ask your agent: "Hand this off to Duet: compare the free tiers of three public weather APIs." Or run it yourself:

```bash
echo "Compare the free tiers of three public weather APIs. Table with limits and links." | hand-it-off ask --app duet
```

The reply is printed and saved to `~/.local/share/hand-it-off/outbox/<id>.md`. Exit codes: 0 done, 1 the app said it could not do it, 2 error (the message says what to do next), 3 timeout (`hand-it-off wait <id>` continues), 4 done marker without a result, 5 the send may have gone out (ask the user to check the Duet window before sending again; `retry` then needs `--force`). `hand-it-off help` lists every command.

## Support

macOS only.

| | Name | Status | How | Docs | Checked |
|---|---|---|---|---|---|
| Target app | Claude Duet | supported | `--app duet` | | Ran on this Mac |
| Target app | Muse by Meta | planned | `--app muse` answers "not implemented yet" | | |
| Coding agent | Claude Code | supported | `~/.claude/skills`, or the plugin | [skills](https://code.claude.com/docs/en/skills), [plugin marketplaces](https://code.claude.com/docs/en/plugins/create-marketplace) | Plugin installed from this repo; skill listed by `claude plugin details` |
| Coding agent | Codex | supported | `~/.agents/skills` | [Codex skills](https://learn.chatgpt.com/docs/build-skills) | Ran on this Mac (`codex exec`) |
| Coding agent | Antigravity CLI (`agy`) | supported | `~/.gemini/config/skills` | [Antigravity skills](https://antigravity.google/docs/skills) | Ran on this Mac (`agy -p`) |
| Coding agent | Gemini CLI | documented | `~/.gemini/skills`, or the extension | [skills](https://geminicli.com/docs/cli/skills/), [extensions](https://geminicli.com/docs/extensions/reference/) | Docs only |
| Coding agent | Grok Build | documented | `~/.grok/skills` | [skills](https://docs.grok.com/build/features/skills-plugins-marketplaces) | Docs only |
| Coding agent | GitHub Copilot CLI | planned (unverified) | `~/.copilot/skills` (`install.sh --copilot-only`) | [skills](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-skills) | Not tested: Copilot CLI is not installed on the test Mac |
| Installer | skills CLI | documented | `npx skills add` | [agents.md](https://github.com/vercel-labs/skills/blob/main/docs/agents.md) | Installed from a local clone into a temporary home |

Skill folders follow each agent's docs and the [skills CLI agent table](https://github.com/vercel-labs/skills/blob/main/docs/agents.md). `~/.codex/skills` is not in Codex's docs, so it is not used. Grok Build also reads `~/.agents/skills` and Claude Code skills, so it may see the skill twice if you link both.

<details>
<summary>Permissions and security</summary>

- `hand-it-off` drives the target app through macOS Accessibility (`osascript` and System Events). The app that runs it needs Accessibility permission, and any program running in that app can then do the same. Grant it only to apps you trust.
- It types only into the app's dedicated window, presses only that window's send button, and reads only the one tagged reply. It refuses buttons marked as an email recipient or draft and never clicks approval cards. It opens the dedicated window only when it is missing, never closes it, and never changes the main window. Duet's main window is never taken as the dedicated window, even when it shows that channel, and the send button is pressed only when exactly one is in the composer.
- Right before every send it checks that the app is not frontmost and its input box is empty, and right before pressing it checks that the input holds exactly the typed text. If anything goes wrong after pressing, the request counts as sent and is never resent automatically. Only adapters bundled in this repository are loaded, and every call into the app has a time limit (`HAND_IT_OFF_OSA_TIMEOUT`, default 30 s).
- An app like Duet can act in your name through its own connectors (for example, email). hand-it-off does not limit what the app does.
- Claude Code asks before each command. To let it send, wait, and check without asking, while still asking for `update`, `install-skill`, and `retry`, add this to your settings:

  ```json
  { "permissions": { "allow": ["Bash(hand-it-off ask *)", "Bash(hand-it-off post *)", "Bash(hand-it-off wait *)", "Bash(hand-it-off status *)", "Bash(hand-it-off check *)"] } }
  ```

See [SECURITY.md](SECURITY.md).
</details>

## How it works

`bin/hand-it-off` is app-neutral: request ids, per-attempt tags, state files, duplicate-send protection, waiting, polling, settings. Each app has an adapter in `adapters/<app>/` that opens its dedicated window, types, presses send, and reads the tagged reply ([docs/adapters.md](docs/adapters.md)). Settings are environment variables or `KEY=VALUE` lines in `~/.config/hand-it-off/config`: `HAND_IT_OFF_APP`, `HAND_IT_OFF_WORKDIR`, `HAND_IT_OFF_BUSY_WAIT`, `HAND_IT_OFF_DUET_CHANNEL`, `HAND_IT_OFF_DUET_APP_ID`, `HAND_IT_OFF_OSA_TIMEOUT`.

## Known limitations

- Duet was tested on one Mac with Korean UI. English UI names are accepted but untested.
- Tab detection was measured only for a separate window.
- Whether requests show up in Duet's memory or briefings is not verified.
- Missing Accessibility permission was tested only with a fake `osascript`.
- If a long reply's start scrolls out of the window, it cannot be read (`waiting:start-not-visible`). Split large results.
- Link addresses cannot be read from Duet's window, so Duet is asked for plain-text URLs.
- Duet splits replies with code blocks into several messages; those are rejected, not saved partially. The end marker must be the reply's last line, and an empty reply counts as a failure.

## Roadmap

- Muse by Meta adapter.
- MCP server: later.
- Listing in the official Claude Code plugin directory: later.
- Not planned: a ZIP for web skill uploads (hand-it-off drives local Mac apps, so it cannot run there).

## Development

See [AGENTS.md](AGENTS.md) and [RELEASING.md](RELEASING.md). Changes are in [CHANGELOG.md](CHANGELOG.md).

## Disclaimer

hand-it-off is an independent project. It is not affiliated with, endorsed by, or sponsored by Anthropic or Meta. Claude Duet and Muse are named only as the apps it works with; their names belong to their owners.

## License

TBD.
