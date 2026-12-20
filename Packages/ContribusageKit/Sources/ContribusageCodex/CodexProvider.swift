import ContribusageCore
import Foundation

extension ProviderID {
    public static let codex = ProviderID(rawValue: "codex")
}

/// SPEC §8.5: limits from `codex app-server` and the session files, activity from the session files. The app itself reads
/// no login and contacts no vendor service.
public struct CodexProvider: UsageProvider {
    public let descriptor = ProviderDescriptor(
        id: .codex, displayName: "Codex", symbolName: "terminal", heatmapHue: .purple,
        capabilities: [.limits, .activity], tokenCategories: [.input, .output, .cacheRead],
        limitsPolicy: SchedulePolicy(
            defaultInterval: .seconds(5 * 60), minimumInterval: .seconds(60), maximumInterval: .seconds(60 * 60),
            staleAfter: .seconds(30 * 60), manualFloor: .seconds(30), needsNetwork: true),
        limitsWithoutTool: true, toolText: title)
    private let codex: ToolExecutable
    private let home: CodexHome
    private let checks: CodexLimits
    private let files: RolloutSource
    public var limits: (any LimitsSource)? { checks }
    public var activity: (any ActivitySource)? { files }
    public var tool: ToolExecutable? { codex }

    /// `override` reads the `provider.codex.pathOverride` setting. `codexHome` is the app's own `CODEX_HOME`. `calendar`
    /// defines the local day of activity.
    public init(
        runner: any ProcessRunning, fileEvents: any FileEvents, fileReader: any FileReading, paths: AppPaths,
        home: URL, shell: URL, time: any TimeSource, calendar: Calendar = .autoupdatingCurrent, codexHome: URL?,
        override: @escaping @Sendable () -> URL? = { nil }
    ) {
        codex = ToolExecutable(name: "codex", runner: runner, home: home, shell: shell, override: override)
        self.home = CodexHome(inherited: codexHome, runner: runner, home: home, shell: shell)
        files = RolloutSource(
            home: self.home, fileEvents: fileEvents, fileReader: fileReader, paths: paths, time: time,
            calendar: calendar)
        checks = CodexLimits(codex: codex, home: self.home, files: files, paths: paths)
    }

    /// Readable session files are enough (SPEC §8.5.2). Never `notSignedIn`: only a check can tell.
    public func detectAvailability() async -> ProviderAvailability {
        if let found = await codex.located() { return .available(version: found.version) }
        let readable = try? await home.sessions.resourceValues(forKeys: [.isDirectoryKey, .isReadableKey])
        return readable?.isDirectory == true && readable?.isReadable == true
            ? .available(version: "") : .notInstalled
    }

    /// FR-36.
    public func diagnostics() async -> [String] {
        await codex.diagnostics() + ["Last limits check: \(await checks.lastCheck)"]
    }
}
