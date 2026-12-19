import ContribusageCodex
import ContribusageCore
import ContribusageTestSupport
import Foundation
import Testing

private struct Rollouts {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let events = FakeFileEvents()
    let reader = FakeFileReader()
    let time = FakeTimeSource(now: Date(timeIntervalSince1970: 1_767_312_000))
    var sessions: URL { home.appending(path: "sessions") }

    var provider: CodexProvider {
        CodexProvider(fileEvents: events, fileReader: reader, time: time, home: home, searchPath: "")
    }
    func remove() { try? FileManager.default.removeItem(at: home) }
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
    #expect(provider.descriptor.limitsPolicy == nil)
}
