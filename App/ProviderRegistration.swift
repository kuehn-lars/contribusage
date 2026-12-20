import ContribusageClaudeCode
import ContribusageCodex
import ContribusageCore
import Foundation

/// The only place that lists providers (FR-1); registration order is display order.
enum ProviderRegistration {
    static func all(time: any TimeSource) -> [any UsageProvider] {
        let runner = LiveProcessRunner()
        let environment = ProcessInfo.processInfo.environment
        let shell = URL(filePath: environment["SHELL"] ?? "/bin/zsh")
        let providers: [any UsageProvider] = [
            ClaudeCodeProvider(
                runner: runner, fileEvents: FSEventsFileEvents(), fileReader: LiveFileReader(), paths: .live,
                home: .homeDirectory, shell: shell, time: time, override: { pathOverride(of: .claudeCode) }),
            CodexProvider(
                runner: runner, fileEvents: FSEventsFileEvents(), fileReader: LiveFileReader(), paths: .live,
                home: .homeDirectory, shell: shell, time: time,
                codexHome: environment["CODEX_HOME"].flatMap { $0.hasPrefix("/") ? URL(filePath: $0) : nil },
                override: { pathOverride(of: .codex) }),
        ]
        #if CONTRIBUSAGE_FAKE_PROVIDER
            return providers + [DebugFakeProvider()]  // debug only, US-11
        #else
            return providers
        #endif
    }

    private nonisolated static func pathOverride(of id: ProviderID) -> URL? {
        UserDefaults.standard.string(forKey: "provider.\(id.rawValue).pathOverride").map { URL(filePath: $0) }
    }
}
