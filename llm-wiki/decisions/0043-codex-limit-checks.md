---
type: decision
status: accepted
updated: 2026-12-20
aliases: [ADR-043]
tags: [provider, codex, scheduling, privacy]
tracks: [Packages/ContribusageKit/Sources/ContribusageCodex]
---
# ADR-043: Codex limits are checked through its app server

- **Decided:** 2026-12-20 · **Spec:** SPEC FR-6, §8.5, §11.6, §12, §17.8 · **Supersedes:** the limits part of [[decisions/0041-codex-local-usage-metadata]]

## Context

[[decisions/0041-codex-local-usage-metadata]] took Codex's limits from session files only. They change only when Codex runs a turn on this Mac, so after a break, a reset or work on another device the value is old and nothing can refresh it. Claude Code's options in Settings (executable, override, interval) had no counterpart, because the app never ran `codex`.

## Options

| Option | For | Against |
|---|---|---|
| Session files only, as before | No request on the account, no experimental interface | Old values, no useful settings |
| `codex app-server` with `account/rateLimits/read` | Current values without a model turn, the CLI signs in itself | The CLI marks the app server experimental, each check is a request to OpenAI |
| Both, the newest reading wins | Live while Codex works, current while it does not, survives a broken interface | Two sources for one value |
| The usage endpoint directly | No process | Needs Codex's token; forbidden by SPEC §2 |

## Decision

Both. The app runs the official `codex`, which makes the request with its own login, as `claude -p "/usage"` does for Claude Code. The policy is Claude Code's: 5 min by default, 1 to 60 min. A check is dated when it completes, a session file reading when Codex wrote it, and the newer one shows. A failed check keeps the last limits, and session files keep updating them.

The login shell may locate `codex` and name `CODEX_HOME`, which ADR-041 excluded: an app started from Finder sees neither.

OpenAI's [terms](https://openai.com/policies/terms-of-use/) restrict automated extraction of data. We read a person checking their own quota through the vendor's unmodified client as ordinary use of that client. This carries interpretive risk and is not legal advice.

## Consequences

- The locator and its cache move to the core as `ToolLocator` and `ToolExecutable`, shared by both providers.
- `ProcessRequest` can carry input. The app server drops the reply when its input closes early, so the runner holds it open until the reply.
- The reply holds the account ID. Only the windows and the plan marker are decoded, and errors and diagnostics never carry the reply.
- A provider whose limits also arrive without its executable says so in its descriptor, so a missing `codex` keeps the last limits visible. Claude Code's behavior is unchanged.
- Signed out and API key billing share the error code -32600. They are told apart by the message, and an unknown message becomes a general error.
- If Codex changes or removes the interface, the app falls back to what ADR-041 gave.
- Cost: [[research/r-9-codex-check-cost]].
