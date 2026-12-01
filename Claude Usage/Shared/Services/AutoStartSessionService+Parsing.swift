import Foundation
import CoreFoundation

extension AutoStartSessionService {
    private struct SessionWindow {
        let percentage: Double
        let resetTime: Date
        let hasOpenWindow: Bool
    }

    func parseUsageResponse(_ data: Data) throws -> (usage: ClaudeUsage, hasOpenWindow: Bool) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppError(code: .apiParsingFailed, message: "Failed to parse usage data", isRecoverable: false)
        }
        let window = parseSessionWindow(json["five_hour"] as? [String: Any])
        let sevenDay = json["seven_day"] as? [String: Any]
        var usage = ClaudeUsage.empty
        usage.sessionPercentage = window.percentage
        usage.sessionResetTime = window.resetTime
        // Same signal as ClaudeAPIService.parseUsageResponse: the session limit
        // is absent only when five_hour is null and limits[] has no non-weekly
        // entry. The usage is saved to the profile, so the two must agree.
        let limits = json["limits"] as? [[String: Any]] ?? []
        let hasNonWeeklyLimit = limits.contains { limit in
            (limit["group"] as? String).map { $0 != "weekly" } ?? false
        }
        usage.hasSessionLimit = json["five_hour"] is [String: Any] || hasNonWeeklyLimit
        usage.weeklyLimit = Constants.weeklyLimit
        usage.weeklyPercentage = try parseWeeklyUtilization(sevenDay?["utilization"])
        usage.weeklyResetTime = parseResetTime(sevenDay?["resets_at"]) ?? usage.weeklyResetTime
        usage.weeklyTokensUsed = try tokenCount(for: usage.weeklyPercentage, limit: usage.weeklyLimit)
        let opus = parseModelWeeklyUsage(json["seven_day_opus"] as? [String: Any])
        usage.opusWeeklyPercentage = opus.percentage
        usage.opusWeeklyTokensUsed = try tokenCount(for: opus.percentage, limit: usage.weeklyLimit)
        usage.opusWeeklyResetTime = opus.resetTime
        let sonnet = parseModelWeeklyUsage(json["seven_day_sonnet"] as? [String: Any])
        usage.sonnetWeeklyPercentage = sonnet.percentage
        usage.sonnetWeeklyTokensUsed = try tokenCount(for: sonnet.percentage, limit: usage.weeklyLimit)
        usage.sonnetWeeklyResetTime = sonnet.resetTime
        return (usage, window.hasOpenWindow)
    }

    private func parseSessionWindow(
        _ json: [String: Any]?
    ) -> SessionWindow {
        let percentage = json?["utilization"].map(parseUtilization) ?? 0
        var resetTime = Date().addingTimeInterval(Constants.sessionWindow)
        var hasOpenWindow = false
        // A window may still round to 0%. Its live reset time distinguishes it
        // from a closed window; the synthesized fallback alone cannot do that.
        if let resetsAt = json?["resets_at"] as? String {
            resetTime = parseResetTime(resetsAt) ?? resetTime
            hasOpenWindow = resetTime > Date()
        }
        return SessionWindow(percentage: percentage, resetTime: resetTime, hasOpenWindow: hasOpenWindow)
    }

    private func parseModelWeeklyUsage(_ json: [String: Any]?) -> (percentage: Double, resetTime: Date?) {
        let percentage = json?["utilization"].map(parseUtilization) ?? 0
        return (percentage, parseResetTime(json?["resets_at"]))
    }

    private func parseResetTime(_ value: Any?) -> Date? {
        guard let value = value as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let formatterWithoutFractions = ISO8601DateFormatter()
        formatterWithoutFractions.formatOptions = [.withInternetDateTime]
        let date = formatter.date(from: value) ?? formatterWithoutFractions.date(from: value)
        if date == nil {
            LoggingService.shared.logWarning(
                "Invalid auto-start reset timestamp; retaining the existing reset fallback"
            )
        }
        return date
    }

    private func parseWeeklyUtilization(_ value: Any?) throws -> Double {
        let percentage: Double?
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            percentage = number.doubleValue
        } else if let string = value as? String {
            percentage = Double(string.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "%", with: ""))
        } else {
            percentage = nil
        }
        guard let percentage = percentage, percentage.isFinite, percentage >= 0 else {
            throw AppError(
                code: .apiParsingFailed,
                message: "Weekly utilization is missing or invalid; auto-start skipped",
                isRecoverable: true
            )
        }
        return percentage
    }

    private func tokenCount(for percentage: Double, limit: Int) throws -> Int {
        guard percentage.isFinite else {
            throw AppError(
                code: .apiParsingFailed,
                message: "Weekly utilization is out of range; auto-start skipped",
                isRecoverable: true
            )
        }
        let product = Double(limit) * (percentage / 100.0)
        guard product.isFinite, let tokens = Int(exactly: product.rounded(.towardZero)) else {
            throw AppError(
                code: .apiParsingFailed,
                message: "Weekly utilization is out of range; auto-start skipped",
                isRecoverable: true
            )
        }
        return tokens
    }

    private func parseUtilization(_ value: Any) -> Double {
        if let intValue = value as? Int {
            return Double(intValue)
        }
        if let doubleValue = value as? Double {
            return doubleValue
        }
        if let stringValue = value as? String {
            let cleaned = stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "%", with: "")
            if let parsed = Double(cleaned) {
                return parsed
            }
        }
        return 0.0
    }

    /// Parse the completion response (SSE format) to extract session reset time from messageLimit.windows.5h

    func parseCompletionResponseForResetTime(_ data: Data) -> Date? {
        guard let responseString = String(data: data, encoding: .utf8) else { return nil }

        // The response is SSE format - find the last completion event with messageLimit data
        let lines = responseString.components(separatedBy: "\n")
        for line in lines.reversed() {
            if line.hasPrefix("data: "),
               let jsonStart = line.index(line.startIndex, offsetBy: 6, limitedBy: line.endIndex),
               let jsonData = String(line[jsonStart...]).data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
               let messageLimit = json["messageLimit"] as? [String: Any],
               let windows = messageLimit["windows"] as? [String: Any],
               let fiveH = windows["5h"] as? [String: Any],
               let resetsAt = fiveH["resets_at"] as? Double {
                return Date(timeIntervalSince1970: resetsAt)
            }
        }
        return nil
    }
}
