---
type: decision
status: accepted
updated: 2026-12-20
aliases: [ADR-044]
tags: [menu-bar, ui, design]
tracks: [App/MenuBar/MenuBarArt.swift, App/MenuBar/MenuBarItem.swift, App/Popover/SectionStateView.swift, App/Resources/Logos.xcassets, Packages/ContribusageKit/Sources/ContribusageCore/Models/MenuBarLabel.swift]
---
# ADR-044: Two providers side by side, with a palette and a logo style to pick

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
A new mode `eachProvider` draws every enabled provider's session side by side, each with its logo. Once more than one provider is on, every provider label shows its logo. A palette setting, `providerColors`, gives each source a color everywhere it appears: the label's tint, the limits bars, the 7-day chart and the heatmap. With `brand` (the default) each tool gets its own color set in `Logos.xcassets`. With `system` the colors are the heatmap hues (Codex moved from blue to purple, by the maintainer's choice; its brand color set followed, #6E4FE6 light and #A898FF dark, close to its color mark). With `monochrome` every source, GitHub included, is in the text color and no orange or red is shown, for a fully black and white app. The logos are a setting of their own, `providerLogos`: `color` (the default, as the vendors draw them; the Codex mark always follows the text color, as OpenAI asks), `monochrome`, or `symbols`, the neutral SF Symbols. Palette, logo style, menu bar style and tint combine freely, so each user picks the look they want. Also on the maintainer's request: `hidden` removes the mark entirely, the `logo` style shows only the mark, `allInOne` puts two providers into one rings glyph, and `menuBarItems = perProvider` gives each provider its own menu bar item. The chips draft was dropped: it was the loudest, and it recolored the Codex mark.

## Consequences
- A provider without an `<id>-brand` color set falls back to its `heatmapHue`, so a new provider needs no color to work.
- 70 % orange and 90 % red still override the provider color in the bars (§11.4), except in `monochrome`, where the percentage text alone carries the warning.
- In `monochrome`, Combined heatmap stripes differ only by position, not by color.
- The menu bar's `monochrome` tint also draws the logos in the text color. A monochrome logo uses its shape only as a mask, so no color shows through the translucent `labelColor`.
- The settings were first a row of pickers in the General tab, with style tiles that clipped side-by-side previews. The maintainer asked for a builder, so the menu bar got its own tab: a live preview, then Layout, value, Icon, Logos and Colors, each step offering only what applies. `MenuBarLayout` in the core maps the layout cards to `menuBarMode` and `menuBarItems`, so no new setting is saved.
- The shared icon is one glyph without logos: the prompt mark draws a code line per provider, the rings one ring per provider, and every value takes its provider's tint.
- `allInOne` and the second item stop at two providers (`ponytail:` notes): a third provider needs a third ring and a third `MenuBarExtra` scene, since scenes cannot loop over providers.
- In SwiftUI, `renderingMode(nil)` draws an asset in its original colors, so the Codex template turned black in dark mode. `icon(_:)` applies `.template` only for `monochrome` and otherwise leaves the asset's intent alone.
- `joined` draws the parts inside its own drawing handler, so each part has `cacheMode = .never` and follows a change of appearance.
- Side by side, the text style drops the names and `sharedHeatmap` draws each provider's own layer. Each part falls back within its own windows, so another provider's value never appears under a logo.
- The brand colors stay away from GitHub green and the red warning ([[decisions/0032-shared-heatmap]]). A vendor's objection removes its color set along with its logo.
