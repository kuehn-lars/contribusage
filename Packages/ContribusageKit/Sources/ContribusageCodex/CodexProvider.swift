import ContribusageCore
import Foundation

extension ProviderID {
    public static let codex = ProviderID(rawValue: "codex")
}

/// SPEC §8.5. No login, shell or vendor requests.
public struct CodexProvider: UsageProvider {
    public let descriptor = ProviderDescriptor(
        id: .codex, displayName: "Codex", symbolName: "terminal", heatmapHue: .blue, capabilities: .limits,
        tokenCategories: [], limitsPolicy: nil, limitsStaleAfter: .seconds(1800), toolText: title)
    private let sessions: URL
    private let searchPath: String
    public let limits: (any LimitsSource)?
    public var activity: (any ActivitySource)? { nil }

    public init(
        fileEvents: any FileEvents, fileReader: any FileReading, time: any TimeSource,
        home: URL? = nil, searchPath: String? = nil
    ) {
        let environment = ProcessInfo.processInfo.environment
        let custom = environment["CODEX_HOME"].flatMap { $0.hasPrefix("/") ? URL(filePath: $0) : nil }
        let base = home ?? custom ?? URL.homeDirectory.appending(path: ".codex")
        sessions = base.standardizedFileURL.appending(path: "sessions", directoryHint: .isDirectory)
        limits = RolloutSource(sessions: sessions, fileEvents: fileEvents, fileReader: fileReader, time: time)
        self.searchPath = searchPath ?? (environment["PATH"] ?? "") + ":/opt/homebrew/bin:/usr/local/bin"
    }

    public func detectAvailability() async -> ProviderAvailability {
        let installed = searchPath.split(separator: ":").contains {
            $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: "\($0)/codex")
        }
        let readable = (try? sessions.resourceValues(forKeys: [.isDirectoryKey, .isReadableKey]))
        return installed || (readable?.isDirectory == true && readable?.isReadable == true)
            ? .available(version: "") : .notInstalled
    }
}
