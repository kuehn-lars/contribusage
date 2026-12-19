---
type: decision
status: proposed
updated: 2026-12-19
aliases: [ADR-041]
tags: [provider, codex, privacy]
---
# ADR-041: Codex usage from local rollout metadata

- **Decided:** pending T-7.1 · **Spec:** SPEC §2.4, §8.5, §17.8 · **Supersedes:** —

## Context

v1 shipped under [[decisions/0037-no-second-provider-for-v1]]. The follow-up to [[research/t-5-17-second-provider]] reproduced a two-window limits shape and usable token breakdowns. Some local events carry incomplete token breakdowns, and reading directly from the official App Server can involve an authenticated network request.

## Options

| Option | For | Against |
|---|---|---|
| Local rollout metadata | Event driven, supports both capabilities within the proposed local-file boundary | Undocumented format, snapshots depend on writes |
| Official App Server usage RPC | Can read quota without a model turn | Authenticated network access, experimental CLI interface, no equivalent local history source |
| Interactive status | Official human-facing comparison | Requires a running interactive interface |

## Decision

Use an allowlist of metadata from Codex-written local rollouts for limits and activity, subject to the gate review. Use the official usage interfaces for manual validation. Insights have no selected source.

## Consequences

Snapshots keep the observation timestamp and age independently of when contribusage reads them. Versioned fixtures and explicit unavailable states are needed as the format changes. See SPEC R-7 and R-8 for remaining validation.
