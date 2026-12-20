---
type: research
status: answered
updated: 2026-12-20
tracks: [Packages/ContribusageKit/Sources/ContribusageClaudeCode/ClaudeCodeProvider.swift]
tags: [research, claude-code, privacy]
---
# R-6: Claude Code's plan

- **Spec:** SPEC §17.0 R-6, §8.1.6, FR-50 · **Blocks:** T-6.10 · **Answered:** 2026-12-19

## Question
Does an official `claude` command name the plan, and what personal data does it print?

## Method
Claude Code 2.1.353 with a Pro subscription: `claude auth --help`, `claude auth status` three times under `time`, field names compared without recording their values.

## Findings
- `claude auth status` prints JSON by default (`--text` for prose). `subscriptionType` is `pro`; an undocumented `planTier` carries the same value here.
- The same object holds the email, the organization's name and ID and local paths. None of these may be stored, logged or shown.
- 0.07 s of CPU, 0.1 to 0.6 s in total, against about 1.7 s of CPU for a probe ([[research/r-1-probe-cost]]), so it runs with every probe and needs no cache.
- Not checked: Max, Team and Enterprise accounts, a logged out CLI and API key billing.

## Outcome
SPEC §8.1.6: decode `subscriptionType` only. T-6.10 done in [[modules/claude-code]].
