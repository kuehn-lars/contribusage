import ContribusageCore
import Foundation
import Testing

/// FR-12 and SPEC §11.1: the menu bar label's modes, fallbacks, stale and unknown values.

private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let enUS = Locale(identifier: "en_US")
/// U+2007: as wide as a digit, so the label keeps the width of two digits, padded in front (SPEC §11.1).
private let pad = "\u{2007}"
private let a = ProviderID(rawValue: "a")
private let b = ProviderID(rawValue: "b")

private func descriptor(_ id: String, symbol: String) -> ProviderDescriptor {
    ProviderDescriptor(
        id: ProviderID(rawValue: id), displayName: id, symbolName: symbol, heatmapHue: .orange,
        capabilities: .limits, tokenCategories: [],
        limitsPolicy: SchedulePolicy(
            defaultInterval: .seconds(300), minimumInterval: .seconds(60), maximumInterval: .seconds(3600),
            staleAfter: .seconds(1800), manualFloor: .seconds(60), needsNetwork: true))
}

private func limits(
    _ id: String, symbol: String = "sparkle", age: TimeInterval = 0, _ windows: (WindowKind, Double)...,
    stale: Bool = false
) -> MenuBarLabel.Provider {
    let report = LimitsReport(
        provider: ProviderID(rawValue: id),
        windows: windows.map {
            UsageWindow(label: "\($0.0)", kind: $0.0, usedPercent: $0.1, isBelowOne: false, resetsAt: now + 3600)
        }, billingNote: nil, insights: nil, rawOutput: nil)
    return (
        descriptor(id, symbol: symbol), Snapshot(value: report, fetchedAt: now - (stale ? 1801 : age), origin: .poll)
    )
}

private func label(
    _ mode: MenuBarMode, provider: String? = nil, _ providers: [MenuBarLabel.Provider],
    github: (today: Int, level: Int, activeDays: Int, isStale: Bool)? = nil
) -> MenuBarLabel {
    MenuBarLabel(
        mode: mode, provider: provider.map(ProviderID.init) ?? providers.first?.descriptor.id, providers: providers,
        github: github, at: now,
        locale: enUS)
}

@Test func primaryAndWeeklyShowTheMenuBarProvidersWindow() {
    let claude = limits("a", (.session, 23), (.weekly, 51), (.weekly, 70))
    #expect(
        label(.primary, [claude])
            == MenuBarLabel(text: "23%", title: "a", meter: 0.23, companion: 0.51, source: .provider(a)))
    #expect(
        label(.weekly, [claude])
            == MenuBarLabel(text: "51%", title: "a", meter: 0.51, companion: 0.23, source: .provider(a)))
    let other = limits("b", (.session, 5))
    #expect(label(.primary, provider: "b", [claude, other]).text == pad + "5%")
    #expect(label(.primary, provider: "b", [claude, other]).companion == nil)
    #expect(label(.primary, [limits("a", (.session, 100))]).text == "100%")
}

/// FR-11: a reset window's value is unknown, so it fills nothing.
@Test func aResetWindowFillsNothing() {
    let report = LimitsReport(
        provider: a,
        windows: [UsageWindow(label: "s", kind: .session, usedPercent: 80, isBelowOne: false, resetsAt: now - 1)],
        billingNote: nil, insights: nil, rawOutput: nil)
    let shown = label(
        .primary, [(descriptor("a", symbol: "sparkle"), Snapshot(value: report, fetchedAt: now, origin: .poll))])
    #expect(shown.meter == nil)
}

@Test func aMissingWindowFallsBackToTheHighestThenToUnknown() {
    let first = limits("a", symbol: "sparkle", (.weekly, 40))
    let second = limits("b", symbol: "terminal", (.session, 12), (.weekly, 77))
    // `highest` across providers shows the provider's symbol once more than one is on (SPEC §7.7).
    #expect(
        label(.primary, [first, second])
            == MenuBarLabel(
                text: "77%", title: "b", meter: 0.77, companion: 0.12, badge: "terminal", source: .provider(b)))
    #expect(label(.highest, [first]).badge == nil)
    // US-1: no probe has succeeded yet.
    #expect(
        label(.primary, [(descriptor("a", symbol: "sparkle"), nil)])
            == MenuBarLabel(text: pad + pad + "?", title: "a", source: .provider(a)))
    #expect(label(.weekly, [limits("a", (.session, 5))]).text == pad + "5%")
}

/// FR-12 `eachProvider`: every enabled provider's session side by side, each falling back within its own windows.
@Test func eachProviderShowsEverySessionSideBySide() {
    let first = limits("a", symbol: "sparkle", (.session, 23), (.weekly, 51))
    let second = limits("b", symbol: "terminal", (.weekly, 77))
    #expect(
        label(.eachProvider, [first, second])
            == MenuBarLabel(
                text: "23%", title: "a", meter: 0.23, companion: 0.51, badge: "sparkle", source: .provider(a),
                others: [MenuBarLabel(text: "77%", title: "b", meter: 0.77, badge: "terminal", source: .provider(b))]))
    #expect(label(.eachProvider, [first, second]).parts.map(\.source) == [.provider(a), .provider(b)])
    #expect(label(.eachProvider, [first]) == label(.primary, [first]))
}

/// FR-12 `allInOne`: one glyph for two providers, the first outside, the second inside, both values in the text.
@Test func allInOneDrawsTwoProvidersInOneGlyph() {
    let first = limits("a", symbol: "sparkle", (.session, 23), (.weekly, 51))
    let second = limits("b", symbol: "terminal", (.session, 5), stale: true)
    #expect(
        label(.allInOne, [first, second])
            == MenuBarLabel(
                text: "23% · " + pad + "~5%", title: "a, b", meter: 0.23, companion: 0.05, isStale: true,
                source: .provider(a), companionSource: .provider(b)))
    #expect(label(.allInOne, [first]) == label(.primary, [first]))
}

/// SPEC §7.7: with more than one provider on, every provider's label carries its symbol, so it tells whose value it is.
@Test func theSymbolMarksTheProviderOnceMoreThanOneIsOn() {
    let first = limits("a", symbol: "sparkle", (.session, 23))
    let second = limits("b", symbol: "terminal", (.session, 5))
    #expect(label(.primary, [first, second]).badge == "sparkle")
    #expect(label(.primary, provider: "b", [first, second]).badge == "terminal")
    #expect(label(.primaryAndGitHub, [first, second], github: (7, 2, 3, false)).badge == "sparkle")
    #expect(label(.githubToday, [first, second], github: (7, 2, 3, false)).badge == nil)
    #expect(label(.primary, [first]).badge == nil)
}

@Test func staleValuesAreMarked() {
    let stale = label(.primary, [limits("a", age: 1801, (.session, 23))])
    #expect(stale.text == "~23%")
    #expect(stale.isStale)
    #expect(label(.githubToday, [], github: (7, 2, 3, true)).text == "~7")
    #expect(label(.githubToday, [], github: (7, 2, 3, true)).isStale)
}

/// The glyph fills to today's level; the rings' inner ring with the days with contributions this week.
@Test func gitHubModesShowTodaysContributions() {
    let first = limits("a", (.session, 23))
    #expect(
        label(.githubToday, [first], github: (7, 2, 3, false))
            == MenuBarLabel(text: "7", title: "GitHub", meter: 0.5, companion: 3.0 / 7, source: .github))
    #expect(label(.githubToday, [first]).text == "?")
    let both = label(.primaryAndGitHub, [first], github: (7, 2, 3, false))
    #expect(both.text == "23% · 7")
    #expect(both.meter == 0.23)
}

/// `iconOnly` keeps the primary meters and drops the text; with every source off it names the app.
@Test func iconOnlyKeepsTheMeters() {
    #expect(
        label(.iconOnly, [limits("a", (.session, 23), (.weekly, 51))], github: (7, 2, 3, false))
            == MenuBarLabel(text: "", title: "a", meter: 0.23, companion: 0.51, source: .provider(a)))
    #expect(label(.iconOnly, []) == MenuBarLabel(text: "", title: "contribusage"))
}

/// FR-12: Settings offers only the modes whose source is on; a saved mode that is not offered shows the first one that
/// is, `iconOnly` with every source off.
@Test func onlyModesOfSourcesThatAreOnAreOffered() {
    #expect(MenuBarMode.offered(providers: true, github: true) == MenuBarMode.allCases)
    #expect(
        MenuBarMode.offered(providers: true, github: false) == [
            .primary, .weekly, .highest, .eachProvider, .allInOne, .iconOnly,
        ])
    #expect(MenuBarMode.offered(providers: false, github: true) == [.githubToday, .iconOnly])
    func resolved(_ mode: MenuBarMode, providers: Bool, github: Bool) -> MenuBarMode {
        mode.resolved(among: MenuBarMode.offered(providers: providers, github: github))
    }
    #expect(resolved(.primaryAndGitHub, providers: true, github: false) == .primary)
    #expect(resolved(.weekly, providers: false, github: true) == .githubToday)
    #expect(resolved(.githubToday, providers: false, github: false) == .iconOnly)
    #expect(resolved(.weekly, providers: true, github: false) == .weekly)
}

@Test func pushOnlyLimitsAgeAndExpirePerWindow() {
    let push = ProviderDescriptor(
        id: b, displayName: "B", symbolName: "terminal", heatmapHue: .blue, capabilities: .limits,
        tokenCategories: [], limitsPolicy: nil, limitsStaleAfter: .seconds(1800))
    let report = LimitsReport(
        provider: b,
        windows: [
            UsageWindow(label: "session", kind: .session, usedPercent: 90, isBelowOne: false, resetsAt: now),
            UsageWindow(label: "week", kind: .weekly, usedPercent: 64, isBelowOne: false, resetsAt: now + 3600),
        ], billingNote: nil, insights: nil, rawOutput: nil)
    let providers = [
        limits("a", (.weekly, 50)), (push, Snapshot(value: report, fetchedAt: now - 1801, origin: .cache)),
    ]
    #expect(label(.primary, provider: "b", providers).meter == nil)
    let weekly = label(.weekly, provider: "b", providers)
    #expect(weekly.text == "~64%")
    #expect(weekly.companion == nil)
    #expect(label(.highest, providers).source == .provider(b))
}

/// FR-12: the menu bar builder's layouts read and write `menuBarMode` and `menuBarItems`.
@Test func layoutsMapToModesAndItems() {
    #expect(MenuBarLayout(mode: .weekly, items: .one) == .single)
    #expect(MenuBarLayout(mode: .weekly, items: .perProvider) == .separate)
    #expect(MenuBarLayout(mode: .eachProvider, items: .perProvider) == .sideBySide)
    #expect(MenuBarLayout(mode: .allInOne, items: .one) == .combined)
    #expect(MenuBarLayout(mode: .githubToday, items: .perProvider) == .github)
    // A layout keeps the value it shares with the mode it leaves, and drops what it cannot show.
    #expect(MenuBarLayout.single.settings(from: .weekly) == (.weekly, .one))
    #expect(MenuBarLayout.single.settings(from: .allInOne) == (.primary, .one))
    #expect(MenuBarLayout.separate.settings(from: .highest) == (.primary, .perProvider))
    #expect(MenuBarLayout.separate.settings(from: .iconOnly) == (.iconOnly, .perProvider))
    #expect(MenuBarLayout.combined.settings(from: .weekly) == (.allInOne, .one))
    #expect(MenuBarLayout.github.settings(from: .primary) == (.githubToday, .one))
}

/// Only layouts whose sources are on are offered; with every source off the one left is `single` (`iconOnly`).
@Test func onlyLayoutsOfSourcesThatAreOnAreOffered() {
    let all = MenuBarMode.offered(providers: true, github: true)
    #expect(MenuBarLayout.offered(modes: all, providers: 2) == MenuBarLayout.allCases)
    #expect(MenuBarLayout.offered(modes: all, providers: 1) == [.single, .github])
    #expect(
        MenuBarLayout.offered(modes: MenuBarMode.offered(providers: false, github: true), providers: 0) == [.github])
    #expect(
        MenuBarLayout.offered(modes: MenuBarMode.offered(providers: false, github: false), providers: 0) == [.single])
}
