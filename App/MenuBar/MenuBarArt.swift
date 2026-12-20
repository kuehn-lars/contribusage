import AppKit
import ContribusageCore

/// SPEC §11.1, FR-51: the menu bar label as one image. It is not a template: the drawing handler runs whenever the
/// status item draws, in its appearance, so `labelColor` follows a light or dark menu bar and the tint stays in color.
enum MenuBarArt {
    /// Points: the status item centers the image vertically.
    private static let height: CGFloat = 18
    private static let gap: CGFloat = 4
    /// Between two providers' parts (FR-12 `eachProvider`): wider than `gap`, so each logo groups with its own value.
    private static let partGap: CGFloat = 9
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)

    /// A heatmap layer: its levels (0 to 4) of the last three weeks, oldest first, from a Sunday through today (the same
    /// days in every layer), and its color; `nil` takes the meter's.
    struct Layer {
        var levels: [Int]
        var color: NSColor?
    }

    /// `color` is the tint, `nil` for monochrome; `companionColor` the tint of `companionSource`'s inner ring
    /// (`allInOne`); `heatmap` holds the layers in block order. `logos` draws the badge (FR-51); `showsTitle` names the
    /// source in the text style.
    static func image(
        _ label: MenuBarLabel, style: MenuBarStyle, color: NSColor?, companionColor: NSColor? = nil,
        heatmap: [Layer] = [], logos: ProviderLogoStyle = .monochrome, showsTitle: Bool = true
    ) -> NSImage {
        let glyph = glyph(style, label, color, companionColor ?? color, heatmap)
        let text = style == .text && showsTitle ? label.title + (label.text.isEmpty ? "" : " ") : ""
        let attributed = NSMutableAttributedString(string: text, attributes: [.font: font])
        if style != .ring && style != .logo {
            attributed.append(NSAttributedString(string: label.text, attributes: [.font: font, .kern: -0.1]))
        }
        let logo: NSImage? =
            if case .provider(let id)? = label.source, logos != .symbols {
                // A template logo may have a colored version, `<id>-colored`.
                (logos == .color ? NSImage(named: id.rawValue + "-colored") : nil) ?? NSImage(named: id.rawValue)
            } else {
                nil
            }
        let badge = label.badge.flatMap { symbol in
            logos == .hidden ? nil : symbol
        }.flatMap { symbol in
            logo
                ?? NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        }
        // `badge` is the logo whenever there is one.
        let badgeKeepsColor = logos == .color && logo?.isTemplate == false
        let badgeWidth = badge.map { $0.size.width + gap } ?? 0
        let textWidth = attributed.length == 0 ? 0 : ceil(attributed.size().width)
        let glyphWidth = glyph.width + (glyph.width > 0 && textWidth > 0 ? gap : 0)
        let size = NSSize(width: max(badgeWidth + glyphWidth + textWidth, 1), height: height)

        // A heatmap is history, not the limit: it keeps its hues, and red next to GitHub's green would fail the most
        // common color blindness (ADR-032). Its value turns red instead. GitHub's meters are activity, never a limit.
        let isHeatmap = style == .heatmap || style == .sharedHeatmap
        let limit = label.source == .github ? nil : label.meter
        let image = NSImage(size: size, flipped: false) { _ in
            let fill = paint(isHeatmap ? nil : limit, color, stale: label.isStale)
            var x: CGFloat = 0
            if let badge {
                // The logo style has no meter, so the logo itself turns red from 90 % and fades while stale.
                let warns = style == .logo && color != nil && (limit ?? 0) >= 0.9
                let drawn =
                    warns ? badge.tinted(.systemRed) : badgeKeepsColor ? badge : badge.tinted(.labelColor)
                drawn.draw(
                    at: NSPoint(x: 0, y: (height - badge.size.height) / 2), from: .zero,
                    operation: .sourceOver, fraction: style == .logo && label.isStale ? 0.5 : 1)
                x += badgeWidth
            }
            glyph.draw(x, fill)
            x += glyphWidth
            // The value takes the tint in the text style; elsewhere the glyph carries it.
            let value = NSMutableAttributedString(attributedString: attributed)
            value.addAttribute(
                .foregroundColor, value: NSColor.labelColor, range: NSRange(location: 0, length: value.length))
            if label.companionSource != nil, color != nil {
                // `allInOne`: no logo tells the values apart, so each takes its provider's tint.
                let values = (label.text as NSString).components(separatedBy: " · ")
                let start = (text as NSString).length
                let second = start + (values[0] as NSString).length + 3
                value.addAttribute(
                    .foregroundColor, value: paint(label.meter, color, stale: label.isStale),
                    range: NSRange(location: start, length: (values[0] as NSString).length))
                if values.count > 1 {
                    value.addAttribute(
                        .foregroundColor, value: paint(label.companion, companionColor, stale: label.isStale),
                        range: NSRange(location: second, length: (values[1] as NSString).length))
                }
            } else if color != nil && (style == .text || isHeatmap && (limit ?? 0) >= 0.9) {
                let range = NSRange(location: (text as NSString).length, length: (label.text as NSString).length)
                value.addAttribute(
                    .foregroundColor, value: paint(limit, color, stale: label.isStale), range: range)
            }
            value.draw(at: NSPoint(x: x, y: (height - value.size().height) / 2 + 0.5))
            return true
        }
        image.accessibilityDescription = [label.title, label.text].filter { !$0.isEmpty }.joined(separator: " ")
        // `joined` draws parts inside its own handler; a cached part would keep the first appearance's colors.
        image.cacheMode = .never
        return image
    }

    /// FR-12 `eachProvider`: the parts side by side, read by VoiceOver in order.
    static func joined(_ parts: [NSImage]) -> NSImage {
        guard parts.count > 1 else { return parts[0] }
        let width = parts.map(\.size.width).reduce(0, +) + partGap * CGFloat(parts.count - 1)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for part in parts {
                part.draw(at: NSPoint(x: x, y: 0), from: .zero, operation: .sourceOver, fraction: 1)
                x += part.size.width + partGap
            }
            return true
        }
        image.accessibilityDescription = parts.compactMap(\.accessibilityDescription).joined(separator: ", ")
        return image
    }

    /// A meter's color: the tint, red from 90 % in any tint but monochrome (SPEC §11.4), half strength while stale;
    /// `labelColor` without a tint.
    private static func paint(_ value: Double?, _ color: NSColor?, stale: Bool) -> NSColor {
        let shown = color.map { (value ?? 0) >= 0.9 ? .systemRed : $0 } ?? .labelColor
        return stale ? shown.withAlphaComponent(0.5) : shown
    }

    private struct Glyph {
        let width: CGFloat
        let draw: (_ x: CGFloat, _ fill: NSColor) -> Void
    }

    /// Computed: a derived color resolves in the appearance it is made in, so it must be made while drawing.
    private static var track: NSColor { NSColor.labelColor.withAlphaComponent(0.25) }

    private static func glyph(
        _ style: MenuBarStyle, _ label: MenuBarLabel, _ color: NSColor?, _ companionColor: NSColor?, _ layers: [Layer]
    ) -> Glyph {
        let meter = label.meter ?? 0
        switch style {
        case .prompt:
            // The mark: a prompt, then three code lines that the agent "types" as the window fills.
            return Glyph(width: 16) { x, fill in
                let mid = height / 2
                chevron(at: NSPoint(x: x + 1, y: mid + 5.5), size: 2.8).stroked(.labelColor, 1.8)
                let lines = [(6.7, 9.0), (3.7, 12.0), (3.7, 7.5)].enumerated().map { row, line in
                    (x: x + line.0, y: mid + 5.5 - CGFloat(row) * 5.5, length: CGFloat(line.1))
                }
                guard let companion = label.companion, label.companionSource != nil else {
                    return bars(lines, filled: meter, fill: fill, width: 2.2)
                }
                // `allInOne`: a code line per provider, the last one a neutral track.
                bars([lines[0]], filled: meter, fill: fill, width: 2.2)
                bars(
                    [lines[1]], filled: companion, fill: paint(companion, companionColor, stale: label.isStale),
                    width: 2.2)
                bars([lines[2]], filled: 0, fill: fill, width: 2.2)
            }
        case .rings:
            return Glyph(width: 15) { x, fill in
                let center = NSPoint(x: x + 7.5, y: height / 2)
                ring(center, radius: 6.5, value: meter, fill: fill, width: 2)
                if let companion = label.companion {
                    let limit = label.source == .github ? nil : companion
                    ring(
                        center, radius: 3.3, value: companion, fill: paint(limit, companionColor, stale: label.isStale),
                        width: 2
                    )
                }
            }
        case .ring:
            return Glyph(width: 16) { x, fill in
                let center = NSPoint(x: x + 8, y: height / 2)
                ring(center, radius: 7.1, value: meter, fill: fill, width: 1.6)
                let value = label.text.split(separator: " · ").first ?? ""
                let digits = value.filter { $0.isNumber || $0 == "<" }
                let number = digits.isEmpty && value.contains("?") ? "?" : String(digits)
                let string = NSAttributedString(
                    string: number,
                    attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: number.count > 2 ? 6.2 : 7.8, weight: .bold),
                        .foregroundColor: NSColor.labelColor, .kern: -0.3,
                    ])
                let size = string.size()
                string.draw(at: NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2 + 0.3))
            }
        case .line:
            return Glyph(width: 28) { x, fill in
                let mid = height / 2
                chevron(at: NSPoint(x: x + 1.5, y: mid), size: 4.5).stroked(.labelColor, 2)
                bars([(x + 9.5, mid - 4.5, 17.5)], filled: meter, fill: fill, width: 2.4)
            }
        case .heatmap, .sharedHeatmap:
            // Rows are weeks, oldest on top; columns are weekdays from Sunday, as in the popover's columns. Shared
            // cells are wider, so two stripes stay apart.
            let cell: CGFloat = style == .heatmap ? 3.6 : 4.2
            let spacing: CGFloat = style == .heatmap ? 1.1 : 1
            return Glyph(width: 7 * cell + 6 * spacing) { x, fill in
                let top = height / 2 + (3 * cell + 2 * spacing) / 2
                for index in 0..<(layers.first?.levels.count ?? 0) {
                    let rect = NSRect(
                        x: x + CGFloat(index % 7) * (cell + spacing),
                        y: top - CGFloat(index / 7 + 1) * cell - CGFloat(index / 7) * spacing, width: cell,
                        height: cell)
                    let shape = NSBezierPath(roundedRect: rect, xRadius: 0.9, yRadius: 0.9)
                    // FR-49 Combined: a stripe per layer active that day; none is level 0, a neutral fill.
                    let active = layers.compactMap { layer -> (level: Int, color: NSColor)? in
                        layer.levels[index] > 0 ? (layer.levels[index], layer.color ?? fill) : nil
                    }
                    guard !active.isEmpty else {
                        NSColor.labelColor.withAlphaComponent(0.15).setFill()
                        shape.fill()
                        continue
                    }
                    NSGraphicsContext.saveGraphicsState()
                    shape.addClip()
                    let width = cell / CGFloat(active.count)
                    for (stripe, day) in active.enumerated() {
                        // SPEC §11.4: levels 1 to 4 from 40 % to full strength.
                        day.color.withAlphaComponent((label.isStale ? 0.5 : 1) * (0.2 + 0.2 * CGFloat(day.level)))
                            .setFill()
                        NSRect(x: rect.minX + CGFloat(stripe) * width, y: rect.minY, width: width, height: cell).fill()
                    }
                    NSGraphicsContext.restoreGraphicsState()
                }
            }
        case .text, .logo:
            return Glyph(width: 0) { _, _ in }
        }
    }

    private static func chevron(at point: NSPoint, size: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: point.x, y: point.y + size))
        path.line(to: NSPoint(x: point.x + size * 1.05, y: point.y))
        path.line(to: NSPoint(x: point.x, y: point.y - size))
        return path
    }

    /// Horizontal bars as a track, filled left to right, bar after bar, up to `filled` of their total length.
    private static func bars(
        _ bars: [(x: CGFloat, y: CGFloat, length: CGFloat)], filled: Double, fill: NSColor, width: CGFloat
    ) {
        var left = bars.map(\.length).reduce(0, +) * filled
        for bar in bars {
            let start = NSPoint(x: bar.x, y: bar.y)
            segment(from: start, length: bar.length).stroked(track, width)
            if left > 0 { segment(from: start, length: min(left, bar.length)).stroked(fill, width) }
            left -= bar.length
        }
    }

    private static func segment(from start: NSPoint, length: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: start)
        path.line(to: NSPoint(x: start.x + length, y: start.y))
        return path
    }

    /// A track and an arc clockwise from 12 o'clock.
    private static func ring(_ center: NSPoint, radius: CGFloat, value: Double, fill: NSColor, width: CGFloat) {
        let circle = NSBezierPath()
        circle.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        circle.stroked(track, width)
        guard value > 0 else { return }
        let arc = NSBezierPath()
        arc.appendArc(
            withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * CGFloat(value), clockwise: true)
        arc.stroked(fill, width)
    }
}

extension NSBezierPath {
    fileprivate func stroked(_ color: NSColor, _ width: CGFloat) {
        lineWidth = width
        lineCapStyle = .round
        lineJoinStyle = .round
        color.setStroke()
        stroke()
    }
}

extension NSImage {
    /// A symbol drawn in `color`, resolved when drawn. The image is only the mask, so a colored logo shows nothing of
    /// its own color through a translucent `labelColor`.
    fileprivate func tinted(_ color: NSColor) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            color.set()
            rect.fill(using: .sourceIn)
            return true
        }
    }
}
