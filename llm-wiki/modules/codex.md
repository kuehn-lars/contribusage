---
type: module
status: active
updated: 2026-12-20
tracks: [Packages/ContribusageKit/Sources/ContribusageCodex, Packages/ContribusageKit/Tests/ContribusageCodexTests]
tags: [provider, codex]
---
# ContribusageCodex

Checks limits through `codex app-server` and reads local rollout metadata. No credential reads and no model turns; the signed-in request is Codex's own.

## Spec
- **Sections:** SPEC §8.5, §16.4
- **Requirements:** FR-3, FR-12, NFR-2, NFR-7, NFR-17
- **Tasks:** T-7.1 to T-7.6
- **Path:** `Packages/ContribusageKit/Sources/ContribusageCodex`

## Depends on
[[modules/core]] only. Tests use [[modules/test-support]].

## Contract
`CodexProvider` exposes limits through `CodexLimits` (polled by `fetch()`, pushed from the files) and activity (input, output and cache read tokens) through `RolloutSource`. A located `codex` or a readable sessions folder suffices for availability. An empty push means no local quota and changes nothing in the coordinator.

## How it works
`CodexLimits` runs `codex app-server` through the core's `ToolExecutable` and sends three JSON lines (SPEC §8.5.7). `AppServer` finds the reply by its ID `contribusage-limits`, decodes only the windows and the plan marker and maps failures without their text. Both sources build windows through one `UsageWindow` initializer, so labels and notification keys agree. `CodexHome` resolves `CODEX_HOME` once, on the first subscription or check, and serves the reader and the check.

`RolloutSource` owns the event stream and the incremental reader. It subscribes before scanning, reconciles changed paths and stops on final cancellation. The reader bounds each pass by file size at open, skips lines above 1 MiB and keeps the partial tail on disk. Symlinks are rejected at open. A repeated quota advances event ordering while keeping the original observation time; the same windows under another plan are a new observation. `Rollout` reads every field on its own, so a malformed usage block leaves the quota usable and the other way round. Only the verified `plus` marker becomes a plan name.

`RolloutActivity` holds one rollout's counter, current turn and days. It accepts an increment only when the previous counter plus the last usage gives the new counter, and otherwise rebaselines and counts a skipped line. The days of all rollouts are summed on each report, a session once per day, and merged with the core's `HistoryStore`. A vanished rollout takes its days with it until they are frozen (FR-29).

On an M3 a release build scans 520 MB of generated rollouts in 1.2 s, updates in under 1 ms and adds 2 MB (`scansFiveHundredMegabytesOfRollouts`, `CONTRIBUSAGE_PERF_TESTS=1`). Duration in minutes keys the translated titles.

## Things that bite
A fork's file holds two `session_meta` records, its own and then its parent's; only the first counts. In 0.179.0 subagents are forks, so their tokens are missing from activity (SPEC §8.5.6).

The reply holds the account ID: never put it, or an error's text, into a `SourceError`, a log or diagnostics. `unparseable` is offered as raw output, so it carries a fixed text. Codex refuses a `CODEX_HOME` that does not exist, so the default home is passed on only to replace an inherited relative one, which the reader ignores. A missing `codex` is located again on every check (a login shell run and four `--version` attempts), as for Claude Code. The app server exits with 0 even when signed out; only the message tells signed out from API key billing.

Archived or compressed sessions are excluded. Explicit refresh rechecks files but cannot make an old observation fresh.

## Related
[[decisions/0041-codex-local-usage-metadata]] · [[decisions/0043-codex-limit-checks]] · [[research/r-9-codex-check-cost]] · [[research/r-7-8-codex-rollouts]]
