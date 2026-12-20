import Foundation

/// A provider's command line tool: located once (FR-6), located again when the override setting changes or the cached
/// path stops working, and run from there.
public actor ToolExecutable {
    /// "claude", "codex".
    public nonisolated let name: String
    private let locator: ToolLocator
    private let runner: any ProcessRunning
    private let override: @Sendable () -> URL?
    private var cached: (found: ToolLocator.Found, override: URL?)?

    /// `override` reads the provider's `pathOverride` setting on every resolution.
    public init(
        name: String, runner: any ProcessRunning, home: URL, shell: URL, override: @escaping @Sendable () -> URL?
    ) {
        self.name = name
        locator = ToolLocator(name: name, runner: runner, home: home, shell: shell)
        self.runner = runner
        self.override = override
    }

    /// `nil` when none is found.
    public func located() async -> ToolLocator.Found? {
        let override = override()
        if let cached, cached.override == override { return cached.found }
        guard let found = await locator.locate(override: override) else { return nil }
        cached = (found, override)
        return found
    }

    /// FR-36: the first lines of a provider's diagnostics.
    public func diagnostics() async -> [String] {
        guard let found = await located() else { return ["\(name): not found"] }
        return [
            "\(name): \(found.executable.path(percentEncoded: false))", "Version: \(found.version)",
            "Type: \(found.kind.diagnostics)",
        ]
    }

    /// `variables` are added to the located environment. A launch failure means the path stopped working, for example
    /// after an update moved it: locate once more (FR-6). Throws `SourceError.toolNotFound` when that fails too.
    public func run(
        _ arguments: [String], in folder: URL, timeout: Duration, variables: [String: String] = [:],
        input: ProcessRequest.Input? = nil
    ) async throws -> ProcessResult {
        for _ in 1...2 {
            guard let found = await located() else { throw SourceError.toolNotFound }
            var environment = found.environment
            if !variables.isEmpty {
                environment = (environment ?? ProcessInfo.processInfo.environment).merging(variables) { $1 }
            }
            let request = ProcessRequest(
                executable: found.executable, arguments: arguments, workingDirectory: folder, environment: environment,
                timeout: timeout, input: input)
            do {
                return try await runner.run(request)
            } catch let error where !(error is SourceError || error is CancellationError) {
                cached = nil
            }
        }
        throw SourceError.toolNotFound
    }
}
