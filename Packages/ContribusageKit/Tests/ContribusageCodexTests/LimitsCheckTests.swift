import ContribusageCodex
import ContribusageCore
import ContribusageTestSupport
import Foundation
import Testing

/// SPEC §8.5.7 through the provider, with made-up values in the shape of Codex CLI 0.179.0.

private let secret = "account-0000"
private let codex = "/opt/homebrew/bin/codex"

private func slot(_ percent: String, _ minutes: String, _ reset: String = "1767330000") -> String {
    #"{"usedPercent":\#(percent),"windowDurationMins":\#(minutes),"resetsAt":\#(reset)}"#
}

private func bucket(_ primary: String, _ secondary: String = "null", id: String = "codex", plan: String = #""plus""#)
    -> String
{
    #"{"limitId":"\#(id)","primary":\#(primary),"secondary":\#(secondary),"credits":{"balance":"\#(secret)"},"planType":\#(plan)}"#
}

private let both = bucket(slot("25", "300"), slot("40", "10080", "1767830400"))

/// The reply among the lines the app server prints around it.
private func reply(_ body: String) -> String {
    """
    {"id":0,"result":{"userAgent":"codex"}}
    {"method":"remoteControl/status/changed","params":{"id":"\(secret)"}}
    not json
    {"id":"contribusage-limits",\(body)}
    {"method":"account/updated","params":{}}

    """
}

private func result(_ bucket: String) -> String {
    reply(#""result":{"rateLimits":\#(bucket),"accountId":"\#(secret)"}"#)
}

private func failure(_ code: Int, _ message: String) -> String {
    reply(#""error":{"code":\#(code),"message":"\#(message) \#(secret)"}"#)
}

extension FakeProcessRunner {
    /// A machine with `codex` from Homebrew; `check` answers `codex app-server`.
    static func codex(
        installed: Bool = true, shellHome: String = "",
        check: @escaping @Sendable (ProcessRequest) async throws -> ProcessResult = { _ in
            ProcessResult(exitCode: 0, stdout: result(both), stderr: "")
        }
    ) -> FakeProcessRunner {
        FakeProcessRunner { request in
            if request.executable.path == "/bin/zsh" {
                let asksHome = request.arguments.last?.contains("CODEX_HOME") == true
                return ProcessResult(
                    exitCode: 0, stdout: "Welcome\n" + (asksHome ? shellHome : "/usr/bin") + "\n", stderr: "")
            }
            guard installed, request.executable.path == ContribusageCodexTests.codex else {
                throw CocoaError(.fileNoSuchFile)
            }
            if request.arguments == ["--version"] {
                return ProcessResult(exitCode: 0, stdout: "codex-cli 0.179.0\n", stderr: "")
            }
            return try await check(request)
        }
    }

    fileprivate static func printing(_ output: String, exitCode: Int32 = 0) -> FakeProcessRunner {
        .codex { _ in ProcessResult(exitCode: exitCode, stdout: output, stderr: "for \(secret)") }
    }

    fileprivate var checks: [ProcessRequest] { requests.filter { $0.arguments == ["app-server"] } }
}

private func fetch(_ runner: FakeProcessRunner) async throws -> LimitsReport {
    let tree = Rollouts()
    defer { tree.remove() }
    return try await #require(tree.provider(runner).limits).fetch()
}

@Test func checksLimitsThroughTheAppServer() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    let fake = FakeProcessRunner.codex()
    let provider = tree.provider(fake)
    let report = try await #require(provider.limits).fetch()
    #expect(
        report.windows == [
            UsageWindow(
                label: "300", kind: .session, usedPercent: 25, isBelowOne: false,
                resetsAt: Date(timeIntervalSince1970: 1_767_330_000)),
            UsageWindow(
                label: "10080", kind: .weekly, usedPercent: 40, isBelowOne: false,
                resetsAt: Date(timeIntervalSince1970: 1_767_830_400)),
        ])
    #expect(report.plan == "Plus")
    #expect(report.observedAt == nil)
    #expect(report.rawOutput == nil)

    let check = try #require(fake.checks.first)
    #expect(check.executable.path == codex)
    #expect(check.timeout == .seconds(30))
    #expect(check.workingDirectory == tree.paths.providerFolder(.codex).appending(path: "probe/"))
    let mode = try FileManager.default.attributesOfItem(atPath: check.workingDirectory.path)[.posixPermissions]
    #expect(mode as? Int == 0o700)
    let input = try #require(check.input)
    let methods = try input.text.split(separator: "\n").map { line in
        try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])["method"] as? String
    }
    #expect(methods == ["initialize", "initialized", "account/rateLimits/read"])
    #expect(input.text.hasSuffix("\n"))
    #expect(input.text.contains(input.until))

    let policy = try #require(provider.descriptor.limitsPolicy)
    #expect(policy.defaultInterval == .seconds(300))
    #expect(policy.minimumInterval == .seconds(60))
    #expect(policy.maximumInterval == .seconds(3600))
    #expect(policy.manualFloor == .seconds(30))
    #expect(policy.needsNetwork)
}

@Test(arguments: [
    (bucket(slot("40", "10080")), ["10080"], "Plus"),
    (bucket("null", slot("7.5", "45", "null"), plan: "null"), ["45"], nil),
    (bucket(slot("-1", "300"), slot("40", "10080"), plan: #""someone@example.com""#), ["10080"], nil),
    (bucket(slot(#""x""#, "300"), slot("40", "10080")), ["10080"], "Plus"),
])
func readsEachWindowOnItsOwn(bucket: String, labels: [String], plan: String?) async throws {
    let report = try await fetch(.printing(result(bucket)))
    #expect(report.windows.map(\.label) == labels)
    #expect(report.plan == plan)
}

/// Another bucket may come first; only Codex's own counts.
@Test func picksTheCodexBucket() async throws {
    let other = bucket(slot("90", "300"), id: "other")
    let output = reply(#""result":{"rateLimits":\#(other),"rateLimitsByLimitId":{"other":\#(other),"codex":\#(both)}}"#)
    #expect(try await fetch(.printing(output)).windows.map(\.usedPercent) == [25, 40])
}

private let unusable = SourceError.unparseable(rawOutput: "No usable reply to account/rateLimits/read")

@Test(arguments: [
    (failure(-32600, "codex account authentication required to read rate limits"), 0, SourceError.notLoggedIn),
    (failure(-32603, "failed to fetch"), 0, .providerSpecific(code: "app-server", message: "-32603")),
    (failure(-32600, "something new"), 0, .providerSpecific(code: "app-server", message: "-32600")),
    ("", 2, .processFailed(exitCode: 2, stderrTail: "")),
    ("{}\n", 0, unusable),
    (reply(#""result":{"accountId":"\#(secret)"}"#), 0, unusable),
    (result(bucket("null")), 0, unusable),
    (result(bucket(slot("90", "300"), id: "other")), 0, unusable),
])
func mapsFailedChecks(output: String, exitCode: Int, error: SourceError) async {
    await #expect(throws: error) { try await fetch(.printing(output, exitCode: Int32(exitCode))) }
}

@Test func apiKeyBillingHasNoPlanLimits() async {
    let runner = FakeProcessRunner.printing(failure(-32600, "chatgpt authentication required to read rate limits"))
    do {
        _ = try await fetch(runner)
        Issue.record("no error")
    } catch {
        guard case SourceError.unsupportedPlan(let note) = error else {
            Issue.record("unexpected \(error)")
            return
        }
        #expect(!note.isEmpty && !note.contains(secret))
    }
}

@Test func withoutCodexTheCheckFailsAndTheFilesStillCount() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    try tree.write(tree.fixture("plus"))
    let provider = tree.provider
    let limits = try #require(provider.limits)
    await #expect(throws: SourceError.toolNotFound) { try await limits.fetch() }
    #expect(await limits.pushedUpdates().first { _ in true }?.windows.count == 2)
    #expect(provider.descriptor.limitsWithoutTool)
    guard case .available = await provider.detectAvailability() else {
        Issue.record("readable session files keep Codex available")
        return
    }
}

@Test func reportsTheInstalledVersion() async {
    let tree = Rollouts()
    defer { tree.remove() }
    #expect(await tree.provider(.codex()).detectAvailability() == .available(version: "codex-cli 0.179.0"))
    #expect(await tree.provider(.codex()).tool?.located()?.executable.path == codex)
}

@Test func joinsARunningCheck() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    let fake = FakeProcessRunner.codex { _ in
        try await Task.sleep(for: .milliseconds(200))
        return ProcessResult(exitCode: 0, stdout: result(both), stderr: "")
    }
    let limits = try #require(tree.provider(fake).limits)
    async let first = limits.fetch()
    async let second = limits.fetch()
    _ = try await (first, second)
    #expect(fake.checks.count == 1)
}

/// SPEC §8.5.2: a Finder-started app learns `CODEX_HOME` from the login shell, for the files and the check alike.
@Test func findsTheHomeThroughTheLoginShell() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    let custom = tree.home.appending(path: "custom")
    let sessions = custom.appending(path: "sessions")
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    try tree.fixture("plus").write(to: sessions.appending(path: "rollout-one.jsonl"))

    let fake = FakeProcessRunner.codex(shellHome: custom.path)
    let limits = try #require(tree.provider(fake, inherited: false).limits)
    #expect(await limits.pushedUpdates().first { _ in true }?.windows.count == 2)
    _ = try await limits.fetch()
    #expect(fake.checks.first?.environment?["CODEX_HOME"] == custom.path)
    #expect(fake.requests.filter { $0.arguments.last?.contains("CODEX_HOME") == true }.count == 1)
}

/// Codex refuses a `CODEX_HOME` that does not exist, so the default home is not passed on.
@Test(arguments: ["", "relative/home"])
func usesTheDefaultHomeOtherwise(shellHome: String) async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    let sessions = tree.home.appending(path: ".codex/sessions")
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    try tree.fixture("plus").write(to: sessions.appending(path: "rollout-one.jsonl"))
    let fake = FakeProcessRunner.codex(shellHome: shellHome)
    let limits = try #require(tree.provider(fake, inherited: false).limits)
    #expect(await limits.pushedUpdates().first { _ in true }?.windows.count == 2)
    _ = try await limits.fetch()
    #expect(fake.checks.first?.environment?["CODEX_HOME"] == ProcessInfo.processInfo.environment["CODEX_HOME"])
}

/// FR-36 without anything from the reply: it holds the account ID.
@Test func diagnosticsNeverCarryTheReply() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    let head = ["codex: \(codex)", "Version: codex-cli 0.179.0", "Type: unknown"]
    let idle = tree.provider(.codex())
    #expect(await idle.diagnostics() == head + ["Last limits check: none since launch"])
    _ = try await idle.limits?.fetch()
    #expect(await idle.diagnostics() == head + ["Last limits check: ok"])
    let cancelled = tree.provider(.codex { _ in throw CancellationError() })
    _ = try? await cancelled.limits?.fetch()
    #expect(await cancelled.diagnostics().last == "Last limits check: failed, cancelled")
    for output in [failure(-32603, "x"), failure(-32600, "codex account authentication"), "\(secret)\n"] {
        let provider = tree.provider(.printing(output, exitCode: 1))
        _ = try? await provider.limits?.fetch()
        let lines = await provider.diagnostics()
        #expect(lines.count == 4 && lines[3].hasPrefix("Last limits check: failed, "))
        #expect(!lines.joined().contains(secret))
    }
}
