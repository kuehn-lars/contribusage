import ContribusageCodex
import ContribusageCore
import ContribusageTestSupport
import Foundation
import Testing

struct Rollouts {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let events = FakeFileEvents()
    let reader = FakeFileReader()
    let time = FakeTimeSource(now: Date(timeIntervalSince1970: 1_767_312_000))
    let paths = AppPaths.temporary()
    var calendar = Calendar.current
    var sessions: URL { home.appending(path: "sessions") }

    var provider: CodexProvider { provider(.codex(installed: false)) }

    /// `inherited` is the app's own `CODEX_HOME`.
    func provider(_ runner: FakeProcessRunner, inherited: Bool = true) -> CodexProvider {
        CodexProvider(
            runner: runner, fileEvents: events, fileReader: reader, paths: paths, home: home,
            shell: URL(filePath: "/bin/zsh"), time: time, calendar: calendar, codexHome: inherited ? home : nil)
    }
    func remove() {
        try? FileManager.default.removeItem(at: home)
        try? FileManager.default.removeItem(at: paths.root.deletingLastPathComponent())
    }
}

@Test func availabilityDoesNotRequireABinaryWithLocalRollouts() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    let provider = tree.provider
    #expect(await provider.detectAvailability() == .notInstalled)
    try FileManager.default.createDirectory(at: tree.sessions, withIntermediateDirectories: true)
    guard case .available = await provider.detectAvailability() else {
        Issue.record("A readable sessions folder should work without the CLI")
        return
    }
    #expect(provider.descriptor.id.rawValue == "codex")
}

extension Rollouts {
    var file: URL { sessions.appending(path: "rollout-one.jsonl") }

    func fixture(_ name: String) throws -> Data {
        let root = Bundle.module.resourceURL!.appending(path: "Fixtures/0.179.0")
        return try Data(contentsOf: root.appending(path: "\(name).jsonl"))
    }

    func write(_ data: Data) throws {
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }
}

@Test func observesPlusQuotaAtItsOriginalTime() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    try tree.write(tree.fixture("plus"))
    let provider = tree.provider
    let limits = try #require(provider.limits)
    let report = try #require(await limits.pushedUpdates().first { _ in true })
    #expect(report.provider == .codex)
    #expect(report.windows.map(\.kind) == [.session, .weekly])
    #expect(report.windows.map(\.usedPercent) == [25, 40])
    #expect(report.plan == "Plus")
    #expect(report.windows.map { $0.resetsAt?.timeIntervalSince1970 } == [1_767_243_600, 1_767_830_400])
    #expect(report.observedAt?.timeIntervalSince1970 == 1_767_225_600)
    #expect(report.rawOutput == nil)
    #expect(provider.descriptor.limitsStaleAfter == .seconds(1800))
}

@Test func localQuotaUsesOnlyDeclaredRollouts() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    try tree.write(tree.fixture("activity"))
    let outside = tree.home.appending(path: "rollout-private.jsonl")
    try tree.fixture("plus").write(to: outside)
    try tree.fixture("plus").write(to: tree.sessions.appending(path: "unrelated.jsonl"))
    try FileManager.default.createSymbolicLink(
        at: tree.sessions.appending(path: "rollout-link.jsonl"), withDestinationURL: outside)
    let limits = try #require(tree.provider.limits)
    let updates = limits.pushedUpdates()
    var iterator = updates.makeAsyncIterator()
    #expect(await iterator.next()?.windows == [])
    try tree.write(tree.fixture("weekly-only"))
    tree.events.send([outside, tree.file])
    let report = try #require(await iterator.next())
    #expect(report.windows.map(\.kind) == [.weekly])
    #expect(
        tree.reader.reads.allSatisfy {
            $0.pathComponents == tree.sessions.pathComponents || $0.pathComponents == tree.file.pathComponents
        })
}

@Test func partialTailRotationAndOlderObservations() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    let plus = try tree.fixture("plus")
    let weekly = try tree.fixture("weekly-only")
    let repeated = Data(String(decoding: plus, as: UTF8.self).replacing("00:00:00", with: "00:00:30").utf8)
    try tree.write(plus + repeated + weekly.dropLast())
    let limits = try #require(tree.provider.limits)
    var iterator = limits.pushedUpdates().makeAsyncIterator()
    #expect(await iterator.next()?.observedAt?.timeIntervalSince1970 == 1_767_225_600)
    let handle = try FileHandle(forWritingTo: tree.file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("\n".utf8))
    try handle.close()
    tree.events.send([tree.file])
    #expect(await iterator.next()?.windows.map(\.kind) == [.weekly])
    try tree.write(plus + Data("bad\n".utf8))
    await limits.rescan()
    #expect(await iterator.next()?.windows.map(\.kind) == [.weekly])
    try tree.write(tree.fixture("missing-plan"))
    await limits.rescan()
    #expect(await iterator.next()?.windows.map(\.kind) == [.session, .weekly])
}

/// SPEC §16.4 for the limits check and both consumers of the shared reader.
@Test func conforms() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    try tree.write(tree.fixture("plus"))
    await ProviderConformance.check(
        tree.provider(.codex()),
        neverFinishing: tree.provider(
            .codex { _ in
                try await Task.sleep(for: .seconds(3600))
                throw SourceError.timedOut
            }),
        failing: tree.provider(.codex { _ in throw SourceError.timedOut }), fileEvents: tree.events,
        fileReader: tree.reader,
        readRoots: [tree.sessions, tree.paths.providerFolder(.codex)])
}

@Test func unknownDurationsAndMalformedSlotsAreIndependent() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    let raw = """
        {"timestamp":"2026-01-01T00:00:00Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","primary":{"window_minutes":300,"used_percent":-2},"secondary":{"window_minutes":45,"used_percent":83,"resets_at":"unknown"}}}}
        {"timestamp":"2026-01-01T00:01:00Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"other","primary":{"window_minutes":300,"used_percent":90}}}}
        {"timestamp":"2026-01-01T00:02:00Z","type":"event_msg","payload":{"type":"token_count","rate_limits":null}}
        """
    try tree.write(Data((raw + "\n").utf8))
    let provider = tree.provider
    let limits = try #require(provider.limits)
    let report = try #require(await limits.pushedUpdates().first { _ in true })
    #expect(
        report.windows == [UsageWindow(label: "45", kind: .other, usedPercent: 83, isBelowOne: false, resetsAt: nil)])
    #expect(provider.descriptor.toolText("45").contains("45"))
}

@Test func duplicatePayloadPreservesAgeAndRejectsLateOlderUpdates() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    let plus = try tree.fixture("plus")
    let later = Data(String(decoding: plus, as: UTF8.self).replacing("00:00:00", with: "00:02:00").utf8)
    try tree.write(later + plus)
    let limits = try #require(tree.provider.limits)
    var iterator = limits.pushedUpdates().makeAsyncIterator()
    let initial = try #require(await iterator.next())
    #expect(initial.observedAt?.timeIntervalSince1970 == 1_767_225_600)
    try tree.fixture("weekly-only").write(to: tree.sessions.appending(path: "rollout-other.jsonl"))
    await limits.rescan()
    #expect(await iterator.next() == initial)
}

/// FR-50: the plan is the selected observation's own, whatever its windows; an unverified marker shows nothing.
@Test func planFollowsTheLatestObservation() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    func line(_ minute: Int, _ plan: String, _ limit: String = "codex") -> String {
        """
        {"timestamp":"2026-01-01T00:0\(minute):00Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"\(limit)","plan_type":\(plan),"primary":{"window_minutes":10080,"used_percent":40,"resets_at":1767830400}}}}

        """
    }
    var content = line(0, #""plus""#)
    try tree.write(Data(content.utf8))
    let limits = try #require(tree.provider.limits)
    var iterator = limits.pushedUpdates().makeAsyncIterator()
    #expect(await iterator.next()?.plan == "Plus")
    for (minute, marker) in [#""someone@example.com""#, #""plus""#, "null", #""plus""#, "7"].enumerated() {
        content += line(minute + 1, marker) + line(minute + 1, #""plus""#, "premium")
        try tree.write(Data(content.utf8))
        await limits.rescan()
        let report = try #require(await iterator.next())
        #expect(report.plan == (marker == #""plus""# ? "Plus" : nil), "\(marker)")
        #expect(report.windows.map(\.usedPercent) == [40])
    }
}
