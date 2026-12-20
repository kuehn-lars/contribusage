---
type: decision
status: accepted
updated: 2026-12-20
aliases: [ADR-044]
tags: [menu-bar, ui, design]
tracks: [App/MenuBar/MenuBarArt.swift, App/MenuBar/MenuBarItem.swift, App/Popover/SectionStateView.swift, App/Resources/Logos.xcassets, Packages/ContribusageKit/Sources/ContribusageCore/Models/MenuBarLabel.swift]
---
# ADR-044: Two providers side by side, in a brand or a system palette

- **Decided:** 2026-12-20 · **Spec:** FR-12, FR-51, SPEC §7.7, §11.1, §11.4 · **Supersedes:** §11.4's accent color for normal bars; §7.7's symbol for `highest` only

## Context
With Claude Code and Codex both on, the menu bar showed one provider's value at a time, and only `highest` said whose. Every provider's popover bars and its 7-day chart used the system accent color, so the two groups looked the same, while the heatmap already used a hue for each provider. The logos from [[decisions/0042-provider-logos]] reached the menu bar only as the `highest` badge, always drawn in the text color.

## Options
| Option | For | Against |
|---|---|---|
| Keep one value, add a provider switch | No new mode | Still one provider at a time |
| `eachProvider`, one part per provider | Both values at a glance, every style reused per part | A wider label; `sharedHeatmap` would repeat its layers |
| One fixed palette | One less setting | Brand colors feel off to some users, system hues to others |
| `brand` and `system` palettes | The maintainer picked both from three rendered drafts (brand, system hues, logo chips) | One more setting |

## Decision
A new mode `eachProvider` draws every enabled provider's session side by side, each with its logo. Once more than one provider is on, every provider label shows its logo. A palette setting, `providerColors`, gives each provider a color everywhere it appears: the label's tint, the limits bars, the 7-day chart and the heatmap. With `brand` (the default) each tool gets its own color set in `Logos.xcassets` and the Claude spark keeps its color. The Codex mark always follows the text color, as OpenAI asks. With `system` the colors are the heatmap hues and every logo follows the text color. The chips draft was dropped: it was the loudest, and it recolored the Codex mark.

## Consequences
- A provider without an `<id>-brand` color set falls back to its `heatmapHue`, so a new provider needs no color to work.
- 70 % orange and 90 % red still override the provider color in the bars (§11.4).
- Side by side, the text style drops the names and `sharedHeatmap` draws each provider's own layer. Each part falls back within its own windows, so another provider's value never appears under a logo.
- The brand colors stay away from GitHub green and the red warning ([[decisions/0032-shared-heatmap]]). A vendor's objection removes its color set along with its logo.
