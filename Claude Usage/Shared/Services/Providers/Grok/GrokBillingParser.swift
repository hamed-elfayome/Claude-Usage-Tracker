import CoreFoundation
import Foundation

/// A weekly SuperGrok quota reading. `usedPercent` is the share already
/// consumed; the UI derives the remainder. A missing reset is not invented.
struct GrokWeeklyQuota: Equatable {
    let usedPercent: Double
    let resetsAt: Date?
    let plan: String?
}

/// Accepts the CLI's usage JSON and legacy billing replies. A prepaid balance
/// alone is not a weekly quota.
enum GrokBillingParser {
    static func quota(from data: Data) -> GrokWeeklyQuota? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if object["error"] != nil, object["result"] == nil {
            return nil
        }
        if let status = object["status"] as? String {
            guard status == "ok", object["period"] as? String == "weekly",
                  let percent = percentage(object["usedPercent"]) else { return nil }
            return GrokWeeklyQuota(
                usedPercent: percent,
                resetsAt: (object["resetsAt"] as? String).flatMap { Date.fromISO8601($0) },
                plan: object["plan"] as? String
            )
        }

        let payload = object["result"] as? [String: Any] ?? object
        guard let config = payload["config"] as? [String: Any],
              let percent = percentage(config["creditUsagePercent"]),
              let period = config["currentPeriod"] as? [String: Any],
              period["type"] as? String == "USAGE_PERIOD_TYPE_WEEKLY" else {
            return nil
        }
        return GrokWeeklyQuota(
            usedPercent: percent,
            resetsAt: (period["end"] as? String).flatMap { Date.fromISO8601($0) },
            plan: payload["subscription_tier"] as? String
        )
    }

    static func usage(from quota: GrokWeeklyQuota, now: Date = Date()) -> ClaudeUsage {
        var usage = ClaudeUsage.empty
        usage.weeklyLimit = 0
        usage.sessionPercentage = 0
        usage.sessionTokensUsed = 0
        usage.sessionLimit = 0
        usage.hasSessionLimit = false
        usage.hasWeeklyLimit = true
        usage.weeklyPercentage = quota.usedPercent
        usage.weeklyTokensUsed = 0
        usage.planType = quota.plan
        usage.lastUpdated = now
        if let reset = quota.resetsAt {
            usage.weeklyResetTime = reset
            usage.weeklyResetKnown = true
        } else {
            usage.weeklyResetKnown = false
        }
        return usage
    }

    private static func percentage(_ value: Any?) -> Double? {
        // JSONSerialization bridges both numbers and booleans to NSNumber.
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              (0...100).contains(number.doubleValue) else { return nil }
        return number.doubleValue
    }
}

/// `nil` means this line is not a reply to our outstanding request.
nonisolated enum GrokCLIProtocol {
    static func reply(to id: Int, in line: Data) -> Result<Data, GrokCLIError>? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["method"] == nil,
              let replyID = object["id"] as? NSNumber, CFGetTypeID(replyID) != CFBooleanGetTypeID(),
              replyID == NSNumber(value: id) else { return nil }

        guard object["jsonrpc"] as? String == "2.0" else { return .failure(.unavailable) }
        if let error = object["error"] as? [String: Any] {
            let message = (error["message"] as? String)?.lowercased() ?? ""
            if message.contains("authentication required") || message.contains("grok login") {
                return .failure(.authenticationRequired)
            }
            return .failure(.unavailable)
        }
        guard object["error"] == nil, object["result"] is [String: Any] else { return .failure(.unavailable) }
        return .success(line)
    }
}
