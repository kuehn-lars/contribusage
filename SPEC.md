# contribusage: Specification

> A native macOS menu bar app for Apple Silicon that shows the usage of your AI coding tools (starting with Claude Code) and your GitHub contributions at a glance.

| | |
|---|---|
| **Product name** | contribusage (lowercase, one word: *contrib*utions + *usage*) |
| **Spec version** | 0.1 (Draft) |
| **Date** | 2026-09-28 |
| **Platform** | macOS 14 Sonoma or later, **Apple Silicon (arm64) only** |
| **Language** | Swift 6, SwiftUI |
| **Providers in v1** | Claude Code (more AI coding tools later, see [section 7](#7-provider-model)) |
| **Development style** | Spec Driven Development: this file is the source of truth. Code follows the spec, not the other way around. |

---

## Table of contents

0. [How to use this spec](#0-how-to-use-this-spec)
1. [Vision, goals and non-goals](#1-vision-goals-and-non-goals)
2. [Constitution: non-negotiable principles](#2-constitution-non-negotiable-principles)
3. [Glossary](#3-glossary)
4. [User stories and acceptance criteria](#4-user-stories-and-acceptance-criteria)
5. [Functional requirements](#5-functional-requirements)
6. [Non-functional requirements](#6-non-functional-requirements)
7. [Provider model](#7-provider-model)
8. [Data sources](#8-data-sources)
9. [Architecture](#9-architecture)
10. [Data model and interfaces](#10-data-model-and-interfaces)
11. [UI specification](#11-ui-specification)
12. [Refresh policy](#12-refresh-policy)
13. [Error handling](#13-error-handling)
14. [Security and privacy](#14-security-and-privacy)
15. [Project setup](#15-project-setup)
16. [Testing strategy](#16-testing-strategy)
17. [Implementation plan and tasks](#17-implementation-plan-and-tasks)
18. [Decision log](#18-decision-log)
19. [Open questions and risks](#19-open-questions-and-risks)
20. [Known macOS and Apple Silicon pitfalls](#20-known-macos-and-apple-silicon-pitfalls)
21. [Appendices](#21-appendices)

---

## 0. How to use this spec

This file drives the whole project. The workflow for every change, whether done by you or by Claude Code:

1. **Pick a task** from [section 17](#17-implementation-plan-and-tasks). Tasks reference requirement IDs (`FR-…`, `NFR-…`).
2. **Read the referenced requirements** and the relevant provider, data source and interface sections.
3. **Write the tests first** (fixtures and expected values come from this spec and its appendices).
4. **Implement** until the tests pass. Keep each task a small, reviewable change.
5. **Check the task box** and, if reality differed from the spec, **update the spec in the same commit**. A spec that drifts from the code is a bug.

Agents follow [`AGENTS.md`](AGENTS.md), which adds the project memory in [`llm-wiki/`](llm-wiki/): every change also updates the vault pages that describe it. This file says *what* to build; the vault records *how* it was built, *why*, and where work stands.

Rules for changing the spec:

- Requirements are never silently deleted. Mark them `~~struck~~` with a note, or move them to the decision log.
- Every resolved research item ([section 19](#19-open-questions-and-risks)) updates the section it affects and gets a line in the decision log.
- IDs are stable. New requirements get the next free number.
- **Adding an AI coding tool** always starts in this file: pass the provider gate ([2.4](#24-provider-gate)), add a provider section under [section 8](#8-data-sources) using the template in [Appendix F](#appendix-f-provider-section-template), then add tasks. No provider code without its spec section.

---

## 1. Vision, goals and non-goals

### 1.1 Vision

One glance at the menu bar tells me how much of my AI coding plan I have left and when it resets. One click shows my coding activity on this Mac and my GitHub contribution graph. The app is quiet, fast, private, native to Apple Silicon and never puts my accounts at risk. Today it knows Claude Code; tomorrow it can learn other AI coding tools without a rewrite.

### 1.2 Goals

| ID | Goal |
|---|---|
| G-1 | Show the current Claude Code plan usage windows (session, weekly, any additional window) with percentage and reset time. |
| G-2 | Show Claude Code activity from this Mac: requests, sessions and tokens for today and the last 7 days. |
| G-3 | Show the GitHub contribution calendar, today's count and the current streak. |
| G-4 | Warn me before I hit a limit (notifications at configurable thresholds). |
| G-5 | Use only official, permitted interfaces of every integrated tool. Never touch credentials that belong to other apps. |
| G-6 | Be a good citizen on Apple Silicon Macs: native arm64 binary, negligible CPU and battery use, native look, dark mode, accessibility. |
| G-7 | Be provider ready: adding another AI coding tool means adding one provider module and one spec section, without changing other providers, the scheduler, the notification logic or existing persistence formats. |

### 1.3 Non-goals (for v1)

- **No Intel Macs.** No universal binary, no x86_64 slice, no Rosetta testing ([ADR-009](llm-wiki/decisions/0009-apple-silicon-only.md)).
- No Windows or Linux version.
- No Mac App Store distribution (the app needs to launch tool binaries such as `claude` and read `~/.claude`, see [ADR-006](llm-wiki/decisions/0006-no-app-sandbox.md)).
- **No AI coding tools other than Claude Code in v1.** The provider framework exists from day one, but further providers are future work ([7.6](#76-future-provider-candidates)).
- No multi-account support (one login per provider, one GitHub account).
- No data from claude.ai chat history, other devices, or tools that are not integrated as a provider.
- No team or organization dashboards, no Admin API usage.
- No cloud sync, no telemetry, no backend server.
- No plan display in v1: showing the plan a tool runs on comes after v1 (FR-50).
- No exact billing. Any "API-equivalent cost" is an estimate and optional ([FR-40](#58-optional-features-p3)).
- No combined or summed limits across providers. Each tool's limits are shown as that tool reports them.

---

## 2. Constitution: non-negotiable principles

These principles override any task, shortcut or "quick fix". If a task conflicts with a principle, the task is wrong.

1. **Official interfaces only.** Data about an AI coding tool comes exclusively from that tool's official, unmodified user facing interfaces (its CLI, its documented hooks or status features) and from files the tool writes on this Mac. For Claude Code this means the official `claude` CLI, its documented status line feature and the transcripts it writes. GitHub data comes exclusively from GitHub's official API.
2. **Never touch other apps' credentials.** The app never reads, copies, stores or forwards any tool's OAuth tokens, API keys, Keychain items, credential files, browser cookies or session tokens. It never calls a tool vendor's backend directly. For Claude Code: no access to its Keychain item or `~/.claude/.credentials.json`, no calls to `api.anthropic.com` or `claude.ai`.
3. **Local first and private.** All data stays on this Mac. The only network destination the app itself contacts is `api.github.com`. No analytics, no crash reporters that phone home.
4. **Honest data.** Every value shows its age, its source and its provider. Unknown is shown as unknown, never as `0 %`. Stale data is visibly marked as stale.
5. **Frugal.** Event driven wherever possible. Background work is bounded, scheduled with tolerance and paused when pointless (asleep, offline, Low Power Mode). Adding providers must not multiply idle cost.
6. **Fail soft.** One broken source or provider never breaks the others. Parsing failures degrade to "show raw text", not to crashes or blank UIs.
7. **Testable core.** All parsing and logic lives in the `ContribusageKit` Swift package, is covered by fixture based tests, and is written test first.
8. **Provider isolation.** Everything specific to one tool lives in that tool's provider module. The core and the UI know only the provider protocols. The core never imports a provider module; this is enforced by the package's target graph.
9. **Small increments.** One task, one focused change, tests green before the next task.

### 2.1 Why principle 2 matters (Claude Code)

Anthropic's Claude Code legal and compliance page states that OAuth sign-in is meant for Claude Code and Anthropic's own apps, that developers may not collect, store or intermediate Claude.ai credentials or session tokens, and that Anthropic may enforce this without prior notice. Many community tools read Claude Code's token and call an undocumented usage endpoint. This app deliberately does not. Running the official `claude` binary with the user's own login is ordinary use of Claude Code.

This is the project's own reading of the terms, not legal advice. Reference: <https://code.claude.com/docs/en/legal-and-compliance>

Every future provider needs an equivalent paragraph for its own vendor's terms before any code is written ([2.4](#24-provider-gate)).

### 2.2 GitHub

The app uses a personal access token that the user creates and pastes in (or imports from the GitHub CLI with consent). It stores the token only in the macOS Keychain and requests only read access.

### 2.3 Naming and trademarks

- The product name is **contribusage**, always written in lowercase in the UI and documentation.
- The name, icon and bundle identifier must not contain "Claude", "Anthropic", "GitHub" or the name of any other integrated tool or vendor, and must not use their logos. The rule covers the product's own identity. The bundle identifier follows the pattern `dev.<yourname>.contribusage`.
- Provider and service names appear only as plain descriptive text ("Claude Code", "GitHub"). In the app, a provider's logo may stand next to its name to identify the tool, unaltered in shape and never larger than the text around it (ADR-042). Every provider also declares a neutral SF Symbol, which shows when the app holds no logo for it.
- Before any public release, check the availability of the name (App Store and web search, domain, trademark databases), tracked as Q-6.

### 2.4 Provider gate

Before any code for a new AI coding tool is written, all of the following must be done and committed to this spec:

1. **Terms review.** Read the vendor's terms regarding automation, third party tools and credentials. Summarize them in the provider section, with links, in the same style as 2.1.
2. **Interface inventory.** List the official interfaces that expose usage or limits (CLI commands, documented hooks, status features, local files the tool writes). Mark each as documented or undocumented.
3. **Compliance decision.** For each capability (limits, activity, insights), decide whether it can be built within principles 1 and 2. A capability that can only be built by reading credentials or calling undocumented vendor endpoints **is not built**. Record the decision as an ADR.
4. **Research items.** Add research items (output variants, file formats, cost of polling) to [section 19](#19-open-questions-and-risks).
5. **Provider section.** Add a section under [section 8](#8-data-sources) from the template in [Appendix F](#appendix-f-provider-section-template), including window classification and token categories.
6. **Tasks.** Add a phase to [section 17](#17-implementation-plan-and-tasks).

---

## 3. Glossary

| Term | Meaning |
|---|---|
| **Provider** | One AI coding tool integrated into contribusage behind the provider protocols ([section 7](#7-provider-model)). v1 ships exactly one: Claude Code. |
| **Provider ID** | Stable lowercase identifier of a provider, for example `claude-code`. Used in settings keys, persistence paths and notification keys. Never changes once released. |
| **Capability** | What a provider can deliver: `limits`, `activity`, `insights`. |
| **Limits source** | The part of a provider that produces usage windows (for Claude Code: the `/usage` probe plus the optional status line bridge). |
| **Activity source** | The part of a provider that produces per day activity (for Claude Code: local transcripts). |
| **Usage window** | One plan limit bucket as reported by a provider, for example Claude Code's "Current session" (rolling 5 hour window) or "Current week (all models)". Has a used percentage and a reset time. |
| **Window kind** | Provider neutral classification of a usage window: `session`, `weekly` or `other`. Used by the menu bar and settings; the label is kept verbatim and shown as the provider's window title (FR-5). |
| **Probe** | (Claude Code) One execution of `claude -p "/usage" --no-session-persistence` by the app. |
| **Probe folder** | (Claude Code) A dedicated empty directory the probe runs in: `~/Library/Application Support/contribusage/providers/claude-code/probe/`. |
| **Status line bridge** | (Claude Code) Optional shell script registered as Claude Code's `statusLine` command that mirrors `rate_limits` JSON into a file the app watches. |
| **Transcript** | (Claude Code) A JSONL file Claude Code writes per session under `~/.claude/projects/`. |
| **Activity** | Aggregated usage derived from a provider's local data: requests, sessions, token counts per day. |
| **Contribution calendar** | GitHub's per day contribution counts for the last year. |
| **Snapshot** | A value plus `fetchedAt` timestamp plus origin (and provider where applicable). Everything the UI shows is a snapshot. |
| **Stale** | A snapshot older than the staleness threshold of its source ([section 12](#12-refresh-policy)). |
| **Popover** | The window that opens when clicking the menu bar item (`MenuBarExtra` with `.window` style). |
| **Source** | Something that fetches data and can be switched on or off: each provider (FR-2) and GitHub (FR-43). Nothing runs for a source that is off. |
| **Section** | One part of the popover the user can show or hide: a provider's limits, activity and insights, the heatmap, GitHub's statistics. Hiding changes only what is shown; whether work runs follows FR-46. |
| **Block** | A top-level part of the popover the user can reorder: one provider group, the heatmap, GitHub (FR-44). The sections inside a provider group are reordered within it (ADR-034). |
| **Plan** | The subscription tier a provider's tool runs on, as the tool itself names it (for Claude Code for example "Pro" or "Max"). Shown verbatim, never inferred from usage (FR-50). |
| **Heatmap layer** | One source's per day values in the shared heatmap, drawn in that source's hue (FR-48). |

---

## 4. User stories and acceptance criteria

Priorities: **P1** = MVP (Milestones M1 and M2), **P2** = v1.0, **P3** = later / optional.

### US-1 (P1): See my Claude Code limits at a glance

*As a Claude subscriber, I want to see my current session usage in the menu bar so I know whether I can start a big task.*

- **Given** Claude Code is installed and logged in with a subscription, **when** the app has completed a probe, **then** the menu bar shows the primary window's percentage (default: the Claude Code window of kind `session`, "Current session"), for example `23%`.
- **Given** no probe has succeeded yet, **then** the menu bar shows the icon with `?` and the popover explains why.
- **Given** the last successful probe is older than the staleness threshold, **then** the menu bar marks the value stale (`~23%`, 11.1), the popover dims it and says "updated 42 min ago".

The menu bar criteria arrive with FR-12 in M4 (T-5.10); until then the menu bar shows a static icon and the popover carries US-1.

### US-2 (P1): Understand when limits reset

*As a user close to a limit, I want to see when each window resets.*

- **Given** a usage window with a reset time, **then** the popover shows a progress bar, the percentage, a relative countdown ("resets in 2 h 10 min") and the absolute local time on hover ("Mon 28 Sep, 04:09").
- **Given** the reset time has passed, **then** the window is shown as "reset, refreshing…" for polled limits and a refresh is scheduled immediately (subject to the minimum interval). Push-only limits show “reset, usage unknown” until the next observation.
- Reset times from the Claude Code output (which includes an IANA time zone) are converted to the Mac's current time zone for display.

### US-3 (P2): Get warned before hitting a limit

- **Given** notifications are enabled and a window crosses a threshold (defaults 80 % and 95 %), **then** at most one notification is sent per threshold per window per reset cycle; a refresh that crosses several sends only the highest (FR-13). The notification names the provider and the window ("Claude Code: Current session at 80 %").
- **Given** the window resets, **then** thresholds re-arm. An optional "limit has reset" notification is off by default.
- **Given** a tool prints a window's reset time slightly differently between two refreshes ("6:59pm", then "7pm"), **then** it is the same cycle: no "has reset" notification and no threshold notification a second time (FR-15).
- **Given** one refresh brings notifications for several windows, **then** they appear one after another a few seconds apart, and Notification Center groups each provider's notifications (FR-52).

### US-4 (P1): See my GitHub contributions

- **Given** a valid GitHub token is stored, **then** the popover shows GitHub's layer in the shared heatmap of the last 26 weeks (US-14), today's count, the current streak and the total for the last year.
- **Given** no token is configured, **then** the GitHub section shows a "Connect GitHub" button that opens Settings.
- **Given** the token is invalid or revoked, **then** the section says so and offers "Change token…", which opens Settings. Other sections keep working.

### US-5 (P2): See my Claude Code activity on this Mac

- **Given** transcripts exist, **then** the popover shows for today: requests, sessions, input tokens, output tokens, cache read and cache write tokens, and a 7 day bar chart of total tokens.
- The numbers match `ccusage daily` (same dates, same machine) within 1 % for token totals (validated in research item R-3).
- New activity appears within 10 seconds of Claude Code writing it, while the popover is open.

### US-6 (P2): Start automatically, run natively and stay out of the way

- The app has no Dock icon and no app switcher entry.
- "Launch at login" is a toggle in Settings (off by default; not offered on first run, ADR-029).
- The app runs natively on Apple Silicon; its executable contains only an arm64 slice.
- The app uses no measurable CPU while idle (see [NFR-1](#6-non-functional-requirements)).

### US-7 (P2): Configure everything in one place

- A Settings window lets me: enable or disable providers, paste/validate/remove the GitHub token, see and override the path to `claude`, choose what the menu bar shows, set refresh intervals within allowed bounds, set notification thresholds, toggle launch at login, and open the data folder. It also lets me arrange the popover (US-13).

### US-8 (P3): See what is driving my Claude Code usage

- **Given** the `/usage` output contains the "What's contributing to your limits usage?" section, **then** the popover can show it in a collapsible "Insights" area: one period at a time (for example last 24 h or last 7 days), its request and session summary, its shares of usage and the top three entries of each ranked list, with the CLI's own note that it is approximate and local only as the title's tooltip (ADR-023).

### US-9 (P3): Near real time Claude Code limits while working

- **Given** the status line bridge is installed, **then** during an active Claude Code session the limits update after each assistant message without running extra probes.

### US-10 (P2): Troubleshoot

- A "Copy diagnostics" action copies app version, macOS version, Mac chip, per provider status (for Claude Code: detected `claude` path, version and executable type, last probe exit code, last raw `/usage` output) and the last error per source to the clipboard. It never includes tokens.

### US-11 (P1): Provider ready architecture (developer story)

*As the developer, I want to add a second AI coding tool later by writing one provider module, without touching Claude Code code, the scheduler, notifications or UI layout logic.*

- **Given** a `FakeProvider` in the test support target whose shape differs from Claude Code (only a weekly window, no cache token categories, limits only pushed and never polled), **then** the full pipeline works with it: scheduling, persistence, notification planning, section states and menu bar selection.
- **Given** the debug build flag `CONTRIBUSAGE_FAKE_PROVIDER`, **then** the app registers the fake provider next to Claude Code and the popover shows two provider groups correctly.
- The core target compiles without any provider target (verified by the package graph, [NFR-17](#6-non-functional-requirements)).

### US-12 (P2): Turn a provider off

- **Given** I disable a provider in Settings, **then** nothing runs for it (no processes, no file watching), its popover group disappears, and the menu bar falls back to the next available source.
- Its history is kept until I explicitly choose "Delete data for this provider" in Settings.
- GitHub can be switched off the same way, without disconnecting: the token stays in the Keychain (FR-43).

### US-13 (P2): Arrange the popover

- **Given** the Popover tab in Settings, **then** I can drag the blocks (each provider group, the heatmap, GitHub) into any order, show or hide each block, and show, hide and reorder a provider group's limits, activity and insights sections. The open popover follows at once.
- Hiding a section never silences the menu bar or notifications: their data keeps coming (FR-46).
- **Given** every block is hidden or every source is off, **then** the popover shows "Nothing to show" with "Open Settings…", and the menu bar shows only its icon.

### US-14 (P2): One heatmap for all my activity

- **Given** GitHub and Claude Code are both in the heatmap, **then** each day shows GitHub's level in green and Claude Code's in orange: as stripes of one cell ("Combined", the default) or as one grid per source sharing the week columns ("Stacked").
- Hovering a day lists every layer ("2026-09-27 · Claude Code: 1.2M tokens · GitHub: 5 contributions"); VoiceOver reads the same line, so no value depends on color alone.
- I can take a source out of the heatmap without hiding its other sections.

### US-15 (P3, after v1): See which plan each tool runs on

*Plans decide what a tool reports: a free plan can lack windows a paid plan has. Once a second provider exists (T-5.17), the popover must make clear why one group shows less than another.*

- **Given** a provider reports its plan, **then** its group header shows it next to the display name ("Claude Code · Max").
- **Given** a plan delivers fewer windows or capabilities, **then** the group shows only what the plan delivers, and the plan in the header explains the gap.
- Copy statistics and diagnostics include the plan.

---

## 5. Functional requirements

### 5.1 Provider framework

| ID | Pri | Requirement |
|---|---|---|
| FR-1 | P1 | **Registry.** The app registers providers at launch from a static list (v1: `claude-code`). Each provider supplies a `ProviderDescriptor` ([10.2](#102-provider-types)): ID, display name, SF Symbol, capabilities, token categories and schedule policies. Registration order defines display order. |
| FR-2 | P1 | **Enablement.** Each provider can be enabled or disabled in Settings. A disabled provider starts no processes, watches no files and schedules nothing; only the Providers tab, while shown, may detect its availability (ADR-028). Default on first run: enabled if its detection reports `available`. |
| FR-3 | P1 | **Detection.** Each provider reports its availability: `available(version)`, `notInstalled`, `notSignedIn`, `unsupportedPlan(note)` or `unknown`. Detection must be cheap and is re-run at most once per minute on popover open while not `available`. |
| FR-4 | P1 | **Popover groups.** The popover shows one group per enabled provider, in the block order and visibility of FR-44 (default: registry order), each with its capability sections (limits, activity, insights). With a single provider no provider picker or extra chrome is shown. |
| FR-5 | P1 | **Window kinds.** Every provider classifies each of its usage windows as `session`, `weekly` or `other`. Menu bar modes and settings use kinds. Labels are kept verbatim as the window's key; the UI shows the provider's window title for a label: its known labels translated, any other label as printed (ADR-033). |

### 5.2 Claude Code: plan limits

| ID | Pri | Requirement |
|---|---|---|
| FR-6 | P1 | **Locate the tool.** For Claude Code `claude`, for Codex `codex` (8.5.2) in the same order with its own name. Resolution order: (1) user override in Settings, (2) `command -v claude` run once through the user's login shell with `-lc` (usually `/bin/zsh`), (3) known locations on Apple Silicon: `~/.local/bin/claude` (native installer), `/opt/homebrew/bin/claude` (Homebrew), `~/.npm-global/bin/claude`, `/usr/local/bin/claude` (npm with default prefix). A candidate is valid if `claude --version` exits with 0 within 10 s. Cache the resolved path and version; re-resolve when the cached path stops working. |
| FR-7 | P1 | **Probe.** Run `claude -p "/usage" --no-session-persistence` with the probe folder as working directory, stdin connected to `/dev/null`, stdout and stderr captured, 30 s timeout. At most one probe runs at a time (single flight: concurrent requests await the running probe). Codex's counterpart is the limits check (8.5.7). |
| FR-8 | P1 | **Parse limits.** Extract every usage window line generically (grammar in [8.1.3](#813-parsing-rules)). Keep label text exactly as printed so new windows appear without code changes. Also extract: subscription status line, insights block (structured, P-11), raw output. |
| FR-9 | P1 | **Unparseable output.** If a probe exits 0 but yields zero windows, the Claude Code limits state becomes `unparseable`, the previous snapshot is kept (marked stale), and the popover offers "Show raw output". |
| FR-10 | P1 | **Persist.** The last successful limits snapshot per provider is persisted and shown immediately on app launch (marked stale if older than the threshold). |
| FR-11 | P1 | **Reset handling.** When `now >= resetsAt` for a window, display it as "reset" (0 % is not assumed, the value is unknown until the next refresh) and schedule a refresh respecting the minimum interval for polled sources. Push-only sources wait for the next observation. |

### 5.3 Menu bar

| ID | Pri | Requirement |
|---|---|---|
| FR-12 | P2 | **Menu bar label.** Display modes: `primary` (default: the `session` window of the menu bar provider), `weekly` (the first `weekly` window of the menu bar provider), `highest` (the window with the highest percentage across all enabled providers), `eachProvider` (every enabled provider's `session` window side by side in registry order, each with its logo; a provider without one falls back within its own windows), `allInOne` (the first two providers' sessions in one shared glyph without logos: the `prompt` mark with a code line per provider, the `rings` with the first outside and the second inside, or the values alone in `text`; every value in its provider's color), `githubToday`, `primaryAndGitHub`, `iconOnly` (the `primary` meters without text, both rings in the `rings` style). The menu bar provider is a setting; it defaults to the first available provider and is hidden in Settings while only one provider exists. With more than one registered provider, the menu bar shows one item or one item per enabled provider (`menuBarItems`); each provider's item shows that provider's `session` window (its `weekly` window in `weekly`, no text in `iconOnly`) with its logo and opens the same popover. If the chosen window is missing, fall back to `highest`, then to `?`. Settings offers only the modes whose source is on (FR-2, FR-43); a saved mode that is not offered shows the first one that is, so with every source off the label is `iconOnly`. Hiding a section does not change the label (FR-46). |
| FR-51 | P2 | **Menu bar style and color.** The label is drawn in one of eight styles (ADR-035, ADR-044): `prompt` (default; the app's mark, a prompt `›` with three code lines that fill as the window is used), `rings` (the shown window outside, the same provider's other window of kind `session` or `weekly` inside), `ring` (one ring with the number inside and no text), `line` (a prompt and a cursor line that fills), `heatmap` (the label source's last three weeks in the levels of 11.4, rows are weeks from Sunday), `sharedHeatmap` (the same three weeks with the shared heatmap's layers, split into stripes as in FR-49's Combined style; the label's source takes the color, the others keep their hues; the label's source alone while no layer is in the heatmap) `text` (the source's name and the value, for example "Claude Code 23%") and `logo` (the source's logo alone, or its symbol; red from 90 % in every color but monochrome, half strength while stale). In the GitHub modes the meter is today's contribution level (FR-20) of four, and the `rings` style's inner ring the days with contributions in the current week (8.4.4's week) of seven; they show activity, not a limit, so they never turn red or orange. Its color is one of: the provider's color (default; GitHub green for the GitHub modes), by usage (11.4's levels), the system accent color, monochrome, or a custom color. From 90 % the meter is red in every color but monochrome; the heatmap styles show activity, not the limit, so they keep their hues and the value turns red instead (red next to GitHub's green, 11.4); a stale value draws its meter at half strength. Settings' General tab shows each style as a live preview of the label. The palette sets the sources' colors in the label, the popover's bars and the heatmap (ADR-044): `brand` (default; each tool's own color where the app has one), `system` (the heatmap hues of 11.4) or `monochrome` (the text color for every source, GitHub included; no orange or red, the percentage carries the warning). Separately, logos are drawn `color` (default; as their vendors draw them), `monochrome` (in the text color) as `symbols` (the neutral SF Symbols of 2.3) or `hidden` (no mark in the menu bar or the popover; Settings' rows show the symbol, and the `logo` style the symbol); the `monochrome` color draws the menu bar's logos in the text color too. Below 70 % the color by usage is the provider's color. Side by side (`eachProvider`) the text style drops the names and `sharedHeatmap` draws each provider's own layer. |

### 5.4 Notifications

| ID | Pri | Requirement |
|---|---|---|
| FR-13 | P2 | Notify when a window's percentage crosses a threshold upward. Defaults: 80 and 95. Configurable list of up to 3 values between 50 and 99, shared by all providers. When one refresh crosses several thresholds of a window, only the highest is notified. |
| FR-14 | P2 | Optional notification when a window that had crossed a threshold resets. Off by default. |
| FR-15 | P2 | De-duplication key: `providerID + label + resetsAt + threshold`; once a threshold is sent, every lower threshold of the same cycle counts as sent (ADR-027). Keys are persisted so an app restart does not repeat notifications. Keys older than 8 days are pruned. A cycle ends only when the reported reset time differs from the cycle's by more than 1 h, or when the window is reported without a reset time after the cycle's has passed; otherwise a missing reset time on either side keeps the cycle. The cycle keeps its first known reset time, which is the `resetsAt` of its key and its notifications' identifier (ADR-038). |
| FR-52 | P2 | **Delivery.** The notifications of one refresh are delivered one at a time, 3 s apart, in the order the provider reports its windows. All notifications of a provider share one thread (its provider ID), so Notification Center stacks them; each keeps its own identifier per window and cycle (ADR-038). |

### 5.5 GitHub

| ID | Pri | Requirement |
|---|---|---|
| FR-16 | P1 | Store the GitHub token only in the Keychain (generic password, service `<bundle id>.github`, account `token`). Never in UserDefaults, files or logs. |
| FR-17 | P1 | Validate a token by querying `viewer { login }`. Show the resolved login in Settings ("@login", "Connected"). |
| FR-18 | P1 | Fetch the contribution calendar for the last 365 days via GraphQL ([8.4](#84-github-contributions)). |
| FR-19 | P1 | Compute: today's count, this week's count (week starts per user locale), total for the range, current streak, longest streak within the range ([8.4.4](#844-statistics-rules)). |
| FR-20 | P1 | Render GitHub's `contributionLevel` (5 levels) as GitHub's layer of the shared heatmap (FR-48), using the app's own palette that adapts to light and dark mode. Range 26 weeks, not configurable. |
| FR-21 | P3 | Optional import of the token from the GitHub CLI (`gh auth token`), only after an explicit button press, showing which account will be used. |

### 5.6 Claude Code: activity

| ID | Pri | Requirement |
|---|---|---|
| FR-22 | P2 | Discover transcript roots: `$CLAUDE_CONFIG_DIR/projects` if set in the login shell environment, `~/.claude/projects`, `~/.config/claude/projects`. Scan `**/*.jsonl` recursively. |
| FR-23 | P2 | Decode lines leniently: unknown fields ignored, malformed lines skipped and counted (shown in diagnostics). |
| FR-24 | P2 | De-duplicate usage entries by `message.id + ":" + requestId` ([8.3.3](#833-aggregation-rules)). |
| FR-25 | P2 | Aggregate per local calendar day and per model: requests, sessions, input, output, cache write, cache read tokens. |
| FR-26 | P2 | Read incrementally: remember per file its identity, size and byte offset; only parse appended complete lines. Rescan a file whose identity changed or whose size shrank. |
| FR-27 | P2 | Watch transcript roots with FSEvents; debounce 5 s; process changes at utility QoS. |
| FR-28 | P2 | Ignore any transcript whose project directory corresponds to the probe folder (defensive, since probes should not persist sessions). |
| FR-29 | P2 | Keep a persisted daily history for 365 days, independent of Claude Code's own transcript cleanup ([8.3.4](#834-history-and-retention)). |

### 5.7 App shell

| ID | Pri | Requirement |
|---|---|---|
| FR-30 | P1 | Agent app: `LSUIElement = YES` (no Dock icon, no app switcher entry). |
| FR-31 | P1 | Popover layout: the visible blocks of FR-44 in their configured order (a provider group shows its sections in their order, default limits, activity, insights), then the footer. Each section renders its own loading, empty, error and stale states. |
| FR-32 | P1 | Manual refresh button in the footer (and `⌘R` while the popover is focused). Refreshes all sources of all enabled providers and GitHub, subject to minimum intervals ([section 12](#12-refresh-policy)). |
| FR-33 | P2 | Settings window (SwiftUI `Settings` scene) covering US-7 and US-12. |
| FR-34 | P2 | Launch at login via `SMAppService.mainApp`. |
| FR-35 | P1 | Quit item in the footer (`⌘Q`). |
| FR-36 | P2 | "Copy diagnostics" (US-10) in Settings' Advanced tab (ADR-030). For the resolved `claude` executable, diagnostics state whether it is a Mach-O arm64 binary, a Mach-O x86_64 binary (would need Rosetta) or a script (for example an npm shim). |
| FR-37 | P2 | ~~First run onboarding in the popover: detects providers, offers GitHub connection, asks notification permission, offers launch at login. Each step skippable.~~ Dropped (ADR-029): the popover's not configured states and Settings cover each step where it is needed. |

### 5.8 Optional features (P3)

| ID | Pri | Requirement |
|---|---|---|
| FR-38 | P3 | Insights area showing the Claude Code `/usage` "What's contributing" block, structured by period (US-8, ADR-023). Period labels, the request and session counts of a summary and the known sentences of the note show translated, shares and rankings as printed (ADR-033). Generic: any provider with the `insights` capability supplies an `Insights` value (10.3). |
| FR-39 | P3 | Claude Code status line bridge support: watch the bridge file, merge its windows with probe data (US-9, [8.2](#82-claude-code-status-line-bridge-optional)). Guided installer that backs up `~/.claude/settings.json`, never overwrites an existing `statusLine` without showing a diff and getting consent, and can uninstall cleanly. |
| FR-40 | P3 | "API-equivalent value" estimate from token counts using a user editable price table per provider, clearly labelled as an estimate, hidden by default. It covers the last 7 days: the tokens per category and the estimated money value, priced per model from `ActivityDay.byModel`; a model missing from the price table is counted in tokens and named as unpriced. |
| FR-41 | P3 | Support a custom Claude config directory chosen in Settings. |
| FR-42 | P2 | "Copy" button in the popover footer (copy statistics): copies what the popover shows as plain text, in its block order and only the visible sections (FR-44): per provider its limits, activity and, while shown, insights with every period; the heatmap one line per layer with its 26 week total; GitHub's statistics; a section without values its error message, without diagnostics (ADR-030). |
| FR-50 | P3 | **Plan (after v1).** A provider may report its plan: the tool's own name for it, verbatim (US-15). It comes only from an official interface named in the provider's section 8, never from credential files or Keychain items (section 2); Claude Code's is `claude auth status` (8.1.6). The group header, copy statistics (FR-42) and diagnostics (FR-36) show it; without one the header stays as it is. Sections and windows still follow what the provider reports, so the app holds no per plan logic. A plan change raises no notification. The plan travels with the limits report (`LimitsReport.plan`), so it always belongs to the limits shown. Codex reports one (8.5.3). |

### 5.9 Popover layout and shared heatmap

| ID | Pri | Requirement |
|---|---|---|
| FR-43 | P2 | **GitHub switch.** GitHub can be switched on or off in Settings' GitHub tab; default on. Off: no requests, its block and heatmap layer are hidden and the GitHub menu bar modes are not offered; the token stays in the Keychain. "Disconnect" still deletes the token (11.6). |
| FR-44 | P2 | **Blocks.** The popover consists of blocks: one per enabled provider, the heatmap, GitHub. In Settings' Popover tab the user sets their order and shows or hides each block, and shows or hides each section of a provider group (limits, activity, insights, as far as its capabilities declare them), and drags those sections into any order within their group (ADR-034). Default: everything visible, provider groups in registry order, then the heatmap, then GitHub. The footer always comes last. |
| FR-45 | P2 | **Layout persistence.** The layout (order, section order per provider, hidden blocks and sections, heatmap membership, heatmap style) is saved with the other settings in UserDefaults. Blocks are keyed by provider ID, `heatmap` and `github`; these two IDs are reserved and no provider may use them. A block missing from the saved order (for example a newly registered provider) is appended at the end and shown. Saved keys of providers that are not registered are kept and ignored. |
| FR-46 | P2 | **Work follows use.** A source's data is fetched only while the source is on and something uses it: a visible section, its heatmap layer, the menu bar mode, or notifications. In v1: a provider's limits are fetched while it is on, because notifications use them; its activity is watched only while its activity section is visible, its heatmap layer is on or the menu bar draws it in the `heatmap` or `sharedHeatmap` style (FR-51); GitHub is fetched only while its block is visible, its layer is on, or the menu bar mode or the `sharedHeatmap` style shows it. A source nobody uses behaves like a disabled one (FR-2). |
| FR-47 | P2 | **Nothing to show.** While no visible block has a source that is on, the popover shows "Nothing to show" with "Open Settings…" above the footer. |
| FR-48 | P2 | **Shared heatmap.** The heatmap block shows the last 26 weeks, with one layer per source that is on and in the heatmap ("In heatmap" in the Popover tab, default on): GitHub's contributions, and for every provider with the `activity` capability its total tokens per day. Levels 0 to 4: GitHub's layer uses `contributionLevel` (FR-20); a provider's layer uses 0 for a day without tokens and otherwise the quartile of that day among the layer's non-zero days in the shown range. Days a source has no data for (before its history begins) are drawn like 0. Layers are never summed (7.7). The block is hidden while it has no layer (ADR-032). |
| FR-49 | P2 | **Heatmap styles.** "Combined" (default): one grid, each cell split into equal vertical stripes, one per layer with activity that day, in block order; a day with one active layer fills the cell with it, a day with none is level 0. "Stacked": one grid per layer in block order, sharing the week columns; there are no month labels. The style is chosen in the Popover tab, which notes that Stacked reads better from three layers on. A legend names each layer in its hue. Tooltip and VoiceOver read one line per day with every layer in block order: "2026-09-27 · Claude Code: 1.2M tokens · GitHub: 5 contributions"; a layer without data for that day reads "no data". |

---

## 6. Non-functional requirements

| ID | Category | Requirement | How it is verified |
|---|---|---|---|
| NFR-1 | CPU | Popover closed and no refresh running: average CPU below 0.1 % over 10 minutes. No app timer fires more often than once per minute while the popover is closed. | Activity Monitor, Instruments Time Profiler |
| NFR-2 | Memory | Typical resident memory below 80 MB with one provider; each additional provider adds at most 20 MB. | Activity Monitor after 24 h |
| NFR-3 | Latency | Popover shows cached data within 150 ms of the click. Opening the popover never waits for a network call or a process. | Manual, Instruments |
| NFR-4 | Main thread | App code never blocks the main thread longer than 16 ms. Process execution, file IO and parsing run off the main actor. | Thread Performance Checker, code review |
| NFR-5 | Probe budget | Automatic Claude Code probes every 5 min by default, never more often than every 1 min (ADR-039). Manual refresh at most every 30 s. | Unit tests on the scheduler |
| NFR-6 | GitHub budget | Automatic GitHub fetches at most every 30 min by default, never more often than every 10 min. Rate limit headers respected. | Unit tests |
| NFR-7 | Scan speed | Initial scan of 500 MB of Claude Code transcripts under 30 s on an Apple M1 (the slowest supported chip) at utility QoS; incremental update under 200 ms. | Performance test with generated fixtures; on an M3 against half the budget ([ADR-026](llm-wiki/decisions/0026-nfr-7-on-an-m3.md)) |
| NFR-8 | Accessibility | Every bar, chart and heatmap has a VoiceOver label; information is never conveyed by color alone; popover and Settings are fully keyboard navigable. | Accessibility Inspector, VoiceOver pass |
| NFR-9 | Appearance | Correct in light and dark mode; respects Reduce Motion and Reduce Transparency; uses system fonts and semantic colors. | Manual checklist |
| NFR-10 | Localization | All user facing strings in a String Catalog. English first; German ships as well, because an app without the user's language formats dates and units in English (ADR-031); a provider's known window labels are translated too (ADR-033). Dates, numbers and relative times formatted with the user's locale. | Build check (CI: catalogs match the extracted strings and carry German, ADR-031), pseudo-localization run |
| NFR-11 | Code quality | Swift 6 language mode, strict concurrency, zero compiler warnings. | CI build |
| NFR-12 | Resilience | Survives: `claude` missing or broken, logged out, offline, sleep and wake, time zone change, clock change, malformed or huge files, deleted transcript folders, a provider throwing on every call. | Test matrix in [16.5](#165-manual-test-matrix) |
| NFR-13 | Privacy | The app itself connects only to `api.github.com`. Logs never contain tokens. | Little Snitch or `nettop`, log review |
| NFR-14 | Energy | Periodic work uses `NSBackgroundActivityScheduler` or timers with at least 10 % tolerance; nothing runs while the Mac sleeps; Low Power Mode doubles all automatic intervals. | Energy tab in Activity Monitor |
| NFR-15 | Tests | Line coverage of at least 80 % for parsing, statistics and scheduling code in every package target. | `swift test --enable-code-coverage` |
| NFR-16 | Architecture | The shipped executable contains only an arm64 slice. `LSMinimumSystemVersion` is 14.0. | `lipo -archs` on the built executable prints `arm64` (CI check) |
| NFR-17 | Provider isolation | `ContribusageCore` has no dependency on any provider or on the GitHub target. Provider targets do not depend on each other. | `Package.swift` target graph; `ArchitectureTests` (run by `swift test` locally and in CI) fails when `ContribusageCore` imports any other target or another target imports anything but the core |
| NFR-18 | Process budget | Across all providers, at most one background child process started by the app runs at a time (global process single flight). | Unit tests on the coordinator |

---

## 7. Provider model

### 7.1 Concept

A **provider** is the integration of one AI coding tool. It translates whatever that tool officially exposes into provider neutral types (usage windows, activity days, insights text). Everything outside a provider (scheduling, persistence, notifications, UI) works only with those neutral types and the provider's descriptor.

v1 ships one provider, **Claude Code** (`claude-code`). The framework is built and tested from the start, with a deliberately different `FakeProvider` in tests so the abstraction is not shaped only by Claude Code.

### 7.2 Capabilities

| Capability | Meaning | Neutral output type | Claude Code source |
|---|---|---|---|
| `limits` | Plan limit windows with percentage and reset time | `LimitsReport` | `/usage` probe, optional status line bridge |
| `activity` | Per day requests, sessions, tokens (per model) on this Mac | `ActivityReport` | Local transcripts |
| `insights` | Tool supplied statistics on what drives usage: periods with shares and ranked lists | `Insights` inside `LimitsReport.insights` | "What's contributing" block of `/usage` |

A provider may implement any subset. The UI renders only the sections for the capabilities a provider declares.

### 7.3 Provider contract

Every provider module must supply:

1. A `ProviderDescriptor` with a stable ID, display name, neutral SF Symbol, heatmap hue, capabilities, token categories it reports and a `SchedulePolicy` per polled source.
2. Availability detection (FR-3), cheap and side effect free.
3. Zero or one `LimitsSource` and zero or one `ActivitySource` ([10.2](#102-provider-types)).
4. Window classification: a pure function from label to `WindowKind`, fixture tested; optionally translations of the known texts its tool prints (window labels, insights periods and counts) in its own String Catalog (ADR-033).
5. Error mapping from tool specific failures to the shared `SourceError`.
6. If the tool's data differs by plan: a table in its section 8 of what each plan delivers (windows, capabilities), and its plan reported per FR-50.
7. Its own fixtures and tests, plus a passing run of the shared provider conformance suite ([16.4](#164-provider-conformance-suite)).
8. A provider section in [section 8](#8-data-sources) with the compliance note required by the provider gate ([2.4](#24-provider-gate)).

A provider must not: talk to the network, read files outside the roots declared in its spec section, touch credentials, deliver notifications, or render UI.

### 7.4 Shared versus provider specific

| Concern | Shared (core and app) | Provider specific |
|---|---|---|
| Scheduling, backoff, wake, offline, Low Power Mode | `RefreshCoordinator`, `Schedule` | Only the `SchedulePolicy` values |
| Process execution | `ProcessRunning` (live runner with timeout and global single flight) | Which executable, which arguments, which working directory |
| File watching | `FileEvents` | Which roots |
| Persistence | Store, atomic writes, schema versions, folder layout | Content of files under `providers/<id>/` |
| Notifications | `NotificationPlanner`, delivery | Nothing |
| UI | All views, states, formatting, popover layout, heatmap levels | Descriptor values only (name, symbol, heatmap hue, token categories) |
| Parsing | Nothing | Everything |

### 7.5 Registered providers

| Provider ID | Display name | Capabilities | Priority | Spec |
|---|---|---|---|---|
| `claude-code` | Claude Code (heatmap hue `orange`) | `limits`, `activity`, `insights` | v1 | [8.1](#81-claude-code-plan-limits-via-usage-probe) to [8.3](#83-claude-code-activity-from-local-transcripts), mapping in [8.1.4](#814-window-classification-and-token-categories) |

### 7.6 Future provider candidates

Other AI coding tools (for example other vendors' coding CLIs, IDE based coding agents or editor extensions) are candidates for later versions. T-5.17 evaluated Codex CLI, GitHub Copilot CLI and Gemini CLI: none is integrated in v1, and Codex CLI is the post-v1 candidate (ADR-037). See the provider contract in §8.5 and work in §17.8. Each one must pass the provider gate ([2.4](#24-provider-gate)) first. It is an acceptable outcome that a tool only supports some capabilities, or none, if its official interfaces do not expose the data.

### 7.7 Rules for multiple providers

- Limits of different providers are never summed, averaged or merged. Merging is allowed only between sources of the same provider (for Claude Code: probe and bridge).
- Notification titles always start with the provider's display name.
- The menu bar shows the provider's symbol (its logo, ADR-042) before each provider's value when more than one provider is enabled, in every mode that shows a provider.
- Activity is shown per provider. A combined "all tools" activity total is out of scope for v1 (token semantics differ between tools). The shared heatmap shows each source as its own layer with its own levels and never sums them (FR-48, ADR-032).
- Each provider has its own color in the palette of FR-51. Green stays GitHub's and red stays the critical limit color (11.4).
- Global budgets (NFR-1, NFR-18) apply to the sum of all providers.

---

## 8. Data sources

Sections 8.1 to 8.3 form the **Claude Code provider** (`claude-code`). Section 8.4 is GitHub, which is not a provider but a separate, always available source.

### 8.1 Claude Code: plan limits via `/usage` probe

Compliance note: see [2.1](#21-why-principle-2-matters-claude-code). The probe runs the official, unmodified `claude` binary with the user's own login, exactly as the user would in Terminal.

#### 8.1.1 Invocation

```text
executable:   <resolved claude path>                  (FR-6)
arguments:    -p "/usage" --no-session-persistence
cwd:          ~/Library/Application Support/contribusage/providers/claude-code/probe/   (empty directory, created on demand)
stdin:        /dev/null
stdout/err:   captured (stdout parsed, stderr kept for diagnostics only)
timeout:      30 s, then SIGTERM, then SIGKILL after 2 s
environment:  inherited app environment plus PATH from the login shell (see FR-6)
```

Why each piece matters:

- `--no-session-persistence` stops the probe from being saved as a session on disk, so probes do not appear in `claude --resume` and do not inflate activity statistics.
- The empty probe folder matters because print mode skips the workspace trust dialog, and the CLI's own help advises using `-p` only in trusted directories. An empty folder guarantees that no project settings, hooks or MCP configuration from some random directory are executed.
- `stdin` must be `/dev/null` because print mode reads piped input and could otherwise wait.

#### 8.1.2 Expected output

A real sample (September 2026, subscription plan) is in [Appendix A](#appendix-a-sample-usage-output). Structure:

1. A status line about how Claude Code is billed ("You are currently using your subscription…").
2. One line per usage window: `<label>: <n>% used · resets <when> (<IANA time zone>)`.
3. Optionally a block starting with "What's contributing to your limits usage?" with approximate, local only statistics.

#### 8.1.3 Parsing rules

| Rule | Detail |
|---|---|
| P-1 | Strip ANSI escape sequences (`ESC [ … letter`) before anything else. |
| P-2 | Split into lines; each line is tested independently. |
| P-3 | Window line grammar (Swift Regex, whole line): `\s*(?<label>[^:]+):\s*<?\s*(?<pct>\d+(?:\.\d+)?)%\s*used(?:.*?\bresets\s+(?<reset>.+?))?\s*` |
| P-4 | Label is trimmed and kept verbatim. Known labels today: `Current session`, `Current week (all models)`. Model specific weekly windows may appear on some plans (for example `Current week (<model>)`). The UI shows these three forms translated, the model name as printed (ADR-033). |
| P-5 | `<1%` is parsed as 0.5 and displayed as `<1%` (keep a flag `isBelowOne`). |
| P-6 | Reset clause: optional trailing `(<IANA zone>)`; if the identifier is unknown, use the Mac's time zone. |
| P-7 | Reset formats tried in order: `MMM d 'at' h:mm a`, `MMM d 'at' h a`, `MMM d`, `h:mm a`, `h a` (after normalizing `am`/`pm` to `AM`/`PM`, locale `en_US_POSIX`). |
| P-8 | Year inference: the output has no year. Use the current year; if the result lies more than 24 h in the past, use next year. Time only formats resolve to the next occurrence after `now`. |
| P-9 | Unparseable reset clause: window still valid, `resetsAt = nil`, UI shows "reset time unknown". |
| P-10 | Billing status: the first non-empty line is stored as `billingNote`. If it does not mention "subscription", `fetch()` throws `SourceError.unsupportedPlan` (ADR-017) and the limits section shows "Plan limits are only available when Claude Code uses a Claude subscription". R-2 (Claude Code 2.1.284): API key billing and a logged out CLI both exit 0 and print the same cost summary, first line `Total cost:            $0.0000`, no windows (fixtures `not-subscription.txt`, `logged-out.txt`). |
| P-11 | Insights block: everything after the line starting with "What's contributing". An unindented line containing ` · ` opens a period (`label · summary`); indented lines fill it: `Top <x>: <name> <n>%, …` is a ranking titled `<X>`, `<n>% of your usage [was \| came from] <what>` a share labelled `<What>`, any other line a share with the whole line and no percent. Remaining unindented lines form the note. Nothing is dropped; a block without a period gives `insights = nil` (FR-38, ADR-023). |

P-1 to P-11 are implemented by `UsageParser` in `ContribusageClaudeCode/Limits/` (tasks T-2.1, T-2.2); its one entry point `UsageParser.report` returns the `LimitsReport`, and the provider decides P-10's `unsupportedPlan` from its `billingNote` (T-2.5).

#### 8.1.4 Window classification and token categories

| Label (after trimming) | Window kind |
|---|---|
| `Current session` | `session` |
| starts with `Current week` | `weekly` |
| anything else | `other` |

Classification is a pure function in the Claude Code target with its own tests. An unknown label is never dropped; it is shown as printed, as kind `other`.

Token categories reported by Claude Code: `input`, `output`, `cacheWrite`, `cacheRead` (all four).

Schedule policy for the probe: default 5 min, minimum 1 min, maximum 60 min (ADR-039), stale after 30 min, manual floor 30 s ([section 12](#12-refresh-policy)).

#### 8.1.5 Limitations (documented, accepted)

- The `/usage` text is written for humans and is not a documented, stable format. Claude Code updates frequently. The parser is generic and fixture tested so a wording change is detected immediately (principles 4 and 6).
- Values are as fresh as the last probe. Usage from claude.ai, Claude Desktop or other devices shares the same plan limits and is reflected by the next probe.
- A probe consumes no plan quota (R-1): `/usage` is a local command with no model turn. Each probe costs about 1.7 s of CPU in the `claude` process, which is why the default is 5 min and 1 min is a choice (ADR-039).

#### 8.1.6 Plan (FR-50)

After a probe that returned limits, the app runs `claude auth status` with the executable, folder and environment of 8.1.1 and a 10 s timeout. It is an official command, makes no model turn and takes about 0.1 s of CPU. It prints JSON by default.

- The plan is `subscriptionType` with its first letter capitalized ("pro" becomes "Pro"). Only a lowercase word of up to 20 letters counts; anything else, `null` and output that is not JSON mean no plan.
- The output also holds the account's email, organization name and IDs. The app decodes this one field and neither stores, logs nor shows the rest, diagnostics included.
- A failure leaves the plan out and never affects the limits.

### 8.2 Claude Code: status line bridge (optional)

Claude Code runs a user configured `statusLine` command and passes session JSON on stdin. For Pro and Max subscribers this JSON contains, after the first API response of a session:

```json
"rate_limits": {
  "five_hour": { "used_percentage": 23.5, "resets_at": 1738425600 },
  "seven_day": { "used_percentage": 41.2, "resets_at": 1738857600 }
}
```

`resets_at` is Unix epoch seconds. Each window may be absent, and Claude Code drops a window once its reset time passes. Documentation: <https://code.claude.com/docs/en/statusline>

**Bridge contract**

- Script: [Appendix D](#appendix-d-status-line-bridge-script). Writes only when `rate_limits` is present, atomically (temp file plus `mv`).
- Output file: `~/Library/Application Support/contribusage/providers/claude-code/statusline-limits.json`

  ```json
  { "rate_limits": { "five_hour": { "used_percentage": 23.5, "resets_at": 1738425600 },
                     "seven_day": { "used_percentage": 41.2, "resets_at": 1738857600 } },
    "written_at": 1738420000.123 }
  ```

- Mapping: `five_hour` → label `Current session` (kind `session`); `seven_day` → label `Current week (all models)` (kind `weekly`).
- Merge rule: per label, the observation with the newest timestamp wins (`written_at` for the bridge, `fetchedAt` for probes). The bridge never removes windows that only the probe knows.
- A bridge file older than the staleness threshold is ignored.
- The bridge is delivered to the core as pushed `LimitsReport` updates of the Claude Code `LimitsSource`; the core does not know it exists.

### 8.3 Claude Code: activity from local transcripts

> ⚠️ The transcript format is **not a documented interface**. This section was verified against real files in research R-3; re-verify it when Claude Code changes.

#### 8.3.1 Location

`<root>/projects/<encoded project path>/<session id>.jsonl`, possibly with nested folders (for example for subagents). Roots per FR-22. The encoded project path is the absolute working directory with every character outside `[a-zA-Z0-9]` replaced by `-` (R-3 observed it for `/` and spaces).

#### 8.3.2 Fields used

| JSON path | Type | Use |
|---|---|---|
| `type` | string | Only `"assistant"` lines carry usage. |
| `timestamp` | ISO 8601 string | Day bucketing (converted to local time). |
| `sessionId` | string | Session counting. |
| `requestId` | string | De-duplication. |
| `message.id` | string | De-duplication. |
| `message.model` | string | Per model breakdown. Skip placeholder models such as `<synthetic>`; R-3 found them carrying zero usage. |
| `message.usage.input_tokens` | int | Input tokens. |
| `message.usage.output_tokens` | int | Output tokens. |
| `message.usage.cache_creation_input_tokens` | int | Cache write tokens. |
| `message.usage.cache_read_input_tokens` | int | Cache read tokens. |
| `isSidechain` | bool | Subagent traffic flag (for the optional "subagent share"). |

An illustrative line is in [Appendix E](#appendix-e-illustrative-transcript-line).

#### 8.3.3 Aggregation rules

- One API response can be written as several lines (one per content block) that repeat the same `usage`. Count each `message.id + ":" + requestId` exactly once. If `requestId` is missing, use `message.id` alone. If both are missing, count the line (and increment a diagnostics counter).
- A **request** is one unique key. A **session** is one unique `sessionId` per day.
- Day = local calendar day of `timestamp` in the Mac's current time zone.
- Totals per day and per model: `requests, sessions, inputTokens, outputTokens, cacheWriteTokens, cacheReadTokens`.

#### 8.3.4 History and retention

Claude Code removes old transcripts after a retention period (setting `cleanupPeriodDays`, default 30 days per Claude Code's settings documentation). The provider therefore keeps two layers:

1. **Live index** (in memory, rebuilt from the transcripts at launch, [ADR-024](llm-wiki/decisions/0024-live-index-in-memory.md)): unique keys and their usage for all entries in files that currently exist. Recent days are computed from it.
2. **History store** (persisted): one aggregate per day. A day is **frozen** into the history store once it is more than 48 h in the past. Frozen days are never recomputed from files, so deleted transcripts do not erase history. Keep 365 days.

Display rule: days younger than 48 h come from the live index, older days from the history store.

The history store implementation is generic (core), keyed by provider ID, so future providers with the `activity` capability reuse it.

#### 8.3.5 Incremental reading

Track each path by device, inode and byte offset. Leave a partial line on disk until it is complete.

- Size grew and identity unchanged: read from `offset`, split on `\n`, and stop the saved offset at the start of an incomplete line. The bounded reader discards an oversized record through its next newline.
- Identity changed or size shrank: drop the file's entries from the live index and rescan it from 0.
- File deleted: drop from live index (frozen history is unaffected).

The incremental JSONL reader is generic (core); the Claude Code target supplies only the line decoder and aggregation keys.

#### 8.3.6 Validation

`ccusage` (`npx ccusage daily --json`) serves as an external reference implementation. Token totals per day must match within 1 % (R-3, T-4.7).

Checked 2026-10-02 (T-4.7): the app's daily token totals, compared by hand with `ccusage daily` on the same machine and dates, match within 1 %.

### 8.4 GitHub contributions

#### 8.4.1 Request

```text
POST https://api.github.com/graphql
Authorization: Bearer <token>
User-Agent: contribusage/<version>
Content-Type: application/json
```

Query and a sample response: [Appendix C](#appendix-c-github-graphql). Variables: `from` = start of the local day 364 days ago, `to` = now (the API accepts a span of at most one year).

#### 8.4.2 Token

- Recommended: fine grained personal access token, read only, shortest practical expiry, no write permissions.
- Whether private contributions are counted depends on token type and profile settings; research R-4 decides the documented recommendation. Fallback: classic token with `read:user` only.
- Optional: import from `gh auth token` (FR-21).

#### 8.4.3 Rate limits and errors

- GraphQL has a points based hourly limit (5,000 points per hour for a user token); this query costs about 1 point.
- Read `x-ratelimit-remaining` and `x-ratelimit-reset`. A failed response (HTTP 200 with `errors`, 403 or 429) with remaining 0 is `rateLimited(until:)` the reset time, and GitHub fetches pause until then. GitHub reports an exhausted primary limit as HTTP 200 with an error and remaining 0; a successful response that spends the last point is used as is. Other 403 or 429 responses (secondary limits) are `http(status:)` and fall under the backoff, which waits longer than GitHub's one minute minimum (ADR-020).
- 401: token invalid, state `unauthorized`, no automatic retries until the token changes.
- GraphQL `errors` array with HTTP 200: treat as failure, keep previous snapshot.

#### 8.4.4 Statistics rules

- **Today** = the calendar day entry whose `date` equals today's date, 0 when there is none yet. The statistics take a `Calendar`: its time zone sets the day boundary (which zone: R-4; until then the app passes the Mac's, `Calendar.current`, ADR-022), its first weekday the week start (ADR-021). Entries after today (GitHub's day ahead of the local one) count toward no statistic.
- **Current streak** = number of consecutive days with `count > 0` ending today; if today is 0 so far, the streak ending yesterday is shown and, when it is not 0, marked "extend today".
- **Longest streak** = longest run within the fetched range, up to today.
- **This week** = sum from the locale's first weekday to today.
- **Total** = `totalContributions` from the API (not recomputed).

### 8.5 Codex CLI: plan limits from its app server and local rollouts, activity from local rollouts (post-v1)

| | |
|---|---|
| **Provider ID** | `codex` |
| **Display name** | Codex |
| **SF Symbol** | `terminal` |
| **Capabilities** | Limits and activity |
| **Token categories** | Input, output and cache read. No separate cache write category verified. |
| **Needs network for polling** | Yes, for the limits check. Session file limits and activity are event driven and local. |

#### 8.5.1 Compliance

OpenAI's terms restrict programmatic extraction of data or output from its services, credential sharing and bypassing limits. This provider uses the usage and lifecycle metadata the unmodified Codex client writes on the user's Mac, and asks that client for the current limits through its app server. The client makes that request with its own login, as `claude -p "/usage"` does for Claude Code (2.1). The app itself contacts no OpenAI service, starts no Codex turn and reads no credentials or conversation content into its reports. This is the project's interpretation of §2. The terms give no explicit exemption for third-party readers or for automated quota checks. This is a project decision, not legal advice. OpenAI's opt-in sign-in integration is a separate interface with its own consent and credential flow. [OpenAI Terms of Use](https://openai.com/policies/terms-of-use/), [Europe Terms of Use](https://openai.com/policies/eu-terms-of-use/), [Sign in with ChatGPT](https://developers.openai.com/siwc/token-sharing-open-source), [ADR-041](llm-wiki/decisions/0041-codex-local-usage-metadata.md), [ADR-043](llm-wiki/decisions/0043-codex-limit-checks.md).

#### 8.5.2 Interfaces

| Interface | Status | Decision |
|---|---|---|
| Codex rollout JSONL under the active `CODEX_HOME`'s `sessions/` directory, default `~/.codex/sessions/` | Codex-written files; undocumented format | Read-only allowlist of rollout files and usage fields. Use the existing file reader and file-event support. The home is an absolute `CODEX_HOME` inherited by the app, else an absolute one from the login shell, else the default; resolved once and passed on to the limits check. Only plain rollout-*.jsonl in sessions/. Exclude archived_sessions/ and compressed files. |
| `codex --version` | Official CLI | Validates the located executable (FR-6, override `provider.codex.pathOverride`). Readable rollouts keep the provider available when no executable is found. |
| Interactive `/status` and ChatGPT Settings → Usage | Documented human interfaces | Manual comparison while validating fixtures. |
| `codex app-server`, request `account/rateLimits/read` | Official protocol; the installed CLI marks App Server experimental | The limits check (8.5.7). Codex performs an authenticated network request. |
| App Server `account/read` | As above | Not used: its result is personal. |
| Hooks and `codex exec --json` | Official interfaces | Hooks require user configuration and supply no equivalent usage stream in the surveyed schema. Exec starts a turn. |

The reader skips records larger than 1 MiB and bounds each pass by file size at open.
Read only declared rollout roots, reject traversal outside them and skip unrelated files and symlinks. Use an allowlist of fields for limits, activity and diagnostics. Do not retain, log, display or include raw JSONL in diagnostics, even on a parse failure. [Codex App Server protocol](https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md), [OpenAI usage guide](https://help.openai.com/en/articles/11369540-using-codex-with-your-chatgpt-plan).

#### 8.5.3 Parsing and mapping

- A limits observation is the newest valid `event_msg` with `payload.type = token_count` and a usable `rate_limits` snapshot for the `codex` bucket. Order observations by event timestamp. Handle the two slots independently within that snapshot. Null observations and unrelated buckets leave the previous report intact. A newer valid weekly-only snapshot replaces a two-window snapshot in full.
- Map 300 minutes to `session`, 10,080 to `weekly` and other valid durations to `other`. Generate stable window labels for settings and notification keys and localize the titles using the String Catalog. Use the reported used percentage and Unix-second reset time. Omit unusable windows and show an unavailable reset time when only that field is missing. Deduplicate identical windows and observations. A repeated quota payload carries no independent freshness signal, so it leaves the last distinct observation time intact. The same quota under another plan marker is a new observation.
- Plus is the initial verified plan shape, with five-hour and weekly windows and a `plus` plan marker. OpenAI currently documents a weekly shared allowance for Pro with no five-hour limit for that allowance. The local Pro wire shape and plan marker are open (R-7). Other plans use whatever valid windows their local snapshots carry. The plan marker, if recognized and present in the selected observation, flows through an optional limits-report field for FR-50. Only `plus` is recognized, shown as "Plus". Unknown or absent plans have no badge. Keep plan identity separate from quota and omit personal or workspace identifiers. [OpenAI's Pro tier guide](https://help.openai.com/en/articles/9793128-about-chatgpt-pro-tiers).
- For activity, validate token deltas against the per-rollout cumulative counters. Repeated counters contribute nothing. Validate the first sample, resets, forks and counter discontinuities with fixtures before accepting them. Skip ambiguous usage and context-estimate records with a positive total and no usable input or output breakdown. Use input less cached input, cached input as cache read, and output once including its reasoning subset. Use the usage event's local calendar day and its verified turn context for model attribution. Leave unattributable tokens in the daily total. Determine unique user turns and active sessions from fixture-backed lifecycle markers, with sessions counted once per active local day (R-8). Follow the existing recent activity, history and heatmap behavior (FR-25, FR-48).

| Plan marker | Verified windows | Local activity |
|---|---|---|
| `plus` | Five hours and weekly | Available with the lifecycle and usage fields in §8.5.6 |
| Missing or unverified | Only the valid slots observed, no plan inferred | Same field checks |

#### 8.5.4 Refresh and staleness

Use a bounded initial scan and one shared incremental watcher for the enabled provider's consumed sources. Reconcile on wake and on an explicit refresh while the provider is enabled. Stop work on disable. Read complete lines, holding a partial tail for the next append. Handle truncation, replacement, rotation and duplicate delivery without re-counting. Use the original observation time in the limits snapshot. Preserve it across restarts and rescans. An elapsed window becomes unknown until a newer check or observation supplies that window. Other windows can remain usable. Limits go stale after 30 minutes as for Claude Code, independent of file modification times. A limits check and a session file reading fill the same snapshot: a check is dated when it completes, a reading when it was observed, and the newer one wins. An accepted reading postpones the next check (section 12 rule 9). An empty reading never clears a check's result or error. Suppress threshold notifications from expired windows, historical bootstrap and replayed observations. An observation is live when its own time lies after the moment the app began watching the enabled provider. Use existing cycle and delivery rules for live, valid observations. A changed plan with an unchanged quota sends nothing.

#### 8.5.5 Errors and limitations

Distinguish unavailable Codex from an installed tool that has yet to write a usable local sample. With usable activity and missing limits, keep activity visible. A read or format error degrades that source only. Keep the last good limits with honest age and expiry, and expose only a sanitized error or skipped-record count. This includes a missing executable: while a snapshot exists its error shows below the limits, and a newer session file reading clears the error (`limitsWithoutTool` in the descriptor). Limits represent the last checked or observed account quota, while activity describes readable sessions on this Mac. A plan or account switch can leave old samples on disk. Show the plan of the selected observation, and clear superseded windows on a newer valid observation. API billing, credits, model-specific buckets, insights and remote history are outside this phase.

#### 8.5.6 Research and fixtures

Codex CLI 0.179.0 is the verified baseline. Both Plus percentages, durations and resets matched the read-only App Server response. The field-only fixtures in §16.2 use synthetic values. Repeat the comparison and counter reconciliation on supported CLI updates. [R-7 and R-8 evidence](llm-wiki/research/r-7-8-codex-rollouts.md).

For supported activity, count a distinct root `task_started` with `turn_attribution.turn_trigger = user` and matching `turn_id` and `root_turn_id` on a user thread. Count `session_meta.id` once per active local day. Attribute tokens only to a matching `turn_context.turn_id` and model within that turn. Accept the first complete breakdown when it matches the last usage, then check each cumulative increment against the last usage. Rebaseline on discontinuity. Exclude forked histories from activity until attribution is verified. A fork repeats its parent's `session_meta`, so only a rollout's first one identifies it. In an unforked rollout outside a user thread, such as a subagent's, tokens count in the daily totals, but its turns are not requests and it adds no session.

#### 8.5.7 Limits check

Run `codex app-server` in the provider's own owner-only `probe` folder with a 30 s timeout. Concurrent requests join the running check. Write three JSON lines: `initialize` with the client name `contribusage`, the notification `initialized`, and `account/rateLimits/read` with the request ID `contribusage-limits`. Keep standard input open until a line with that ID arrives, then close it, which ends the process. Skip every other line.

From the result read only the `codex` bucket: per window `usedPercent`, `windowDurationMins` and `resetsAt`, plus `planType`. Windows, labels, kinds and the plan marker follow 8.5.3. The result also holds the account ID and credits; they are not decoded, and neither the reply nor an error text reaches the UI, a log or diagnostics.

| Condition | Result |
|---|---|
| No executable found | `toolNotFound` |
| Error -32600 naming "codex account authentication" | `notLoggedIn` |
| Error -32600 naming "chatgpt authentication" (API key billing) | `unsupportedPlan` with the app's own text |
| Any other error reply | `providerSpecific`, code `app-server`, message the numeric code |
| No reply, non-zero exit | `processFailed` without the error output |
| No reply with exit 0, or no usable window | `unparseable` with a fixed text in place of the reply |

Diagnostics name the executable, its version and type, and the outcome of the last check. Cost and evidence: [R-9](llm-wiki/research/r-9-codex-check-cost.md).

---

## 9. Architecture

### 9.1 Overview

```mermaid
flowchart TB
  subgraph App["contribusage app target (SwiftUI, MainActor)"]
    MB["MenuBarExtra label"]
    PO["Popover views"]
    SE["Settings scene"]
    AS["AppState (@Observable)"]
  end
  subgraph Kit["ContribusageKit Swift package"]
    subgraph Core["ContribusageCore"]
      RC["RefreshCoordinator (actor)"]
      PR["ProviderRegistry"]
      NP["NotificationPlanner"]
      HS["HistoryStore, JSONL reader"]
      PE["Persistence"]
      SU["Support: TimeSource, ProcessRunning, HTTPTransport, SecretStore, FileEvents, AppPaths"]
    end
    subgraph CC["ContribusageClaudeCode (provider)"]
      CCP["ClaudeCodeProvider"]
      CLS["Limits: locator, probe, parser, bridge"]
      CAS["Activity: transcript decoder, aggregator"]
    end
    subgraph CX["ContribusageCodex (provider)"]
      CXP["CodexProvider"]
      ROL["Shared rollout reader"]
    end
    subgraph GHT["ContribusageGitHub"]
      GS["GitHubService"]
    end
  end
  subgraph Ext["Outside the app"]
    CLI["claude CLI"]
    TR["~/.claude/projects/**/*.jsonl"]
    BR["statusline-limits.json"]
    CR["CODEX_HOME/sessions/**/*.jsonl"]
    GH["api.github.com"]
  end
  MB --> AS
  PO --> AS
  SE --> AS
  AS --> RC
  RC --> PR
  PR --> CCP
  PR --> CXP
  CXP --> ROL
  ROL --> CR
  ROL --> SU
  RC --> GS
  RC --> NP
  CCP --> CLS
  CCP --> CAS
  CLS --> CLI
  CLS --> BR
  CAS --> TR
  GS --> GH
  CLS --> SU
  CAS --> HS
  GS --> SU
  RC --> PE
```

The Claude Code, Codex and GitHub targets depend only on `ContribusageCore`. The app target depends on all four and is the only place where providers are registered.

### 9.2 Responsibilities

| Component | Target | Responsibility | Must not |
|---|---|---|---|
| App target | app | Views, `AppState`, provider registration, notification delivery, `SMAppService`, Settings UI. | Contain parsing or business logic. |
| `AppState` | app | `@MainActor @Observable` view model. Holds one `SourceState` per provider capability and one for GitHub, plus settings. Receives updates from the coordinator. | Do IO or run processes. |
| `ProviderRegistry` | core | Ordered list of registered providers, enablement, availability cache. | Know any concrete provider type. |
| `RefreshCoordinator` | core | Decides when each source refreshes ([section 12](#12-refresh-policy)), enforces budgets, single flight (per source and global for processes), backoff, reacts to wake, offline and Low Power Mode. | Know anything about parsing or any concrete provider. |
| `NotificationPlanner` | core | Pure logic: given a fetched limits report and the persisted keys, returns notifications to send; the coordinator runs it (ADR-027). | Deliver notifications itself (the app does). |
| `HistoryStore`, `IncrementalJSONLReader` | core | Generic history freezing and incremental line reading, reusable by any provider. | Decode tool specific lines. |
| `Persistence` | core | Versioned, atomic JSON files in Application Support, one folder per provider. | Store secrets. |
| `ToolLocator`, `ToolExecutable` | core | Find a provider's command line tool (FR-6), cache it and run it. | Know a tool's name or arguments. |
| Support | core | Protocols with live implementations for time, processes, HTTP, Keychain, file events and paths. | Contain business rules. |
| `ClaudeCodeProvider` | Claude Code | Descriptor, detection, probe (FR-7), `UsageParser` (FR-8), window classification, bridge reader and merge (FR-39), transcript decoder and aggregation keys (FR-22 to FR-28). | Touch Claude credentials, call Anthropic endpoints, use the network at all. |
| `GitHubService` | GitHub | GraphQL client, token validation, statistics. | Store the token anywhere but `SecretStore`. |

### 9.3 Concurrency model

- Swift 6 strict concurrency. All cross boundary types are `Sendable` value types.
- Views and `AppState` are `@MainActor`. Services and providers are `actor`s or `Sendable` structs wrapping actors.
- Blocking work (process execution, file reads, JSON decoding of large files) runs on `Task.detached(priority: .utility)` or a dedicated serial `DispatchQueue`, never on the main actor and never blocking the cooperative pool for long without yielding.
- Providers publish immutable snapshots; `AppState` applies them on the main actor.
- Cancellation: every refresh task checks `Task.isCancelled`; a child process is terminated when its task is cancelled. Disabling a provider cancels all its tasks and stops its file watching.

---

## 10. Data model and interfaces

Sketches, not final code. Public API of `ContribusageCore` unless noted.

### 10.1 Core types

```swift
public struct Snapshot<Value: Sendable & Codable>: Sendable, Codable {
    public let value: Value
    public let fetchedAt: Date
    public let origin: Origin
}

/// Open set of origins; providers add their own constants.
public struct Origin: RawRepresentable, Hashable, Sendable, Codable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let cache = Origin(rawValue: "cache")
    public static let poll = Origin(rawValue: "poll")     // a limits source's fetch(), run by the coordinator (ADR-018)
    public static let push = Origin(rawValue: "push")     // a limits source's pushedUpdates(), received by the coordinator (ADR-036)
    public static let github = Origin(rawValue: "github")
}
// In ContribusageClaudeCode:
// Providers add constants for what the coordinator cannot name, e.g. a status line bridge.

public enum SourceState<Value: Sendable & Codable>: Sendable {
    case notConfigured(NotConfiguredReason)
    case loading(previous: Snapshot<Value>?)
    case loaded(Snapshot<Value>)
    case failed(SourceError, previous: Snapshot<Value>?)
}

public enum NotConfiguredReason: Sendable, Equatable {
    case providerDisabled
    case toolNotInstalled
    case unsupportedPlan(note: String)
    case noLocalData
    case noLocalLimits
    case githubTokenMissing
}

public enum SourceError: Error, Sendable, Equatable {
    case toolNotFound
    case notLoggedIn
    case unsupportedPlan(note: String)   // shown as notConfigured(.unsupportedPlan) (ADR-017)
    case timedOut
    case processFailed(exitCode: Int32, stderrTail: String)
    case unparseable(rawOutput: String)
    case offline
    case tokenMissing      // no GitHub token saved: notConfigured(.githubTokenMissing)
    case unauthorized
    case rateLimited(until: Date)
    case http(status: Int)
    case decoding(String)
    case io(String)
    case providerSpecific(code: String, message: String)   // escape hatch, must be documented in the provider section
}
```

### 10.2 Provider types

```swift
public struct ProviderID: RawRepresentable, Hashable, Sendable, Codable {
    public let rawValue: String          // lowercase, [a-z0-9-], stable forever
    public init(rawValue: String) { self.rawValue = rawValue }
}
// In ContribusageClaudeCode: extension ProviderID { public static let claudeCode = ProviderID(rawValue: "claude-code") }

public struct ProviderCapabilities: OptionSet, Sendable, Codable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let limits   = ProviderCapabilities(rawValue: 1 << 0)
    public static let activity = ProviderCapabilities(rawValue: 1 << 1)
    public static let insights = ProviderCapabilities(rawValue: 1 << 2)
}

public enum TokenCategory: String, Sendable, Codable, CaseIterable {
    case input, output, cacheWrite, cacheRead
}

public struct SchedulePolicy: Sendable, Equatable {
    public let defaultInterval: Duration
    public let minimumInterval: Duration
    public let maximumInterval: Duration
    public let staleAfter: Duration
    public let manualFloor: Duration
    public let needsNetwork: Bool               // skipped while offline (section 12 rule 2, ADR-018)
}

public struct ProviderDescriptor: Sendable {
    public let id: ProviderID
    public let displayName: String              // "Claude Code"
    public let symbolName: String               // neutral SF Symbol, shown when the app has no logo (2.3)
    public let heatmapHue: HeatmapHue           // its color in the `system` palette, the fallback in `brand` (FR-51, 11.4)
    public let capabilities: ProviderCapabilities
    public let tokenCategories: Set<TokenCategory>
    public let limitsPolicy: SchedulePolicy?    // nil if limits are push only or absent
    public let limitsStaleAfter: Duration?      // also applies to push-only sources
    public let limitsWithoutTool: Bool          // limits also arrive without the executable (8.5.5)
    public let toolText: @Sendable (String) -> String  // printed text → UI text, default as printed (ADR-033)
}

/// Named system hues; the app maps them to colors. Green is GitHub's and never a provider's.
public enum HeatmapHue: String, Sendable, Codable { case orange, blue, purple, teal, pink, indigo }

public enum ProviderAvailability: Sendable, Equatable {
    case available(version: String)
    case notInstalled
    case notSignedIn
    case unsupportedPlan(note: String)
    case unknown(reason: String)
}

public protocol UsageProvider: Sendable {
    var descriptor: ProviderDescriptor { get }
    func detectAvailability() async -> ProviderAvailability
    var limits: (any LimitsSource)? { get }
    var activity: (any ActivitySource)? { get }
    func diagnostics() async -> [String]       // provider specific lines for FR-36; may detect, never fetches;
                                               // no secret; default [] (ADR-030)
}

public protocol LimitsSource: Sendable {
    /// Polled refresh (for Claude Code: one probe). Must honour cancellation.
    func fetch() async throws -> LimitsReport
    /// Updates the source pushes on its own (for Claude Code: the status line bridge). Empty stream if none.
    func pushedUpdates() -> AsyncStream<LimitsReport>
    func rescan() async                        // reconcile local pushes, default no-op
}

public protocol ActivitySource: Sendable {   // watching runs while a reports() stream is consumed (ADR-016)
    func reports() -> AsyncStream<ActivityReport>   // start watching, emit an initial report, then one per change;
                                                    // cancelling the consumer stops watching, releases file handles
    func rescan() async                             // e.g. on wake or popover open; result arrives on open streams
}
```

### 10.3 Limits

```swift
public enum WindowKind: String, Sendable, Codable { case session, weekly, other }

public struct UsageWindow: Equatable, Sendable, Codable {
    public let label: String          // verbatim, e.g. "Current session"
    public let kind: WindowKind
    public let usedPercent: Double    // 0...100 (can exceed 100 in theory; clamp only in UI)
    public let isBelowOne: Bool       // output said "<1%"
    public let resetsAt: Date?
}

public struct LimitsReport: Sendable, Codable {
    public let provider: ProviderID
    public let windows: [UsageWindow]
    public let billingNote: String?   // Claude Code: first line of the output
    public let insights: Insights?    // capability `insights`: note, periods of shares and rankings (P-11)
    public let rawOutput: String?     // for "Show raw output" and diagnostics
    public let observedAt: Date?      // original time when supplied by the source
    public let plan: String?          // FR-50; nil when not reported or not recognized
}

public struct Insights: Sendable, Codable, Equatable {   // FR-38, P-11
    public let note: String?          // the tool's caveat: approximate, local only
    public let periods: [Period]      // printed order, at least one, e.g. "Last 24h", "Last 7d"
    public struct Period { label: String; summary: String; shares: [Share]; rankings: [Ranking] }
    public struct Share { label: String; percent: Int? }      // nil: a line the provider could not read
    public struct Ranking { title: String; items: [Share] }   // "Skills": printed order
}
```

### 10.4 Activity

```swift
public struct TokenCounts: Sendable, Codable, Equatable {
    public var input = 0, output = 0, cacheWrite = 0, cacheRead = 0
    public var total: Int { input + output + cacheWrite + cacheRead }
}

public struct DayKey: Hashable, Sendable, Codable, Comparable {   // "2026-09-28", local calendar day
    public let rawValue: String
}

public struct ActivityDay: Sendable, Codable, Equatable {
    public let day: DayKey
    public var requests: Int
    public var sessions: Int
    public var tokens: TokenCounts
    public var byModel: [String: TokenCounts]
}

public struct ActivityReport: Sendable, Codable {
    public let provider: ProviderID
    public let days: [ActivityDay]    // newest last, up to 365
    public let skippedLines: Int
}
```

Providers that do not report a token category leave it at 0 and omit it from `ProviderDescriptor.tokenCategories`; the UI hides categories a provider does not report instead of showing 0.

### 10.5 GitHub (in `ContribusageGitHub`)

```swift
public enum ContributionLevel: Int, Sendable, Codable { case none, first, second, third, fourth }

public struct ContributionDay: Sendable, Codable, Equatable {
    public let date: DayKey
    public let count: Int
    public let level: ContributionLevel
}

public struct ContributionStats: Sendable, Codable, Equatable {
    public let today: Int
    public let thisWeek: Int
    public let currentStreak: Int
    public let streakNeedsToday: Bool  // today is 0 so far, streak counted up to yesterday
    public let longestStreak: Int
}

public struct ContributionCalendar: Sendable, Codable, Equatable {   // as GitHub returns it
    public let login: String
    public let weeks: [[ContributionDay]]   // Sunday first; the first and last week can be short
    public var days: [ContributionDay] { Array(weeks.joined()) }
    public let totalContributions: Int
}

public struct GitHubReport: Sendable, Codable {
    public let calendar: ContributionCalendar
    public let stats: ContributionStats
}
```

### 10.6 Seams for testing

```swift
public protocol TimeSource: Sendable { var now: Date { get } }   // not named Clock: avoids clashing with Swift.Clock

public struct ProcessRequest: Sendable {
    public let executable: URL
    public let arguments: [String]
    public let workingDirectory: URL
    public let environment: [String: String]?
    public let timeout: Duration
}
public struct ProcessResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
}
public protocol ProcessRunning: Sendable {
    func run(_ request: ProcessRequest) async throws -> ProcessResult
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public protocol SecretStore: Sendable {
    func read(_ key: String) throws -> String?
    func write(_ key: String, value: String) throws
    func delete(_ key: String) throws
}

public protocol FileEvents: Sendable {
    func changes(in roots: [URL], debounce: Duration) -> AsyncStream<Set<URL>>
}

public protocol FileReading: Sendable {                   // what an activity source lists or reads (16.4, ADR-025)
    func enumerator(at folder: URL) -> FileManager.DirectoryEnumerator?
    func handle(forReadingFrom file: URL, followingSymlinks: Bool) throws -> FileHandle
    func contents(of file: URL) throws -> Data
}

public struct AppPaths: Sendable {                        // a struct, not a seam (ADR-015)
    public let root: URL                                   // .live: ~/Library/Application Support/contribusage
    public init(root: URL)                                 // tests pass a temporary folder
    public func providerFolder(_ id: ProviderID) -> URL    // root/providers/<id>
}
```

Every protocol has a live implementation (in `ContribusageCore/Support/Live`) and a fake (in `ContribusageTestSupport`). The live process runner is shared by all providers and enforces the global process single flight (NFR-18).

### 10.7 Persistence

Directory: `~/Library/Application Support/contribusage/` (created with permissions `0700`).

| File | Content | Loss tolerable? |
|---|---|---|
| `state.json` | `schemaVersion`, last limits snapshot per provider, last GitHub snapshot, notification keys | Yes (cache) |
| `providers/claude-code/history.json` | Frozen daily aggregates, 365 days | **No**: back up to `history.json.bak` before migrations |
| `providers/claude-code/statusline-limits.json` | Written by the optional bridge script | Yes |
| `providers/claude-code/probe/` | Empty working directory for probes | Yes |

Rules: all writes atomic (`Data.write(options: .atomic)`); every file the app writes is `{"schemaVersion": n, "value": …}` (`statusline-limits.json` is the bridge's own format, Appendix D); unknown or newer versions of cache files are discarded, `history.json` is never discarded automatically. "Delete data for this provider" (US-12) removes `providers/<id>/` after a confirmation dialog.

Non secret settings live in `UserDefaults`. Global keys: `enabledProviders`, `menuBarMode`, `menuBarProvider`, `menuBarStyle`, `menuBarTint`, `menuBarColor` (the custom color as `RRGGBB`, FR-51), `providerColors` (FR-51's palette), `providerLogos` (FR-51's logo style), `menuBarItems` (FR-12), `githubEnabled` (FR-43, default on), `githubInterval`, `githubLogin` (the login the saved token resolved to, FR-17), `notificationThresholds`, `notifyOnReset`, `popoverLayout` (the `PopoverLayout` of 10.8 as JSON, FR-45). Intervals are stored in minutes. Provider keys are namespaced `provider.<id>.<key>`, for Claude Code: `provider.claude-code.pathOverride`, `provider.claude-code.probeInterval`, `provider.claude-code.configDir`. Launch at login state is read from `SMAppService`, not stored.

### 10.8 Popover layout and heatmap

Plain values in the core, so the rules of FR-44 to FR-49 are tested without the app ([16.3](#163-must-have-test-cases)). GitHub enters as an ID and its data as plain day values, so the core still imports no GitHub target (NFR-17).

```swift
public enum BlockID: Hashable, Sendable, Codable {   // persisted as the provider ID, "heatmap" or "github" (FR-45)
    case provider(ProviderID), heatmap, github
}
public enum SectionKind: String, Sendable, Codable { case limits, activity, insights }
public enum HeatmapStyle: String, Sendable, Codable { case combined, stacked }

public struct PopoverLayout: Sendable, Codable, Equatable {
    public var order: [BlockID]
    public var hiddenBlocks: Set<BlockID>
    public var hiddenSections: [ProviderID: Set<SectionKind>]
    public var sectionOrder: [ProviderID: [SectionKind]]   // missing sections follow in default order (ADR-034)
    public var outOfHeatmap: Set<BlockID>              // .provider(_) or .github
    public var heatmapStyle: HeatmapStyle              // .combined by default
    /// Visible blocks in order, given the registry order and the sources that are on (FR-44, FR-47).
    public func blocks(registered: [ProviderID], on: Set<BlockID>) -> [BlockID]
    /// What must run (FR-46); the menu bar's sources come from its mode.
    public func demand(on: Set<BlockID>, menuBar: Set<BlockID>) -> Demand
    /// The heatmap's layers in block order: sources that are on and in the heatmap; `sources` have daily data (FR-48).
    public func heatmapLayers(sources: [ProviderID], on: Set<BlockID>) -> [BlockID]
}

public struct Demand: Sendable, Equatable {        // limits need none: they run while their provider is on (FR-46)
    public var activity: Set<ProviderID>
    public var github: Bool
}

public struct HeatmapLayer: Sendable, Equatable {
    public let id: BlockID
    public let name: String                            // "GitHub" or the provider's display name
    public let values: [DayKey: Int]                   // tokens or contributions; a missing day is "no data"
    public let levels: [DayKey: Int]                   // 0...4
    public static func quartiled(_ id: BlockID, name: String, values: [DayKey: Int]) -> HeatmapLayer   // providers (FR-48)
    public static func days(through now: Date, calendar: Calendar) -> [DayKey]          // 26 weeks from a Sunday
    public func text(on day: DayKey, locale: Locale) -> String                           // "1.2M tokens", "no data"
    public static func line(_ day: DayKey, layers: [HeatmapLayer], locale: Locale) -> String   // the FR-49 line
}
```

---

## 11. UI specification

### 11.1 Menu bar item

- One image drawn by the app in the style and color of FR-51, not a template (ADR-035). Its drawing handler runs whenever the status item draws, in the status item's appearance, so the text and the neutral parts use `labelColor` and follow a light or dark menu bar; the meter keeps its color.
- Content by mode (FR-12), for example `primary` in the `prompt` style: the mark with the session window's fill, then `23%`.
- Stale value: prefixed with `~` (`~23%`) and the meter at half strength. Unknown: `?` and an empty meter. At 90 % or more the meter is red (11.4) unless the color is monochrome.
- With more than one enabled provider, the provider's symbol stands before the glyph (7.7); `eachProvider` draws one such part per provider, 9 pt apart.
- `githubToday`: today's count (`7`) with the glyph filled to today's contribution level (FR-51), or GitHub's last three weeks in the `heatmap` style; `primaryAndGitHub`: the primary label followed by ` · 7`. GitHub without data yet reads `?`.
- Width stays stable and the label ends at its value: monospaced digits, with figure spaces in front up to two digits; `100%` widens the label by one digit (ADR-035).
- VoiceOver reads the source's name and the text ("Claude Code 23%").

### 11.2 Popover (width 360 pt)

```text
┌────────────────────────────────────────────┐
│ ◆ Claude Code                  updated 2m  │
│ Current session                       23%  │
│ ██████░░░░░░░░░░░░░░░░░░  resets in 2h 10m │
│ Current week (all models)             41%  │
│ ██████████░░░░░░░░░░░░░░  resets Sun 18:59 │
│ On this Mac                                │
│ Today: 668 requests · 8 sessions · 4.2M    │
│ ▁ ▃ ▂ ▅ ▇ ▆ ▃   last 7 days                │
│ ▸ Insights                                 │
├────────────────────────────────────────────┤
│ Heatmap             ■ Claude Code ■ GitHub │
│ ▚▞▚█░▞▚▒▞▚█▞▚░▞ … (26 weeks × 7 days)       │
├────────────────────────────────────────────┤
│ GitHub  @login                             │
│ Today 5 · Streak 12 days · Year 1,234      │
├────────────────────────────────────────────┤
│ ⟳             ⚙︎             ⧉             ⏻ │
└────────────────────────────────────────────┘
```

- Each provider group has a header with its symbol, display name and the age of its limits data. Additional providers appear as further groups; all blocks follow the order and visibility of FR-44, separated by dividers. The sketch shows the default order and the Combined heatmap style (FR-49).
- Countdowns and ages update once per minute, only while the popover is visible (`TimelineView(.periodic(from: .now, by: 60))`).
- Hovering a heatmap cell shows its FR-49 line ("2026-09-27 · Claude Code: 1.2M tokens · GitHub: 5 contributions"). Hovering a reset text shows the absolute local date and time. Both are tooltips that appear after 0.2 s.
- The 7 day chart uses Swift Charts, total tokens per day, with an accessibility summary.
- If the popover content exceeds the screen height (many providers), the provider groups scroll; the footer stays pinned.
- The footer's buttons show only their icons, with the titles as tooltips and VoiceOver labels: the titles do not fit 360 pt in every language (German).
- The popover paints no background of its own: the menu bar window's Liquid Glass follows System Settings → Appearance (clear or tinted glass) and Reduce Transparency, and the content uses semantic, vibrant styles on top of it.

### 11.3 Section states

| State | Limits | Activity | GitHub |
|---|---|---|---|
| Provider disabled | Group hidden | Group hidden | n/a |
| Hidden by the user (FR-44), GitHub off (FR-43) | Section hidden | Section hidden | Block hidden |
| Not configured | "Claude Code not found" + "Locate…" button | "No Claude Code sessions found on this Mac" | "Connect GitHub" button |
| First load | Skeleton bars | Skeleton rows | Skeleton grid |
| Loaded | Values | Values | Values |
| Stale | Values dimmed + "updated 42 min ago" | n/a | Values dimmed + age |
| Failed, has previous | Previous values dimmed + one line error + "Retry" | same | same |
| Failed, no previous | Error message + action | same | same |
| Unsupported plan | "Plan limits need a Claude subscription login in Claude Code" | unaffected | unaffected |
| Unparseable | Previous values dimmed + "Couldn't read /usage output" + "Show raw output" | n/a | n/a |

The texts in this table show Claude Code as the example; the app words each state once with the provider's display name, so providers supply no strings, and the unsupported plan text is the tool's own note (ADR-017, ADR-031).

The heatmap block takes each layer from its source's last snapshot, stale or failed ones included, and dims a stale layer like its section. A layer without any snapshot counts every day as "no data".

### 11.4 Colors and thresholds

| Level | Range | Bar color |
|---|---|---|
| Normal | below 70 % | The provider's color (FR-51) |
| Warning | 70 to 89 % | System yellow/orange |
| Critical | 90 % and above | System red |

The percentage is always shown as text next to the bar. Each heatmap layer draws levels 1 to 4 in four steps of its hue (40 to 100 % opacity, T-5.7) and level 0 in a neutral secondary fill, on light and dark backgrounds. GitHub's hue is system green; a provider's is its color in the palette of FR-51: with `system` its descriptor's `heatmapHue` (Claude Code: system orange), with `brand` its `<id>-brand` color set, falling back to the `heatmapHue`. Red is not a layer hue: it means critical here, and red next to green fails the most common color blindness (ADR-032).

### 11.5 Formatting

- Percent: integers; `<1%` when `isBelowOne`.
- Tokens: compact notation with the user's locale (`4.2M`, `812K`).
- Reset text: more than 24 h away → weekday and time ("resets Sun 18:59"); 1 to 24 h → "resets in 2 h 10 min"; under 1 h → "resets in 12 min", never below 1 min; passed → "reset, refreshing…" (US-2) with the percentage shown as "–" (FR-11). Push-only sources show “reset, usage unknown” after expiry and “reset time unavailable” when the sample lacks a reset time. Durations use the locale's condensed abbreviated units (en_US: "2 hr 10 min"); VoiceOver gets wide units ("2 hours, 10 minutes").
- Ages: "updated just now", "updated 2 min ago", "updated 3 h ago".

### 11.6 Settings window

| Tab | Controls |
|---|---|
| General | Launch at login; notification thresholds; notify on reset |
| Menu bar | A builder (ADR-044): the live label on a menu bar strip, then Layout (one provider, side by side, shared icon, separate items, GitHub; cards drawing what each would show, only those whose sources are on, FR-12), the value where the layout has a choice (session, week, highest, icon only; the provider while more than one is on; GitHub's count beside one provider), Icon (the styles as tiles; the shared icon offers prompt, rings and text), Logos (in color, monochrome, symbols, off; only for layouts that show logos) and Colors (the palette with each source's swatch, the menu bar color, a color well for the custom one) (FR-51). The tab scrolls at a fixed height. |
| Popover | Block list in popover order, reorderable by drag (FR-44); per block a visibility toggle and, for a source with daily data, "In heatmap" (FR-48); a provider row expands into toggles for the sections its capabilities declare, reorderable by drag within the row (ADR-034); a drop target lights up and rows slide into place, without motion under Reduce Motion; a block whose source is off is greyed out with a note pointing to Providers or GitHub; heatmap style Combined or Stacked with a legend preview and the three-layer hint (FR-49) |
| Providers | List of registered providers with enable toggle and availability status. Claude Code and Codex show: detected `claude` or `codex` path, version and executable type; override path (file picker) and "Test" button; limits interval (1 to 60 min). Claude Code also: status line bridge instructions (P3: installer); "Delete data for this provider", offered while the provider is off (ADR-028) |
| GitHub | On/off switch, keeping the token (FR-43); account row: "@login" with "Connected" or, after a 401, "Token invalid or expired", and "Disconnect" (deletes the token); token secure field with "Connect", or "Replace" while connected (the saved token stays until the new one validates); refresh interval (10 min to 6 h); link to GitHub's token creation page |
| Advanced | Open data folder; reset caches (never history, never the notification keys, ADR-028); copy diagnostics |
| About | The app icon, name, version and build, a one-line description, the copyright (author, from the Info.plist), links to the source code, the license and the README's acknowledgements |

### 11.7 Accessibility examples

- Limits bar: "Claude Code, Current session, 23 percent used, resets in 2 hours 10 minutes."
- Heatmap: container label "Heatmap, last 26 weeks, Claude Code 41M tokens, GitHub 812 contributions"; individual days reachable by keyboard, each read as its FR-49 line. GitHub's statistics: "GitHub, today 5, current streak 12 days, last year 1,234".
- Chart: "Claude Code tokens per day, last 7 days, highest Thursday with 5.1 million."

---

## 12. Refresh policy

| Source | Automatic interval (default / min / max) | Extra triggers | Stale after | On failure |
|---|---|---|---|---|
| Claude Code limits probe | 5 min / 1 min / 60 min | Popover opened and data older than 5 min; a window's reset time reached; wake (after 10 s); manual | 30 min | Exponential backoff: 2×, 4×, 8× the interval, capped at 60 min; reset on success |
| Codex limits check | 5 min / 1 min / 60 min | As the Claude Code probe | 30 min | Same backoff; session file readings keep arriving (8.5.4) |
| Claude Code bridge file | Event driven (file watch) | none | 30 min | Ignore file, fall back to probe |
| Claude Code transcripts | Event driven (FSEvents, 5 s debounce) | Popover opened; wake | not applicable | Retry on next event |
| GitHub | 30 min / 10 min / 6 h | Popover opened and data older than 10 min; wake (after 10 s); token changed; manual | 2 h | Rate limit: run again at the reset, not earlier even manually; other errors: 2×, 4×, 8× backoff capped at 6 h; no token or 401: no automatic run until the token changes, manual refresh still runs (ADR-022) |
| Future providers | From their `SchedulePolicy` | Same triggers as above for polled limits | From policy | Same backoff rules |

Global rules:

1. Nothing runs while the Mac sleeps. On wake, wait 10 s (network), then run every source that is due.
2. When offline (`NWPathMonitor`), network dependent sources (the Claude Code probe, the Codex limits check, GitHub) are skipped and marked "offline"; they run as soon as the path is satisfied, within their `manualFloor`. A source waiting for a token or a rate limit's reset keeps that state and that wait. Each provider declares in its descriptor section whether its polled source needs the network (Claude Code and Codex: yes).
3. Low Power Mode doubles automatic intervals.
4. Manual refresh ignores intervals and backoff, but never runs a polled source more often than its `manualFloor` (Claude Code probe, Codex limits check and GitHub: 30 s).
5. At most one child process runs at a time across all providers (NFR-18). When several are due, they run in registry order.
6. Disabled providers are never scheduled.
7. The scheduling decision is a pure function, `nextRun(policy:lastSuccess:lastAttempt:failures:now:conditions:manual:triggers:) -> Date?`, fully unit tested and provider neutral. `conditions` carries online, Low Power Mode, asleep and the last wake; `nil` means not scheduled (asleep, or offline for a source that needs the network). The coordinator runs the unsupported-plan recheck (section 13) through it as a 6 h policy (ADR-018).
8. An extra trigger ("popover opened", "a window's reset time reached", and the last wake plus 10 s from `conditions`) is a date in `triggers`: the first one after the last run runs the source then, or once the minimum interval since its last run has passed, skipping interval and backoff. The coordinator passes its snapshot's `resetsAt` dates; the app reports the popover opening, which only the pass it starts sees, so a trigger not due at that moment is dropped (ADR-019).
9. Pushed limits are not scheduled: the coordinator consumes every enabled provider's `pushedUpdates()` while it runs and treats each report as a success (shown with origin `push`, persisted, planned for notifications). A push also counts as the polled source's last success. `start()` starts and stops the consumers when providers are enabled or disabled (ADR-036).
10. A polled source that runs the tool's own CLI or reads local files may run every minute (ADR-039); a source behind a network API keeps the budget its service allows (GitHub: NFR-6).

---

## 13. Error handling

| Condition | Detection | State | User facing message | Recovery |
|---|---|---|---|---|
| `claude` not found | FR-6 resolution fails | `notConfigured(.toolNotInstalled)` | "Claude Code wasn't found. Install it or locate it in Settings." | Re-resolve on each popover open (max once per minute) |
| Not logged in | Non-zero exit and the output says "login", "log in" or "logged in" (other non-zero exits: `processFailed` with the last 500 characters of stderr). R-2: Claude Code 2.1.284 prints no login text; logged out looks like API key billing and lands in the next row | `failed(.notLoggedIn)` | "Claude Code isn't logged in. Run `claude` in Terminal and log in." | Normal schedule |
| API key billing, no subscription | P-10; `fetch()` throws `SourceError.unsupportedPlan` | `notConfigured(.unsupportedPlan)` | See 11.3 | Re-check every 6 h |
| Probe timeout | 30 s elapsed | `failed(.timedOut)` | "Claude Code didn't answer in time." | Backoff |
| Unparseable output | Exit 0, zero windows | `failed(.unparseable)` | "Couldn't read the /usage output. Claude Code may have changed its format." | Keep previous; offer raw output; diagnostics in Settings (FR-36) |
| Offline | `NWPathMonitor` | `failed(.offline)` with previous | "Offline" badge | Auto on reconnect |
| GitHub 401 | HTTP status | `failed(.unauthorized)` | "GitHub token is invalid or expired." + "Change token…" button (opens Settings) | Stop until token changes |
| GitHub rate limited | Failed response with `x-ratelimit-remaining: 0` (8.4.3) | `failed(.rateLimited(until:))` | "GitHub rate limit, retrying at 15:04." | Wait until reset |
| Transcript root missing | Directory absent | `notConfigured(.noLocalData)` | See 11.3 | Watch parent directory for creation |
| Malformed transcript lines | Decode failure | Loaded, `skippedLines > 0` | Only in diagnostics | none |
| Provider throws unexpectedly | Any error not mapped | `failed(.providerSpecific)` for that provider only | "Something went wrong with <provider>." (diagnostics in Settings, FR-36) | Backoff; other providers unaffected |
| Disk write failure | Throwing write | Keep in memory | Only in diagnostics (log error) | Retry on next change |

---

## 14. Security and privacy

- **Secrets:** only the GitHub token, stored in the Keychain (`kSecClassGenericPassword`, accessible after first unlock, this device only). Never logged, never shown after saving (only "Connected as @login").
- **Tool credentials:** never accessed, for any provider (principle 2). Code review checklist item for every PR touching a provider target.
- **Process execution:** only executables resolved by a provider's locator (`claude`, `codex`) and, through the login shell with constant strings, `command -v <constant tool name>` with `$PATH` for each locator and one `printf` of a provider's home variable (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`, 8.3.1, 8.5.2). All other invocations use argument arrays; never build shell strings from user input or file content.
- **Network:** the app itself only talks to `api.github.com` over HTTPS. Provider targets have no network access by design (no `HTTPTransport` is passed to them). The `claude` child process talks to Anthropic as it always does; the app does not inspect or proxy that traffic.
- **Files:** reads only the roots declared in provider sections (v1: Claude Code transcript roots and the bridge file) and its own Application Support folder. Writes only its own folder (and, for FR-39 with consent, `~/.claude/settings.json` plus a backup).
- **Logging:** `os.Logger` with subsystem = bundle id and categories `providers.<id>`, `github`, `scheduler`, `persistence`. Paths logged with `privacy: .private`. No token, no transcript content, no prompt text.
- **Transcript content:** only the fields listed in 8.3.2 are decoded; message text is never decoded into memory structures beyond what the JSON decoder must skip.
- **Hardened Runtime:** on. **App Sandbox:** off ([ADR-006](llm-wiki/decisions/0006-no-app-sandbox.md)).

---

## 15. Project setup

### 15.1 Prerequisites

- A Mac with Apple Silicon (M1 or later).
- Xcode 26 or later (Swift 6.2 toolchain). Check Apple's release notes for the macOS version Xcode itself needs; the app's deployment target stays macOS 14.
- Claude Code installed natively for Apple Silicon and logged in with your subscription (`claude` works in Terminal).
- A GitHub account and a personal access token (see 8.4.2).
- Optional: `jq` (status line bridge), Node.js for `npx ccusage` (validation only), the SF Symbols app, Homebrew (installed under `/opt/homebrew`).

### 15.2 Repository layout

```text
contribusage/
├── SPEC.md                         ← this file
├── AGENTS.md                       ← agent instructions (replaces Appendix B)
├── CLAUDE.md                       ← imports AGENTS.md for Claude Code
├── .claude/settings.json           ← Claude Code hooks for the llm-wiki protocol
├── .github/workflows/ci.yml        ← CI (16.1): package tests, app build, architecture, wiki lint; release on version bump
├── llm-wiki/                       ← project memory (Obsidian vault), ADRs in decisions/
├── .gitignore
├── .swift-format
├── Contribusage.xcodeproj
├── App/                            ← thin app target (a folder synchronised with the Xcode target)
│   ├── ContribusageApp.swift
│   ├── AppState.swift
│   ├── ProviderRegistration.swift  ← the only place that lists providers
│   ├── MenuBar/ (MenuBarItem, MenuBarArt)
│   ├── Popover/ (PopoverView, ProviderGroup, LimitsSection, ActivitySection, InsightsSection, GitHubSection, FooterView)
│   ├── Settings/ (SettingsView, GeneralTab, ProvidersTab, ClaudeCodeSettingsPane, GitHubTab, AdvancedTab)
│   ├── Notifications/NotificationDelivery.swift
│   └── Resources/ (Assets.xcassets, Localizable.xcstrings)
├── Packages/
│   └── ContribusageKit/
│       ├── Package.swift
│       ├── Sources/
│       │   ├── ContribusageCore/
│       │   │   ├── Models/           (Snapshot, SourceState, UsageWindow, ActivityDay, …)
│       │   │   ├── Providers/        (UsageProvider, LimitsSource, ActivitySource, ProviderDescriptor, ProviderRegistry, ToolLocator, ToolExecutable)
│       │   │   ├── Activity/         (IncrementalJSONLReader, HistoryStore)
│       │   │   ├── Scheduling/       (Schedule, RefreshCoordinator)
│       │   │   ├── Notifications/NotificationPlanner.swift
│       │   │   ├── Persistence/
│       │   │   ├── Support/          (protocols + Live/ implementations)
│       │   │   └── Resources/Localizable.xcstrings  (the core's texts: reset text, notification titles; ADR-031)
│       │   ├── ContribusageClaudeCode/
│       │   │   ├── ClaudeCodeProvider.swift   (descriptor, detection and the probe as its LimitsSource: locate cache, error mapping)
│       │   │   ├── Limits/           (UsageParser with window classification, StatusLineBridgeReader)
│       │   │   └── Activity/         (TranscriptLine, TranscriptAggregator, TranscriptRoots)
│       │   ├── ContribusageCodex/   (provider, limits check, local rollout reader, limits and activity)
│       │   └── ContribusageGitHub/
│       │       └── (GitHubClient, GitHubService; statistics in `ContributionStats`)
│       └── Tests/
│           ├── ContribusageTestSupport/   (fakes, FakeProvider, ProviderConformance)
│           ├── ContribusageCoreTests/
│           ├── ContribusageClaudeCodeTests/
│           │   └── Fixtures/ (usage/, jsonl/)
│           ├── ContribusageCodexTests/
│           │   └── Fixtures/ (0.179.0/)
│           └── ContribusageGitHubTests/
│               └── Fixtures/ (github/)
└── scripts/
    └── contribusage-statusline.sh  ← Appendix D
```

### 15.3 Creating the Xcode project

1. Xcode → New Project → macOS → App. Interface SwiftUI, language Swift, product name `Contribusage` (the type becomes `ContribusageApp`), bundle id `dev.<yourname>.contribusage`.
2. Build settings of the app target:
   - `PRODUCT_NAME = contribusage` (bundle `contribusage.app`), `INFOPLIST_KEY_CFBundleDisplayName = contribusage`.
   - `MACOSX_DEPLOYMENT_TARGET = 14.0`.
   - **`ARCHS = arm64`** for all configurations (do not use "Standard Architectures", which adds x86_64 in Release). `ONLY_ACTIVE_ARCH = YES` in Debug.
   - Swift 6 language mode; treat warnings as errors in all configurations (NFR-11).
   - `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`: the app target holds views and wiring only.
3. Signing & Capabilities: remove **App Sandbox**; keep **Hardened Runtime**; signing "Sign to Run Locally" (no Developer ID, ADR-006).
4. Info.plist: generated from build settings (`GENERATE_INFOPLIST_FILE`); `INFOPLIST_KEY_LSUIElement = YES` makes the app an agent without a Dock icon. `App/` is a synchronised folder, so files added there join the target without editing the project file.
5. Create the local package at `Packages/ContribusageKit` (File → New → Package), add it to the project (File → Add Package Dependencies → Add Local…), link `ContribusageCore`, `ContribusageClaudeCode`, `ContribusageCodex` and `ContribusageGitHub` to the app target.
6. Verify after the first Release build: `lipo -archs .build/xcode/Build/Products/Release/contribusage.app/Contents/MacOS/contribusage` prints `arm64` (NFR-16).

### 15.4 `Package.swift`

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "ContribusageKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ContribusageCore", targets: ["ContribusageCore"]),
        .library(name: "ContribusageClaudeCode", targets: ["ContribusageClaudeCode"]),
        .library(name: "ContribusageCodex", targets: ["ContribusageCodex"]),
        .library(name: "ContribusageGitHub", targets: ["ContribusageGitHub"]),
    ],
    targets: [
        // Provider neutral core. Must never depend on a provider or on GitHub (NFR-17).
        .target(name: "ContribusageCore"),

        // Providers. Each depends only on the core.
        .target(name: "ContribusageClaudeCode", dependencies: ["ContribusageCore"]),

        .target(name: "ContribusageCodex", dependencies: ["ContribusageCore"], resources: [.process("Resources")]),

        // GitHub contributions.
        .target(name: "ContribusageGitHub", dependencies: ["ContribusageCore"]),

        // Shared fakes, FakeProvider and the provider conformance suite (not shipped).
        .target(
            name: "ContribusageTestSupport",
            dependencies: ["ContribusageCore"],
            path: "Tests/ContribusageTestSupport"
        ),

        // Test targets gain `resources: [.copy("Fixtures")]` with their first fixture (16.2).
        .testTarget(
            name: "ContribusageCoreTests",
            dependencies: ["ContribusageCore", "ContribusageTestSupport"]
        ),
        .testTarget(
            name: "ContribusageClaudeCodeTests",
            dependencies: ["ContribusageClaudeCode", "ContribusageTestSupport"]
        ),
        .testTarget(
            name: "ContribusageCodexTests",
            dependencies: ["ContribusageCodex", "ContribusageTestSupport"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "ContribusageGitHubTests",
            dependencies: ["ContribusageGitHub", "ContribusageTestSupport"]
        ),
    ]
)
```

Adding a provider later means adding one `.target` and one `.testTarget` following the Claude Code pattern, and one line in `App/ProviderRegistration.swift`.

### 15.5 App entry point (sketch)

```swift
import SwiftUI
import ContribusageCore
import ContribusageClaudeCode
import ContribusageGitHub

@main
struct ContribusageApp: App {
    @State private var appState = AppState.live(providers: ProviderRegistration.all())

    var body: some Scene {
        MenuBarExtra {
            PopoverView()
                .environment(appState)
                .frame(width: 360)
        } label: {
            MenuBarLabel(state: appState)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(appState)
        }
    }
}
```

```swift
// App/ProviderRegistration.swift
import ContribusageCore
import ContribusageClaudeCode

enum ProviderRegistration {
    static func all() -> [any UsageProvider] {
        var providers: [any UsageProvider] = [ClaudeCodeProvider.live()]
        #if CONTRIBUSAGE_FAKE_PROVIDER
        providers.append(DebugFakeProvider())   // debug only, US-11
        #endif
        return providers
    }
}
```

`DebugFakeProvider` lives in `App/DebugFakeProvider.swift`, wrapped in `#if CONTRIBUSAGE_FAKE_PROVIDER`, since `ContribusageTestSupport` never links into the app. No configuration sets the flag; build with it by adding it to the conditions: `xcodebuild … -configuration Debug build 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG CONTRIBUSAGE_FAKE_PROVIDER'` (ADR-036).

### 15.6 Everyday commands

```bash
# All package tests (fast, no Xcode UI needed)
swift test --package-path Packages/ContribusageKit -Xswiftc -warnings-as-errors

# Only the Claude Code provider tests
swift test --package-path Packages/ContribusageKit -Xswiftc -warnings-as-errors --filter ContribusageClaudeCodeTests

# With coverage
swift test --package-path Packages/ContribusageKit -Xswiftc -warnings-as-errors --enable-code-coverage

# Build the app
xcodebuild -project Contribusage.xcodeproj -scheme Contribusage -configuration Debug \
  -derivedDataPath .build/xcode build

# Run the built app
open .build/xcode/Build/Products/Debug/contribusage.app

# Check the architecture of a Release build (NFR-16)
lipo -archs .build/xcode/Build/Products/Release/contribusage.app/Contents/MacOS/contribusage

# Format and lint (swift-format ships with the Swift 6 toolchain)
swift format lint --strict -r App Packages
```

### 15.7 Git conventions

- `.gitignore`: `.build/`, `DerivedData/`, `xcuserdata/`, `*.xcuserstate`, `.DS_Store`.
- Commit messages reference tasks and requirements: `T-2.4: live process runner with timeout (FR-7)`.
- Never commit tokens, real transcripts or unscrubbed tool output containing personal data.

---

## 16. Testing strategy

### 16.1 Levels

| Level | Scope | Where | Runs in CI |
|---|---|---|---|
| Unit | Parsers, classification, statistics, aggregation, scheduler, notification planner, persistence | Per target test suites with fixtures and fakes | Yes |
| Integration | Providers and services wired to fakes (`ProcessRunning`, `HTTPTransport`, `FileEvents`, `TimeSource`) | Per target test suites | Yes |
| Provider conformance | Shared suite run against every provider and `FakeProvider` | `ContribusageTestSupport`, invoked from each provider's tests | Yes |
| Process | `LiveProcessRunner` against `/bin/echo`, `/bin/sleep`, `/usr/bin/false` | `ContribusageCoreTests` | Yes |
| Architecture | `lipo -archs` of the Release build prints `arm64`; core imports no other target | `lipo` step in CI; `ArchitectureTests` in `ContribusageCoreTests` scans the sources | Yes |
| Live smoke | Real `claude` probe, real GitHub call | Only when `CONTRIBUSAGE_LIVE_TESTS=1` (token from env var `CONTRIBUSAGE_GITHUB_TOKEN`) | No |
| UI | SwiftUI previews for every section state, with one and with two providers; manual matrix below | App target | No |

Use the Swift Testing framework (`import Testing`, `@Test`, `#expect`) for new tests.

### 16.2 Fixtures

| Fixture | Target | Origin | Purpose |
|---|---|---|---|
| `0.179.0/plus.jsonl` | Codex | Verified Plus shape, synthetic values | Both windows |
| `0.179.0/weekly-only.jsonl`, `0.179.0/missing-plan.jsonl` | Codex | Synthetic variants | Replacement and absence of plan |
| `0.179.0/activity.jsonl` | Codex | Verified fields, synthetic sequence | Missing limits, turn, model, cumulative deltas and repeat |
| `usage/subscription-basic.txt` | Claude Code | Real (Appendix A), captured byte for byte | Baseline parsing |
| `usage/not-subscription.txt` | Claude Code | Real, from R-2 (2.1.284) | P-10 |
| `usage/logged-out.txt` | Claude Code | Real, from R-2 (2.1.284) | Error mapping; same bytes as `not-subscription.txt` |
| `jsonl/basic.jsonl` | Claude Code | Real, scrubbed (R-3) | Field decoding |
| `jsonl/duplicate-blocks.jsonl` | Claude Code | Real or synthetic | De-duplication |
| `jsonl/malformed.jsonl` | Claude Code | Synthetic | Skipped lines counter |
| `jsonl/partial-last-line.jsonl` | Claude Code | Synthetic | Incremental reading |
| `jsonl/cross-midnight.jsonl` | Claude Code | Synthetic | Local day bucketing |
| `github/calendar.json` | GitHub | Synthetic, in the shape of a real 365-day response (real counts are personal data) | Stats and heatmap |
| `github/graphql-errors.json` | GitHub | Synthetic | Error handling |

The synthetic `/usage` cases (a model specific week, an unknown label, `<1%` with a time only reset, ANSI color codes) are inline strings in `UsageParserTests`, not fixture files.

Scrubbing rule for real fixtures: replace user names, paths, prompt text and ids with neutral placeholders; keep structure and numbers.

### 16.3 Must-have test cases

- Reset times across the Berlin DST change on 2026-10-25 (CEST to CET) and across New Year.
- Unknown time zone identifier falls back to the Mac's zone.
- Window classification for all known labels and for unknown labels.
- Streak when today is 0 so far, when the whole range is active, and when the range is empty.
- De-duplication across content blocks and across files.
- Truncated file and replaced file (identity change) during incremental reading.
- Day freezing after 48 h; deleted transcript does not change frozen history.
- Scheduler: minimum intervals, backoff growth and cap, Low Power Mode doubling, offline skip, wake delay, manual refresh floor, global process single flight across two providers, disabled providers never scheduled.
- Notification planner: thresholds fire once per provider, window and reset cycle, survive restart, re-arm after reset; identical labels from two providers produce separate notifications; a reset time moving by up to 1 h (or missing) keeps the cycle and its identifier and sends nothing, one moving further re-arms; a cycle begun without a reset time takes the first one reported; a window reported without a reset time after the cycle's has passed ends the cycle; several thresholds crossed in one refresh send only the highest.
- Persistence: atomic write, schema version mismatch handling, history never discarded, provider data deletion removes only that provider's folder.
- Menu bar selection: `primary` falls back to `highest`, then `?`; `highest` across two providers.
- Popover layout: default order; a new provider appended and shown; saved keys of unknown providers kept; hidden blocks and sections left out; sections in their saved order, moving within their group only; "Nothing to show" when no visible block has a source that is on.
- Work follows use (FR-46): a hidden activity section with its heatmap layer off watches nothing; a hidden limits section keeps probing; a hidden GitHub block still fetches while its layer is on or the menu bar shows it.
- Heatmap levels: quartiles over non-zero days, a range with one active day and an all-zero range, days without data, GitHub levels passed through unchanged; layer order follows block order; the FR-49 line including "no data".

### 16.4 Provider conformance suite

`ProviderConformance` in `ContribusageTestSupport` is a reusable set of checks that every provider's test target runs against the provider wired to fakes:

- The descriptor has a valid ID (`[a-z0-9-]+`), a non-empty display name and an existing SF Symbol name.
- Declared capabilities match the sources the provider exposes (`limits` ↔ `limits != nil`, `activity` ↔ `activity != nil`).
- Every `LimitsReport` and `ActivityReport` carries the provider's own ID.
- Every window has a kind; percentages are finite and not negative.
- For polled sources, `fetch()` honours cancellation within 2 s (fake process runner that never finishes). Test a push-only source through `pushedUpdates()` without polling fixtures.
- Failures surface as `SourceError`, never as crashes or untyped errors.
- Cancelling the consumer of `reports()` releases all file watching (fake `FileEvents` reports zero active streams).
- The provider performs no HTTP (it receives no `HTTPTransport`; holds by construction) and reads no path outside its declared roots: every listing and read goes through `FileReading`, whose fake passes through to the disk and records each URL; up to the first activity or local push-only limits report, at least one URL must be recorded and every recorded URL, symlinks resolved, must lie inside the roots the test wiring declares (the roots in the provider’s §8 contract plus its own storage folder). Not covered: child processes, writes, and polled limits reads such as the locator's look at the located executable (FR-36) ([ADR-025](llm-wiki/decisions/0025-read-roots-check-with-t-4-7.md)).

`FakeProvider` intentionally differs from Claude Code: only one window of kind `weekly`, limits delivered only via `pushedUpdates()`, token categories `input` and `output` only.

### 16.5 Manual test matrix

| Scenario | Expected |
|---|---|
| Sleep 1 h, wake | Refresh after about 10 s; ages correct |
| Wi-Fi off | "Offline" badges; transcripts still update |
| `claude` renamed or uninstalled | Limits show "not found"; others unaffected |
| Claude Code provider disabled | Group hidden; no `claude` processes (check Activity Monitor); menu bar falls back |
| Debug build with `CONTRIBUSAGE_FAKE_PROVIDER` | Two provider groups render correctly; notifications name the right provider; the heatmap shows three layers in both styles |
| Popover tab: reorder, hide every block, switch GitHub off | Popover follows at once; "Nothing to show"; menu bar and notifications keep working while their sections are hidden |
| Fresh macOS user without `~/.claude` | Popover sections explain ("Claude Code not found" with "Locate…", "No Claude Code sessions found on this Mac"); no crash |
| Invalid GitHub token | GitHub section error with "Change token…", which opens Settings |
| Dark mode, increased contrast, Reduce Motion | Readable, no animations beyond system defaults |
| VoiceOver through popover | All values announced meaningfully |
| Time zone changed in System Settings | Reset times and day buckets update |
| Low Power Mode | Intervals doubled (check log) |
| Crowded menu bar / notch (MacBook Air and Pro) | Label stays narrow and stable |

### 16.6 When Claude Code updates

1. `claude --version` and note it.
2. `cd ~/Library/Application\ Support/contribusage/providers/claude-code/probe && claude -p "/usage" --no-session-persistence > /tmp/usage.txt`
3. Scrub, save as `usage/subscription-<version>.txt`, add a test case, run the suite.
4. If parsing broke: fix the parser, never loosen tests to pass.

Every future provider documents an equivalent update procedure in its provider section.

---

## 17. Implementation plan and tasks

Milestones: **M1** Claude Code limits live in the popover. **M2** GitHub contributions. **M3** Claude Code activity. **M4** v1.0 (menu bar label, polish, notifications, settings). **M5** optional extras and release.

Each task lists its requirements, dependencies and acceptance. A task is done when its acceptance holds and the [Definition of Done](#177-definition-of-done) is met.

### 17.0 Phase 0: Research (do first, each updates the spec)

- [x] **R-1 Probe cost.** Note current session %; run 20 probes 30 s apart; compare. Also run `claude -p "/usage" --output-format json --no-session-persistence` and inspect cost and token fields. *Outcome:* default and minimum probe interval confirmed or changed (NFR-5, 8.1.4), ADR entry. Done 2026-10-04 in T-5.21: no quota cost, about 1.7 s CPU per probe; default 5 min, minimum 1 min (ADR-039, `llm-wiki/research/r-1-probe-cost.md`).
- [x] **R-2 Output variants.** Capture exit code, stdout and stderr for: subscription (done), logged out (try an empty config: `CLAUDE_CONFIG_DIR=$(mktemp -d) claude -p "/usage"`, so your real login stays untouched; if it still finds your login, capture this variant on a second macOS user account instead), API key billing (same, plus a dummy `ANTHROPIC_API_KEY`). *Outcome:* fixtures, exact texts for P-10 and section 13. Answered 2026-09-29: `llm-wiki/research/r-2-usage-output-variants.md`.
- [x] **R-3 Transcripts.** Inspect real files (`ls ~/.claude/projects`, `head -n 5 file.jsonl | jq .`). Confirm roots, field paths, duplicate lines per response, subagent file layout, placeholder models, default `cleanupPeriodDays`. Compare a quick prototype's daily totals with `npx ccusage daily --json`. *Outcome:* section 8.3 confirmed or corrected, fixtures. The ccusage comparison was done 2026-10-02 against the built activity source (8.3.6). Closed 2026-10-04: roots, field paths and de-duplication confirmed by T-4.1 to T-4.7, daily totals within 1 % of ccusage, `<synthetic>` lines carry zero usage and are skipped, `cleanupPeriodDays` defaults to 30 days; 8.3 updated.
- [ ] **R-4 GitHub details.** Which token type and permissions include private contributions; meaning of `restrictedContributionsCount`; which time zone defines "today" (compare API with the profile page around midnight). *Outcome:* 8.4.2 and 8.4.4 finalized.
- [ ] **R-5 Probe performance.** `time` a probe in the probe folder; watch Activity Monitor for child processes (user level MCP servers may start even in an empty folder). Check that the resolved `claude` runs natively (`file "$(command -v claude)"`, Activity Monitor "Kind" column shows "Apple"). Evaluate adding `--strict-mcp-config --mcp-config '{"mcpServers":{}}'` to skip MCP startup, adopt only if the output is unchanged. *Outcome:* final argument list in 8.1.1.
- [x] **R-6 Plan source.** For Claude Code: `/usage` says only that a subscription is used, not which. Check whether `claude auth status` (an official CLI command) names the plan, in which format, and what personal data it prints that must not be stored or logged; the credential file's fields stay off limits (section 2). Running it from the app extends 8.1.1 and FR-6's argument list, so the outcome is a spec change. For later providers the same question is part of their provider gate (2.4). *Outcome:* FR-50's Claude Code source, or an ADR that it has none. After v1. **Answered:** `claude auth status` names it as `subscriptionType` (8.1.6).

### 17.1 Phase 1: Foundation

- [x] **T-1.1** Create the Xcode project per 15.3, arm64 only. *(FR-30, NFR-16)* Accept: app launches, menu bar icon visible, no Dock icon, Quit works, `lipo -archs` prints `arm64`.
- [x] **T-1.2** Create `ContribusageKit` with the targets from 15.4, link them. *(ADR-004, ADR-010)* Accept: `swift test --package-path Packages/ContribusageKit` passes with one placeholder test per test target.
- [x] **T-1.3** Add `SPEC.md`, `AGENTS.md` (with `CLAUDE.md` importing it), `.gitignore`, `.swift-format`. Accept: lint command runs clean.
- [x] **T-1.4** Support protocols with live implementations and fakes: `TimeSource`, `ProcessRunning`, `HTTPTransport`, `SecretStore`, `FileEvents`, `AppPaths` (a struct, ADR-015). The live `ProcessRunning`, `SecretStore` and `FileEvents` are T-2.4, T-3.1 and T-4.5. *(10.6)* Accept: fakes used in at least one test each.
- [x] **T-1.5** Persistence: versioned atomic JSON store, Application Support folder with `0700`, per provider folders. *(10.7)* Accept: tests for round trip, atomicity, version mismatch, provider folder deletion.
- [x] **T-1.6** Provider framework: `UsageProvider`, `LimitsSource`, `ActivitySource`, `ProviderDescriptor`, `ProviderRegistry`, `FakeProvider`, `ProviderConformance`. *(FR-1 to FR-5, US-11, 16.4)* Accept: `FakeProvider` passes the conformance suite; registry tests for order, enablement and availability caching.
- [x] **T-1.7** Popover shell with mock `AppState`: provider groups, GitHub, footer, all states from 11.3 as SwiftUI previews, with one and with two providers. *(FR-4, FR-31)* Accept: every state renders in previews in light and dark mode.

### 17.2 Phase 2: Claude Code limits (M1)

- [x] **T-2.1** `UsageParser` in `ContribusageClaudeCode/Limits/` returning classified `UsageWindow`s (8.1.4), Swift Testing tests, fixtures loaded via `Bundle.module`. The earlier app-side `UsageParser.swift` never reached this repository, so the parser was written from the rules. *(FR-8, P-1 to P-9, 8.1.4)* Accept: tests cover P-1 to P-9, classification, Appendix A and the reset cases in 16.3.
- [x] **T-2.2** Extend the parser to `LimitsReport`: `billingNote`, `insights`, `rawOutput`; add fixtures from R-2 and 16.2. *(FR-5, FR-8, P-10, P-11)* Depends: R-2.
- [x] **T-2.3** `ClaudeLocator` implementing FR-6 against `ProcessRunning`, including executable type detection for diagnostics. Stateless: it also returns PATH from the login shell (8.1.1), and the cache belongs to T-2.5. *(FR-6, FR-36)* Accept: tests for override, login shell result, fallback list, invalid candidates.
- [x] **T-2.4** `LiveProcessRunner` in the core: reads stdout and stderr concurrently (no pipe deadlock), timeout with SIGTERM then SIGKILL, terminates on task cancellation, stdin `/dev/null`, global single flight (a FIFO queue shared by every instance; timeout throws `SourceError.timedOut`, cancellation `CancellationError`). FR-7's "concurrent requests await the running probe" is the provider's join (T-2.5), not this queue. *(FR-7, NFR-18)* Accept: process tests from 16.1.
- [x] **T-2.5** `ClaudeCodeProvider` with descriptor, detection and its `LimitsSource`: locate (caching path, version and environment, re-resolving when the path stops working, FR-6), probe (single flight), parse, classify, map errors (section 13). Capabilities are `limits` and `insights` until T-4 adds the `ActivitySource`; P-10 surfaces as `SourceError.unsupportedPlan` (ADR-017). A launch failure re-resolves once, then maps to `toolNotFound`. *(FR-3, FR-6 to FR-11)* Depends: T-1.6, T-2.2 to T-2.4. Accept: conformance suite passes.
- [x] **T-2.6** `Schedule` pure function and `RefreshCoordinator` for polled limits sources: intervals from `SchedulePolicy`, backoff, wake, offline, Low Power Mode, manual floor, persistence of snapshots. The coordinator takes conditions through `update(_:)`; the app feeds them and registers providers in T-2.7, which also adds the popover-open and reset-reached triggers (ADR-018). *(FR-10, section 12, NFR-5, NFR-14, NFR-18)* Accept: scheduler tests from 16.3.
- [x] **T-2.7** Limits section UI with bars, countdowns, all states, accessibility labels. Wires `ClaudeCodeProvider` and `RefreshCoordinator` into `AppState`: conditions from wake and sleep notifications, `NWPathMonitor` and Low Power Mode; the section 12 triggers "popover opened" and "a window's reset time reached" (FR-11), both through `Schedule.nextRun`'s `triggers` (section 12 rule 8, ADR-019). *(US-1, US-2, FR-11, 11.2 to 11.7)*
- [x] **M1 check:** US-1 (its popover criteria; the menu bar ones come with T-5.10) and US-2 acceptance criteria hold on your Mac for 24 h; NFR-1 and NFR-2 measured. Done 2026-09-29: US-1 and US-2 checked by hand over a day without sleep; Release build sampled with `ps` and `footprint`: minutes without a refresh or an open popover cost at most 0.01 s CPU (under 0.02 %, NFR-1), memory footprint 15 to 25 MB (NFR-2).

### 17.3 Phase 3: GitHub (M2)

- [x] **T-3.1** `KeychainSecretStore`. *(FR-16)* Accept: live test behind `CONTRIBUSAGE_LIVE_TESTS`, unit tests with fake.
- [x] **T-3.2** GitHub tab in Settings: secure field, validate, remove, "Connected as @login". *(FR-17, 11.6)*
- [x] **T-3.3** `GitHubClient`: GraphQL request, decoding, rate limit headers, error mapping. `contributions(token:from:to:)` returns a `ContributionCalendar` (10.5), which `GitHubReport` carries next to the stats; the caller computes `from` and `to` (T-3.6). *(FR-18, 8.4.3)* Accept: fixture tests incl. errors and 401.
- [x] **T-3.4** Contribution statistics: `ContributionStats(days:now:calendar:)`, pure; the R-4 time zone is the caller's `calendar` (ADR-021). *(FR-19, 8.4.4)* Accept: streak and week tests.
- [x] **T-3.5** Heatmap view with hover details (11.2). Palette, keyboard and VoiceOver moved to T-5.11. *(FR-20)*
- [x] **T-3.6** Wire GitHub into `RefreshCoordinator` as a job the app supplies (ADR-018, ADR-022); the app passes `Calendar.current` until R-4 names GitHub's zone. *(section 12)* Accept: coordinator tests for restore, token missing, 401, token change and rate limit.
- [x] **M2 check:** US-4 acceptance holds. Done 2026-09-30: US-4 checked by hand in the running app with a live token.

### 17.4 Phase 4: Claude Code activity (M3)

- [x] **T-4.1** `TranscriptLine` lenient decoder. *(FR-23, 8.3.2)* Depends: R-3 (field paths checked against real files; the ccusage comparison stays in T-4.7).
- [x] **T-4.2** `TranscriptAggregator`: de-duplication, day buckets, per model totals. *(FR-24, FR-25, 8.3.3)*
- [x] **T-4.3** Generic `IncrementalJSONLReader` in the core plus Claude Code root discovery: incremental reading, identity and truncation handling, probe folder exclusion. *(FR-22, FR-26, FR-28, 8.3.5)*
- [x] **T-4.4** Generic `HistoryStore` in the core: freezing after 48 h, 365 day retention, never discarded, keyed by provider. *(FR-29, 8.3.4)*
- [x] **T-4.5** Live `FileEvents` with FSEvents (file level events, 5 s latency). *(FR-27)*
- [x] **T-4.6** Claude Code `ActivitySource` and Activity section UI: today row, 7 day chart, states, hidden token categories. *(US-5, 10.4)* Accept: conformance suite passes with activity.
- [x] **T-4.7** Validation against `ccusage` and performance test with generated 500 MB fixture set (on an M3 against half the budget, ADR-026); persist the live index only if the launch scan misses NFR-7 (ADR-024), and keep it within NFR-2; the file system seam and the conformance check that a provider reads only its declared roots (16.4, ADR-025). *(8.3.4, 8.3.6, NFR-2, NFR-7, 16.4)*
- [x] **M3 check:** US-5 acceptance holds. Done 2026-10-02: US-5 checked by hand in the running app.

### 17.5 Phase 5: v1.0 (M4)

- [x] **T-5.1** `NotificationPlanner` plus delivery with `UNUserNotificationCenter`, planned in the coordinator (ADR-027). *(FR-13 to FR-15, US-3)*
- [x] **T-5.2** Complete Settings window including Providers tab, enable toggles and data deletion; the controls of T-5.3, T-5.5, T-5.10 and T-6.2 come with those tasks (ADR-028). *(FR-2, FR-33, US-7, US-12)*
- [x] **T-5.3** Launch at login with `SMAppService.mainApp`. *(FR-34)*
- [ ] ~~**T-5.4** First run onboarding. *(FR-37)*~~ Dropped with FR-37 (ADR-029).
- [x] **T-5.5** Copy diagnostics in Settings, with provider lines through `UsageProvider.diagnostics()`, and copy statistics in the popover footer (ADR-030). *(FR-36, FR-42, US-10)*
- [x] **T-5.6** Wake, offline and Low Power Mode behaviour end to end. *(section 12, NFR-12)*
- [x] **T-5.7** Accessibility and localization pass. *(NFR-8 to NFR-10)* String Catalogs in the app and the core, English and German, with a CI sync check (ADR-031); provider groups scroll only when they overflow, so VoiceOver reaches them directly; the popover keeps the system's Liquid Glass, the heatmap uses system green in four steps (11.4), the footer shows icons with tooltips; heatmap keyboard and VoiceOver stay with T-5.11; VoiceOver, keyboard and appearance are checked with the 16.5 matrix.
- [x] **T-5.8** Performance and energy verification on an M1. *(NFR-1 to NFR-4, NFR-14)* Done 2026-10-03 on an M3 as the stand-in (ADR-026): Release build with the popover closed and no transcript writes, 0.07 % CPU over 7.7 min; with a Claude Code session writing transcripts, 0.2 %; footprint 43 to 47 MB; 3 idle wakeups per minute; NFR-3, NFR-4 and NFR-14 checked in code. Method and results in `llm-wiki/research/t-5-8-performance-energy.md`.
- [ ] ~~**T-5.9** Debug build with `CONTRIBUSAGE_FAKE_PROVIDER` verified end to end.~~ Moved to T-5.12.
- [x] **T-5.10** Menu bar label with display modes, stale and unknown rendering, stable width, fallback rules; reuses `UsageWindow.percentText(at:)`. Moved from Phase 2 (formerly T-2.8). *(FR-12, US-1, 11.1)* Depends: T-3.6 for the GitHub modes, T-5.13 and T-5.14 for offering only the modes of sources that are on; adds the display mode and menu bar provider settings to Settings' General tab (ADR-028). Done 2026-10-03: `MenuBarMode` and `MenuBarLabel` in the core, the label and the General tab's Menu bar section in the app.
- [x] **T-5.11** Heatmap keyboard navigation and VoiceOver on the shared heatmap, in both styles, reading the FR-49 line; the palette (11.4, light and dark) came with T-5.7. Moved from Phase 3 (split from T-3.5). *(FR-20, FR-49, NFR-8)* Depends: T-5.16. The grids take focus as one control: arrow keys move a day or a week (`HeatmapLayer.step`), the reached day is outlined and its line shows below the grid; every day is a VoiceOver element read as its line, Stacked exposes only its first grid.
- [x] **T-5.12** Debug build with `CONTRIBUSAGE_FAKE_PROVIDER` verified end to end. Moved from T-5.9: the popover layout and shared heatmap (T-5.13 to T-5.16) change what US-11 checks, so this check runs after them. *(US-11)* Done 2026-10-04: the coordinator consumes pushed limits (§12 rule 9), `DebugFakeProvider` in the app under the flag (ADR-036); checked by hand.
- [x] **T-5.13** Popover layout in the core: blocks, order, visibility, heatmap membership and style, persistence keys, and the demand rule; the coordinator and activity watching follow the demand. *(FR-44 to FR-47, 10.8, US-13)* Accept: the 16.3 cases for layout and work follows use.
- [x] **T-5.14** GitHub on/off switch that keeps the token; the GitHub job is not scheduled while off. *(FR-43, US-12)* Depends: T-5.13.
- [x] **T-5.15** Settings' Popover tab, the popover drawing its blocks in the configured order, the "Nothing to show" state, and copy statistics following the layout. *(FR-42, FR-44, FR-47, 11.6, US-13)* Depends: T-5.13, T-5.14.
- [x] **T-5.16** Shared heatmap block: provider layers with quartile levels, `heatmapHue` in the descriptor, Combined and Stacked styles, legend and tooltip, the legend preview in the Popover tab, and the heatmap's line per layer in copy statistics; the heatmap leaves the GitHub section. *(FR-20, FR-48, FR-49, 11.4, US-14, ADR-032)* Depends: T-5.13. Accept: the 16.3 heatmap cases.
- [x] **T-5.17** Second provider evaluation (research only), moved from T-6.9: a second real shape tests the layout and the heatmap metric before v1. Run the provider gate (2.4), then either write its provider section and a new phase, or record an ADR explaining why it is not integrated. *(Q-7)* *Outcome:* no second provider for v1 (ADR-037); Codex CLI is the candidate after v1, its interfaces surveyed in the vault's research page for T-5.17.
- [x] **T-5.18** Name availability check (Q-6), split from T-6.7: a rename costs more with every string and the bundle ID. *Outcome:* 2026-10-04, the name is free in the App Stores, the domains `.com`, `.dev`, `.app`, `.io` and `.org`, GitHub, the package registries, the web, USPTO and TMview; ADR-011 stands. Method in the vault's research page for T-5.18.
- [x] **T-5.19** Menu bar styles and colors: the `prompt` mark, rings, ring, line, heatmap, shared heatmap and text, five colors, live previews in Settings; the label carries its meter, companion window and source instead of a gauge symbol. *(FR-51, FR-12, FR-46, 11.1)* Depends: T-5.10. Done 2026-10-04: `MenuBarStyle`, `MenuBarTint` and the new `MenuBarLabel` in the core, `MenuBarArt` and `MenuBarItem` in the app (ADR-035).
- [x] **T-5.20** Notification fixes: a cycle ends only when the reset time moves more than 1 h (the false "has reset" and repeated "at 80 %" after background probes), only the highest threshold crossed in one refresh, delivery 3 s apart and grouped per provider. *(FR-13, FR-15, FR-52, US-3, ADR-038)* Seam: `NotificationPlanner.plan` for the cycle and threshold rules; delivery checked by hand. Accept: the 16.3 notification planner cases.
- [x] **T-5.21** Claude Code probe every minute: `SchedulePolicy` 1 min minimum, 5 min default (changed from 1 min after R-1 measured the CPU per probe), Settings from 1 min; answer R-1 (does a probe cost plan quota) before the default ships, and re-measure NFR-1 with the 1 min probe. *(NFR-5, NFR-1, section 12, 11.6, ADR-039)* Seam: `Schedule.nextRun` with Claude Code's `limitsPolicy`. Done 2026-10-04: R-1 answered (no quota); Release build probing every minute, popover closed, 0.08 % CPU over 9 min, footprint 22 to 23 MB.
- [x] **T-5.22** Menu bar polish: `iconOnly` keeps the companion ring; the GitHub modes fill the glyph with today's level and the inner ring with the week's active days, never red; the value is padded in front to two digits so no space trails it; rings and ring drawn at 15 and 16 pt. *(FR-12, FR-51, 11.1, ADR-035)* Seam: `MenuBarLabel` and `ContributionStats.menuBarMeters`; the drawing checked in rendered light and dark sheets. Done 2026-10-04.
- [x] **T-5.23** App icon and README, split from T-6.7: the icon is the app's mark in Liquid Glass, a prompt `›`, a cursor line that fills like a meter and the agent's spark (§2.3: no vendor logo), as an Icon Composer document `App/AppIcon.icon` with light, dark, clear and tinted renditions and Xcode's flat fallback for macOS 14 and 15 (ADR-040); Claude Code's SF Symbol is `sparkle`, the icon's spark, in place of `terminal`; the README with header, logo, badges and screenshots from the real views with mock data. *(§2.3, Q-6)* Check: the app builds with `AppIcon.icns` and `Assets.car`, and the icon was rendered in every rendition with Icon Composer's `ictool`. Done 2026-10-04. Since 2026-12-19 the icon is the menu bar mark in graphite and orange, without the spark (ADR-040).

- [x] **T-5.24** About tab in Settings: the app icon, version and build, the copyright from `NSHumanReadableCopyright`, links to the source, the MIT license and the acknowledgements. *(11.6)* Check: the app builds, its Info.plist carries the copyright, and the String Catalog sync of NFR-10 finds every new string translated. Done 2026-10-04.

Order: T-5.13, T-5.14, T-5.15, T-5.16, then T-5.10, T-5.11, T-5.12; T-5.17 and T-5.18 any time before the M4 check; T-5.20, T-5.21, T-5.22, T-5.23 and T-5.24 before the M4 check.
- [x] **M4 check:** manual matrix 16.5 passes. Done 2026-10-04: every row checked by hand in the Release build and the Debug build with `CONTRIBUSAGE_FAKE_PROVIDER`; the Rosetta row was dropped from 13 and 16.5 instead of built (ADR-009).

### 17.6 Phase 6: Optional and release (M5)

- [x] **T-6.1** Insights area: structured parse and period picker, done before Phase 4 (ADR-023). *(FR-38, US-8)*
- [ ] **T-6.2** Status line bridge reader and merge, plus manual setup instructions in Settings. *(FR-39, 8.2)*
- [ ] **T-6.3** Guided bridge installer with backup, diff and uninstall. *(FR-39)*
- [ ] **T-6.4** API-equivalent value estimate for the last 7 days: tokens per category and money per model from a price table. *(FR-40)* Seam: a pure estimate over `ActivityDay`s and a price table in the core.
- [ ] **T-6.5** Import token from `gh`. *(FR-21)*
- [ ] **T-6.6** Custom Claude config directory. *(FR-41)*
- [ ] **T-6.7** Distribution: Developer ID signing, notarization (`xcrun notarytool`), arm64 only DMG. The DMG came 2026-10-04: CI's `release` job attaches it, ad-hoc signed, to every release, and the README tells users to clear the quarantine flag once. Signing and notarization are deferred to a later stage, for example once the project draws enough users (ADR-006). The name check moved to T-5.18, the icon to T-5.23; CI checks `LSMinimumSystemVersion` 14.0.
- [x] **T-6.8** CI: `swift test` and the architecture checks on an Apple Silicon macOS runner for every push. Done in Phase 1 (`.github/workflows/ci.yml`, ADR-014). Since 2026-10-04 its `release` job turns a version bump on `main` into the GitHub release `v<MARKETING_VERSION>` once the other jobs pass: tag, generated notes and the ad-hoc signed arm64 DMG with a build provenance attestation (`gh attestation verify`, `SECURITY.md`) (ADR-006).
- [ ] ~~**T-6.9** Second provider evaluation (research only).~~ Moved to T-5.17.
- [x] **T-6.10** Plan display: the plan in the group header, copy statistics and diagnostics. *(FR-50, US-15)* Depends: R-6. After v1; becomes relevant with a second provider whose data differs by plan (T-5.17).

### 17.7 Definition of Done

- Tests written first and passing; new logic lives in `ContribusageKit`, in the correct target.
- Zero warnings in Swift 6 language mode.
- The core still imports no provider and no GitHub code.
- Every new UI state has a preview; VoiceOver labels present.
- No main actor blocking; no new timers while the popover is closed unless the spec allows it.
- Spec updated if anything differed; task box ticked; an ADR added to the decision log when a choice was made; vault updated per `AGENTS.md`.

### 17.8 Phase 7: Codex provider (post-v1)

Tracking issue [#55](https://github.com/kuehn-lars/contribusage/issues/55).

- [x] **T-7.1** Close the provider gate for the initial supported shapes, review the local metadata decision, record supported versions and check in scrubbed fixtures for R-7 and R-8. Use Plus as the initial plan baseline. Document any capability or plan shape without enough evidence. Commit the gate before implementation. *(§2.4, §8.5, §16.2)*
- [x] **T-7.2** Build the limits and activity sources behind one provider target. Test both through the provider with controlled files, clock and file events. Cover cumulative deltas, reloads, missing data and watcher lifetime. Extend provider conformance to validate the push-only path without polling fixtures and to assert declared roots for both consumers. *(§8.5, FR-3, FR-25, NFR-17)* Depends: T-7.1.
- [x] **T-7.3** Register Codex and wire observation time, window expiry and optional plan through the existing coordinator and UI. Cover provider disablement, the menu bar, popover, heatmap, notifications, copy statistics and diagnostics. Verify cache compatibility, localization, VoiceOver and the extra provider's resource budget. *(FR-2, FR-12 to FR-15, FR-36, FR-42, FR-48, FR-50, NFR-2, NFR-7)* Depends: T-7.2.

Limits checks, tracking issue [#62](https://github.com/kuehn-lars/contribusage/issues/62):

- [x] **T-7.4** Move the locator and its cache to the core for both providers; let a process request carry input and end at its reply. *(FR-6, FR-7, §8.5.2)* Accept: the locator tests pass for both names, and a live test shows a tool that answers only while its input is open.
- [x] **T-7.5** The Codex limits check, the home from the login shell, and the newest reading winning in the coordinator. *(§8.5.4, §8.5.5, §8.5.7, section 12, ADR-043)* Depends: T-7.4. Accept: every row of the §8.5.7 table is tested through the provider, and the account ID appears in no report, error or diagnostics line.
- [x] **T-7.6** Codex's rows in Settings, shared with Claude Code; README. *(11.6, NFR-8 to NFR-10)* Depends: T-7.5.

Menu bar with two providers:

- [x] **T-7.7** `eachProvider` shows every provider side by side with its logo, the logo marks every provider label once two are on, the palette (`brand`, `system` or `monochrome`) colors each source in the label, the popover's bars and the heatmap, and the logo style (`color`, `monochrome`, `symbols`, `hidden`) is a setting of its own. Added the same day: `allInOne`, one menu bar item per provider (`menuBarItems`), and the `logo` style. *(FR-12, FR-51, 7.7, 11.1, 11.4, ADR-044)* Seam: `MenuBarLabel` (`others`, `parts`, `badge`); the drawing checked in a rendered light and dark sheet. Done 2026-12-20.

---

## 18. Decision log

Decisions are recorded as ADR pages in [`llm-wiki/decisions/`](llm-wiki/decisions/), one file per decision with its context, the options considered and the consequences. `ADR-NNN` in this spec is the file `llm-wiki/decisions/0NNN-<slug>.md`; new decisions take the next free number there. ADR-001 to ADR-011 were first recorded in this section and moved there unchanged in substance ([ADR-013](llm-wiki/decisions/0013-spec-standalone-contract.md)).

---

## 19. Open questions and risks

### 19.1 Open questions

| ID | Question | Blocks | Status |
|---|---|---|---|
| R-1 | Does a `/usage` probe consume plan quota? | Final NFR-5 values; the default interval (T-5.21) | Answered: no; default 5 min, minimum 1 min |
| R-2 | Exact Claude Code outputs for logged out and API key billing | T-2.2, section 13 | Answered |
| R-3 | Transcript format details and retention default | Phase 4 | Answered (8.3) |
| R-4 | GitHub private contributions and day boundaries | 8.4.2; the calendar passed in T-3.6 | Open |
| R-5 | Probe duration, child processes, MCP skipping, native execution | 8.1.1 | Open |
| Q-6 | Availability of the name "contribusage" and final icon | T-5.18 (name), T-5.23 (icon) | Answered: the name is free (T-5.18); the icon is done (T-5.23, ADR-040) |
| Q-7 | Which AI coding tool becomes the second provider | T-5.17 | Answered: none for v1; Codex CLI after v1 (ADR-037) |
| R-6 | Which official interface reports a tool's plan; for Claude Code, whether `claude auth status` names it and what else it prints | T-6.10 | Answered: `subscriptionType` in its JSON (8.1.6) |
| Q-8 | Could Claude Code's `stats-cache.json` (behind `/stats`) fill heatmap days that Claude Code already deleted from its transcripts? It is undocumented, versioned and updated with a lag; not used (ADR-032) | Nothing | Open |
| R-7 | Which Pro and other plan variants produce usable local observations? Compare fresh CLI rollouts with `/status` or the official read-only RPC, including weekly-only, missing-plan, logged-out and API billing cases. | Claims of support for additional plan variants | Plus matched App Server (0.179.0). Pro and other variants open |
| R-8 | Which rollouts and lifecycle fields enable accurate daily usage? Verify complete counters, context estimates, repeats, cache writes, forks, archives, disabled persistence, custom homes, retention and incremental watcher cost. | T-7.1 activity and watch rules | 0.179.0 baseline in §8.5.6. Forks, compressed logs, nonzero cache writes and retention remain open. Performance in T-7.3 |
| R-9 | What does a Codex limits check cost the Mac and the plan? | Nothing; confirm before release | Answered: about 0.1 s CPU per check, no quota change over fifteen checks, about 0.02 % app CPU at the 5 min default (0.179.0) |

### 19.2 Risks

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| `/usage` text format changes | High | Claude Code limits unreadable until fixed | Generic parser, fixtures per version (16.6), raw output fallback, diagnostics |
| `-p "/usage"` stops working in print mode | Low | Primary Claude Code source lost | Status line bridge as fallback source (FR-39) |
| Anthropic changes its policy on automated CLI use | Low | Feature must be removed | Monitor the legal and compliance page; the app only runs the official binary as the user |
| Transcript format changes | Medium | Wrong activity numbers | Lenient decoder, ccusage comparison, skipped line counter |
| Probe is slow or heavy | Medium | Battery, CPU | R-5, conservative intervals, MCP skipping, Low Power Mode |
| `claude` path changes after updates | Medium | Probe fails | Re-resolution in FR-6 |
| Provider abstraction shaped too closely to Claude Code | Medium | Second provider needs core changes | `FakeProvider` with a deliberately different shape, conformance suite, `providerSpecific` error escape hatch |
| A future tool offers no compliant interface | Medium | That tool cannot be integrated (or only partly) | Provider gate (2.4); partial capabilities are acceptable, non compliant ones are not built |
| Users on Intel Macs ask for support | Low | Support requests | Documented non-goal (ADR-009); the README states "Apple Silicon only" |

---

## 20. Known macOS and Apple Silicon pitfalls

- **GUI apps do not inherit your shell environment.** `PATH`, `CLAUDE_CONFIG_DIR` and friends are missing when launched from Finder. Resolve once through the login shell (FR-6, FR-22).
- **Homebrew lives in `/opt/homebrew` on Apple Silicon**, which is not on the default GUI `PATH`. Never assume `/usr/local/bin` is the Homebrew prefix.
- **x86_64 tools need Rosetta.** A tool installed through an x86_64 Node.js or an old Homebrew under Rosetta launches only if Rosetta is installed. The app itself never needs Rosetta; diagnostics report the executable type (FR-36). Without Rosetta such a tool fails FR-6's `--version` check and shows as not found; no Rosetta specific message (ADR-009).
- **Accidental universal builds.** "Standard Architectures" includes x86_64 in Release builds. Set `ARCHS = arm64` explicitly and check with `lipo -archs` in CI (NFR-16).
- **CI runners.** Use Apple Silicon macOS runners; performance numbers from Intel runners are meaningless for NFR-7.
- **Pipe deadlocks.** Waiting for a process to exit before reading its output deadlocks when the output fills the pipe buffer. Read stdout and stderr concurrently (T-2.4).
- **Opening Settings from an agent app** often leaves the window behind other apps. Use `@Environment(\.openSettings)` and call `NSApp.activate()`; test it explicitly.
- **`MenuBarExtra` has no official "is open" binding or programmatic dismiss.** Use `.onAppear` of the popover content for "popover opened" triggers and verify it fires on every open. If more control is needed, evaluate the open source `MenuBarExtraAccess` package.
- **Menu bar labels render as templates.** SF Symbols and text in a `MenuBarExtra` label lose their colors. A non-template `NSImage` keeps them: draw it in a drawing handler, which runs in the status item's appearance, and derive colors such as `labelColor.withAlphaComponent(_:)` inside the handler, since a derived color resolves in the appearance it is made in (ADR-035).
- **The notch hides menu bar items** when the bar is crowded (all current MacBook Air and Pro models have a notch). Keep the label short and stable in width.
- **Notifications** need a stable bundle identifier and a signed app; test from the built `.app`, not only from Xcode's run button.
- **`SMAppService.mainApp`** registers the app at its current location; move the app to `/Applications` before enabling launch at login.
- **DateFormatter** parsing must use `en_US_POSIX`, otherwise user locale settings break parsing.
- **Default MainActor isolation** in new Xcode 26 app targets: keep blocking work in `ContribusageKit` (no default isolation) and hop off the main actor explicitly.
- **FSEvents** delivers directory level events by default; request file level events and use a latency of about 5 s.
- **Efficiency cores.** Work at `.utility` or `.background` QoS is scheduled on efficiency cores on Apple Silicon. That is intended for scans; never use it for work the open popover waits on.

---

## 21. Appendices

### Appendix A: Sample `/usage` output

Captured 2026-09-27 on a subscription plan. The test fixture must be captured byte for byte with the command in 16.6; punctuation in the "Approximate…" line is simplified here, and skill and plugin names are replaced with placeholders (scrubbing rule in 16.2).

```text
You are currently using your subscription to power your Claude Code usage

Current session: 3% used · resets Sep 28 at 4:09am (Europe/Berlin)
Current week (all models): 5% used · resets Oct 4 at 6:59pm (Europe/Berlin)

What's contributing to your limits usage?
Approximate, based on local sessions on this machine; does not include other devices or claude.ai. Behaviors are independent characteristics, not a breakdown.

Last 24h · 668 requests · 8 sessions
  80% of your usage was at >150k context
  31% of your usage came from subagent-heavy sessions
  Top skills: /skill-a 76%, /skill-b 9%, /skill-c 1%
  Top plugins: plugin-a 76%

Last 7d · 3002 requests · 63 sessions
  72% of your usage was at >150k context
  13% of your usage came from sessions active for 8+ hours
  12% of your usage came from subagent-heavy sessions
  Top skills: /skill-a 29%, /skill-d 18%, /skill-b 6%, /skill-e 2%, /skill-f 1%
  Top subagents: general-purpose 1%
  Top plugins: plugin-a 29%
```

Expected parse (with `now` = 2026-09-27 20:00 UTC):

| label | kind | usedPercent | resetsAt (UTC) |
|---|---|---|---|
| Current session | session | 3 | 2026-09-28 02:09 |
| Current week (all models) | weekly | 5 | 2026-10-04 16:59 |

### Appendix B: Agent instructions

Superseded by [`AGENTS.md`](AGENTS.md) at the repository root, which carries this appendix's workflow and commands together with the llm-wiki protocol; the hard rules are the principles in section 2. `CLAUDE.md` imports it for Claude Code.

### Appendix C: GitHub GraphQL

Query:

```graphql
query Contributions($from: DateTime!, $to: DateTime!) {
  viewer {
    login
    contributionsCollection(from: $from, to: $to) {
      restrictedContributionsCount
      contributionCalendar {
        totalContributions
        weeks {
          contributionDays {
            date
            contributionCount
            contributionLevel
          }
        }
      }
    }
  }
}
```

Request body:

```json
{
  "query": "query Contributions($from: DateTime!, $to: DateTime!) { … }",
  "variables": { "from": "2025-09-29T00:00:00+02:00", "to": "2026-09-28T20:00:00+02:00" }
}
```

Sample response (shortened):

```json
{
  "data": {
    "viewer": {
      "login": "octocat",
      "contributionsCollection": {
        "restrictedContributionsCount": 0,
        "contributionCalendar": {
          "totalContributions": 1234,
          "weeks": [
            {
              "contributionDays": [
                { "date": "2026-09-20", "contributionCount": 0, "contributionLevel": "NONE" },
                { "date": "2026-09-21", "contributionCount": 7, "contributionLevel": "SECOND_QUARTILE" }
              ]
            }
          ]
        }
      }
    }
  }
}
```

Level mapping: `NONE` → 0, `FIRST_QUARTILE` → 1, `SECOND_QUARTILE` → 2, `THIRD_QUARTILE` → 3, `FOURTH_QUARTILE` → 4.

### Appendix D: Status line bridge script

`scripts/contribusage-statusline.sh`, copied to `~/.claude/contribusage-statusline.sh` and made executable (`chmod +x`). Requires `jq`.

```bash
#!/bin/bash
# contribusage status line bridge: mirrors Claude Code's rate_limits into a file contribusage watches.
# Register in ~/.claude/settings.json:
#   "statusLine": { "type": "command", "command": "~/.claude/contribusage-statusline.sh" }
input=$(cat)
out="$HOME/Library/Application Support/contribusage/providers/claude-code/statusline-limits.json"
(umask 077 && mkdir -p "$(dirname "$out")")   # the app's folders are owner-only (10.7), whoever creates them first

# Write only when rate_limits is present, so a fresh session never wipes good data
if echo "$input" | jq -e '.rate_limits' > /dev/null 2>&1; then
  echo "$input" | jq '{rate_limits, written_at: now}' > "$out.tmp" && mv "$out.tmp" "$out"
fi

# Keep an existing status line by calling it here with the same input, for example:
#   echo "$input" | ~/.claude/statusline.sh
echo "$input" | jq -r '.model.display_name'
```

### Appendix E: Illustrative transcript line

Illustrative only; verify every field in R-3. Real lines contain more fields (including message content) that the app ignores.

```json
{"type":"assistant","isSidechain":false,"sessionId":"6f1c2a7e-0000-4000-8000-000000000000","cwd":"/Users/me/code/contribusage","timestamp":"2026-09-27T12:34:56.789Z","requestId":"req_0000000000000000","message":{"id":"msg_0000000000000000","model":"claude-opus-5-5","role":"assistant","usage":{"input_tokens":12,"cache_creation_input_tokens":1834,"cache_read_input_tokens":145210,"output_tokens":421}}}
```

### Appendix F: Provider section template

Copy this into [section 8](#8-data-sources) for every new AI coding tool, after passing the provider gate (2.4).

```markdown
### 8.x <Tool name>: <capability> via <interface>

| | |
|---|---|
| **Provider ID** | `<lowercase-id>` (stable forever) |
| **Display name** | <Tool name> |
| **SF Symbol** | `<neutral symbol>`, the fallback for the logo (2.3) |
| **Capabilities** | limits / activity / insights (only those that pass the gate) |
| **Token categories** | subset of input, output, cacheWrite, cacheRead |
| **Needs network for polling** | yes / no |

#### 8.x.1 Compliance note
Summary of the vendor's terms on automation, third party tools and credentials, with links.
Which interfaces are used, and why that is ordinary use of the tool. What is deliberately not done.

#### 8.x.2 Interfaces
Official interfaces used (documented / undocumented), exact invocations or file locations,
working directory, environment, timeouts.

#### 8.x.3 Parsing and mapping
Output format, parsing rules (numbered), mapping to UsageWindow / ActivityDay,
window classification table (label → session / weekly / other).

#### 8.x.4 Schedule policy
default / minimum / maximum interval, stale after, manual floor, extra triggers.

#### 8.x.5 Error mapping
Tool specific conditions → SourceError; the app words each case (ADR-031), and a provider that needs its own wording adds a String Catalog to its target.

#### 8.x.6 Limitations and update procedure
What is not covered, how to capture new fixtures when the tool updates.

#### 8.x.7 Research items and fixtures
R-items added to section 19, fixture list added to section 16.2.
```

### Appendix G: References

- Claude Code status line: <https://code.claude.com/docs/en/statusline>
- Claude Code legal and compliance: <https://code.claude.com/docs/en/legal-and-compliance>
- Claude Code CLI reference: <https://code.claude.com/docs/en/cli-reference>
- GitHub GraphQL `ContributionsCollection`: <https://docs.github.com/en/graphql/reference/objects#contributionscollection>
- GitHub GraphQL rate limits: <https://docs.github.com/en/graphql/overview/rate-limits-and-query-limits-for-the-graphql-api>
- SwiftUI `MenuBarExtra`: <https://developer.apple.com/documentation/swiftui/menubarextra>
- `SMAppService`: <https://developer.apple.com/documentation/servicemanagement/smappservice>
- `NSBackgroundActivityScheduler`: <https://developer.apple.com/documentation/foundation/nsbackgroundactivityscheduler>
- Building a universal or single architecture macOS binary: <https://developer.apple.com/documentation/apple-silicon/building-a-universal-macos-binary>
- ccusage (validation reference): <https://github.com/ryoppippi/ccusage>

*End of specification.*