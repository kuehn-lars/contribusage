---
type: guide
status: active
updated: 2026-12-20
tracks: [README.md, docs/assets]
tags: [docs, design]
---
# README design

## Look
- **Color:** neutral only. Stage `#f5f5f7` in light, `#161618` in dark; ink `#1d1d1f` and `#f5f5f7`; secondary text `#6e6e73` and `#a1a1a6`. Color comes from the app's own views, the orange in the mark and one blue button (`#0071e3`). No gradients, glow, purple or badge rows.
- **Images:** one idea each, real views with mock data, no marketing text inside. Every image except the button has a light and a dark file behind `<picture>`, and alt text that gives its content.
- **Page:** name, offer, download, product, then one heading and one sentence per image. Reference material follows as plain Markdown; rarely needed detail sits in `<details>`.
- **Text:** plain and short. No forced line breaks in centered paragraphs, they wrap badly on phones.

## Files in `docs/assets/`
| File | Shows |
|---|---|
| `header*.svg` | The menu bar's prompt mark, the name and the tagline, in the reader's system font |
| `download.svg` | The button, readable on both backgrounds |
| `popover*.png` | Limits of both agents and the combined heatmap, with activity, insights and GitHub's block hidden in the layout |
| `activity*.png`, `heatmap*.png` | One view each |
| `menu-bar*.png` | Both providers side by side with their logos in six styles (brand palette), then the prompt style in system colors, black and white, and with symbols |
| `social-preview.svg`, `.png` | Uploaded by hand in the GitHub repository settings |

## Redraw
A scratch app, not committed, compiles `App/` without `ContribusageApp.swift` next to its own entry point and saves the views as PNGs 2000 px wide.

- Draw through an `NSHostingView` in an offscreen window; `ImageRenderer` cannot draw the footer's buttons.
- Override the window's `backingScaleFactor`. Otherwise text is rasterized for the connected display, and `scaleEffect` blurs it.
- `cacheDisplay` flips shadow offsets.
- Clear the first responder, or the heatmap shows its keyboard selection.
- `menu-bar*.png` skip the scratch app: a command line harness compiles `App/MenuBar/MenuBarArt.swift` (without its `NSColor(hex:)` extension) against the built `ContribusageCore.o`, registers the logo SVGs under their asset names with `NSImage.setName`, and draws each label at 3× under `aqua` and `darkAqua`.

## Check
Render `README.md` through GitHub's Markdown API in light and dark, at 1012 and 390 px, then look at the pushed page.
