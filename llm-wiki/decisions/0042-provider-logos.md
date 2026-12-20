---
type: decision
status: accepted
updated: 2026-12-20
aliases: [ADR-042]
tags: [ui, trademarks]
---
# ADR-042: Provider logos in the app

- **Decided:** 2026-12-19 · **Spec:** SPEC §2.3 · **Supersedes:** —

## Context

With two agents in the popover, their own logos tell the groups apart faster than neutral symbols. SPEC §2.3 ruled vendor logos out everywhere.

The vendors' terms, read on 2026-12-19:

- [Anthropic](https://code.claude.com/docs/en/legal-and-compliance): no logo in a product's name, its own logo or in a way that suggests endorsement. Any other use needs written permission.
- [OpenAI](https://openai.com/brand/): no logo without permission or outside its terms, no unapproved variations or colors, and not together with a tier or plan name. The header "Codex · Plus" (FR-50) is such a combination.

## Options

| Option | For | Against |
|---|---|---|
| Neutral SF Symbols | No trademark question | Less recognizable |
| Logos next to the names | Recognizable at a glance | Both vendors ask for permission |

## Decision

The maintainer decided, knowing these terms, to show the logos in the popover, Settings, the menu bar badge and the README screenshots, only to identify the tool. Neither vendor has been asked for permission. The app's name, icon and bundle identifier stay free of them.

## Consequences

- If a vendor objects, remove its image set and redraw the README screenshots.
- `App/Resources/Logos.xcassets` holds one SVG per provider, named by provider ID. `ProviderDescriptor.icon(_:)` falls back to the SF Symbol, so deleting an image set restores the neutral symbol without a code change.
- The Claude spark keeps its color. The Codex mark is a template image that follows the text color; with logos `color` the app draws `codex-colored`, the Lobe Icons color mark (gradient #B1A7FF to #3941FF, its `>_` filled white as the original's white tile shows it, since the mark's holes would show the menu bar through, MIT, © LobeHub, notice in the SVG and the README), at the maintainer's request (2026-12-20), knowing OpenAI asks for no recolored mark. A logo with a `<id>-colored` image set gets it in the `color` style; the asset name avoids a `-color` suffix, which Xcode's generated asset symbols strip. The `system` palette draws every logo in the text color, in the menu bar too ([[decisions/0044-provider-palettes]]).
- CoreSVG cannot read SVG arc flags written without separators, so paths are written out in full.
