import AppKit
import ContribusageCore
import SwiftUI

/// SPEC §11.1, FR-51: the label in the chosen style and tint, re-read every minute for staleness and resets.
/// A `TimelineView` in a `MenuBarExtra` label makes SwiftUI request label updates in an endless loop, so a task ticks.
/// `slot` is the item's index in `menuBarLabels(at:)`: 0 for the one item, 1 for the second provider's (FR-12).
struct MenuBarItem: View {
    var slot = 0
    @Environment(AppState.self) private var appState
    @State private var now = Date.now

    var body: some View {
        let image = appState.menuBarImage(at: now, slot: slot)
        Image(nsImage: image)
            .accessibilityLabel(image.accessibilityDescription ?? "contribusage")
            // The highest window can change provider on an update or a reset (FR-46).
            .onChange(of: appState.menuBarLabel(at: now).source) { appState.applyDemand() }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    now = .now
                }
            }
    }
}

extension AppState {
    /// The item in `slot` as drawn; without a slot, every item side by side, for the previews in Settings, whose
    /// `style`, `mode` and `items` override the saved ones.
    func menuBarImage(
        at now: Date, style: MenuBarStyle? = nil, mode: MenuBarMode? = nil, items: MenuBarItems? = nil, slot: Int? = nil
    ) -> NSImage {
        let labels = menuBarLabels(at: now, mode: mode, items: items)
        guard let slot else { return MenuBarArt.joined(labels.map { menuBarImage(at: now, label: $0, style: style) }) }
        return labels.indices.contains(slot) ? menuBarImage(at: now, label: labels[slot], style: style) : NSImage()
    }

    private func menuBarImage(at now: Date, label: MenuBarLabel, style: MenuBarStyle?) -> NSImage {
        let style = label.partStyle(style ?? menuBarStyle)
        let days = HeatmapLayer.days(through: now, calendar: .current)
        // The current week and the two before it, from Sunday (`days` ends today).
        let shown = days.suffix(14 + Calendar.current.component(.weekday, from: now))
        let levels = { (source: BlockID) in
            let layer = self.layer(source, days: days, at: now)?.layer
            return shown.map { layer?.levels[$0] ?? 0 }
        }
        let parts = label.parts.map { part in
            var part = part
            var style = style
            var logos = menuBarTint == .monochrome && providerLogos == .color ? .monochrome : providerLogos
            if style == .logo {
                // The logo style always draws a mark: the provider's, else GitHub's symbol, else the app's prompt.
                logos = logos == .hidden ? .symbols : logos
                switch part.source {
                case .provider(let id)?: part.badge = group(id).descriptor.symbolName
                case .github?: part.badge = "square.grid.3x3.fill"
                default: style = .prompt
                }
            }
            // The part's source takes the tint; the other layers keep their hues (SPEC §11.4).
            let layers = menuBarHeatmapSources(part, style: style).map { source in
                MenuBarArt.Layer(
                    levels: levels(source),
                    color: source == part.source || menuBarTint == .monochrome ? nil : source.hue(in: self))
            }
            // Side by side the logos name the providers, so the text style drops the names.
            return MenuBarArt.image(
                part, style: style, color: menuBarTintColor(for: part.source, meter: part.meter),
                companionColor: part.companionSource.flatMap {
                    menuBarTintColor(for: $0, meter: part.companion)
                }, heatmap: layers, logos: logos,
                showsTitle: part.companionSource == nil && (label.others.isEmpty || logos == .hidden))
        }
        return MenuBarArt.joined(parts)
    }

    /// FR-51: the layers a heatmap style draws, in block order: the label's source for `heatmap`; the shared heatmap's
    /// layers for `sharedHeatmap`, whether or not its block is visible, else the label's source; none for the others.
    func menuBarHeatmapSources(_ label: MenuBarLabel, style: MenuBarStyle) -> [BlockID] {
        let own = label.source.map { [$0] } ?? []
        switch style {
        case .heatmap: return own
        case .sharedHeatmap: return heatmapSources.isEmpty ? own : heatmapSources
        default: return []
        }
    }

    /// FR-51: a source's tint at `meter`, `nil` for monochrome; usage follows SPEC §11.4's levels.
    private func menuBarTintColor(for source: BlockID?, meter: Double?) -> NSColor? {
        switch menuBarTint {
        case .monochrome: nil
        case .accent: .controlAccentColor
        case .usage:
            source != .github && (meter ?? 0) >= 0.7 ? .systemOrange : source?.hue(in: self) ?? .controlAccentColor
        case .custom: NSColor(hex: menuBarColor)
        // A monochrome palette leaves the label black and white, without the warning red.
        case .provider: providerColors == .monochrome ? nil : source?.hue(in: self) ?? .controlAccentColor
        }
    }
}

extension MenuBarLabel {
    /// FR-51: side by side, the shared heatmap would repeat its layers in every part, so each part draws its own.
    /// `allInOne` is one shared glyph: the prompt with a code line per provider, the rings (first outside, second
    /// inside), or the values alone; every other style draws the rings.
    func partStyle(_ style: MenuBarStyle) -> MenuBarStyle {
        if companionSource != nil { return [.prompt, .rings, .text].contains(style) ? style : .rings }
        return style == .sharedHeatmap && !others.isEmpty ? .heatmap : style
    }
}

extension BlockID {
    /// A source's heatmap hue (SPEC §11.4); `nil` for the heatmap block.
    fileprivate func hue(in appState: AppState) -> NSColor? {
        switch self {
        case .provider(let id): appState.group(id).descriptor.nsColor(appState.providerColors)
        case .github: appState.providerColors.gitHub
        case .heatmap: nil
        }
    }
}

extension NSColor {
    /// `RRGGBB` in sRGB; `nil` for anything else.
    convenience init?(hex: String) {
        guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    /// `RRGGBB` in sRGB.
    var hex: String {
        let rgb = usingColorSpace(.sRGB) ?? self
        return String(
            format: "%02X%02X%02X", Int(round(rgb.redComponent * 255)), Int(round(rgb.greenComponent * 255)),
            Int(round(rgb.blueComponent * 255)))
    }
}
