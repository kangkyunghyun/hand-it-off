hand-it-off: Hand tasks from your coding agent to personal agent apps (Claude Duet now, more later). Unofficial, not affiliated with Anthropic or Meta.

<!-- 히어로 이미지와 데모 GIF 자리(데모 준비 중) -->
> 데모 준비 중입니다.

[English](README.md)

코딩 에이전트에게 "이거 Duet에 넘겨"라고 하면 에이전트가 `hand-it-off`를 실행합니다. `hand-it-off`는 앱의 전용 대화 창에 요청을 입력하고 답장을 기다린 뒤 로컬 파일에 저장해 에이전트에게 돌려줍니다. 앱의 메인 대화는 건드리지 않습니다.

## 설치

**권장: 명령과 함께 이 맥에 있는 모든 에이전트의 스킬 폴더에 링크를 겁니다.**

```bash
git clone https://github.com/kangkyunghyun/hand-it-off ~/.hand-it-off && ~/.hand-it-off/install.sh
```

명령은 `~/.local/bin`에 들어가는데, 이 폴더는 macOS 기본 PATH에 없습니다. 어느 폴더에서든 사용자와 에이전트가 `hand-it-off`를 실행할 수 있게 한 번 추가합니다.

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc
```

`hand-it-off` 명령을 `~/.local/bin`에 링크하고, 찾은 코딩 에이전트마다 그 에이전트의 스킬 폴더에 스킬을 링크합니다(아래 표). 심볼릭 링크만 만들고 이미 있는 것은 덮어쓰지 않습니다. 옵션은 `--claude-only`, `--codex-only`, `--gemini-only`, `--agy-only`, `--grok-only`, `--copilot-only`(함께 써도 됩니다), `--all`, `--dry-run`, `--no-bin`입니다. 업데이트는 `~/.hand-it-off/update.sh`(`--check`는 확인만), 제거는 `~/.hand-it-off/uninstall.sh`로 합니다. 같은 기능을 `hand-it-off install-skill`로도 씁니다.

스킬만 다른 방법으로 설치할 수도 있습니다. 이때도 `hand-it-off` 명령은 필요하니 위 줄들을 먼저 실행합니다.

Claude Code 플러그인:

```text
/plugin marketplace add kangkyunghyun/hand-it-off
/plugin install hand-it-off@hand-it-off
```

[skills CLI](https://github.com/vercel-labs/skills)(고른 에이전트에 스킬 폴더를 복사합니다):

```bash
npx skills add kangkyunghyun/hand-it-off -g -a claude-code -a codex
```

Gemini CLI 확장(Gemini CLI 문서에 따르면 무료 이용자와 Google One 이용자에게는 2026년 6월 18일부터 Antigravity CLI가 Gemini CLI를 대신합니다. [확장 문서 상단 안내](https://geminicli.com/docs/extensions/) 참고):

```bash
gemini extensions install https://github.com/kangkyunghyun/hand-it-off
```

스킬 기능이 없는 에이전트는 [docs/snippets/AGENTS.md](docs/snippets/AGENTS.md)를 `AGENTS.md`, `GEMINI.md` 같은 지침 파일에 붙여 넣습니다.

## Duet은 처음 한 번 설정합니다

1. Duet에서 `hand-it-off`라는 채널을 만듭니다. 이 용도로만 쓰는 다른 채널이 있으면 `HAND_IT_OFF_DUET_CHANNEL`에 그 이름을 넣습니다.
2. 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 에이전트를 돌리는 앱(터미널, iTerm, 에이전트 앱)을 켭니다. macOS가 System Events 제어를 물으면 허용합니다.
3. 권장: Duet이 채널을 메인 창의 탭으로 열지 않게 하고 Duet을 다시 켭니다.

   ```bash
   defaults write com.anthropic.aibo.macOS AppleWindowTabbingMode manual   # 되돌리기: defaults delete com.anthropic.aibo.macOS AppleWindowTabbingMode
   ```

4. `hand-it-off init && hand-it-off open --app duet && hand-it-off check --app duet`을 실행합니다. 채널 창은 열린 채로 두고, 원하면 최소화합니다.

## 쓰는 법

에이전트에게 "이거 Duet에 넘겨: 공개 날씨 API 세 곳의 무료 요금제를 비교해 줘"라고 하면 됩니다. 직접 실행해도 됩니다.

```bash
echo "Compare the free tiers of three public weather APIs. Table with limits and links." | hand-it-off ask --app duet
```

답장은 화면에 나오고 `~/.local/share/hand-it-off/outbox/<id>.md`에 저장됩니다. 종료 코드는 0이 완료, 1이 앱이 할 수 없다고 답한 경우, 2가 오류(다음에 할 일을 함께 출력), 3이 시간 초과(`hand-it-off wait <id>`로 이어서 기다림), 4가 결과 없이 완료 표시만 있는 경우, 5가 보냈는지 확실하지 않은 경우입니다. 5가 나오면 사용자에게 Duet 창을 확인받기 전에는 다시 보내지 않고, 그 뒤 `retry`에는 `--force`가 필요합니다. 전체 명령은 `hand-it-off help`로 봅니다.

## 지원 범위

macOS 전용입니다.

| | 이름 | 상태 | 방법 | 문서 | 확인 |
|---|---|---|---|---|---|
| 대상 앱 | Claude Duet | 지원 | `--app duet` | | 이 맥에서 실행 |
| 대상 앱 | Muse(Meta) | 예정 | `--app muse`는 "not implemented yet"을 냅니다 | | |
| 코딩 에이전트 | Claude Code | 지원 | `~/.claude/skills` 또는 플러그인 | [skills](https://code.claude.com/docs/en/skills), [plugin marketplaces](https://code.claude.com/docs/en/plugins/create-marketplace) | 이 저장소에서 플러그인을 설치했고 `claude plugin details`에 스킬이 보임 |
| 코딩 에이전트 | Codex | 지원 | `~/.agents/skills` | [Codex skills](https://learn.chatgpt.com/docs/build-skills) | 이 맥에서 실행(`codex exec`) |
| 코딩 에이전트 | Antigravity CLI(`agy`) | 지원 | `~/.gemini/config/skills` | [Antigravity skills](https://antigravity.google/docs/skills) | 이 맥에서 실행(`agy -p`) |
| 코딩 에이전트 | Gemini CLI | 문서 확인 | `~/.gemini/skills` 또는 확장 | [skills](https://geminicli.com/docs/cli/skills/), [extensions](https://geminicli.com/docs/extensions/reference/) | 문서만 확인 |
| 코딩 에이전트 | Grok Build | 문서 확인 | `~/.grok/skills` | [skills](https://docs.grok.com/build/features/skills-plugins-marketplaces) | 문서만 확인 |
| 코딩 에이전트 | GitHub Copilot CLI | 예정(미확인) | `~/.copilot/skills`(`install.sh --copilot-only`) | [skills](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-skills) | 시험 맥에 Copilot CLI가 없어 시험하지 않음 |
| 설치 도구 | skills CLI | 문서 확인 | `npx skills add` | [agents.md](https://github.com/vercel-labs/skills/blob/main/docs/agents.md) | 로컬 클론에서 임시 홈으로 설치 |

스킬 폴더는 각 에이전트 문서와 [skills CLI 에이전트 표](https://github.com/vercel-labs/skills/blob/main/docs/agents.md)를 따릅니다. `~/.codex/skills`는 Codex 문서에 없어서 쓰지 않습니다. Grok Build는 `~/.agents/skills`와 Claude Code 스킬도 읽으므로 둘 다 링크하면 스킬이 두 번 보일 수 있습니다.

<details>
<summary>권한과 보안</summary>

- `hand-it-off`는 macOS 손쉬운 사용(`osascript`와 System Events)으로 대상 앱을 조작합니다. 실행하는 앱에 손쉬운 사용 권한이 필요하고, 그 앱 안에서 도는 다른 프로그램도 같은 일을 할 수 있게 됩니다. 믿는 앱에만 권한을 줍니다.
- 앱의 전용 창에만 입력하고 그 창의 보내기 버튼만 누르며, 태그가 붙은 답장 하나만 읽습니다. 받는 사람이나 초안 표시가 있는 메일 버튼은 누르지 않고 승인 카드도 누르지 않습니다. 전용 창은 없을 때만 열고, 닫거나 메인 창을 바꾸지 않습니다. 메인 창이 그 채널을 보여 주더라도 메인 창을 전용 창으로 쓰지 않고, 작성창에 보내기 버튼이 정확히 하나일 때만 누릅니다.
- 보내기 직전마다 앱이 맨 앞에 있지 않은지와 입력창이 비었는지 보고, 누르기 직전에는 입력창 글이 넣은 글과 똑같은지 다시 봅니다. 누른 뒤에 무엇이든 잘못되면 보낸 것으로 기록하고 저절로 다시 보내지 않습니다. 이 저장소에 든 어댑터만 불러오고, 앱을 부르는 호출마다 제한 시간(`HAND_IT_OFF_OSA_TIMEOUT`, 기본 30초)이 있습니다.
- Duet 같은 앱은 자기 커넥터로 사용자 이름으로 메일 보내기 같은 일을 할 수 있습니다. hand-it-off는 앱 안에서 하는 일을 제한하지 않습니다.
- Claude Code는 명령마다 허용을 묻습니다. 보내기, 기다리기, 확인은 묻지 않고 `update`, `install-skill`, `retry`는 계속 묻게 하려면 설정에 아래를 넣습니다.

  ```json
  { "permissions": { "allow": ["Bash(hand-it-off ask *)", "Bash(hand-it-off post *)", "Bash(hand-it-off wait *)", "Bash(hand-it-off status *)", "Bash(hand-it-off check *)"] } }
  ```

자세한 내용은 [SECURITY.md](SECURITY.md)에 있습니다.
</details>

## 동작 방식

`bin/hand-it-off`는 앱과 무관한 공통 부분입니다. 요청 id, 시도별 태그, 상태 파일, 중복 전송 방지, 대기, 폴링, 설정을 맡습니다. 앱마다 `adapters/<app>/`에 어댑터가 있고, 어댑터가 전용 창을 열고 입력하고 보내기를 누르고 태그 답장을 읽습니다([docs/adapters.md](docs/adapters.md)). 설정은 환경 변수나 `~/.config/hand-it-off/config`의 `KEY=VALUE` 줄로 정합니다. `HAND_IT_OFF_APP`, `HAND_IT_OFF_WORKDIR`, `HAND_IT_OFF_BUSY_WAIT`, `HAND_IT_OFF_DUET_CHANNEL`, `HAND_IT_OFF_DUET_APP_ID`, `HAND_IT_OFF_OSA_TIMEOUT`이 있습니다.

## 알려진 한계

- Duet은 한국어 UI 맥 한 대에서만 시험했습니다. 영어 UI 이름은 받도록만 했고 시험하지 않았습니다.
- 탭 판별은 별도 창인 경우만 실측했습니다.
- 요청이 Duet 메모리나 브리핑에 섞이는지는 확인하지 않았습니다.
- 손쉬운 사용 권한이 없는 경우는 가짜 `osascript`로만 시험했습니다.
- 긴 답장의 시작이 창 밖으로 밀려나면 읽지 못합니다(`waiting:start-not-visible`). 큰 결과는 나눠서 요청합니다.
- Duet 창에서는 링크 주소를 읽지 못해서 Duet에 URL을 글자로 쓰게 합니다.
- Duet은 코드 블록이 든 답장을 여러 메시지로 나눕니다. 그런 답장은 일부만 저장하지 않고 실패로 처리합니다. 끝 표식은 답장의 마지막 줄이어야 하고, 빈 답장은 실패로 봅니다.

## 앞으로 할 일

- Muse(Meta) 어댑터
- MCP 서버: 나중에
- Claude Code 공식 플러그인 디렉터리 등재: 나중에
- 하지 않을 것: 웹 스킬 업로드용 ZIP. hand-it-off는 로컬 맥 앱을 조작하므로 웹에서는 돌지 않습니다.

## 개발

[AGENTS.md](AGENTS.md)와 [RELEASING.md](RELEASING.md)를 봅니다. 바뀐 내용은 [CHANGELOG.md](CHANGELOG.md)에 있습니다.

## 고지

hand-it-off는 독립 프로젝트이며 Anthropic, Meta와 제휴, 보증, 후원 관계가 없습니다. Claude Duet과 Muse는 함께 쓰는 앱의 이름으로만 적었고, 이름의 권리는 각 소유자에게 있습니다.

## 라이선스

미정(TBD).
