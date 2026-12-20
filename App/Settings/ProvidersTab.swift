import ContribusageCore
import SwiftUI

/// SPEC §11.6 Providers tab: one section per registered provider (FR-1 order).
struct ProvidersTab: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Form {
            ForEach(appState.registry?.providers ?? [], id: \.descriptor.id) { provider in
                ProviderSection(provider: provider)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ProviderSection: View {
    let provider: any UsageProvider
    @Environment(AppState.self) private var appState
    @State private var availability: ProviderAvailability?
    @State private var confirmingDeletion = false
    @State private var deletionError: String?

    var body: some View {
        let descriptor = provider.descriptor
        let enabled = appState.enabledIDs.contains(descriptor.id)
        Section {
            Toggle(
                isOn: Binding(get: { enabled }, set: { on in Task { await appState.setEnabled(descriptor.id, on) } })
            ) {
                Label {
                    Text(descriptor.displayName)
                } icon: {
                    descriptor.icon(appState.providerColors)
                }
                Text(availability.map(Self.text) ?? String(localized: "Checking…"))
            }
            if let tool = provider.tool { ToolRows(tool: tool, descriptor: descriptor) }
            LabeledContent {
                Button("Delete…", role: .destructive) { confirmingDeletion = true }.disabled(enabled)
            } label: {
                Text("Data")
                Text(enabled ? "Turn \(descriptor.displayName) off to delete its data." : "History and caches")
                if let deletionError { Text(deletionError).foregroundStyle(.red) }
            }
            .confirmationDialog(
                "Delete all data for \(descriptor.displayName)?", isPresented: $confirmingDeletion
            ) {
                Button("Delete", role: .destructive) {
                    Task {
                        do {
                            try await appState.deleteData(of: descriptor.id)
                            deletionError = nil
                        } catch {
                            deletionError = error.localizedDescription
                        }
                    }
                }
            } message: {
                Text("Its usage history cannot be restored.")
            }
        }
        // FR-3: the registry runs detection at most once per minute while not available.
        .task { availability = await appState.registry?.availability(of: provider) }
    }

    private static func text(_ availability: ProviderAvailability) -> String {
        switch availability {
        case .available: String(localized: "Available")
        case .notInstalled: String(localized: "Not installed")
        case .notSignedIn: String(localized: "Not signed in")
        case .unsupportedPlan(let note): note
        case .unknown(let reason): reason
        }
    }
}

/// The provider's located tool, its override and the limits interval (SPEC §11.6, FR-6).
private struct ToolRows: View {
    let tool: ToolExecutable
    let descriptor: ProviderDescriptor
    @AppStorage private var pathOverride: String?
    @State private var lookup = Lookup.searching
    @State private var testResult: String?
    @State private var choosingPath = false

    init(tool: ToolExecutable, descriptor: ProviderDescriptor) {
        self.tool = tool
        self.descriptor = descriptor
        _pathOverride = AppStorage("provider.\(descriptor.id.rawValue).pathOverride")
    }

    var body: some View {
        LabeledContent(tool.name) {
            switch lookup {
            case .searching: ProgressView().controlSize(.small)
            case .notFound: Text("Not found")
            case .found(let found):
                VStack(alignment: .trailing) {
                    Text(found.executable.path(percentEncoded: false)).textSelection(.enabled)
                    Text("\(found.version) · \(Self.text(found.kind))")
                }
            }
        }
        LabeledContent {
            HStack {
                if pathOverride != nil { Button("Clear") { set(nil) } }
                Button("Choose…") { choosingPath = true }
                Button("Test", action: test).disabled(pathOverride == nil)
            }
        } label: {
            Text("Override")
            Text(pathOverride ?? String(localized: "None"))
            if let testResult { Text(testResult) }
        }
        .fileImporter(isPresented: $choosingPath, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { set(url.path(percentEncoded: false)) }
        }
        .task { lookup = Lookup(await tool.located()) }
        if let policy = descriptor.limitsPolicy {
            IntervalPicker(
                "Check limits every", key: "provider.\(descriptor.id.rawValue).probeInterval", policy: policy)
        }
    }

    private enum Lookup {
        case searching, notFound
        case found(ToolLocator.Found)

        init(_ found: ToolLocator.Found?) { self = found.map(Lookup.found) ?? .notFound }
    }

    private func set(_ path: String?) {
        pathOverride = path
        testResult = nil
    }

    /// The tool is located again when the override changed; an override that fails `--version` falls through (FR-6).
    private func test() {
        testResult = String(localized: "Testing…")
        Task {
            let found = await tool.located()
            lookup = Lookup(found)
            testResult =
                switch found {
                case let found? where found.executable.path(percentEncoded: false) == pathOverride:
                    String(localized: "Works: \(found.version)")
                case let found?:
                    String(localized: "Doesn't run; using \(found.executable.path(percentEncoded: false))")
                case nil: String(localized: "Doesn't run, and no other \(tool.name) was found")
                }
        }
    }

    private static func text(_ kind: ToolLocator.ExecutableKind) -> String {
        switch kind {
        case .machOArm64: String(localized: "Apple silicon")
        case .machOIntel: String(localized: "Intel, needs Rosetta")
        case .script: String(localized: "Script")
        case .unknown: String(localized: "Unknown type")
        }
    }
}
