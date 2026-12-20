import ContribusageCore
import ContribusageTestSupport
import Foundation
import Testing
import os

/// SPEC §12, §16.3, FR-10, NFR-18: the coordinator runs polled limits sources through `Schedule`.

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let a = ProviderID(rawValue: "a")
private let b = ProviderID(rawValue: "b")

/// A polled limits source with the probe row of SPEC §12; `fetch` runs for every refresh.
private struct PolledProvider: UsageProvider, LimitsSource {
    let id: ProviderID
    let fetch: @Sendable (ProviderID) async throws -> LimitsReport

    var descriptor: ProviderDescriptor {
        ProviderDescriptor(
            id: id, displayName: "Polled", symbolName: "gauge", heatmapHue: .blue, capabilities: .limits,
            tokenCategories: [],
            limitsPolicy: SchedulePolicy(
                defaultInterval: .seconds(900), minimumInterval: .seconds(300), maximumInterval: .seconds(3600),
                staleAfter: .seconds(1800), manualFloor: .seconds(30), needsNetwork: true))
    }
    var limits: (any LimitsSource)? { self }
    var activity: (any ActivitySource)? { nil }
    func detectAvailability() async -> ProviderAvailability { .available(version: "1") }
    func fetch() async throws -> LimitsReport { try await fetch(id) }
    func pushedUpdates() -> AsyncStream<LimitsReport> { AsyncStream { $0.finish() } }
}

private func report(
    _ id: ProviderID, percent: Double = 5, resetsAt: Date? = nil, observedAt: Date? = nil, plan: String? = nil
) -> LimitsReport {
    LimitsReport(
        provider: id,
        windows: [
            UsageWindow(label: "Week", kind: .weekly, usedPercent: percent, isBelowOne: false, resetsAt: resetsAt)
        ],
        billingNote: nil, insights: nil, rawOutput: nil, observedAt: observedAt, plan: plan)
}

/// Records fetches and state updates.
private final class Log: Sendable {
    private let state = OSAllocatedUnfairLock(
        initialState: (
            fetches: [ProviderID](), running: 0, maxRunning: 0, updates: [(ProviderID, SourceState<LimitsReport>)]()
        ))

    var fetches: [ProviderID] { state.withLock { $0.fetches } }
    var maxRunning: Int { state.withLock { $0.maxRunning } }
    var updates: [(ProviderID, SourceState<LimitsReport>)] { state.withLock { $0.updates } }

    func fetch(_ id: ProviderID, pause: Duration = .zero, resetsAt: Date? = nil) async throws -> LimitsReport {
        state.withLock {
            $0.fetches.append(id)
            $0.running += 1
            $0.maxRunning = max($0.maxRunning, $0.running)
        }
        try? await Task.sleep(for: pause)
        state.withLock { $0.running -= 1 }
        return report(id, resetsAt: resetsAt)
    }

    func record(_ id: ProviderID, _ update: SourceState<LimitsReport>) {
        state.withLock { $0.updates.append((id, update)) }
    }
}

private func coordinator(
    _ providers: [any UsageProvider], enabled: Set<ProviderID>? = nil, paths: AppPaths = .temporary(),
    time: FakeTimeSource = FakeTimeSource(now: start), log: Log, github: RefreshCoordinator<Int>.Job<Int>? = nil,
    notifications: RefreshCoordinator<Int>.Notifications? = nil,
    limitsInterval: @escaping @Sendable (ProviderID) -> Duration? = { _ in nil }
) -> RefreshCoordinator<Int> {
    RefreshCoordinator(
        registry: ProviderRegistry(
            providers: providers, enabledIDs: enabled ?? Set(providers.map(\.descriptor.id)), time: time),
        paths: paths, time: time, github: github, notifications: notifications, limitsInterval: limitsInterval,
        onUpdate: { log.record($0, $1) })
}

/// NFR-18, SPEC §12 rule 5: two overlapping passes still run one fetch at a time, in registry order.
@Test func dueSourcesRunOneAtATimeInRegistryOrder() async {
    let log = Log()
    let coordinator = coordinator(
        [b, a].map { id in PolledProvider(id: id) { try await log.fetch($0, pause: .milliseconds(50)) } }, log: log)

    async let first = coordinator.runDue()
    async let second = coordinator.runDue()
    _ = await (first, second)

    #expect(log.fetches == [b, a])
    #expect(log.maxRunning == 1)
}

/// SPEC §12 rule 6, also for manual refresh; a push-only source (no policy) is never polled either.
@Test func disabledAndPushOnlySourcesAreNeverScheduled() async {
    let log = Log()
    let pushOnly = FakeProvider(fetch: { try await log.fetch(.fake) })
    let coordinator = coordinator(
        [
            PolledProvider(id: a) { try await log.fetch($0) }, PolledProvider(id: b) { try await log.fetch($0) },
            pushOnly,
        ],
        enabled: [a, .fake], log: log)

    _ = await coordinator.runDue()
    await coordinator.refreshNow()

    #expect(log.fetches == [a])
}

/// FR-10: the last success survives a restart, shows at once as `cache` and keeps its schedule.
@Test func aSuccessIsPersistedAndShownOnLaunch() async {
    let paths = AppPaths.temporary()
    let time = FakeTimeSource(now: start)
    let log = Log()
    let first = coordinator([PolledProvider(id: a) { try await log.fetch($0) }], paths: paths, time: time, log: log)
    _ = await first.runDue()
    await first.restore()  // `start()` again, after enabling a provider
    guard case (a, .loaded(let fresh))? = log.updates.last else {
        Issue.record("no snapshot: \(log.updates)")
        return
    }
    #expect(fresh.origin == .poll)

    time.advance(by: .seconds(60))
    let relaunchLog = Log()
    let relaunched = coordinator(
        [PolledProvider(id: a) { try await relaunchLog.fetch($0) }], paths: paths, time: time, log: relaunchLog)
    await relaunched.restore()
    let next = await relaunched.runDue()

    guard case (a, .loaded(let snapshot))? = relaunchLog.updates.first else {
        Issue.record("no restored snapshot: \(relaunchLog.updates)")
        return
    }
    #expect(snapshot.origin == .cache)
    #expect(snapshot.fetchedAt == start)
    #expect(snapshot.value == report(a))
    #expect(relaunchLog.fetches.isEmpty)
    #expect(next == start + 900)
}

/// FR-15, US-3: a fetched report is planned and delivered; the sent keys survive a restart, a cached report sends nothing.
@Test func notificationsAreSentOnceAcrossARestart() async {
    let paths = AppPaths.temporary()
    let time = FakeTimeSource(now: start)
    let sent = OSAllocatedUnfairLock(initialState: [String]())
    let notifications = RefreshCoordinator<Int>.Notifications(
        settings: { NotificationPlanner.Settings(thresholds: [50]) },
        deliver: { notes in sent.withLock { $0 += notes.map(\.title) } })
    let provider = PolledProvider(id: a) { report($0, percent: 60) }
    _ = await coordinator([provider], paths: paths, time: time, log: Log(), notifications: notifications).runDue()
    #expect(sent.withLock { $0 } == ["Polled: Week at 50 %"])

    time.advance(by: .seconds(3600))
    let relaunched = coordinator([provider], paths: paths, time: time, log: Log(), notifications: notifications)
    await relaunched.restore()
    _ = await relaunched.runDue()
    #expect(sent.withLock { $0 }.count == 1)
}

/// US-11: a push-only source's report shows as `push`, is planned for notifications and persisted like a fetched one.
@Test func aPushedReportIsShownNotifiedAndPersisted() async throws {
    let paths = AppPaths.temporary()
    let log = Log()
    let sent = OSAllocatedUnfairLock(initialState: [String]())
    let notifications = RefreshCoordinator<Int>.Notifications(
        settings: { NotificationPlanner.Settings(thresholds: [50]) },
        deliver: { notes in sent.withLock { $0 += notes.map(\.title) } })
    let pushing = coordinator([FakeProvider()], paths: paths, log: log, notifications: notifications)
    await pushing.start()
    for _ in 0..<200 where log.updates.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    await pushing.stop()

    guard case (.fake, .loaded(let snapshot))? = log.updates.first else {
        Issue.record("no pushed snapshot: \(log.updates)")
        return
    }
    #expect(snapshot.origin == .push)
    #expect(snapshot.value.windows.map(\.usedPercent) == [62])
    #expect(sent.withLock { $0 } == ["Fake Tool: This week at 50 %"])

    let relaunchLog = Log()
    await coordinator([FakeProvider()], paths: paths, log: relaunchLog).restore()
    guard case (.fake, .loaded(let restored))? = relaunchLog.updates.first else {
        Issue.record("no restored snapshot: \(relaunchLog.updates)")
        return
    }
    #expect(restored.origin == .cache)
}

/// SPEC §11.6: an interval setting replaces the default interval, clamped to the policy's bounds.
@Test(arguments: [(Duration.seconds(600), 600.0), (.seconds(60), 300), (.seconds(7200), 3600)])
func anIntervalSettingReplacesTheDefault(setting: Duration, expected: TimeInterval) async {
    let coordinator = coordinator(
        [PolledProvider(id: a) { try await Log().fetch($0) }], log: Log(), limitsInterval: { $0 == a ? setting : nil })
    #expect(await coordinator.runDue() == start + expected)
    #expect(await coordinator.runDue() == start + expected)  // nothing was due
}

@Test func gitHubsIntervalSettingIsClampedToo() async {
    let github = RefreshCoordinator<Int>.Job(
        policy: gitHubPolicy, origin: .github, fetch: { 1 }, onUpdate: { _ in }, interval: { .seconds(24 * 3600) })
    #expect(await coordinator([], log: Log(), github: github).runDue() == start + 6 * 3600)
}

/// SPEC §11.6 "reset caches": the snapshots go and every source runs again; the notification keys stay (FR-15).
@Test func resettingTheCachesRefetchesButSendsNothingTwice() async {
    let paths = AppPaths.temporary()
    let log = Log()
    let sent = OSAllocatedUnfairLock(initialState: 0)
    let notifications = RefreshCoordinator<Int>.Notifications(
        settings: { NotificationPlanner.Settings(thresholds: [50]) },
        deliver: { notes in sent.withLock { $0 += notes.count } })
    let reset = coordinator(
        [
            PolledProvider(id: a) {
                _ = try await log.fetch($0)
                return report($0, percent: 60)
            }
        ], paths: paths,
        log: log, notifications: notifications)
    _ = await reset.runDue()

    await reset.resetCaches()

    #expect(log.fetches == [a, a])
    #expect(sent.withLock { $0 } == 1)
    let loading = log.updates.filter { if case .loading(nil) = $0.1 { true } else { false } }.map(\.0)
    #expect(loading == [a, a])  // the first run and the one after the reset
}

/// SPEC §13: a failure keeps the previous snapshot and backs off.
@Test func aFailureKeepsThePreviousSnapshotAndBacksOff() async {
    let time = FakeTimeSource(now: start)
    let fail = OSAllocatedUnfairLock(initialState: false)
    let log = Log()
    let coordinator = coordinator(
        [
            PolledProvider(id: a) {
                if fail.withLock({ $0 }) { throw SourceError.timedOut }
                return try await log.fetch($0)
            }
        ], time: time, log: log)
    _ = await coordinator.runDue()

    fail.withLock { $0 = true }
    time.advance(by: .seconds(900))
    let next = await coordinator.runDue()

    guard case (a, .failed(.timedOut, let previous?))? = log.updates.last else {
        Issue.record("no failure: \(log.updates)")
        return
    }
    #expect(previous.fetchedAt == start)
    #expect(next == time.now + 1800)
}

/// SPEC §13: API key billing is `notConfigured` and checked again after 6 h, not on the backoff schedule.
@Test func unsupportedPlanIsNotConfiguredAndRecheckedAfterSixHours() async {
    let log = Log()
    let coordinator = coordinator(
        [PolledProvider(id: a) { _ in throw SourceError.unsupportedPlan(note: "API Usage Billing") }], log: log)

    let next = await coordinator.runDue()

    guard case (a, .notConfigured(.unsupportedPlan(note: "API Usage Billing")))? = log.updates.last else {
        Issue.record("not unsupported: \(log.updates)")
        return
    }
    #expect(next == start + 6 * 3600)
}

/// SPEC §12 rule 2, §13 "auto on reconnect": offline marks a network source without running it; reconnecting runs it
/// at once, not at its next interval.
@Test func offlineMarksTheSourceAndReconnectingRunsIt() async {
    let time = FakeTimeSource(now: start)
    let log = Log()
    let coordinator = coordinator([PolledProvider(id: a) { try await log.fetch($0) }], time: time, log: log)
    _ = await coordinator.runDue()

    time.advance(by: .seconds(60))
    await coordinator.update(ScheduleConditions(isOnline: false))
    #expect(await coordinator.runDue() == nil)
    guard case (a, .failed(.offline, _?))? = log.updates.last else {
        Issue.record("not offline: \(log.updates)")
        return
    }
    #expect(log.fetches == [a])
    await coordinator.update(ScheduleConditions())
    #expect(await coordinator.runDue() == start + 60 + 900)
    #expect(log.fetches == [a, a])
    guard case (a, .loaded)? = log.updates.last else {
        Issue.record("still offline: \(log.updates)")
        return
    }
}

/// SPEC §12 rule 4.
@Test func manualRefreshRunsEarlyButNotWithinTheFloor() async {
    let time = FakeTimeSource(now: start)
    let log = Log()
    let coordinator = coordinator([PolledProvider(id: a) { try await log.fetch($0) }], time: time, log: log)
    _ = await coordinator.runDue()

    time.advance(by: .seconds(10))
    await coordinator.refreshNow()
    #expect(log.fetches == [a])

    time.advance(by: .seconds(20))
    _ = await coordinator.runDue()
    #expect(log.fetches == [a, a])
}

/// SPEC §13: a missing tool is `notConfigured`, an untyped error `providerSpecific`; both back off.
@Test func missingToolAndUntypedErrorsMapAndBackOff() async {
    let log = Log()
    let coordinator = coordinator(
        [
            PolledProvider(id: a) { _ in throw SourceError.toolNotFound },
            PolledProvider(id: b) { _ in throw URLError(.cannotFindHost) },
        ], log: log)

    let next = await coordinator.runDue()

    guard case (a, .notConfigured(.toolNotInstalled))? = log.updates.first(where: { $0.0 == a && !isLoading($0.1) }),
        case (b, .failed(.providerSpecific(code: "unexpected", _), nil))? = log.updates.last
    else {
        Issue.record("unexpected states: \(log.updates)")
        return
    }
    #expect(next == start + 1800)
}

/// SPEC §12 "popover opened and data older than 5 min": younger data is left alone, and the trigger does not linger.
@Test func openingThePopoverRefreshesDataOlderThanTheMinimumInterval() async {
    let time = FakeTimeSource(now: start)
    let log = Log()
    let coordinator = coordinator([PolledProvider(id: a) { try await log.fetch($0) }], time: time, log: log)
    _ = await coordinator.runDue()

    time.advance(by: .seconds(240))
    await coordinator.popoverOpened()
    time.advance(by: .seconds(120))
    _ = await coordinator.runDue()
    #expect(log.fetches == [a])

    await coordinator.popoverOpened()
    #expect(log.fetches == [a, a])
}

/// FR-11: a window's reset brings the next refresh forward once, but not within the minimum interval.
@Test func aWindowsResetSchedulesOneRefresh() async {
    let time = FakeTimeSource(now: start)
    let log = Log()
    let coordinator = coordinator(
        [
            PolledProvider(id: a) { try await log.fetch($0, resetsAt: start + 600) },
            PolledProvider(id: b) { try await log.fetch($0, resetsAt: start + 60) },
        ], time: time, log: log)

    #expect(await coordinator.runDue() == start + 300)
    time.advance(by: .seconds(300))
    #expect(await coordinator.runDue() == start + 600)
    time.advance(by: .seconds(300))
    #expect(await coordinator.runDue() == start + 300 + 900)
    #expect(log.fetches == [a, b, b, a])
}

/// SPEC §12 GitHub row, with a value the core cannot name standing in for `GitHubReport`.
private let gitHubPolicy = SchedulePolicy(
    defaultInterval: .seconds(1800), minimumInterval: .seconds(600), maximumInterval: .seconds(6 * 3600),
    staleAfter: .seconds(7200), manualFloor: .seconds(30), needsNetwork: true)

/// Answers GitHub fetches with `answer` and records the states.
private final class GitHubLog: Sendable {
    private let state = OSAllocatedUnfairLock(
        initialState: (answer: Result<Int, SourceError>.success(1), fetches: 0, updates: [SourceState<Int>]()))

    var fetches: Int { state.withLock { $0.fetches } }
    var last: SourceState<Int>? { state.withLock { $0.updates.last } }
    func answer(_ answer: Result<Int, SourceError>) { state.withLock { $0.answer = answer } }

    var job: RefreshCoordinator<Int>.Job<Int> {
        RefreshCoordinator.Job(
            policy: gitHubPolicy, origin: .github,
            fetch: {
                try self.state.withLock {
                    $0.fetches += 1
                    return $0.answer
                }.get()
            },
            onUpdate: { update in self.state.withLock { $0.updates.append(update) } })
    }
}

/// ADR-018: GitHub runs in the same passes, persists next to the limits and shows on launch as `cache`.
@Test func gitHubRunsInThePassesAndIsRestored() async {
    let paths = AppPaths.temporary()
    let time = FakeTimeSource(now: start)
    let github = GitHubLog()
    let first = coordinator(
        [PolledProvider(id: a) { try await Log().fetch($0) }], paths: paths, time: time, log: Log(), github: github.job)
    #expect(await first.runDue() == start + 900)
    guard case .loaded(let fresh)? = github.last else {
        Issue.record("not loaded: \(String(describing: github.last))")
        return
    }
    #expect(fresh.origin == .github)
    #expect(fresh.value == 1)

    let relaunched = GitHubLog()
    let log = Log()
    let second = coordinator(
        [PolledProvider(id: a) { try await log.fetch($0) }], paths: paths, time: time, log: log,
        github: relaunched.job)
    await second.restore()
    guard case .loaded(let cached)? = relaunched.last, case (a, .loaded)? = log.updates.last else {
        Issue.record("not restored: \(String(describing: relaunched.last)), \(log.updates)")
        return
    }
    #expect(cached.origin == .cache)
    #expect(cached.fetchedAt == start)
    #expect(await second.runDue() == start + 900)
    #expect(relaunched.fetches == 0)
}

/// SPEC §12, §8.4.3: no token and 401 stop automatic runs, offline included; Retry and a token change run it again.
@Test(arguments: [Result<Int, SourceError>.failure(.tokenMissing), .failure(.unauthorized)])
func aMissingOrRejectedTokenWaitsForTheUser(answer: Result<Int, SourceError>) async {
    let paths = AppPaths.temporary()
    let time = FakeTimeSource(now: start)
    let github = GitHubLog()
    github.answer(answer)
    let coordinator = coordinator([], paths: paths, time: time, log: Log(), github: github.job)
    #expect(await coordinator.runDue() == nil)
    #expect(isWaiting(github.last))

    await coordinator.update(ScheduleConditions(isOnline: false))
    time.advance(by: .seconds(7 * 3600))
    #expect(await coordinator.runDue() == nil)
    await coordinator.update(ScheduleConditions())
    #expect(await coordinator.runDue() == nil)
    #expect(github.fetches == 1)
    #expect(isWaiting(github.last))

    await coordinator.refreshNow()
    #expect(github.fetches == 2)

    github.answer(.success(2))
    await coordinator.gitHubTokenChanged()
    #expect(github.fetches == 3)
    guard case .loaded(let snapshot)? = github.last else {
        Issue.record("not loaded: \(String(describing: github.last))")
        return
    }
    #expect(snapshot.value == 2)
}

/// `start()` again (a provider was enabled) shows cached snapshots only where nothing is shown yet: a rejected token
/// keeps waiting for the user instead of turning back into its old snapshot.
@Test func startingAgainKeepsARejectedToken() async {
    let time = FakeTimeSource(now: start)
    let github = GitHubLog()
    let coordinator = coordinator([], time: time, log: Log(), github: github.job)
    _ = await coordinator.runDue()
    github.answer(.failure(.unauthorized))
    time.advance(by: .seconds(60))
    await coordinator.refreshNow()

    await coordinator.restore()

    guard case .failed(.unauthorized, previous: _?)? = github.last else {
        Issue.record("token no longer rejected: \(String(describing: github.last))")
        return
    }
    time.advance(by: .seconds(3600))
    _ = await coordinator.runDue()
    #expect(github.fetches == 2)
}

/// A removed token drops the old account's data from memory and from `state.json`.
@Test func removingTheTokenForgetsTheSnapshot() async {
    let paths = AppPaths.temporary()
    let github = GitHubLog()
    let first = coordinator([], paths: paths, log: Log(), github: github.job)
    _ = await first.runDue()

    github.answer(.failure(.tokenMissing))
    await first.gitHubTokenChanged()
    guard case .notConfigured(.githubTokenMissing)? = github.last else {
        Issue.record("still configured: \(String(describing: github.last))")
        return
    }

    let relaunched = GitHubLog()
    await coordinator([], paths: paths, log: Log(), github: relaunched.job).restore()
    #expect(relaunched.last == nil)
}

/// SPEC §12, §13 "retrying at 15:04": a rate limit runs again at its reset, neither earlier nor later.
@Test func aRateLimitWaitsForItsReset() async {
    let time = FakeTimeSource(now: start)
    let github = GitHubLog()
    github.answer(.failure(.rateLimited(until: start + 120)))
    let coordinator = coordinator([], time: time, log: Log(), github: github.job)
    #expect(await coordinator.runDue() == start + 120)

    time.advance(by: .seconds(60))
    await coordinator.refreshNow()
    await coordinator.popoverOpened()
    #expect(github.fetches == 1)

    github.answer(.success(1))
    time.advance(by: .seconds(60))
    #expect(await coordinator.runDue() == start + 120 + 1800)
    #expect(github.fetches == 2)
}

/// Being offline does not replace a rate limit: reconnecting before the reset still waits for it.
@Test func aRateLimitOutlastsBeingOffline() async {
    let time = FakeTimeSource(now: start)
    let github = GitHubLog()
    github.answer(.failure(.rateLimited(until: start + 3600)))
    let coordinator = coordinator([], time: time, log: Log(), github: github.job)
    _ = await coordinator.runDue()

    await coordinator.update(ScheduleConditions(isOnline: false))
    _ = await coordinator.runDue()
    time.advance(by: .seconds(60))
    await coordinator.update(ScheduleConditions())
    #expect(await coordinator.runDue() == start + 3600)
    #expect(github.fetches == 1)
    guard case .failed(.rateLimited, _)? = github.last else {
        Issue.record("rate limit replaced: \(String(describing: github.last))")
        return
    }
}

private func isWaiting(_ state: SourceState<Int>?) -> Bool {
    switch state {
    case .notConfigured(.githubTokenMissing)?, .failed(.unauthorized, nil)?: true
    default: false
    }
}

private func isLoading(_ state: SourceState<LimitsReport>) -> Bool {
    if case .loading = state { true } else { false }
}

/// FR-46: GitHub runs only while something uses it; wanted again, it runs what is due at once.
@Test func gitHubRunsOnlyWhileWanted() async {
    let github = GitHubLog()
    let coordinator = coordinator([], log: Log(), github: github.job)
    await coordinator.setGitHubWanted(false)
    #expect(await coordinator.runDue() == nil)
    await coordinator.refreshNow()
    #expect(github.fetches == 0)
    await coordinator.setGitHubWanted(true)
    #expect(github.fetches == 1)
}

private struct LocalProvider: UsageProvider, LimitsSource {
    let descriptor = ProviderDescriptor(
        id: a, displayName: "Local", symbolName: "terminal", heatmapHue: .blue, capabilities: .limits,
        tokenCategories: [], limitsPolicy: nil, limitsStaleAfter: .seconds(1800),
        toolText: { _ in "Translated week" })
    var availability = ProviderAvailability.available(version: "1")
    let updates = AsyncStream.makeStream(of: LimitsReport.self)
    let rescans = OSAllocatedUnfairLock(initialState: 0)

    var limits: (any LimitsSource)? { self }
    var activity: (any ActivitySource)? { nil }
    func detectAvailability() async -> ProviderAvailability { availability }
    func fetch() async throws -> LimitsReport { throw SourceError.toolNotFound }
    func pushedUpdates() -> AsyncStream<LimitsReport> { updates.stream }
    func rescan() async { rescans.withLock { $0 += 1 } }
}

@Test func datedPushPreservesAgeAcrossRelaunchAndRejectsReplays() async throws {
    let paths = AppPaths.temporary()
    let source = LocalProvider()
    let log = Log()
    let notes = RefreshCoordinator<Int>.Notifications(
        settings: { NotificationPlanner.Settings(thresholds: [50]) },
        deliver: { _ in Issue.record("historical data must not alert") })
    let original = report(a, percent: 60, observedAt: start - 2000)
    source.updates.continuation.yield(original)
    let first = coordinator([source], paths: paths, log: log, notifications: notes)
    await first.start()
    for _ in 0..<200 where log.updates.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    await first.stop()
    let snapshot = try #require(log.updates.first?.1.snapshot)
    #expect(snapshot.fetchedAt == start - 2000)
    #expect(snapshot.isStale(at: start, after: try #require(source.descriptor.limitsStaleAfter)))

    let next = LocalProvider()
    let relaunched = coordinator([next], paths: paths, log: log, notifications: notes)
    await relaunched.start()
    next.updates.continuation.yield(emptyLimits)
    next.updates.continuation.yield(report(a, percent: 80, observedAt: start - 3000))
    next.updates.continuation.yield(report(a, percent: 80, observedAt: start - 2000))
    next.updates.continuation.yield(report(a, percent: 60, observedAt: start - 1000))
    next.updates.continuation.yield(report(a, percent: 20, observedAt: start))
    for _ in 0..<200 where log.updates.last?.1.snapshot?.value.windows.first?.usedPercent != 20 {
        try await Task.sleep(for: .milliseconds(10))
    }
    await relaunched.stop()
    #expect(log.updates.count == 3)
    #expect(log.updates.last?.1.snapshot?.value.windows.first?.usedPercent == 20)
    #expect(log.updates.compactMap { $0.1.snapshot?.origin } == [.push, .cache, .push])
    #expect(log.updates.compactMap { $0.1.snapshot?.fetchedAt } == [start - 2000, start - 2000, start])
}

private let emptyLimits = LimitsReport(provider: a, windows: [], billingNote: nil, insights: nil, rawOutput: nil)

@Test(arguments: [ProviderAvailability.available(version: "1"), .notInstalled])
func emptyPushDistinguishesMissingToolFromMissingSample(availability: ProviderAvailability) async throws {
    let source = LocalProvider(availability: availability)
    let log = Log()
    let coordinator = coordinator([source], log: log)
    source.updates.continuation.yield(emptyLimits)
    await coordinator.start()
    for _ in 0..<200 where log.updates.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    await coordinator.stop()
    guard case .notConfigured(let reason)? = log.updates.first?.1 else {
        Issue.record("missing availability state")
        return
    }
    #expect(reason == (availability == .notInstalled ? .toolNotInstalled : .noLocalLimits))
}

@Test func rescanPushOnlySourcesOnWakeManualRefreshAndCacheResetWhileEnabled() async {
    let source = LocalProvider()
    let time = FakeTimeSource(now: start)
    let registry = ProviderRegistry(providers: [source], enabledIDs: [a], time: time)
    let coordinator = RefreshCoordinator<Int>(
        registry: registry, paths: .temporary(), time: time, github: nil, onUpdate: { _, _ in })
    await coordinator.start()
    await coordinator.update(ScheduleConditions(isOnline: false))
    #expect(source.rescans.withLock { $0 } == 0)
    await coordinator.update(ScheduleConditions(isOnline: false, lastWake: start))
    await coordinator.update(ScheduleConditions(isOnline: false, lastWake: start))
    #expect(source.rescans.withLock { $0 } == 1)
    await coordinator.refreshNow()
    #expect(source.rescans.withLock { $0 } == 2)
    await coordinator.resetCaches()
    #expect(source.rescans.withLock { $0 } == 3)
    await registry.setEnabled(a, false)
    await coordinator.start()
    await coordinator.refreshNow()
    await coordinator.update(ScheduleConditions(lastWake: start + 5))
    #expect(source.rescans.withLock { $0 } == 3)
    await coordinator.stop()
}

/// SPEC §8.5.4: only an observation made while the app watches can alert; FR-15 holds across a restart.
@Test func datedPushesAlertOnlyOnLiveObservations() async throws {
    let paths = AppPaths.temporary()
    let time = FakeTimeSource(now: start)
    let sent = OSAllocatedUnfairLock(initialState: [String]())
    let notes = RefreshCoordinator<Int>.Notifications(
        settings: { NotificationPlanner.Settings(thresholds: [50, 90], notifyOnReset: true) },
        deliver: { notes in sent.withLock { $0 += notes.map(\.title) } })
    let reset = start + 3600

    /// Runs the app until it has shown the last of `reports`.
    func run(_ reports: [LimitsReport]) async throws {
        let source = LocalProvider()
        let log = Log()
        let coordinator = coordinator([source], paths: paths, time: time, log: log, notifications: notes)
        await coordinator.start()
        time.advance(by: .seconds(600))
        for report in reports { source.updates.continuation.yield(report) }
        for _ in 0..<200 where log.updates.last?.1.snapshot?.value != reports.last {
            try await Task.sleep(for: .milliseconds(10))
        }
        await coordinator.stop()
        #expect(log.updates.last?.1.snapshot?.value == reports.last)
    }

    // The initial scan, then a window that has already ended.
    try await run([
        report(a, percent: 95, resetsAt: reset, observedAt: start - 60),
        report(a, percent: 99, resetsAt: start + 60, observedAt: start + 30),
    ])
    #expect(sent.withLock { $0 }.isEmpty)

    // Live, then an older one and a replay, which change nothing.
    let live = report(a, percent: 55, resetsAt: reset, observedAt: start + 700)
    let late = report(a, percent: 95, resetsAt: reset, observedAt: start + 650)
    let newest = report(a, percent: 56, resetsAt: reset, observedAt: start + 710)
    try await run([live, late, live, newest])
    #expect(sent.withLock { $0 } == ["Local: Translated week at 50 %"])

    // Relaunched: the history stays silent, and so does the threshold already sent in this cycle.
    try await run([
        report(a, percent: 96, resetsAt: reset, observedAt: start + 1100),
        report(a, percent: 57, resetsAt: reset, observedAt: start + 1300),
    ])
    #expect(sent.withLock { $0 }.count == 1)

    // A later observation in the next cycle.
    try await run([report(a, percent: 92, resetsAt: reset + 18_000, observedAt: start + 1900)])
    #expect(
        sent.withLock { $0 }.dropFirst() == ["Local: Translated week has reset", "Local: Translated week at 90 %"])
}

/// FR-50: a new plan with unchanged windows shows, survives a relaunch and sends nothing.
@Test func aPlanChangeShowsWithoutANotification() async throws {
    let paths = AppPaths.temporary()
    let source = LocalProvider()
    let log = Log()
    let notes = RefreshCoordinator<Int>.Notifications(
        settings: { NotificationPlanner.Settings(thresholds: [50]) },
        deliver: { _ in Issue.record("a plan change must not alert") })
    let coordinator = coordinator([source], paths: paths, log: log, notifications: notes)
    await coordinator.start()
    source.updates.continuation.yield(report(a, percent: 80, observedAt: start - 10, plan: "Plus"))
    source.updates.continuation.yield(report(a, percent: 80, observedAt: start + 10, plan: "Other"))
    source.updates.continuation.yield(report(a, percent: 80, observedAt: start + 20))
    for _ in 0..<200 where log.updates.count < 3 { try await Task.sleep(for: .milliseconds(10)) }
    await coordinator.stop()
    #expect(log.updates.map { $0.1.snapshot?.value.plan } == ["Plus", "Other", nil])
}

/// FR-50: a cached report from before the plan field still decodes.
@Test func limitsReportDecodesWithoutAPlan() throws {
    let json = #"{"provider":"codex","windows":[]}"#
    #expect(try JSONDecoder().decode(LimitsReport.self, from: Data(json.utf8)).plan == nil)
}

/// SPEC §8.5.4: a source that is polled and pushed, like Codex; `fetch` answers each poll.
private struct PolledAndPushed: UsageProvider, LimitsSource {
    let descriptor = ProviderDescriptor(
        id: a, displayName: "Both", symbolName: "terminal", heatmapHue: .blue, capabilities: .limits,
        tokenCategories: [],
        limitsPolicy: SchedulePolicy(
            defaultInterval: .seconds(300), minimumInterval: .seconds(60), maximumInterval: .seconds(3600),
            staleAfter: .seconds(1800), manualFloor: .seconds(30), needsNetwork: true),
        limitsWithoutTool: true)
    let updates = AsyncStream.makeStream(of: LimitsReport.self)
    let rescans = OSAllocatedUnfairLock(initialState: 0)
    let poll: @Sendable () async throws -> LimitsReport

    var limits: (any LimitsSource)? { self }
    var activity: (any ActivitySource)? { nil }
    func detectAvailability() async -> ProviderAvailability { .available(version: "1") }
    func fetch() async throws -> LimitsReport { try await poll() }
    func pushedUpdates() -> AsyncStream<LimitsReport> { updates.stream }
    func rescan() async { rescans.withLock { $0 += 1 } }
}

extension Log {
    fileprivate var last: SourceState<LimitsReport>? { updates.last?.1 }

    /// Waits until a state matches; records an issue if none does within 2 s.
    fileprivate func waitFor(
        _ what: String, sourceLocation: SourceLocation = #_sourceLocation,
        _ matches: (SourceState<LimitsReport>) -> Bool
    ) async {
        for _ in 0..<200 {
            if let last, matches(last) { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("never \(what): \(updates)", sourceLocation: sourceLocation)
    }
}

extension SourceState<LimitsReport> {
    fileprivate var percent: Double? { snapshot?.value.windows.first?.usedPercent }
    fileprivate var error: SourceError? { if case .failed(let error, _) = self { error } else { nil } }
}

@Test func theNewestOfPollAndPushWins() async {
    let time = FakeTimeSource(now: start)
    let log = Log()
    let source = PolledAndPushed { report(a, percent: 40) }
    let coordinator = coordinator([source], time: time, log: log)
    await coordinator.start()
    await log.waitFor("polled") { $0.percent == 40 && !isLoading($0) }

    time.advance(by: .seconds(120))
    source.updates.continuation.yield(emptyLimits)
    source.updates.continuation.yield(report(a, percent: 30, observedAt: start - 60))
    source.updates.continuation.yield(report(a, percent: 43, observedAt: start + 120))
    await log.waitFor("pushed") { $0.percent == 43 }
    #expect(!log.updates.contains { $0.1.percent == 30 || $0.1.snapshot?.value.windows.isEmpty == true })

    // The push postpones the poll to 300 s after it, and the poll replaces it.
    time.advance(by: .seconds(200))
    #expect(await coordinator.runDue() == start + 420)
    #expect(log.last?.percent == 43)
    time.advance(by: .seconds(100))
    await coordinator.runDue()
    #expect(log.last?.percent == 40)
    #expect(log.last?.snapshot?.fetchedAt == start + 420)
    await coordinator.stop()
}

/// SPEC §8.5.5: a failed poll, a missing tool included, keeps the last limits, and the files keep updating them.
@Test(arguments: [SourceError.timedOut, .toolNotFound, .notLoggedIn])
func pushesOutliveAFailingPoll(error: SourceError) async {
    let time = FakeTimeSource(now: start)
    let log = Log()
    let source = PolledAndPushed { throw error }
    let coordinator = coordinator([source], time: time, log: log)
    await coordinator.start()
    await log.waitFor("failed") { $0.snapshot == nil && !isLoading($0) }
    source.updates.continuation.yield(emptyLimits)
    let failed = log.updates.count

    time.advance(by: .seconds(60))
    source.updates.continuation.yield(report(a, percent: 43, observedAt: start + 50))
    await log.waitFor("pushed") { $0.percent == 43 && $0.error == nil }
    #expect(log.updates.count == failed + 1, "the empty push changed the state")

    time.advance(by: .seconds(40))  // past the manual floor, which a push starts too
    await coordinator.refreshNow()
    #expect(log.last?.error == error)
    #expect(log.last?.percent == 43)
    #expect(log.last?.snapshot?.fetchedAt == start + 50)

    // The same quota observed again later is proof enough to clear the error.
    time.advance(by: .seconds(10))
    source.updates.continuation.yield(report(a, percent: 43, observedAt: start + 105))
    await log.waitFor("recovered") { $0.error == nil && $0.snapshot?.fetchedAt == start + 105 }
    await coordinator.stop()
}

/// A push that lands while a poll is failing is not rolled back to what the poll started from.
@Test func aPushDuringAFailingPollStays() async {
    let time = FakeTimeSource(now: start)
    let log = Log()
    let gate = AsyncStream.makeStream(of: Void.self)
    let source = PolledAndPushed {
        for await _ in gate.stream { break }
        throw SourceError.timedOut
    }
    let coordinator = coordinator([source], time: time, log: log)
    await coordinator.start()
    await log.waitFor("loading") { isLoading($0) }
    time.advance(by: .seconds(5))
    source.updates.continuation.yield(report(a, percent: 43, observedAt: start + 5))
    await log.waitFor("pushed") { $0.percent == 43 }
    gate.continuation.yield()
    await log.waitFor("failed") { $0.error == .timedOut }
    #expect(log.last?.percent == 43)
    await coordinator.stop()
}

/// FR-15 across both ways in: one note per threshold and cycle.
@Test func pollAndPushShareTheirNotifications() async {
    let time = FakeTimeSource(now: start)
    let log = Log()
    let sent = OSAllocatedUnfairLock(initialState: 0)
    let notes = RefreshCoordinator<Int>.Notifications(
        settings: { NotificationPlanner.Settings(thresholds: [50]) },
        deliver: { notes in sent.withLock { $0 += notes.count } })
    let reset = start + 7200
    let source = PolledAndPushed { report(a, percent: 60, resetsAt: reset) }
    let coordinator = coordinator([source], time: time, log: log, notifications: notes)
    await coordinator.start()
    await log.waitFor("polled") { $0.percent == 60 && !isLoading($0) }
    time.advance(by: .seconds(60))
    source.updates.continuation.yield(report(a, percent: 61, resetsAt: reset, observedAt: start + 60))
    await log.waitFor("pushed") { $0.percent == 61 }
    await coordinator.stop()
    #expect(sent.withLock { $0 } == 1)
}

/// SPEC §8.5.4: the files are re-read on wake and manual refresh although the source is polled.
@Test func aPolledSourceRescansItsPushesToo() async {
    let source = PolledAndPushed { report(a) }
    let coordinator = coordinator([source], log: Log())
    await coordinator.refreshNow()
    await coordinator.update(ScheduleConditions(lastWake: start))
    #expect(source.rescans.withLock { $0 } == 2)
}

/// Offline, the same quota pushed again is no news and does not flip the state.
@Test func offlineRepeatsDoNotFlipTheState() async {
    let time = FakeTimeSource(now: start)
    let log = Log()
    let source = PolledAndPushed { report(a, percent: 40) }
    let coordinator = coordinator([source], time: time, log: log)
    await coordinator.update(ScheduleConditions(isOnline: false))
    source.updates.continuation.yield(report(a, percent: 43, observedAt: start - 10))
    await coordinator.start()
    await log.waitFor("offline") { $0.error == .offline }
    time.advance(by: .seconds(60))
    let before = log.updates.count
    source.updates.continuation.yield(report(a, percent: 43, observedAt: start + 30))
    source.updates.continuation.yield(report(a, percent: 44, observedAt: start + 40))
    await log.waitFor("new quota") { $0.percent == 44 }
    #expect(log.updates.count == before + 1)
    await coordinator.stop()
}
