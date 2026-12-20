import ContribusageCore
import Foundation

/// Codex's limits: the check through its app server (SPEC §8.5.7) and what the session files push (§8.5.3).
actor CodexLimits: LimitsSource {
    private let codex: ToolExecutable
    private let home: CodexHome
    private let files: RolloutSource
    private let folder: URL
    private var running: Task<LimitsReport, any Error>?
    /// For diagnostics; never anything from the reply, which holds the account ID.
    private(set) var lastCheck = "none since launch"

    init(codex: ToolExecutable, home: CodexHome, files: RolloutSource, paths: AppPaths) {
        self.codex = codex
        self.home = home
        self.files = files
        folder = paths.providerFolder(.codex).appending(path: "probe", directoryHint: .isDirectory)
    }

    nonisolated func pushedUpdates() -> AsyncStream<LimitsReport> { files.pushedUpdates() }

    func rescan() async { await files.rescan() }

    /// Joins the running check if there is one.
    func fetch() async throws -> LimitsReport {
        // ponytail: cancelling one joined caller cancels the check for all; count waiters if joins become common.
        let task =
            running
            ?? Task {
                defer { running = nil }
                return try await check()
            }
        running = task
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func check() async throws -> LimitsReport {
        do {
            do {
                try JSONStore.createFolder(folder)
            } catch {
                throw SourceError.io(error.localizedDescription)
            }
            let result = try await codex.run(
                ["app-server"], in: folder, timeout: .seconds(30), variables: await home.variables,
                input: AppServer.request)
            let report = try AppServer.report(from: result)
            lastCheck = "ok"
            return report
        } catch {
            lastCheck = "failed, \(error is CancellationError ? "cancelled" : "\(error)")"
            throw error
        }
    }
}

/// The app server's JSON lines. Only the windows and the plan marker are decoded, and no error carries its text.
private enum AppServer {
    private static let replyID = "contribusage-limits"

    /// Closing the input before the reply loses it, hence `until`.
    static let request = ProcessRequest.Input(
        text: """
            {"id":0,"method":"initialize","params":{"clientInfo":{"name":"contribusage","title":"contribusage","version":"1"}}}
            {"method":"initialized"}
            {"id":"\(replyID)","method":"account/rateLimits/read"}

            """,
        until: "\"\(replyID)\"")

    static func report(from output: ProcessResult) throws -> LimitsReport {
        let lines = output.stdout.split(whereSeparator: \.isNewline)
        guard
            let reply = lines.lazy.compactMap({ try? JSONDecoder().decode(Reply.self, from: Data($0.utf8)) })
                .first(where: { $0.id == replyID })
        else {
            guard output.exitCode == 0 else {
                throw SourceError.processFailed(exitCode: output.exitCode, stderrTail: "")
            }
            throw unusable
        }
        if let error = reply.error { throw error.sourceError }
        guard let quota = reply.result?.codex, !quota.windows.isEmpty else { throw unusable }
        return LimitsReport(
            provider: .codex, windows: quota.windows, billingNote: nil, insights: nil, rawOutput: nil, plan: quota.plan)
    }

    /// The UI offers this text as raw output, so it stands in for the reply.
    private static let unusable = SourceError.unparseable(rawOutput: "No usable reply to account/rateLimits/read")

    private struct Reply: Decodable {
        let id: String
        let result: Result?
        let error: Failure?
    }

    private struct Failure: Decodable {
        let code: Int
        let message: String

        /// Signed out and API key billing share a code and differ only in the message.
        var sourceError: SourceError {
            if message.contains("codex account authentication") { return .notLoggedIn }
            if message.contains("chatgpt authentication") {
                return .unsupportedPlan(
                    note: String(localized: "Codex uses an API key, which has no plan limits.", bundle: .module))
            }
            return .providerSpecific(code: "app-server", message: "\(code)")
        }
    }

    private struct Result: Decodable {
        let rateLimits: Quota?
        let rateLimitsByLimitId: [String: Quota]?

        var codex: Quota? {
            ([rateLimits] + [rateLimitsByLimitId?["codex"]]).compactMap(\.self).first(where: \.isCodex)
        }
    }

    /// Each window is read on its own, so a malformed one costs only itself.
    private struct Quota: Decodable {
        let isCodex: Bool
        let windows: [UsageWindow]
        let plan: String?

        enum Key: String, CodingKey { case limitId, primary, secondary, planType }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Key.self)
            isCodex = (try? fields.decode(String.self, forKey: .limitId)) == "codex"
            windows = [Key.primary, .secondary].compactMap { (try? fields.decode(Slot.self, forKey: $0))?.window }
            plan = planName((try? fields.decode(String.self, forKey: .planType)))
        }
    }

    private struct Slot: Decodable {
        let usedPercent: Double
        let windowDurationMins: Int
        let resetsAt: Int?

        var window: UsageWindow? { UsageWindow(usedPercent: usedPercent, minutes: windowDurationMins, reset: resetsAt) }
    }
}
