import AppKit
import ContribusageCore
import SwiftUI

extension EnvironmentValues {
    /// Ticks once per minute while the popover is visible (SPEC §11.2).
    @Entry var now = Date.now
}

/// Draws one source in every state of SPEC §11.3 around its loaded content.
struct SectionStateView<Value: Sendable & Codable, Content: View>: View {
    let state: SourceState<Value>
    let displayName: String
    /// `nil` for sources that never go stale (activity).
    var staleAfter: Duration?
    /// The skeleton of the first load is this value, redacted.
    let placeholder: Value
    /// `nil` hides Retry, for sources nothing refreshes yet.
    var retry: (() -> Void)?
    @ViewBuilder let content: (Value) -> Content
    @Environment(\.now) private var now

    var body: some View {
        switch state {
        case .notConfigured(let reason):
            NotConfiguredView(reason: reason, displayName: displayName)
        case .loading(nil):
            content(placeholder).redacted(reason: .placeholder)
        case .loading(let previous?):
            content(previous.value)
        case .loaded(let snapshot):
            // The age is always in the section header (`SectionHeader`), so stale only dims.
            let stale = staleAfter.map { snapshot.isStale(at: now, after: $0) } ?? false
            content(snapshot.value).opacity(stale ? 0.5 : 1)
        case .failed(let error, let previous):
            if let previous { content(previous.value).opacity(0.5) }
            ErrorLine(error: error, displayName: displayName, retry: retry)
        }
    }
}

struct NotConfiguredView: View {
    let reason: NotConfiguredReason
    let displayName: String

    var body: some View {
        switch reason {
        case .providerDisabled:
            EmptyView()
        case .toolNotInstalled:
            HStack {
                Text("\(displayName) not found")
                Spacer()
                SettingsButton(title: "Locate…", tab: .providers)
            }
        case .unsupportedPlan(let note):
            Text(note).foregroundStyle(.secondary)
        case .noLocalData:
            Text("No \(displayName) sessions found on this Mac").foregroundStyle(.secondary)
        case .noLocalLimits:
            Text("Limits will appear when \(displayName) records usage on this Mac.").foregroundStyle(.secondary)
        case .githubTokenMissing:
            SettingsButton(title: "Connect GitHub", tab: .github)
        }
    }
}

struct SettingsButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    let tab: SettingsTab
    @AppStorage("settingsTab") private var shownTab = SettingsTab.general
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if let systemImage {
            Button(title, systemImage: systemImage, action: open)
        } else {
            Button(title, action: open)
        }
    }

    private func open() {
        shownTab = tab
        // SPEC §20: an agent app must activate itself, or Settings opens behind other apps.
        NSApp.activate()
        openSettings()
    }
}

struct ErrorLine: View {
    let error: SourceError
    let displayName: String
    let retry: (() -> Void)?

    var body: some View {
        HStack {
            let message = error.message(displayName: displayName)
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .help(message)
            Spacer()
            // A 401 repeats until the token changes (SPEC §12), so it offers the token instead of Retry.
            if case .unauthorized = error {
                SettingsButton(title: "Change token…", tab: .github)
            } else if let retry {
                Button("Retry", action: retry)
            }
        }
        .font(.caption)
        .controlSize(.small)
        if case .unparseable(let raw) = error {
            DisclosureGroup("Show raw output") {
                ScrollView { Text(raw).font(.caption.monospaced()).textSelection(.enabled) }.frame(maxHeight: 120)
            }
            .font(.caption)
        }
    }
}

extension ProviderDescriptor {
    /// The tool's logo from `Logos.xcassets`, named by provider ID, else its neutral symbol (SPEC §2.3, ADR-042), in
    /// the logo style of FR-51; `hidden` gives the symbol, for rows that need an icon.
    func icon(_ logos: ProviderLogoStyle) -> Image {
        guard NSImage(named: id.rawValue) != nil, logos == .color || logos == .monochrome else {
            return Image(systemName: symbolName)
        }
        // `renderingMode(nil)` would draw the asset's original colors and lose a template asset's text color.
        if logos == .monochrome { return Image(id.rawValue).renderingMode(.template) }
        // A template logo may have a colored version, `<id>-colored` (FR-51 logos `color`).
        return NSImage(named: id.rawValue + "-colored") == nil ? Image(id.rawValue) : Image(id.rawValue + "-colored")
    }

    /// FR-51, SPEC §11.4: the `<id>-brand` color set from `Logos.xcassets` with the `brand` colors, else the heatmap hue;
    /// the text color in `monochrome`.
    func nsColor(_ palette: ProviderPalette) -> NSColor {
        switch palette {
        case .brand: NSColor(named: id.rawValue + "-brand") ?? NSColor(heatmapHue.color)
        case .system: NSColor(heatmapHue.color)
        case .monochrome: .labelColor
        }
    }

    /// `nsColor(_:)` for SwiftUI.
    func color(_ palette: ProviderPalette) -> Color { Color(nsColor: nsColor(palette)) }
}

extension ProviderPalette {
    /// GitHub's color: green (SPEC §11.4), the text color in `monochrome`.
    var gitHub: NSColor { self == .monochrome ? .labelColor : .systemGreen }
}

/// Symbol, title, an optional subtitle and the age of the section's data (SPEC §11.2).
struct SectionHeader: View {
    let title: String
    /// What VoiceOver reads when the title needs more words.
    var spokenTitle: String?
    /// `nil`: no icon (FR-51, logos `hidden`).
    let icon: Image?
    var subtitle: String?
    let fetchedAt: Date?

    var body: some View {
        HStack {
            Label {
                Text(title)
            } icon: {
                if let icon { icon }
            }.font(.headline)
                .accessibilityLabel(spokenTitle ?? title).accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).foregroundStyle(.secondary) }
            Spacer()
            if let fetchedAt { AgeText(fetchedAt: fetchedAt).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

/// "updated just now", "updated 2 min ago" (SPEC §11.5).
struct AgeText: View {
    let fetchedAt: Date
    @Environment(\.now) private var now

    var body: some View {
        let age = now.timeIntervalSince(fetchedAt)
        if age < 60 {
            Text("updated just now")
        } else {
            let duration = Duration.seconds(age)
            let units = duration.formatted(
                .units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 1))
            let spoken = duration.formatted(
                .units(allowed: [.days, .hours, .minutes], width: .wide, maximumUnitCount: 1))
            Text("updated \(units) ago").accessibilityLabel("updated \(spoken) ago")
        }
    }
}

extension SourceError {
    /// SPEC §13, shared by the popover's error lines and Settings.
    func message(displayName: String) -> String {
        switch self {
        case .toolNotFound: String(localized: "\(displayName) wasn't found")
        case .notLoggedIn: String(localized: "\(displayName) isn't logged in")
        case .unsupportedPlan(let note): note
        case .timedOut: String(localized: "\(displayName) didn't answer in time")
        case .processFailed(let exitCode, _): String(localized: "Exited with code \(exitCode)")
        case .unparseable: String(localized: "Couldn't read the usage output")
        case .offline: String(localized: "Offline")
        case .tokenMissing: String(localized: "No \(displayName) token saved")
        case .unauthorized: String(localized: "\(displayName) token is invalid or expired")
        case .rateLimited(let until):
            String(localized: "Rate limited until \(until.formatted(date: .omitted, time: .shortened))")
        case .http(let status): String(localized: "Server error \(status)")
        // Technical detail, kept as the source reported it (ADR-031).
        case .decoding(let message), .io(let message): message
        case .providerSpecific: String(localized: "Something went wrong with \(displayName)")
        }
    }
}
