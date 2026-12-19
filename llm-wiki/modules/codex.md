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
`CodexProvider` exposes push-only limits. A readable sessions folder or a CLI in the search path suffices for availability. An initial empty report signals missing local quota to the coordinator. Calling `fetch()` throws the provider-specific `push-only` error.

## How it works
`RolloutSource` owns the event stream and the incremental reader. It subscribes before scanning, reconciles changed paths and stops on final cancellation. The reader bounds each pass by file size at open, skips lines above 1 MiB and keeps the partial tail on disk. Symlinks are rejected at open. A repeated quota advances event ordering while keeping the original observation time. Duration in minutes keys the translated titles.

## Things that bite
A GUI launch may lack the shell's custom home. Archived or compressed sessions are excluded. Explicit refresh rechecks files but cannot make an old observation fresh.

## Related
[[decisions/0041-codex-local-usage-metadata]] · [[research/r-7-8-codex-rollouts]]
