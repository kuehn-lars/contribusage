---
type: decision
status: accepted
updated: 2026-12-20
aliases: [ADR-041]
tags: [provider, codex, privacy]
---
# ADR-041: Codex usage from local rollout metadata

- **Decided:** 2026-12-19 · **Spec:** SPEC §2.4, §8.5, §17.8 · **Supersedes:** — · **Amended by:** [[decisions/0043-codex-limit-checks]] (limits, shell lookup)

## Context

v1 shipped under [[decisions/0037-no-second-provider-for-v1]]. The follow-up to [[research/t-5-17-second-provider]] reproduced a two-window limits shape and usable token breakdowns. Some local events carry incomplete token breakdowns, and reading directly from the official App Server can involve an authenticated network request.

## Options

| Option | For | Against |
|---|---|---|
| Local rollout metadata | Event driven, supports both capabilities within the local-file boundary | Undocumented format, snapshots depend on writes |
| Official App Server usage RPC | Can read quota without a model turn | Authenticated network access, experimental CLI interface, no equivalent local history source |
| Interactive status | Official human-facing comparison | Requires a running interactive interface |

## Decision

Accept limits and activity from Codex CLI 0.179.0 plain rollout files under the app’s inherited absolute `CODEX_HOME/sessions` or the default `~/.codex/sessions`. Exclude archives, compressed files, credentials, conversation fields, account identifiers and workspace details. Use the official usage interfaces for manual validation only. Omit insights because the reviewed interfaces provide no suitable report.

The [terms](https://openai.com/policies/terms-of-use/) and [European terms](https://openai.com/policies/eu-terms-of-use/) restrict automated extraction, sharing access and bypassing limits. We interpret a local summary of usage metadata already written during normal operation as distinct from extracting service content. This carries interpretive risk. SPEC §8.5.1 records the boundary and [[research/r-7-8-codex-rollouts]] records the evidence.

## Consequences

Snapshots keep the observation timestamp and age independently of when contribusage reads them. Versioned fixtures and explicit unavailable states are needed as the format changes. See SPEC R-7 and R-8 for remaining validation.
