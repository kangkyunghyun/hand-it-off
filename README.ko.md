<div align="center">

# hio

[English](README.md) | **한국어**

[![Release](https://img.shields.io/github/v/release/kangkyunghyun/hio)](https://github.com/kangkyunghyun/hio/releases) [![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE) [![platform: macOS](https://img.shields.io/badge/platform-macOS-lightgrey)](docs/support.md) [![CI](https://img.shields.io/github/actions/workflow/status/kangkyunghyun/hio/ci.yml?branch=main&label=CI)](https://github.com/kangkyunghyun/hio/actions/workflows/ci.yml)

**hio, hand it off.** 코딩 에이전트가 하던 일을 Claude Duet 같은 개인 에이전트 앱에 넘겨 줍니다.

[![hio 데모](assets/demo.gif)](assets/demo.mp4)

[빠른 시작](#빠른-시작) | [명령](docs/cli.md) | [보안](SECURITY.md)

</div>

코딩 에이전트(Claude Code, Codex, Antigravity 등)에게 "이거 Duet에 넘겨"라고 하면 에이전트가 `hio`를 실행합니다.

- **메인 대화는 그대로입니다.** 요청은 평소 쓰는 대화가 아니라 앱의 전용 대화 창에 들어갑니다.
- **두 번 보내지 않습니다.** 스스로 요청을 다시 보내지 않고, 준비 단계가 하나라도 빠져 있으면 아무것도 보내지 않습니다.
- **답장은 파일로 돌아옵니다.** 답장을 기다렸다가 로컬에 저장하고 에이전트에게 돌려줍니다.

## 빠른 시작

```bash
git clone https://github.com/kangkyunghyun/hio ~/.hio && ~/.hio/install.sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc
```

설치 스크립트는 `hio` 명령을 `~/.local/bin`에 링크하고, 찾은 코딩 에이전트마다 스킬을 링크합니다. `~/.local/bin`은 macOS 기본 PATH에 없어서 둘째 줄이 필요합니다. 이미 있는 것은 덮어쓰지 않습니다. 다른 설치 방법(Claude Code 플러그인, `npx skills`, Gemini 확장)과 옵션은 [docs/install.md](docs/install.md)에 있습니다.

이어서 Duet을 준비합니다.

1. Claude Duet을 열고 로그인합니다.
2. Duet 사이드바에서 `hand-it-off`라는 채널을 만듭니다.
3. 에이전트를 돌리는 앱에 손쉬운 사용 권한을 켭니다(시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용). macOS가 System Events 제어를 물으면 허용합니다.
4. `hio check --app duet`을 실행합니다.

세부 사항은 외우지 않아도 됩니다. `check`와 무언가를 보내는 모든 명령이 아직 빠진 단계만 순서대로 알려 주고, 다 될 때까지 아무것도 보내지 않습니다.

## hand-it-off에서 옮겨 오는 경우

hio의 예전 이름은 hand-it-off이고, 이미 설치한 것은 그대로 동작합니다.

- `hand-it-off` 명령은 같은 인자로 `hio`를 실행하고, 그렇다고 한 줄 알려 줍니다. 이 이름은 나중 릴리스에서 없앱니다.
- `HAND_IT_OFF_*` 설정도 그대로 읽습니다. 두 이름이 다 있으면 `HIO_*`가 이깁니다.
- 처음 실행할 때 `~/.config/hand-it-off/config`와 `~/.local/share/hand-it-off`를 `~/.config/hio/config`와 `~/.local/share/hio`로 옮깁니다. 새 경로가 이미 있으면 옮기지 않습니다. 옮기다 실패하면 옛 파일은 그 자리에 두고 그것을 씁니다.
- Duet 채널 기본값은 여전히 `hand-it-off`라서 만들어 둔 채널을 그대로 씁니다.
- `install.sh`로 설치했다면 `~/.hand-it-off/update.sh`를 실행한 뒤 `~/.hand-it-off/install.sh`를 한 번 실행합니다. 스킬과 명령을 `hio` 이름으로 링크하고 옛 스킬 링크를 지웁니다. 옛 GitHub 주소는 새 주소로 넘어옵니다.

## 쓰는 법

에이전트에게 "이거 Duet에 넘겨: 공개 날씨 API 세 곳의 무료 요금제를 비교해 줘"라고 하면 됩니다. 직접 실행해도 됩니다.

```bash
echo "Compare the free tiers of three public weather APIs. Table with limits and links." | hio ask --app duet
```

답장은 화면에 나오고 `~/.local/share/hio/outbox/<id>.md`에 저장됩니다. 명령, 종료 코드, 설정은 [docs/cli.md](docs/cli.md)에 있습니다.

## 지원 범위

macOS 전용입니다.

| 대상 앱 | 상태 |
|---|---|
| Claude Duet | 지원 |
| Muse(Meta) | 예정 |

| 코딩 에이전트 | 상태 |
|---|---|
| Claude Code, Codex, Antigravity CLI | 실행 확인 |
| Gemini CLI, Grok Build | 문서만 확인 |
| GitHub Copilot CLI | 예정 |

스킬 폴더, 공식 문서, 확인한 범위는 [docs/support.md](docs/support.md)에 있습니다.

## 보안

- hio는 macOS 손쉬운 사용으로 앱을 조작합니다. 그래서 실행하는 앱이 다른 앱을 조작할 수 있게 되니, 믿는 앱에만 권한을 줍니다.
- 앱의 전용 창에만 입력하고 그 창의 보내기 버튼만 누르며, 태그가 붙은 답장 하나만 읽습니다. 같은 요청을 스스로 두 번 보내지 않습니다.
- Duet 같은 앱은 자기 커넥터로 사용자 이름으로 메일 보내기 같은 일을 할 수 있습니다. hio는 앱 안에서 하는 일을 제한하지 않습니다.

자세한 내용과 Claude Code 허용 목록 예시는 [SECURITY.md](SECURITY.md)에 있습니다.

## 한계

- macOS 전용입니다.
- Duet은 한국어 UI에서만 시험했고 영어 UI는 시험하지 않았습니다.
- 창보다 긴 답장은 전용 창의 메시지 목록을 스크롤해서 읽고(메인 창은 건드리지 않음), 다 읽은 뒤 목록을 맨 아래로 내려 둡니다.

나머지는 [docs/limitations.md](docs/limitations.md)에 있습니다.

## 앞으로 할 일과 개발

다음은 Muse 어댑터이고, MCP 서버와 Claude Code 공식 플러그인 디렉터리 등재는 나중에 합니다. 기여하거나 앱을 더하려면 [AGENTS.md](AGENTS.md)와 [docs/adapters.md](docs/adapters.md)를 봅니다.

## 고지

hio는 독립 프로젝트이며 Anthropic, Meta와 제휴, 보증, 후원 관계가 없습니다. Claude Duet과 Muse는 함께 쓰는 앱의 이름으로만 적었고, 이름의 권리는 각 소유자에게 있습니다.

## 라이선스

[MIT](LICENSE)
