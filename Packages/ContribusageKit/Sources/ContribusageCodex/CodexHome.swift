import ContribusageCore
import Foundation

/// Codex's folder (SPEC §8.5.2): the app's own `CODEX_HOME`, else the login shell's, which a Finder-started app does not
/// inherit, else `~/.codex`. Resolved once; it does not change while the app runs.
actor CodexHome {
    /// The one lookup, shared by every caller; its value is `nil` for the default.
    private var resolution: Task<URL?, Never>?
    private let runner: any ProcessRunning
    private let home: URL
    private let shell: URL

    init(inherited: URL?, runner: any ProcessRunning, home: URL, shell: URL) {
        if let inherited { resolution = Task { inherited } }
        self.runner = runner
        self.home = home
        self.shell = shell
    }

    var sessions: URL {
        get async {
            (await resolved() ?? home.appending(path: ".codex")).standardizedFileURL
                .appending(path: "sessions", directoryHint: .isDirectory)
        }
    }

    /// For the limits check, so it reads the same home as the session files. Codex refuses a home that does not exist, so
    /// the default is named only to replace an inherited relative one.
    var variables: [String: String] {
        get async {
            let relative = ProcessInfo.processInfo.environment["CODEX_HOME"] != nil
            let home = await resolved() ?? (relative ? home.appending(path: ".codex") : nil)
            return home.map { ["CODEX_HOME": $0.path(percentEncoded: false)] } ?? [:]
        }
    }

    private func resolved() async -> URL? {
        let task = resolution ?? Task { [runner, home, shell] in await Self.ask(shell, runner: runner, in: home) }
        resolution = task
        return await task.value
    }

    /// Profile scripts may print first, so the value is the last line; only an absolute path counts.
    private static func ask(_ shell: URL, runner: any ProcessRunning, in home: URL) async -> URL? {
        let request = ProcessRequest(
            executable: shell, arguments: ["-lc", #"printf '%s\n' "$CODEX_HOME""#], workingDirectory: home,
            environment: nil, timeout: .seconds(10))
        guard let result = try? await runner.run(request), result.exitCode == 0,
            let line = result.stdout.split(whereSeparator: \.isNewline).last, line.hasPrefix("/")
        else { return nil }
        return URL(filePath: String(line))
    }
}
