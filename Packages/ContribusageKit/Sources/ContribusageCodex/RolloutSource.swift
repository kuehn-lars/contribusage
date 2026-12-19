import ContribusageCore
import Foundation

/// One incremental reader and FSEvents stream for all subscribers.
actor RolloutSource: LimitsSource {
    private let sessions: URL
    private let events: any FileEvents
    private let files: any FileReading
    private let time: any TimeSource
    private var reader: IncrementalJSONLReader
    private var latest = LimitsReport(provider: .codex, windows: [], billingNote: nil, insights: nil, rawOutput: nil)
    // A repeated snapshot advances ordering but carries no independent freshness signal.
    private var previousChange = Date.distantPast
    private var newest = Date.distantPast
    private var streams: [UUID: AsyncStream<LimitsReport>.Continuation] = [:]
    private var watcher: Task<Void, Never>?

    init(sessions: URL, fileEvents: any FileEvents, fileReader: any FileReading, time: any TimeSource) {
        self.sessions = sessions
        events = fileEvents
        files = fileReader
        self.time = time
        reader = IncrementalJSONLReader(fileReader: fileReader, maximumLineBytes: 1 << 20, followingSymlinks: false)
    }

    func fetch() async throws -> LimitsReport {
        throw SourceError.providerSpecific(code: "push-only", message: "limits are only pushed")
    }

    nonisolated func pushedUpdates() -> AsyncStream<LimitsReport> {
        AsyncStream { continuation in
            let id = UUID()
            let registration = Task(priority: .utility) { await self.subscribe(id, continuation) }
            continuation.onTermination = { _ in
                registration.cancel()
                Task {
                    await registration.value
                    await self.unsubscribe(id)
                }
            }
        }
    }

    private func subscribe(_ id: UUID, _ continuation: AsyncStream<LimitsReport>.Continuation) {
        guard !Task.isCancelled else { return }
        streams[id] = continuation
        if watcher == nil {
            let changes = events.changes(in: [sessions], debounce: .seconds(2))
            watcher = Task(priority: .utility) { [weak self] in
                for await urls in changes { await self?.update(urls) }
            }
            rescan()
        } else {
            continuation.yield(latest)
        }
    }

    private func unsubscribe(_ id: UUID) {
        streams[id] = nil
        if streams.isEmpty {
            watcher?.cancel()
            watcher = nil
        }
    }

    func rescan() {
        guard !streams.isEmpty else { return }
        if sessions.resolvingSymlinksInPath().pathComponents == sessions.pathComponents,
            let entries = files.enumerator(at: sessions)
        {
            for case let file as URL in entries {
                guard !Task.isCancelled else { return }
                read(file)
            }
        }
        publish()
    }

    private func update(_ urls: Set<URL>) {
        guard !streams.isEmpty, !Task.isCancelled else { return }
        let previous = latest
        for url in urls { read(url) }
        if latest != previous { publish() }
    }

    private func publish() {
        for stream in streams.values { stream.yield(latest) }
    }

    private func read(_ url: URL) {
        guard url.isFileURL, !url.pathComponents.contains("..") else { return }
        let file = url.standardizedFileURL
        guard file.lastPathComponent.hasPrefix("rollout-"), file.pathExtension == "jsonl",
            file.pathComponents.starts(with: sessions.pathComponents),
            file.resolvingSymlinksInPath().pathComponents == file.pathComponents,
            (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { return }

        let decoder = JSONDecoder()
        let now = time.now
        var candidate = latest
        var lastDate = newest
        var previous = previousChange
        do {
            _ = try reader.read(file) { line in
                guard let record = try? decoder.decode(Rollout.self, from: line),
                    let next = record.observation, let date = next.observedAt, date <= now
                else { return }
                if next.windows == candidate.windows, next.plan == candidate.plan {
                    if date > previous, date < (candidate.observedAt ?? .distantPast) { candidate = next }
                    lastDate = max(date, lastDate)
                } else if date > lastDate {
                    previous = lastDate
                    lastDate = date
                    candidate = next
                } else {
                    previous = max(previous, date)
                }
            }
            previousChange = previous
            latest = candidate
            newest = lastDate
        } catch { return }
    }
}
