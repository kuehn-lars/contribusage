import ContribusageCore
import Foundation

/// What one rollout contributes to the daily statistics (SPEC §8.5.3, §8.5.6).
struct RolloutActivity {
    /// The user session the days count for; `nil` for a subagent's rollout.
    private(set) var session: String?
    /// Without sessions: one session can span several rollouts.
    private(set) var days: [DayKey: ActivityDay] = [:]
    var skipped = 0
    /// `nil` before the first `session_meta`, the rollout's own: a fork also repeats its parent's.
    private var isFork: Bool?
    private var requests: Set<String> = []
    private var turn: String?
    private var model: String?
    private var counter = TokenCounts()

    mutating func add(_ record: Rollout, now: Date, calendar: Calendar) {
        let payload = record.payload
        if record.type == "session_meta", isFork == nil {
            isFork = payload.isFork
            session = payload.threadSource == "user" ? payload.id : nil
        }
        // A fork repeats its parent's history, which is not its own usage.
        guard isFork == false else { return }
        switch (record.type, payload.type) {
        case ("turn_context", _):
            model = turn != nil && payload.turn == turn ? payload.model : nil
        case ("event_msg", "task_started"):
            turn = payload.turn
            model = nil
            guard session != nil, let turn, payload.rootTurn == turn, payload.turnTrigger == "user",
                requests.insert(turn).inserted
            else { return }
            count(record, now, calendar) { $0.requests += 1 }
        case ("event_msg", "task_complete"), ("event_msg", "turn_aborted"):
            turn = nil
            model = nil
        case ("event_msg", "token_count"):
            guard let usage = payload.usage else { return }
            guard let total = usage.total else {
                skipped += 1
                return
            }
            guard total != counter else { return }
            var expected = counter
            counter = total
            guard let last = usage.last, last.total > 0 else {
                skipped += 1
                return
            }
            expected += last
            guard expected == total else {
                skipped += 1
                return
            }
            count(record, now, calendar) { [model] in
                $0.tokens += last
                if let model { $0.byModel[model, default: TokenCounts()] += last }
            }
        default: break
        }
    }

    private mutating func count(
        _ record: Rollout, _ now: Date, _ calendar: Calendar, _ change: (inout ActivityDay) -> Void
    ) {
        guard let date = record.date, date <= now else {
            skipped += 1
            return
        }
        let key = DayKey(date, calendar: calendar)
        change(
            &days[key, default: ActivityDay(day: key, requests: 0, sessions: 0, tokens: TokenCounts(), byModel: [:])])
    }
}

extension Collection<RolloutActivity> {
    /// The days of all rollouts, oldest first; a session counts once on every day it was active.
    var days: [ActivityDay] {
        var days: [DayKey: ActivityDay] = [:]
        var sessions: [DayKey: Set<String>] = [:]
        for rollout in self {
            for (key, day) in rollout.days {
                var sum =
                    days[key] ?? ActivityDay(day: key, requests: 0, sessions: 0, tokens: TokenCounts(), byModel: [:])
                sum.requests += day.requests
                sum.tokens += day.tokens
                for (model, tokens) in day.byModel { sum.byModel[model, default: TokenCounts()] += tokens }
                if let session = rollout.session, sessions[key, default: []].insert(session).inserted {
                    sum.sessions += 1
                }
                days[key] = sum
            }
        }
        return days.values.sorted { $0.day < $1.day }
    }
}
