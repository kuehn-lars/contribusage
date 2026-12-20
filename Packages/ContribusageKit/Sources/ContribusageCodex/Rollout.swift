import ContribusageCore
import Foundation

/// Only the usage projection of the record. Unknown fields never reach provider state.
struct Rollout: Decodable {
    let type: String
    let timestamp: String
    let payload: Payload

    /// Every field is read on its own, so an unexpected one costs only itself.
    struct Payload: Decodable {
        let type, id, threadSource, turn, rootTurn, turnTrigger, model: String?
        let isFork: Bool
        let usage: Usage?
        let rateLimits: Quota?

        enum Key: String, CodingKey {
            case type, id, model, info
            case threadSource = "thread_source"
            case forkedFrom = "forked_from_id"
            case turn = "turn_id"
            case rootTurn = "root_turn_id"
            case attribution = "turn_attribution"
            case trigger = "turn_trigger"
            case rateLimits = "rate_limits"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Key.self)
            func text(_ key: Key) -> String? { try? fields.decode(String.self, forKey: key) }
            func isSet(_ key: Key) -> Bool { (try? fields.decodeNil(forKey: key)) == false }
            type = text(.type)
            id = text(.id)
            threadSource = text(.threadSource)
            isFork = isSet(.forkedFrom)
            turn = text(.turn)
            rootTurn = text(.rootTurn)
            turnTrigger = try? fields.nestedContainer(keyedBy: Key.self, forKey: .attribution)
                .decode(String.self, forKey: .trigger)
            model = text(.model)
            usage = isSet(.info) ? (try? fields.decode(Usage.self, forKey: .info)) ?? Usage() : nil
            rateLimits = try? fields.decode(Quota.self, forKey: .rateLimits)
        }
    }

    /// The session's counter and its last increment; `nil` without a complete, consistent breakdown.
    struct Usage: Decodable {
        var last, total: TokenCounts?

        enum Key: String, CodingKey {
            case last = "last_token_usage"
            case total = "total_token_usage"
        }

        init() {}

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Key.self)
            last = (try? fields.decode(Counts.self, forKey: .last))?.tokens
            total = (try? fields.decode(Counts.self, forKey: .total))?.tokens
        }
    }

    private struct Counts: Decodable {
        let input, cached, output, total: Int
        let cacheWrite: Int?

        enum CodingKeys: String, CodingKey {
            case input = "input_tokens"
            case cached = "cached_input_tokens"
            case output = "output_tokens"
            case total = "total_tokens"
            case cacheWrite = "cache_write_input_tokens"
        }

        /// Codex's input includes the cached input and its output the reasoning. How it counts cache writes is
        /// unverified (R-8).
        var tokens: TokenCounts? {
            let range = 0...1_000_000_000_000  // keeps every sum in range
            guard range.contains(input), range.contains(output), (0...input).contains(cached),
                cacheWrite ?? 0 == 0, total == input + output
            else { return nil }
            return TokenCounts(input: input - cached, output: output, cacheRead: cached)
        }
    }

    struct Quota: Decodable {
        let windows: [UsageWindow]
        let plan: String?
        enum Key: String, CodingKey {
            case limitID = "limit_id"
            case primary, secondary
            case planType = "plan_type"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Key.self)
            var found: [UsageWindow] = []
            if try fields.decode(String.self, forKey: .limitID) == "codex" {
                for key in [Key.primary, .secondary] {
                    guard let slot = try? fields.decode(Slot.self, forKey: key),
                        let window = slot.window, !found.contains(window)
                    else { continue }
                    found.append(window)
                }
            }
            windows = found
            plan = planName(try? fields.decode(String.self, forKey: .planType))
        }
    }

    struct Slot: Decodable {
        let usedPercent: Double
        let windowMinutes: Int
        let resetsAt: Int?

        enum Key: String, CodingKey {
            case usedPercent = "used_percent"
            case windowMinutes = "window_minutes"
            case resetsAt = "resets_at"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Key.self)
            usedPercent = try fields.decode(Double.self, forKey: .usedPercent)
            windowMinutes = try fields.decode(Int.self, forKey: .windowMinutes)
            resetsAt = try? fields.decode(Int.self, forKey: .resetsAt)
        }

        var window: UsageWindow? { UsageWindow(usedPercent: usedPercent, minutes: windowMinutes, reset: resetsAt) }
    }

    var date: Date? {
        try? Date(timestamp, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: timestamp.contains(".")))
    }

    var observation: LimitsReport? {
        guard type == "event_msg", payload.type == "token_count",
            let quota = payload.rateLimits, !quota.windows.isEmpty,
            let date
        else { return nil }
        return LimitsReport(
            provider: .codex, windows: quota.windows, billingNote: nil, insights: nil, rawOutput: nil,
            observedAt: date, plan: quota.plan)
    }
}

extension UsageWindow {
    /// One window as both sources report it (SPEC §8.5.3), so labels and notification keys agree; `nil` if unusable.
    init?(usedPercent: Double, minutes: Int, reset: Int?) {
        guard (0...100).contains(usedPercent), minutes > 0 else { return nil }
        let kind: WindowKind =
            switch minutes {
            case 300: .session
            case 10_080: .weekly
            default: .other
            }
        let resetsAt = reset.flatMap {
            (1...253_402_300_799).contains($0) ? Date(timeIntervalSince1970: Double($0)) : nil
        }
        self.init(
            label: "\(minutes)", kind: kind, usedPercent: usedPercent,
            isBelowOne: usedPercent > 0 && usedPercent < 1, resetsAt: resetsAt)
    }
}

/// Only a verified marker becomes a name (SPEC §8.5.3), so no free text reaches the UI or diagnostics.
func planName(_ marker: String?) -> String? { marker == "plus" ? "Plus" : nil }

/// The duration in minutes stays the key across locale and plan changes.
func title(_ label: String) -> String {
    switch label {
    case "300": return String(localized: "5 hours", bundle: .module)
    case "10080": return String(localized: "Weekly", bundle: .module)
    default:
        guard let minutes = Int(label) else { return label }
        return String(localized: "\(minutes) min", bundle: .module)
    }
}
