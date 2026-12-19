import ContribusageCodex
import ContribusageCore
import ContribusageTestSupport
import Foundation
import Testing

/// NFR-7 and NFR-2 for an additional provider on 500 MB of synthetic rollouts: only with `CONTRIBUSAGE_PERF_TESTS=1`,
/// ideally with `-c release`. The bars are half of NFR-7's budget on an M3 (ADR-026) and NFR-2's 20 MB. Content lines of
/// 10 KB around a usage record, about the ratio of real rollouts; the files sit in the page cache.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONTRIBUSAGE_PERF_TESTS"] == "1"))
func scansFiveHundredMegabytesOfRollouts() async throws {
    let tree = Rollouts()
    defer { tree.remove() }
    try FileManager.default.createDirectory(at: tree.sessions, withIntermediateDirectories: true)
    let content = String(repeating: "let value = file ", count: 600)
    let files = 100
    let perFile = 100
    var bytes = 0
    for file in 0..<files {
        try autoreleasepool {
            var text = """
                {"timestamp":"2026-01-01T08:00:00Z","type":"session_meta","payload":{"id":"s\(file)","thread_source":"user"}}

                """
            for index in 1...perFile {
                for _ in 0..<5 {
                    text += """
                        {"timestamp":"2026-01-01T09:00:00.000Z","type":"response_item","payload":{"type":"message","content":[{"type":"output_text","text":"\(content)"}]}}

                        """
                }
                text += usage(index)
            }
            bytes += text.utf8.count
            try Data(text.utf8).write(to: tree.sessions.appending(path: "rollout-\(file).jsonl"))
        }
    }
    let provider = tree.provider
    let clock = ContinuousClock()
    let before = try footprint()
    var start = clock.now
    let source = try #require(provider.activity)
    var reports = source.reports().makeAsyncIterator()
    let first = try #require(await reports.next())
    let scan = clock.now - start

    let file = tree.sessions.appending(path: "rollout-0.jsonl")
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(usage(perFile + 1).utf8))
    try handle.close()
    start = clock.now
    tree.events.send([file])
    let updated = try #require(await reports.next())
    let incremental = clock.now - start
    let after = try footprint()
    print(
        "NFR-7 Codex: \(bytes / 1_000_000) MB, first scan \(scan), incremental \(incremental);",
        "footprint before \(before.now) MB, after \(after.now) MB")
    #expect(first.days.reduce(0) { $0 + $1.tokens.total } == files * perFile * 11)
    #expect(updated.days.reduce(0) { $0 + $1.tokens.total } == (files * perFile + 1) * 11)
    #expect(scan <= .seconds(15))
    #expect(incremental <= .milliseconds(100))
    #expect(after.now - before.now <= 20)
}

private func usage(_ index: Int) -> String {
    func counts(_ count: Int) -> String {
        #"{"input_tokens":\#(count * 10),"cached_input_tokens":0,"output_tokens":\#(count),"total_tokens":\#(count * 11)}"#
    }
    return """
        {"timestamp":"2026-01-01T09:00:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":\(counts(1)),"total_token_usage":\(counts(index))},"rate_limits":null}}

        """
}
