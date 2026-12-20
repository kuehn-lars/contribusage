import AppKit
import ContribusageCore
import Foundation
import Testing
import os

/// The shared checks of SPEC §16.4, run from every provider's test target against the provider wired to fakes.
/// Violations are recorded as test issues at the caller's line.
///
/// "No reads outside the declared roots" covers what a pushing or activity source opens, lists or reads through `FileReading`
/// up to its first report: an enumerated folder counts when it is opened, an entry when it is read. An activity source
/// that records no read at all fails, so bypassing the seam cannot pass. Paths are compared whole component by whole
/// component after resolving symlinks on both sides. Not covered: child processes (`claude`, the login shell) read
/// what they like, writes, and polled limits reads (the locator's executable header read, FR-36). "No HTTP" holds
/// by construction: a provider receives no `HTTPTransport`.
public enum ProviderConformance {
    /// - Parameters:
    ///   - provider: wired to fakes that answer normally.
    ///   - neverFinishing: wired so `limits.fetch()` never finishes. Required for polled limits.
    ///   - failing: wired so `limits.fetch()` fails. Required for polled limits.
    ///   - fileEvents: the fake watched by file-based pushes or activity.
    ///   - fileReader: the fake read by file-based pushes or activity.
    ///   - readRoots: the folders its spec section lets it read, its own `AppPaths.providerFolder` included.
    public static func check(
        _ provider: any UsageProvider,
        neverFinishing: (any UsageProvider)? = nil,
        failing: (any UsageProvider)? = nil,
        fileEvents: FakeFileEvents? = nil,
        fileReader: FakeFileReader? = nil,
        readRoots: [URL] = [],
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        checkDescriptor(of: provider, at: sourceLocation)
        if let limits = provider.limits {
            let pushOnly = provider.descriptor.limitsPolicy == nil && neverFinishing == nil && failing == nil
            let start = fileReader?.reads.count ?? 0
            await checkLimits(
                limits, of: provider.descriptor.id, neverFinishing: neverFinishing?.limits, failing: failing?.limits,
                pushOnly: pushOnly, at: sourceLocation
            )
            // A polled source may push from files too (Codex); one that reads none has nothing to check.
            if pushOnly || fileReader?.reads.count ?? 0 > start, !readRoots.isEmpty {
                await checkFiles(fileEvents, fileReader, since: start, readRoots: readRoots, at: sourceLocation)
            }
        }
        if let activity = provider.activity {
            await checkActivity(
                activity, of: provider.descriptor.id, fileEvents: fileEvents, fileReader: fileReader,
                readRoots: readRoots, at: sourceLocation)
        }
    }

    private static func checkDescriptor(of provider: any UsageProvider, at location: SourceLocation) {
        let descriptor = provider.descriptor
        #expect(descriptor.id.rawValue.wholeMatch(of: /[a-z0-9-]+/) != nil, "invalid ID", sourceLocation: location)
        #expect(!descriptor.displayName.isEmpty, sourceLocation: location)
        #expect(
            NSImage(systemSymbolName: descriptor.symbolName, accessibilityDescription: nil) != nil,
            "unknown SF Symbol \(descriptor.symbolName)", sourceLocation: location
        )
        #expect(descriptor.capabilities.contains(.limits) == (provider.limits != nil), sourceLocation: location)
        #expect(descriptor.capabilities.contains(.activity) == (provider.activity != nil), sourceLocation: location)
    }

    private static func checkLimits(
        _ limits: any LimitsSource, of id: ProviderID, neverFinishing: (any LimitsSource)?,
        failing: (any LimitsSource)?, pushOnly: Bool, at location: SourceLocation
    ) async {
        func checkReport(_ report: LimitsReport) {
            #expect(report.provider == id, sourceLocation: location)
            for window in report.windows {
                #expect(
                    window.usedPercent.isFinite && window.usedPercent >= 0, "\(window.label): \(window.usedPercent)",
                    sourceLocation: location
                )
            }
        }
        func checkFailure(_ error: any Error) {
            #expect(error is SourceError, "untyped error \(error)", sourceLocation: location)
        }

        if !pushOnly {
            do { checkReport(try await limits.fetch()) } catch { checkFailure(error) }
        }
        let pushed = limits.pushedUpdates()
        if let report = await withTimeout(.seconds(2), { await pushed.first { _ in true } }) {
            checkReport(report)
        } else if pushOnly {
            Issue.record("missing initial push", sourceLocation: location)
        }

        if pushOnly {
            let consumer = Task { for await _ in pushed {} }
            consumer.cancel()
            await consumer.value
            return
        }
        guard let failing, let neverFinishing else {
            Issue.record("limits need the neverFinishing and failing wirings", sourceLocation: location)
            return
        }
        do {
            _ = try await failing.fetch()
            Issue.record("the failing wiring did not fail", sourceLocation: location)
        } catch {
            checkFailure(error)
        }

        let fetch = Task { try await neverFinishing.fetch() }
        try? await Task.sleep(for: .milliseconds(50))  // let the fetch get under way before cancelling it
        fetch.cancel()
        let finished = await withTimeout(.seconds(2)) { () -> Bool? in
            _ = await fetch.result
            return true
        }
        #expect(finished == true, "fetch() ignored cancellation", sourceLocation: location)
    }

    private static func checkActivity(
        _ activity: any ActivitySource, of id: ProviderID, fileEvents: FakeFileEvents?, fileReader: FakeFileReader?,
        readRoots: [URL], at location: SourceLocation
    ) async {
        let start = fileReader?.reads.count ?? 0
        let stream = activity.reports()
        let report = await withTimeout(.seconds(2)) { await stream.first { _ in true } }
        #expect(report?.provider == id, "no initial activity report of its own", sourceLocation: location)

        let consumer = Task { for await _ in stream {} }
        consumer.cancel()
        await consumer.value
        await checkFiles(fileEvents, fileReader, since: start, readRoots: readRoots, at: location)
    }

    private static func checkFiles(
        _ fileEvents: FakeFileEvents?, _ fileReader: FakeFileReader?, since start: Int, readRoots: [URL],
        at location: SourceLocation
    ) async {
        guard let fileEvents, let fileReader else {
            Issue.record("file source needs the fileEvents and fileReader fakes", sourceLocation: location)
            return
        }
        let reads = fileReader.reads.dropFirst(start)
        #expect(!reads.isEmpty, "no reads through FileReading before the first report", sourceLocation: location)
        func components(_ url: URL) -> [String] { url.standardizedFileURL.resolvingSymlinksInPath().pathComponents }
        let roots = readRoots.map(components)
        let outside = reads.filter { read in !roots.contains { components(read).starts(with: $0) } }
        #expect(outside.isEmpty, "read outside its roots: \(outside.map(\.path))", sourceLocation: location)

        let released = await withTimeout(.seconds(2)) { () -> Bool? in
            while fileEvents.activeStreams > 0 { try? await Task.sleep(for: .milliseconds(10)) }
            return true
        }
        #expect(released == true, "watching survived cancellation", sourceLocation: location)
    }

    /// The operation's result, or `nil` if it takes longer than `limit`; a stuck operation is left behind.
    private static func withTimeout<T: Sendable>(
        _ limit: Duration, _ operation: @escaping @Sendable () async -> T?
    ) async -> T? {
        await withCheckedContinuation { continuation in
            let resumed = OSAllocatedUnfairLock(initialState: false)
            let resume: @Sendable (T?) -> Void = { value in
                let first = resumed.withLock { done in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(returning: value) }
            }
            Task { resume(await operation()) }
            Task {
                try? await Task.sleep(for: limit)
                resume(nil)
            }
        }
    }
}
