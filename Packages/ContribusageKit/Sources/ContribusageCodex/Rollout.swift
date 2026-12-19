import ContribusageCore
import Foundation

/// Only the usage projection of the record. Unknown fields never reach provider state.
struct Rollout: Decodable {
    let type: String
    let timestamp: String
    let payload: Payload
    struct Payload: Decodable {
        let type: String
        let rateLimits: Quota?
        enum CodingKeys: String, CodingKey {
            case type
            case rateLimits = "rate_limits"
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
            // Only a verified marker becomes a name (SPEC §8.5.3), so no free text reaches the UI or diagnostics.
            plan = (try? fields.decode(String.self, forKey: .planType)) == "plus" ? "Plus" : nil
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

        var window: UsageWindow? {
            guard (0...100).contains(usedPercent), windowMinutes > 0 else { return nil }
            let kind: WindowKind =
                switch windowMinutes {
                case 300: .session
                case 10_080: .weekly
                default: .other
                }
            let reset = resetsAt.flatMap {
                (1...253_402_300_799).contains($0) ? Date(timeIntervalSince1970: Double($0)) : nil
            }
            return UsageWindow(
                label: "\(windowMinutes)", kind: kind, usedPercent: usedPercent,
                isBelowOne: usedPercent > 0 && usedPercent < 1, resetsAt: reset)
        }
    }

    var observation: LimitsReport? {
        guard type == "event_msg", payload.type == "token_count",
            let quota = payload.rateLimits, !quota.windows.isEmpty,
            let date = try? Date(
                timestamp, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: timestamp.contains(".")))
        else { return nil }
        return LimitsReport(
            provider: .codex, windows: quota.windows, billingNote: nil, insights: nil, rawOutput: nil,
            observedAt: date, plan: quota.plan)
    }
}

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
