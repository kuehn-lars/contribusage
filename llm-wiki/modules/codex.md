---
type: module
status: active
updated: 2026-12-19
tracks: [Packages/ContribusageKit/Sources/ContribusageCodex, Packages/ContribusageKit/Tests/ContribusageCodexTests]
tags: [provider, codex]
---
# ContribusageCodex

Reads local rollout metadata. No authenticated requests, credential reads or model turns.

## Spec
- **Sections:** SPEC §8.5, §16.4
- **Requirements:** FR-3, FR-12, NFR-2, NFR-7, NFR-17
- **Tasks:** T-7.1 to T-7.3
- **Path:** `Packages/ContribusageKit/Sources/ContribusageCodex`

## Depends on
[[modules/core]] only. Tests use [[modules/test-support]].

## Contract
`CodexProvider` exposes push-only limits and activity (input, output and cache read tokens) through one `RolloutSource`. A readable sessions folder or a CLI in the search path suffices for availability. An initial empty report signals missing local quota to the coordinator. Calling `fetch()` throws the provider-specific `push-only` error.

## How it works
`RolloutSource` owns the event stream and the incremental reader. It subscribes before scanning, reconciles changed paths and stops on final cancellation. The reader bounds each pass by file size at open, skips lines above 1 MiB and keeps the partial tail on disk. Symlinks are rejected at open. A repeated quota advances event ordering while keeping the original observation time; the same windows under another plan are a new observation. `Rollout` reads every field on its own, so a malformed usage block leaves the quota usable and the other way round. Only the verified `plus` marker becomes a plan name.

`RolloutActivity` holds one rollout's counter, current turn and days. It accepts an increment only when the previous counter plus the last usage gives the new counter, and otherwise rebaselines and counts a skipped line. The days of all rollouts are summed on each report, a session once per day, and merged with the core's `HistoryStore`. A vanished rollout takes its days with it until they are frozen (FR-29).

On an M3 a release build scans 520 MB of generated rollouts in 1.2 s, updates in under 1 ms and adds 2 MB (`scansFiveHundredMegabytesOfRollouts`, `CONTRIBUSAGE_PERF_TESTS=1`). Duration in minutes keys the translated titles.

## Things that bite
A fork's file holds two `session_meta` records, its own and then its parent's; only the first counts. In 0.179.0 subagents are forks, so their tokens are missing from activity (SPEC §8.5.6).

A GUI launch may lack the shell's custom home. Archived or compressed sessions are excluded. Explicit refresh rechecks files but cannot make an old observation fresh.

## Related
[[decisions/0041-codex-local-usage-metadata]] · [[research/r-7-8-codex-rollouts]]
