# Support

macOS only.

| | Name | Status | Skill folder or method | Docs | Checked |
|---|---|---|---|---|---|
| Target app | Claude Duet | supported | `--app duet` | | Ran on the test Mac |
| Target app | Pickle | supported, opt-in | `--app pickle` with `HIO_PICKLE_MAIN_CHAT=yes`; types into and reads the user's main Pickle chat | | Ran on the test Mac (Pickle 1.1.3, Korean UI) |
| Target app | Muse by Meta | supported, opt-in | `--app muse` with `HIO_MUSE_MAIN_CHAT=yes`; types into and reads the user's main Muse chat | | Ran on the test Mac (Muse 16.0, Korean UI) |
| Coding agent | Claude Code | supported | `~/.claude/skills`, or the plugin | [skills](https://code.claude.com/docs/en/skills), [plugin marketplaces](https://code.claude.com/docs/en/plugins/create-marketplace) | Plugin installed from this repo; skill listed by `claude plugin details` |
| Coding agent | Codex | supported | `~/.agents/skills` | [Codex skills](https://learn.chatgpt.com/docs/build-skills) | Ran on the test Mac (`codex exec`) |
| Coding agent | Antigravity CLI (`agy`) | supported | `~/.gemini/config/skills` | [Antigravity skills](https://antigravity.google/docs/skills) | Ran on the test Mac (`agy -p`) |
| Coding agent | Gemini CLI | documented | `~/.gemini/skills`, or the extension | [skills](https://geminicli.com/docs/cli/skills/), [extensions](https://geminicli.com/docs/extensions/reference/) | Docs only |
| Coding agent | Grok Build | documented | `~/.grok/skills` | [skills](https://docs.grok.com/build/features/skills-plugins-marketplaces) | Docs only |
| Coding agent | GitHub Copilot CLI | planned (unverified) | `~/.copilot/skills` (`install.sh --copilot-only`) | [skills](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-skills) | Not tested: Copilot CLI is not installed on the test Mac |
| Installer | skills CLI | documented | `npx skills add` | [agents.md](https://github.com/vercel-labs/skills/blob/main/docs/agents.md) | Installed from a local clone into a temporary home |

Skill folders follow each agent's docs and the [skills CLI agent table](https://github.com/vercel-labs/skills/blob/main/docs/agents.md). `~/.codex/skills` is not in Codex's docs, so it is not used. Grok Build also reads `~/.agents/skills` and Claude Code skills, so it may see the skill twice if you link both. Gemini CLI's docs say that for unpaid and Google One users it was replaced by Antigravity CLI on June 18, 2026 ([banner](https://geminicli.com/docs/extensions/)).
