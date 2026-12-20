---
type: research
status: open
updated: 2026-12-20
tracks: [Packages/ContribusageKit/Sources/ContribusageCodex]
tags: [research, provider, codex, scheduling, energy]
---
# R-9: Codex check cost

- **Spec:** SPEC §8.5, §12, NFR-5 · **Blocks:** nothing; the long idle run is due before release

## Question

What does one `account/rateLimits/read` cost the Mac and the plan, and how does it fail?

## Method

Codex CLI 0.179.0 on an Apple M3. `codex app-server` over standard input and output with `initialize`, `initialized` and `account/rateLimits/read`. Five checks in a row, then one each with an empty Codex home, with a made-up API key and with an unreachable proxy. Only shapes and error texts were kept.

## Findings

- A check takes 0.4 to 0.7 s wall clock and 0.10 to 0.13 s CPU. A Claude Code probe takes about 1.65 s CPU ([[research/r-1-probe-cost]]).
- The whole-number percentages did not change over the five checks. This is weak evidence; the request starts no model turn.
- Closing standard input right after writing lost the reply in 3 of 3 runs. Held open, the reply came and the process exited with 0 once the input closed.
- Every failure is a JSON-RPC error with exit code 0. Signed out: -32600 "codex account authentication required to read rate limits". API key: -32600 "chatgpt authentication required to read rate limits". Unreachable service: -32603 with the address of OpenAI's service in the text.
- The result holds an account ID, credits and the same windows as the session files, under camel case names.
- Starting the app server opens Codex's own state databases. It created no session file.

## Outcome

[[decisions/0043-codex-limit-checks]]. Open: percentages over a longer idle run with checks every minute.
