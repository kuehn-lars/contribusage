---
type: research
status: open
updated: 2026-12-19
tracks: [Packages/ContribusageKit/Tests/ContribusageCodexTests/Fixtures/0.179.0]
tags: [research, provider, codex]
---
# R-7 and R-8: Codex rollout metadata

- **Spec:** SPEC §8.5, §16.2, T-7.1 · **Blocks:** broader support claims · **Baseline checked:** 2026-12-19

## Question

Which local records reliably establish quota, token increments and user requests?

## Method

Compared the latest Plus base observation with the official [App Server](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/app-server/README.md) using only initialization and `account/rateLimits/read`. Checked event keys, identity relationships and counter differences in six local 0.179.0 rollouts without emitting identifiers, content or real quota values. Cross-checked [protocol definitions](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/protocol/src/protocol.rs) and [recorder layouts](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/rollout/src/recorder.rs).

## Findings

- **R-7.** Both base slots matched the RPC on duration, used percentage and Unix reset seconds. Only the Plus shape is verified. Weekly-only and omitted-plan fixtures test parser behavior. Neither establishes a Pro wire format.
- **R-8.** Root user tasks and matching turn contexts were present even without a user-message event. A child task can carry the user trigger too. Require the root identity check. Clear attribution on a new task, completion or abort. Count each verified request at its start and each session on days with a request or accepted usage. Resuming the same session on the same day adds no session. Use identifiers only for local reconciliation.
- **Worked fixture.** In UTC, `activity.jsonl` yields one request and one session on 2026-01-01. The first increment gives 70 input, 30 cached and 20 output. The repeat gives zero. The next adds 15, 10 and 10, for 155 tokens in total, all attributed to model-a. Reasoning is included in output. Incomplete context estimates cannot establish consumption. On a counter reset or unexplained jump skip that increment and resume from a complete baseline. Skip activity with `forked_from_id` to avoid counting copied history. Forked files carry a second `session_meta`, the parent's without `forked_from_id`, so only the first one decides. Every subagent rollout seen in 0.179.0 was such a fork.
- **Coverage.** [Configuration](https://developers.openai.com/codex/config-advanced/) locates state under `CODEX_HOME`. A GUI launch can lack shell overrides. Only count available active plain rollouts. Archiving, compression, deletion and absent persistence can remove coverage. An absent rollout contributes no observations. History preferences alone do not prove which rollouts exist.

- **Reconciliation.** An independent count over real local rollouts gave the same requests, sessions and tokens per day as the app's reader. A null plan marker can appear between `plus` ones. 0.158 alpha rollouts hold only estimates without a breakdown and count nothing.

## Outcome

[[decisions/0041-codex-local-usage-metadata]] accepts this baseline. Open questions include Pro and other plan variants, nonzero cache writes, fork-only deltas, retention and effects of disabling history persistence. No completeness guarantee for local history.
