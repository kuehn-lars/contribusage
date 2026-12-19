import ContribusageCodex
import ContribusageCore
import ContribusageTestSupport
import Foundation
import Testing

/// Rollout lines in the verified 0.179.0 shape (SPEC §8.5.6), synthetic values.
private enum Line {
    static func record(_ time: String, _ type: String, _ payload: String) -> String {
        #"{"timestamp":"\#(time)","type":"\#(type)","payload":{\#(payload)}}"# + "\n"
    }

    static func meta(_ id: String, source: String = "user", fork: String? = nil) -> String {
        let fork = fork.map { #","forked_from_id":"\#($0)""# } ?? ""
        return record("2026-01-01T09:00:00Z", "session_meta", #""id":"\#(id)","thread_source":"\#(source)"\#(fork)"#)
    }

    /// `task_started` and its `turn_context`.
    static func turn(_ id: String, _ time: String, model: String = "model-a", root: String? = nil) -> String {
        record(
            time, "event_msg",
            #""type":"task_started","turn_id":"\#(id)","root_turn_id":"\#(root ?? id)","turn_attribution":{"turn_trigger":"user"}"#
        ) + record(time, "turn_context", #""turn_id":"\#(id)","model":"\#(model)""#)
    }

    static func complete(_ id: String, _ time: String) -> String {
        record(time, "event_msg", #""type":"task_complete","turn_id":"\#(id)""#)
    }

    /// Input includes the cached input, as Codex writes it.
    typealias Usage = (input: Int, cached: Int, output: Int)

    static func usage(_ time: String, last: Usage, total: Usage, cacheWrite: Int = 0) -> String {
        func counts(_ usage: Usage) -> String {
            #"{"input_tokens":\#(usage.input),"cached_input_tokens":\#(usage.cached),"cache_write_input_tokens":\#(cacheWrite),"output_tokens":\#(usage.output),"reasoning_output_tokens":0,"total_tokens":\#(usage.input + usage.output)}"#
        }
        return record(
            time, "event_msg",
            #""type":"token_count","info":{"last_token_usage":\#(counts(last)),"total_token_usage":\#(counts(total))},"rate_limits":null"#
        )
    }
}

extension Rollouts {
    /// 2026-01-02 00:00 UTC is this tree's now.
    fileprivate static var utc: Rollouts {
        var tree = Rollouts()
        tree.calendar = Calendar(identifier: .gregorian)
        tree.calendar.timeZone = .gmt
        return tree
    }

    fileprivate func write(_ text: String, to name: String = "rollout-one.jsonl") throws {
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: sessions.appending(path: name))
    }

    fileprivate func report() async throws -> ActivityReport {
        let source = try #require(provider.activity)
        return try #require(await source.reports().first { _ in true })
    }
}

private let newYear = DayKey(rawValue: "2026-01-01")

@Test func usageWithoutQuota() async throws {
    let tree = Rollouts.utc
    defer { tree.remove() }
    try tree.write(tree.fixture("activity"))
    let provider = tree.provider
    #expect(provider.descriptor.tokenCategories == [.input, .output, .cacheRead])
    let source = try #require(provider.activity)
    var reports = source.reports().makeAsyncIterator()
    let report = try #require(await reports.next())
    let tokens = TokenCounts(input: 85, output: 30, cacheRead: 40)
    #expect(
        report.days == [
            ActivityDay(day: newYear, requests: 1, sessions: 1, tokens: tokens, byModel: ["model-a": tokens])
        ])
    #expect(report.skippedLines == 0)
    await source.rescan()
    #expect(await reports.next() == report)
}

/// One watcher and one reader for both sources; a replaced file takes its old counts with it.
@Test func sharedWatchAndReplacement() async throws {
    let tree = Rollouts.utc
    defer { tree.remove() }
    try tree.write(tree.fixture("activity"))
    let provider = tree.provider
    let limits = try #require(provider.limits)
    var updates = limits.pushedUpdates().makeAsyncIterator()
    #expect(await updates.next()?.windows == [])
    let source = try #require(provider.activity)
    var reports = source.reports().makeAsyncIterator()
    #expect(await reports.next()?.days.first?.tokens.total == 155)
    #expect(tree.events.activeStreams == 1)
    try tree.write(tree.fixture("plus"))
    tree.events.send([tree.file])
    #expect(await reports.next()?.days == [])
    #expect(await updates.next()?.windows.count == 2)
}

/// FR-25: the local day of each event; tokens outside a matching turn stay in the day without a model.
@Test func splitsDaysAndKeepsUnattributedTokens() async throws {
    var tree = Rollouts.utc
    tree.calendar.timeZone = try #require(TimeZone(secondsFromGMT: -3600))
    defer { tree.remove() }
    try tree.write(
        Line.meta("s") + Line.turn("t1", "2026-01-01T00:30:00Z")
            + Line.usage("2026-01-01T00:59:59Z", last: (10, 0, 1), total: (10, 0, 1))
            + Line.usage("2026-01-01T01:00:00Z", last: (20, 5, 2), total: (30, 5, 3))
            + Line.complete("t1", "2026-01-01T01:01:00Z")
            + Line.usage("2026-01-01T01:02:00Z", last: (4, 0, 0), total: (34, 5, 3))
            + Line.turn("t2", "2026-01-01T02:00:00Z", model: "model-b")
            + Line.usage("2026-01-01T02:01:00Z", last: (6, 0, 1), total: (40, 5, 4)))
    let old = TokenCounts(input: 10, output: 1)
    let first = TokenCounts(input: 15, output: 2, cacheRead: 5)
    let second = TokenCounts(input: 6, output: 1)
    #expect(
        try await tree.report().days == [
            ActivityDay(
                day: DayKey(rawValue: "2025-12-31"), requests: 1, sessions: 1, tokens: old, byModel: ["model-a": old]),
            ActivityDay(
                day: newYear, requests: 1, sessions: 1, tokens: TokenCounts(input: 25, output: 3, cacheRead: 5),
                byModel: ["model-a": first, "model-b": second]),
        ])
}

/// SPEC §8.5.3: an unexplained jump, a reset, a cache write or an estimate without a breakdown counts nothing, and
/// counting resumes from the next complete counter.
@Test func rebaselinesAfterUnusableCounters() async throws {
    let tree = Rollouts.utc
    defer { tree.remove() }
    let estimate =
        #""type":"token_count","info":{"last_token_usage":{"total_tokens":900},"total_token_usage":{"total_tokens":900}}"#
    try tree.write(
        Line.meta("s") + Line.turn("t", "2026-01-01T10:00:00Z")
            + Line.record("2026-01-01T10:00:30Z", "event_msg", estimate)
            + Line.usage("2026-01-01T10:01:00Z", last: (5, 0, 5), total: (500, 0, 50))  // a jump
            + Line.usage("2026-01-01T10:02:00Z", last: (10, 0, 1), total: (510, 0, 51))
            + Line.usage("2026-01-01T10:03:00Z", last: (7, 0, 1), total: (7, 0, 1))  // a reset
            + Line.usage("2026-01-01T10:04:00Z", last: (3, 0, 1), total: (10, 0, 2))
            + Line.usage("2026-01-01T10:05:00Z", last: (3, 0, 1), total: (13, 0, 3), cacheWrite: 2)
            + "not json\n"
            + Line.usage("2026-01-03T10:06:00Z", last: (1, 0, 1), total: (11, 0, 3)))  // after now
    let report = try await tree.report()
    #expect(report.days.map(\.tokens) == [TokenCounts(input: 13, output: 2)])
    #expect(report.skippedLines == 6)
}

/// A fork repeats its parent's records, the parent's `session_meta` included. A subagent's own tokens count, its turns
/// are not user requests.
@Test func countsEachSessionAndRequestOnce() async throws {
    let tree = Rollouts.utc
    defer { tree.remove() }
    let turn = Line.turn("t1", "2026-01-01T10:00:00Z")
    let usage = Line.usage("2026-01-01T10:01:00Z", last: (10, 0, 1), total: (10, 0, 1))
    try tree.write(Line.meta("s") + turn + usage + turn)
    try tree.write(
        Line.meta("s") + Line.turn("t2", "2026-01-01T11:00:00Z") + Line.turn("t3", "2026-01-01T11:01:00Z", root: "t2"),
        to: "rollout-resumed.jsonl")
    try tree.write(Line.meta("f", fork: "s") + Line.meta("s") + turn + usage, to: "rollout-fork.jsonl")
    try tree.write(
        Line.meta("a", source: "subagent") + Line.turn("t4", "2026-01-01T12:00:00Z") + usage, to: "rollout-agent.jsonl")
    let day = try #require(try await tree.report().days.first)
    #expect(day.requests == 2)
    #expect(day.sessions == 1)
    #expect(day.tokens == TokenCounts(input: 20, output: 2))
}

/// FR-26: appended lines add up, and a rollout that is archived and restored, inode and all, counts once.
@Test func appendsAndSurvivesArchiving() async throws {
    let tree = Rollouts.utc
    defer { tree.remove() }
    let start = Line.meta("s") + Line.turn("t", "2026-01-01T10:00:00Z")
    let first = Line.usage("2026-01-01T10:01:00Z", last: (10, 0, 1), total: (10, 0, 1))
    let second = Line.usage("2026-01-01T10:02:00Z", last: (20, 0, 2), total: (30, 0, 3))
    try tree.write(start + first + second.prefix(40))
    let source = try #require(tree.provider.activity)
    var reports = source.reports().makeAsyncIterator()
    #expect(await reports.next()?.days.first?.tokens.total == 11)

    let handle = try FileHandle(forWritingTo: tree.file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(second.dropFirst(40).utf8))
    try handle.close()
    tree.events.send([tree.file])
    #expect(await reports.next()?.days.first?.tokens.total == 33)

    let archived = tree.home.appending(path: "rollout-one.jsonl")
    try FileManager.default.moveItem(at: tree.file, to: archived)
    tree.events.send([tree.file])
    #expect(await reports.next()?.days == [])
    try FileManager.default.moveItem(at: archived, to: tree.file)
    tree.events.send([tree.file])
    #expect(await reports.next()?.days.first?.tokens.total == 33)

    try FileManager.default.removeItem(at: tree.file)
    await source.rescan()
    #expect(await reports.next()?.days == [])
}

/// SPEC §8.5.5: a format error in one half of a record leaves the other half usable.
@Test func malformedHalvesAreIndependent() async throws {
    let tree = Rollouts.utc
    defer { tree.remove() }
    let quota =
        #"{"limit_id":"codex","primary":{"window_minutes":300,"used_percent":25}}"#
    let counts =
        #"{"input_tokens":10,"cached_input_tokens":0,"output_tokens":1,"total_tokens":11}"#
    try tree.write(
        Line.meta("s")
            + Line.record(
                "2026-01-01T10:00:00Z", "event_msg", #""type":"token_count","info":"x","rate_limits":\#(quota)"#)
            + Line.record(
                "2026-01-01T10:01:00Z", "event_msg",
                #""type":"token_count","info":{"last_token_usage":\#(counts),"total_token_usage":\#(counts)},"rate_limits":[1]"#
            ))
    let provider = tree.provider
    let limits = try #require(provider.limits)
    #expect(await limits.pushedUpdates().first { _ in true }?.windows.map(\.usedPercent) == [25])
    let activity = try #require(provider.activity)
    let report = try #require(await activity.reports().first { _ in true })
    #expect(report.days.map(\.tokens.total) == [11])
    #expect(report.skippedLines == 1)
}

/// FR-29: a day older than 48 h stays after its rollout is gone.
@Test func historyOutlivesTheRollout() async throws {
    let tree = Rollouts.utc
    defer { tree.remove() }
    tree.time.advance(by: .seconds(3 * 86_400))
    try tree.write(tree.fixture("activity"))
    #expect(try await tree.report().days.map(\.tokens.total) == [155])
    try FileManager.default.removeItem(at: tree.file)
    #expect(try await tree.report().days.map(\.tokens.total) == [155])
}
