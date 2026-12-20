import ContribusageCore
import SwiftUI

/// SPEC §11.6, FR-12, FR-51: the menu bar builder. The live label on top, then one step per choice, each offering only
/// what applies to the layout chosen above it.
struct MenuBarTab: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let layout = MenuBarLayout(mode: appState.resolvedMenuBarMode, items: appState.menuBarItems)
        Form {
            Section {
                MenuBarPreview(image: appState.menuBarImage(at: .now))
            }
            Section {
                LayoutPicker(selection: layout)
                ValueRows(layout: layout)
            } header: {
                Text("Layout")
            }
            Section("Icon") {
                StylePicker(layout: layout)
            }
            if layout == .single || layout == .sideBySide || layout == .separate {
                Section {
                    Picker("Logos", selection: Bindable(appState).providerLogos) {
                        ForEach(ProviderLogoStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } header: {
                    Text("Logos")
                } footer: {
                    Text("Shown before a provider's value while more than one provider is on.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Colors") {
                ColorRows()
            }
        }
        .formStyle(.grouped)
        // Taller than most screens allow in full, so it scrolls below the preview's section.
        .frame(height: 640)
    }
}

/// The label as the menu bar draws it now, on a strip like the menu bar, larger than life.
private struct MenuBarPreview: View {
    let image: NSImage

    var body: some View {
        HStack(spacing: 14) {
            Spacer()
            Image(nsImage: image)
                .resizable()
                .frame(width: image.size.width * 1.5, height: image.size.height * 1.5)
                .accessibilityLabel(image.accessibilityDescription ?? "contribusage")
            Group {
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text(Date.now, format: .dateTime.weekday().hour().minute())
            }
            .font(.title3)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }
}

/// One card per offered layout, each showing the label that layout would draw now.
private struct LayoutPicker: View {
    let selection: MenuBarLayout
    @Environment(AppState.self) private var appState

    var body: some View {
        let offered = MenuBarLayout.offered(
            modes: appState.menuBarModes, providers: appState.menuBarProviders.count)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(offered, id: \.self) { layout in
                let settings = layout.settings(from: appState.menuBarMode)
                Card(isSelected: layout == selection, title: layout.title, subtitle: layout.subtitle) {
                    PreviewImage(image: appState.menuBarImage(at: .now, mode: settings.mode, items: settings.items))
                } action: {
                    appState.menuBarMode = settings.mode
                    appState.menuBarItems = settings.items
                }
            }
        }
    }
}

/// The value the label shows, where the layout has a choice; GitHub's count beside a single provider.
private struct ValueRows: View {
    let layout: MenuBarLayout
    @Environment(AppState.self) private var appState

    var body: some View {
        switch layout {
        case .single:
            if appState.menuBarProviders.count > 1 {
                Picker("Provider", selection: provider) {
                    ForEach(appState.menuBarProviders) { Text($0.descriptor.displayName).tag(Optional($0.id)) }
                }
            }
            if !appState.menuBarProviders.isEmpty {
                Picker("Shows", selection: value) {
                    Text("Session").tag(MenuBarMode.primary)
                    Text("Week").tag(MenuBarMode.weekly)
                    if appState.menuBarProviders.count > 1 { Text("Highest").tag(MenuBarMode.highest) }
                    Text("Icon only").tag(MenuBarMode.iconOnly)
                }
                .pickerStyle(.segmented)
            }
            if appState.gitHubEnabled && !appState.menuBarProviders.isEmpty {
                Toggle("Add today's GitHub contributions", isOn: withGitHub)
                    .disabled(value.wrappedValue != .primary)
            }
        case .separate:
            Picker("Shows", selection: value) {
                Text("Session").tag(MenuBarMode.primary)
                Text("Week").tag(MenuBarMode.weekly)
                Text("Icon only").tag(MenuBarMode.iconOnly)
            }
            .pickerStyle(.segmented)
        case .sideBySide, .combined, .github:
            EmptyView()
        }
    }

    /// `primaryAndGitHub` shows as the session with GitHub added.
    private var value: Binding<MenuBarMode> {
        Binding {
            appState.resolvedMenuBarMode == .primaryAndGitHub ? .primary : appState.resolvedMenuBarMode
        } set: {
            appState.menuBarMode = $0
        }
    }

    private var withGitHub: Binding<Bool> {
        Binding {
            appState.resolvedMenuBarMode == .primaryAndGitHub
        } set: {
            appState.menuBarMode = $0 ? .primaryAndGitHub : .primary
        }
    }

    /// Shows the provider the label uses (FR-12).
    private var provider: Binding<ProviderID?> {
        Binding {
            appState.shownMenuBarProvider
        } set: {
            appState.menuBarProvider = $0
        }
    }
}

/// FR-51: each style as a tile drawing the label in the chosen layout, scaled down to fit.
private struct StylePicker: View {
    let layout: MenuBarLayout
    @Environment(AppState.self) private var appState

    var body: some View {
        // The shared icon has three forms; the others fall back to its rings.
        let styles: [MenuBarStyle] = layout == .combined ? [.prompt, .rings, .text] : MenuBarStyle.allCases
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach(styles, id: \.self) { style in
                Card(isSelected: appState.menuBarStyle == style, title: style.title) {
                    PreviewImage(image: appState.menuBarImage(at: .now, style: style))
                } action: {
                    appState.menuBarStyle = style
                }
            }
        }
    }
}

/// FR-51: the palette with each source's swatch, then the menu bar's tint.
private struct ColorRows: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Picker("Palette", selection: Bindable(appState).providerColors) {
            ForEach(ProviderPalette.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        HStack(spacing: 16) {
            ForEach(appState.providers) { group in
                Swatch(color: group.descriptor.color(appState.providerColors), name: group.descriptor.displayName)
            }
            if appState.gitHubEnabled {
                Swatch(color: Color(nsColor: appState.providerColors.gitHub), name: "GitHub")
            }
            Spacer()
        }
        Picker("Menu bar color", selection: Bindable(appState).menuBarTint) {
            ForEach(MenuBarTint.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if appState.menuBarTint == .custom {
            ColorPicker("Custom color", selection: customColor, supportsOpacity: false)
        }
    }

    /// FR-51: kept as `RRGGBB`.
    private var customColor: Binding<Color> {
        Binding {
            Color(nsColor: NSColor(hex: appState.menuBarColor) ?? .controlAccentColor)
        } set: {
            appState.menuBarColor = NSColor($0).hex
        }
    }
}

private struct Swatch: View {
    let color: Color
    let name: String

    var body: some View {
        Label {
            Text(name)
        } icon: {
            Circle().fill(color).frame(width: 10, height: 10)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// A selectable tile: a preview on a menu bar strip, a title and an optional subtitle.
private struct Card<Preview: View>: View {
    let isSelected: Bool
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    @ViewBuilder let preview: Preview
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                preview
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 7))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2)
                    }
                VStack(spacing: 1) {
                    Text(title).font(.caption.weight(isSelected ? .semibold : .regular))
                    if let subtitle { Text(subtitle).font(.caption2).foregroundStyle(.secondary) }
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A label image at menu bar size, scaled down only when it is wider than its tile.
private struct PreviewImage: View {
    let image: NSImage

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: image.size.width, maxHeight: image.size.height)
    }
}

extension MenuBarLayout {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .single: "One provider"
        case .sideBySide: "Side by side"
        case .combined: "Shared icon"
        case .separate: "Separate items"
        case .github: "GitHub"
        }
    }

    fileprivate var subtitle: LocalizedStringKey {
        switch self {
        case .single: "Session, week or highest limit"
        case .sideBySide: "Each provider with its own icon"
        case .combined: "One icon, a value per provider"
        case .separate: "A menu bar item per provider"
        case .github: "Today's contributions"
        }
    }
}

extension MenuBarStyle {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .prompt: "Prompt"
        case .rings: "Rings"
        case .ring: "Ring"
        case .line: "Line"
        case .heatmap: "Heatmap"
        case .sharedHeatmap: "Shared heatmap"
        case .text: "Text"
        case .logo: "Logo"
        }
    }
}

extension ProviderPalette {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .brand: "Brand"
        case .system: "System"
        case .monochrome: "Monochrome"
        }
    }
}

extension ProviderLogoStyle {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .color: "In color"
        case .monochrome: "Monochrome"
        case .symbols: "Symbols"
        case .hidden: "Off"
        }
    }
}

extension MenuBarTint {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .provider: "Provider color"
        case .usage: "By usage"
        case .accent: "Accent color"
        case .monochrome: "Monochrome"
        case .custom: "Custom"
        }
    }
}
