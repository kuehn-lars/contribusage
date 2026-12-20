<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/header-dark.svg">
    <img src="docs/assets/header.svg" alt="contribusage. Know your limits before your agents do." width="760">
  </picture>
</p>

<p align="center">
  Claude Code and Codex usage in your Mac's menu bar, next to your GitHub contributions.
</p>

<p align="center">
  <a href="https://github.com/kuehn-lars/contribusage/releases/latest"><img src="docs/assets/download.svg" alt="Download for Mac" height="46"></a>
</p>

<p align="center">
  <sub>Free and open source. For Apple silicon Macs with macOS 14 or later.</sub>
</p>

<br>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/popover-dark.png">
    <img src="docs/assets/popover.png" alt="The contribusage popover below its menu bar label. Claude Code on the Max plan: session 23 percent, week 61 percent, in terracotta. Codex on the Plus plan: 5 hours 38 percent, week 52 percent, in purple. Below them a heatmap of both agents and GitHub." width="100%">
  </picture>
</p>

<p align="center">
  Your plans' limits, with the time each one resets. Notifications warn you at the thresholds you choose.
</p>

<br>

<h3 align="center">What they did today</h3>

<p align="center">
  Requests, sessions and tokens, counted on your Mac from the files your agents already write.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/activity-dark.png">
    <img src="docs/assets/activity.png" alt="Two activity cards. Claude Code today: 668 requests, 8 sessions, 5.3 million tokens. Codex today: 112 requests, 3 sessions, 1.8 million tokens. Each with a bar chart of the last seven days in its own color." width="100%">
  </picture>
</p>

<br>

<h3 align="center">Half a year in one grid</h3>

<p align="center">
  Each agent has its own color, and your GitHub contributions join them.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/heatmap-dark.png">
    <img src="docs/assets/heatmap.png" alt="A heatmap of the last 26 weeks with Claude Code in terracotta, Codex in purple and GitHub in green" width="100%">
  </picture>
</p>

<br>

<h3 align="center">At home in the menu bar</h3>

<p align="center">
  Eight styles. Show every provider side by side, in one icon or in an item of its own. Pick brand colors, system colors or black and white, and logos in color, in black and white, as plain symbols or not at all.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/menu-bar-dark.png">
    <img src="docs/assets/menu-bar.png" alt="Menu bar labels for Claude Code at 23 percent and Codex at 38 percent: side by side with their logos in the prompt, rings and logo styles; one shared icon with each value in its provider color, as prompt and rings, and one provider alone; then system colors, black and white, and without logos" width="100%">
  </picture>
</p>

<br>

## Private by design

- **No credentials.** contribusage never reads your Claude Code or Codex login. It asks the official `claude` and `codex` commands, which use their own login, and reads the session files both tools keep on your Mac.
- **No prompts.** It keeps counts, models and times from those files, never your messages.
- **No tracking.** There is no analytics and no crash reporter. The app itself contacts only `api.github.com`, and only if you connect GitHub. That token stays in your Keychain.

[SPEC §2](SPEC.md#2-constitution-non-negotiable-principles) has the full rules and the reasons behind them.

## Install

1. Download the DMG from the [latest release](https://github.com/kuehn-lars/contribusage/releases/latest) and drag contribusage to Applications.
2. Run this once in Terminal, then open the app:

   ```bash
   xattr -dr com.apple.quarantine /Applications/contribusage.app
   ```

The second step is needed because the app is not notarized by Apple, so macOS blocks its first launch. You can also open the app once, close the warning, and choose **Open Anyway** in System Settings under Privacy & Security. To check that your download is the one CI built, see [Verify a download](SECURITY.md#verify-a-download).

You need [Claude Code](https://code.claude.com) with a subscription, [Codex](https://developers.openai.com/codex), or both. contribusage turns on the ones it finds at first launch. If you are updating from 1.0, switch Codex on in **Settings** under **Providers**. GitHub is optional and needs a personal access token with read-only access.

## Where the numbers come from

| Data | Source | Updated |
|:--|:--|:--|
| **Claude Code limits** | `claude -p "/usage"` | Every 5 minutes by default, 1 minute at the fastest |
| **Claude Code plan** | `claude auth status`, only the plan's name | With the limits |
| **Claude Code activity** | Transcripts in `~/.claude/projects` | As files change |
| **Codex limits and plan** | `codex app-server`, plus session files | Every 5 minutes by default, 1 minute at the fastest, and as files change |
| **Codex activity** | Session files in `~/.codex/sessions` | As files change |
| **GitHub** | GraphQL API with your token | Every 10 minutes to 6 hours |

When a tool adds or drops a limit, the app follows without an update. Checking Claude Code every minute takes about 0.08 % CPU and 23 MB of memory ([measurements](llm-wiki/research/r-1-probe-cost.md)).

<details>
<summary><b>Good to know about Codex</b></summary>
<br>

- Limits come from Codex's own app server, which Codex marks as experimental. A check starts no Codex turn. The newest value wins, whether it comes from a check or from a session file.
- If a check fails, the last limits stay visible with their age, and session files keep updating them. They count as stale after 30 minutes.
- Activity leaves out archived, compressed and forked sessions. In Codex 0.179.0 that includes subagents.
- A custom `CODEX_HOME` is read from your login shell and must be an absolute path.
- The formats are [verified](llm-wiki/research/r-7-8-codex-rollouts.md) with Codex CLI 0.179.0 on the Plus plan.

</details>

## Planned next

- **Antigravity** and more coding agents
- Live limits while you work, through Claude Code's [status line](SPEC.md#176-phase-6-optional-and-release-m5)
- A download notarized by Apple, if enough people use the app

## Build from source

You need Xcode 26 or later. An app you build yourself opens without the extra step above.

```bash
git clone https://github.com/kuehn-lars/contribusage.git && cd contribusage
xcodebuild -scheme Contribusage -configuration Release -derivedDataPath .build/xcode
open .build/xcode/Build/Products/Release/contribusage.app
```

contribusage is native Swift 6 and SwiftUI, written spec-first with coding agents. [`SPEC.md`](SPEC.md) says what to build, [`llm-wiki/`](llm-wiki/overview.md) records how and why, and [`AGENTS.md`](AGENTS.md) is the protocol every agent follows. [CONTRIBUTING.md](CONTRIBUTING.md) covers tests and pull requests.

## Thanks

- [ccusage](https://github.com/ryoppippi/ccusage) by [@ryoppippi](https://github.com/ryoppippi), the reference for counting Claude Code's tokens. Daily totals match within 1 %.
- Andrej Karpathy's [LLM wiki pattern](llm-wiki/sources/karpathy-llm-wiki.md), kept in [Obsidian](https://obsidian.md).
- [Simple Icons](https://simpleicons.org) (Claude outline, CC0) and [Lobe Icons](https://github.com/lobehub/lobe-icons) (Codex outline and color mark, MIT, © LobeHub).

<br>

<p align="center">
  <sub>
    <a href="LICENSE">MIT License</a>. An independent project, not affiliated with or endorsed by Anthropic, OpenAI or GitHub.<br>
    Claude and Claude Code are trademarks of Anthropic, PBC. OpenAI and Codex are trademarks of OpenAI. GitHub is a trademark of GitHub, Inc.<br>
    Apple, macOS and Apple silicon are trademarks of Apple Inc. All logos belong to their owners.
  </sub>
</p>
