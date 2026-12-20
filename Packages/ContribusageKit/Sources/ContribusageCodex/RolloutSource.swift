import ContribusageCore
import Foundation
import os

private let log = Logger(subsystem: "contribusage", category: "codex")

/// One incremental reader and FSEvents stream for all subscribers: Codex's activity and the limits its files push.
actor RolloutSource: ActivitySource {
    private enum Subscriber {
        case limits(AsyncStream<LimitsReport>.Continuation)
        case activity(AsyncStream<ActivityReport>.Continuation)
    }

    private let home: CodexHome
    /// Resolved on the first subscription.
    private var sessions: URL?
    private let events: any FileEvents
    private let files: any FileReading
    private let paths: AppPaths
    private let time: any TimeSource
    private let calendar: Calendar
    private let decoder = JSONDecoder()
    private var reader: IncrementalJSONLReader
    private var latest = LimitsReport(provider: .codex, windows: [], billingNote: nil, insights: nil, rawOutput: nil)
    // A repeated snapshot advances ordering but carries no independent freshness signal.
    private var previousChange = Date.distantPast
    private var newest = Date.distantPast
    private var rollouts: [URL: RolloutActivity] = [:]
    /// `nil` when `history.json` is unreadable: it stays on disk untouched and the report shows live days only.
    private lazy var history: HistoryStore? = {
        do {
            return try HistoryStore(provider: .codex, paths: paths, fileReader: files)
        } catch {
            log.error("history unreadable, left untouched: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }()
    private var subscribers: [UUID: Subscriber] = [:]
    private var watcher: Task<Void, Never>?

    init(
        home: CodexHome, fileEvents: any FileEvents, fileReader: any FileReading, paths: AppPaths,
        time: any TimeSource, calendar: Calendar
    ) {
        self.home = home
        events = fileEvents
        files = fileReader
        self.paths = paths
        self.time = time
        self.calendar = calendar
        reader = IncrementalJSONLReader(fileReader: fileReader, maximumLineBytes: 1 << 20, followingSymlinks: false)
    }

    nonisolated func pushedUpdates() -> AsyncStream<LimitsReport> { stream { .limits($0) } }

    nonisolated func reports() -> AsyncStream<ActivityReport> { stream { .activity($0) } }

    private nonisolated func stream<Report: Sendable>(
        _ subscriber: @escaping @Sendable (AsyncStream<Report>.Continuation) -> Subscriber
    ) -> AsyncStream<Report> {
        AsyncStream { continuation in
            let id = UUID()
            let registration = Task(priority: .utility) { await self.subscribe(id, subscriber(continuation)) }
            continuation.onTermination = { _ in
                registration.cancel()
                Task {
                    await registration.value
                    await self.unsubscribe(id)
                }
            }
        }
    }

    private func subscribe(_ id: UUID, _ subscriber: Subscriber) async {
        let sessions = await home.sessions
        self.sessions = sessions
        guard !Task.isCancelled else { return }
        subscribers[id] = subscriber
        if watcher == nil {
            let changes = events.changes(in: [sessions], debounce: .seconds(2))
            watcher = Task(priority: .utility) { [weak self] in
                for await urls in changes { await self?.update(urls) }
            }
            rescan()
        } else {
            send(to: subscriber)
        }
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
        if subscribers.isEmpty {
            watcher?.cancel()
            watcher = nil
        }
    }

    func rescan() {
        guard !subscribers.isEmpty, let sessions else { return }
        var vanished = Set(rollouts.keys)
        if sessions.resolvingSymlinksInPath().pathComponents == sessions.pathComponents,
            let entries = files.enumerator(at: sessions)
        {
            for case let file as URL in entries {
                guard !Task.isCancelled else { return }
                read(file)
                vanished.remove(file.standardizedFileURL)
            }
        }
        for file in vanished { read(file) }
        for subscriber in subscribers.values { send(to: subscriber) }
    }

    private func update(_ urls: Set<URL>) {
        guard !subscribers.isEmpty, !Task.isCancelled else { return }
        let previous = latest
        for url in urls { read(url) }
        for subscriber in subscribers.values {
            if case .limits = subscriber, latest == previous { continue }
            send(to: subscriber)
        }
    }

    private func send(to subscriber: Subscriber) {
        switch subscriber {
        case .limits(let stream): stream.yield(latest)
        case .activity(let stream): stream.yield(activityReport())
        }
    }

    private func activityReport() -> ActivityReport {
        let live = rollouts.values.days
        var days = live
        do {
            days = try history?.merge(live, now: time.now, calendar: calendar) ?? live
        } catch {
            // SPEC §13 disk write failure: show the live days, freeze again on the next change.
            log.error("history not saved: \(error.localizedDescription, privacy: .public)")
        }
        return ActivityReport(
            provider: .codex, days: days, skippedLines: rollouts.values.reduce(0) { $0 + $1.skipped })
    }

    private func read(_ url: URL) {
        guard let sessions, url.isFileURL, !url.pathComponents.contains("..") else { return }
        let file = url.standardizedFileURL
        guard file.lastPathComponent.hasPrefix("rollout-"), file.pathExtension == "jsonl",
            file.pathComponents.starts(with: sessions.pathComponents),
            file.resolvingSymlinksInPath().pathComponents == file.pathComponents
        else { return }

        let now = time.now
        var candidate = latest
        var lastDate = newest
        var previous = previousChange
        var activity = rollouts[file] ?? RolloutActivity()
        do {
            let outcome = try reader.read(
                file, onRescan: { activity = RolloutActivity() },
                lines: { line in
                    guard let record = try? decoder.decode(Rollout.self, from: line) else {
                        activity.skipped += 1
                        return
                    }
                    activity.add(record, now: now, calendar: calendar)
                    guard let next = record.observation, let date = next.observedAt, date <= now else { return }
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
                })
            previousChange = previous
            latest = candidate
            newest = lastDate
            rollouts[file] = outcome == .gone ? nil : activity
        } catch { return }
    }
}
