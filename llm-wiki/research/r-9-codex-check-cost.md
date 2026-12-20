---
type: research
status: answered
updated: 2026-12-20
tracks: [Packages/ContribusageKit/Sources/ContribusageCodex]
tags: [research, provider, codex, scheduling, energy]
---
# R-9: Codex check cost

- **Spec:** SPEC §8.5, §12, NFR-5 · **Blocks:** nothing · **Answered:** 2026-12-20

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

- **In the app.** The Release build of the branch was started with `open`, so without the shell's environment, as from Finder, with Codex checked every minute. It found `codex` through the login shell, and every check saved a snapshot with origin `poll`.
- **Quota.** Ten checks over ten minutes changed no percentage, while Codex wrote no session file. Together with the five checks above there is no sign that a check costs quota.
- **App CPU.** With Claude Code probing every minute as well, the app used 0.35 % of one core with Codex checked every minute and 0.25 % with it checked every hour (10 and 5 minutes). A check every minute therefore adds about 0.1 %, and the 5 min default about 0.02 %. The footprint stayed at 27 MB.

## Outcome

[[decisions/0043-codex-limit-checks]] keeps Claude Code's policy, 5 min by default and 1 min at the fastest.
