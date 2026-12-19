import AppKit
import ContribusageCore
import Foundation

/// The two texts the app copies: statistics from the popover (FR-42), diagnostics from Settings (FR-36, ADR-030).
extension AppState {
    /// FR-42: what the popover shows, in its order, as plain text. Insights give every period, not only the one picked.
    func statistics(at now: Date) -> String {
        let login = github.snapshot.map { " @\($0.value.calendar.login)" } ?? ""
        return blocks.compactMap { block in
            switch block {
            case .provider(let id): statistics(of: group(id), at: now)
            case .heatmap:
                // One line per layer with its 26 week total.
                [String(localized: "Heatmap, last 26 weeks")]
                    + heatmap(at: now).layers.map(\.layer).map {
                        "\($0.name): \($0.text($0.total))"
                    }
            case .github:
                [header("GitHub" + login, github.snapshot?.fetchedAt)] + values(github, "GitHub") { [$0.statsText] }
            }
        }
        .map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
    }

    /// A provider group's lines: its header, then the sections the Popover tab shows, in its order.
    private func statistics(of group: ProviderGroupState, at now: Date) -> [String] {
        let name = group.descriptor.displayName
        return [header(group.title, group.limits?.snapshot?.fetchedAt)]
            + layout.shownSections(of: group.id).flatMap { section -> [String] in
                switch section {
                case .limits:
                    values(group.limits, name) { report in
                        report.windows.map { window in
                            [
                                "\(group.descriptor.toolText(window.label)): \(window.percentText(at: now))",
                                window.resetText(at: now, pushOnly: group.descriptor.limitsPolicy == nil),
                            ]
                            .compactMap(\.self).joined(separator: " · ")
                        }
                    }
                case .activity:
                    values(group.activity, name) { report in
                        let figures = ActivitySection.Figures(report: report, now: now)
                        let week = figures.week.map {
                            "\($0.day.formatted(.dateTime.weekday())) \(ActivitySection.Figures.compact($0.tokens))"
                        }
                        return [
                            figures.todayText, figures.categoriesText(group.descriptor.tokenCategories),
                            String(localized: "Last 7 days: \(week.joined(separator: " · "))"),
                        ]
                    }
                case .insights:
                    group.insights.map { insightsLines($0, group.descriptor.toolText) } ?? []
                }
            }
    }

    /// FR-42: copies `statistics(at:)` to the clipboard.
    func copyStatistics() {
        copy(statistics(at: .now))
    }

    /// US-10, FR-36: copies `diagnostics()` to the clipboard.
    func copyDiagnostics() {
        Task { copy(await diagnostics()) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// The app, the Mac, every registered provider and GitHub. Never a token: the GitHub token never reaches `AppState`.
    /// English in every language, since it goes into bug reports (ADR-031).
    func diagnostics() async -> String {
        var lines = [
            "contribusage \(Bundle.main.versionAndBuild)",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Chip: \(Self.chip)",
        ]
        for group in providers {
            lines += ["", "\(group.descriptor.displayName): \(enabledIDs.contains(group.id) ? "enabled" : "disabled")"]
            if let limits = group.limits { lines.append("Limits: \(limits.diagnostics)") }
            if let plan = group.plan { lines.append("Plan: \(plan)") }
            if let activity = group.activity {
                lines.append("Activity: \(activity.diagnostics)")
                if let report = activity.snapshot?.value { lines.append("Skipped lines: \(report.skippedLines)") }
            }
            if let provider = registry?.providers.first(where: { $0.descriptor.id == group.id }) {
                lines += await provider.diagnostics()
            }
        }
        lines += ["", "GitHub: \(github.diagnostics)"]
        return lines.joined(separator: "\n")
    }

    /// "Apple M3".
    private static var chip: String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var bytes = [UInt8](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &bytes, &size, nil, 0)
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// The section's title and, when it has values, when they were fetched.
private func header(_ title: String, _ fetchedAt: Date?) -> String {
    fetchedAt.map { String(localized: "\(title) · updated \($0.formatted(date: .abbreviated, time: .shortened))") }
        ?? title
}

/// The shown values (current or previous), else a failure's §13 message; a source that is loading or not configured
/// adds nothing.
private func values<Value>(_ state: SourceState<Value>?, _ name: String, _ lines: (Value) -> [String]) -> [String] {
    if let snapshot = state?.snapshot { return lines(snapshot.value) }
    if case .failed(let error, _) = state { return [error.message(displayName: name)] }
    return []
}

/// `InsightsSection`'s content per period: summary, shares, then the top three of each ranking.
private func insightsLines(_ insights: Insights, _ toolText: (String) -> String) -> [String] {
    func line(_ share: Insights.Share, indent: String) -> String {
        indent + share.label + (share.percent.map { " " + $0.formatted(.percent) } ?? "")
    }
    var lines = [String(localized: "Insights") + (insights.note.map { " (\(toolText($0)))" } ?? "")]
    for period in insights.periods {
        lines.append("\(toolText(period.label)): \(toolText(period.summary))")
        lines += period.shares.map { line($0, indent: "  ") }
        for ranking in period.rankings {
            lines.append("  \(ranking.title)")
            lines += ranking.shown.map { line($0, indent: "    ") }
        }
    }
    return lines
}

extension Bundle {
    /// "1.0 (1)", shared by diagnostics and Settings' About tab.
    var versionAndBuild: String { "\(infoString("CFBundleShortVersionString")) (\(infoString("CFBundleVersion")))" }

    /// An Info.plist string that the build settings always set.
    func infoString(_ key: String) -> String { object(forInfoDictionaryKey: key) as! String }
}
