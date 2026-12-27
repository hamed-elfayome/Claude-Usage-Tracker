//
//  QwenCloudUsageMapper.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//
//  Maps the Token Plan responses onto `ClaudeUsage`. Current plans have one
//  monthly window: it goes into the long (weekly) slot with its real length
//  in `weeklyWindowLength`, and there is no session window. Plans still on
//  the legacy 5-hour + weekly windows map those to session + weekly.
//

import Foundation

/// Everything one refresh read. Only `usage` is required; the rest come from
/// best-effort side calls and are nil when they failed.
struct QwenCloudSnapshot: Equatable {
    let usage: QwenCloudUsageResponse
    var subscription: QwenCloudSubscription?
    var quotaConfig: QwenCloudQuotaConfig?
    var addons: QwenCloudAddonList?
}

enum QwenCloudUsageMapper {
    /// Subscription months are anchored in UTC+8 (resets at 00:00 Singapore time).
    static let billingTimeZone = TimeZone(identifier: "Asia/Singapore") ?? TimeZone(secondsFromGMT: 8 * 3600)!

    static func mapToUsage(_ snapshot: QwenCloudSnapshot, previous: ClaudeUsage? = nil, now: Date = Date()) -> ClaudeUsage {
        var usage = ClaudeUsage.empty
        usage.sessionLimit = 0
        usage.weeklyLimit = 0  // .empty uses a placeholder token limit; QwenCloud reports credits, not tokens

        let windows = snapshot.usage
        let specCode = snapshot.subscription?.specCode

        if let monthly = windows.window(count: 1, unit: .month) ?? windows.windows.last(where: { $0.unit == .month }) {
            usage.hasSessionLimit = false
            usage.hasWeeklyLimit = true
            usage.weeklyPercentage = percentage(monthly, specCode: specCode, quotaConfig: snapshot.quotaConfig) ?? 0
            (usage.weeklyResetTime, usage.weeklyResetKnown) = resetTime(
                monthly.resetTime, previous: previous.flatMap(\.knownWeeklyResetTime),
                placeholder: now.addingTimeInterval(30 * 24 * 60 * 60), now: now)
            usage.weeklyWindowLength = monthLength(endingAt: usage.weeklyResetTime, subscription: snapshot.subscription)
            setCredits(of: monthly, on: &usage, snapshot: snapshot)
            // No session window: no session reset to show, pace or log as a reset.
            usage.sessionResetTime = usage.weeklyResetTime
            usage.sessionResetKnown = false
        } else {
            // Legacy (pre-Sept-2026) windows: 5-hour → session, weekly → weekly.
            let session = windows.window(count: 5, unit: .hour)
                ?? windows.windows.first { $0.unit == .hour || $0.unit == .day }
            let weekly = windows.window(count: 1, unit: .week) ?? windows.windows.first { $0.unit == .week }

            usage.hasSessionLimit = session != nil
            usage.hasWeeklyLimit = weekly != nil
            usage.sessionPercentage = session.flatMap { percentage($0, specCode: specCode, quotaConfig: snapshot.quotaConfig) } ?? 0
            (usage.sessionResetTime, usage.sessionResetKnown) = resetTime(
                session?.resetTime, previous: previous.flatMap(\.knownSessionResetTime),
                placeholder: now.addingTimeInterval(session?.nominalDuration ?? 5 * 60 * 60), now: now)
            usage.weeklyPercentage = weekly.flatMap { percentage($0, specCode: specCode, quotaConfig: snapshot.quotaConfig) } ?? 0
            (usage.weeklyResetTime, usage.weeklyResetKnown) = resetTime(
                weekly?.resetTime, previous: previous.flatMap(\.knownWeeklyResetTime),
                placeholder: now.addingTimeInterval(weekly?.nominalDuration ?? 7 * 24 * 60 * 60), now: now)
            if let weekly, weekly.nominalDuration != Constants.weeklyWindow {
                usage.weeklyWindowLength = weekly.nominalDuration
            }
            if let weekly { setCredits(of: weekly, on: &usage, snapshot: snapshot) }
        }

        if let specCode, !specCode.isEmpty {
            usage.planType = specCode.capitalized
        }
        usage.creditsBalance = creditPackBalance(snapshot.addons)

        usage.lastUpdated = now
        usage.userTimezone = .current
        return usage
    }

    /// Used percentage, 0–100: the reported fraction, else used ÷ total
    /// credits (total from the payload, else quota-config for the tier).
    static func percentage(_ window: QwenCloudUsageWindow, specCode: String?, quotaConfig: QwenCloudQuotaConfig?) -> Double? {
        if let fraction = window.usedFraction, fraction.isFinite {
            return clamp(fraction * 100)
        }
        let credits = credits(window, specCode: specCode, quotaConfig: quotaConfig)
        if let used = credits.used, let total = credits.total, total > 0 {
            return clamp(used / total * 100)
        }
        return nil
    }

    /// Used and total credits of a window. Total: the payload's absolute
    /// field, else quota-config[specCode][window], else nil.
    static func credits(_ window: QwenCloudUsageWindow, specCode: String?, quotaConfig: QwenCloudQuotaConfig?) -> (used: Double?, total: Double?) {
        var total = window.totalCredits.flatMap { $0 > 0 ? $0 : nil }
        if total == nil, let specCode, let key = window.quotaConfigKey {
            total = quotaConfig?.limit(specCode: specCode, window: key)
        }
        var used = window.usedCredits
        if used == nil, let fraction = window.usedFraction, let total {
            used = fraction * total
        }
        return (used, total)
    }

    /// Credits used of the allowance, when both are known (for the popover's
    /// "credits left" line).
    private static func setCredits(of window: QwenCloudUsageWindow, on usage: inout ClaudeUsage, snapshot: QwenCloudSnapshot) {
        let credits = credits(window, specCode: snapshot.subscription?.specCode, quotaConfig: snapshot.quotaConfig)
        guard let used = credits.used, let total = credits.total, total > 0, used.isFinite else { return }
        usage.weeklyCreditsUsed = max(used, 0)
        usage.weeklyCreditsLimit = total
    }

    /// Remaining credits across Credit Packs; nil when there are none (an
    /// account without packs shows no credits row rather than "0").
    static func creditPackBalance(_ addons: QwenCloudAddonList?) -> Double? {
        let inactive: Set<String> = ["EXPIRED", "INVALID", "USED_UP", "EXHAUSTED"]
        let remaining = (addons?.items ?? [])
            .filter { !inactive.contains(($0.status ?? "").uppercased()) }
            .compactMap(\.remainingCredits)
        return remaining.isEmpty ? nil : remaining.reduce(0, +)
    }

    /// The reported reset; else the previous reported reset while it is
    /// still in the future (a now-relative value would move every refresh,
    /// and any move reads as a reset); else `placeholder`, marked unknown so
    /// it is never shown or used for pace (#391).
    static func resetTime(_ reported: Date?, previous: Date?, placeholder: Date, now: Date) -> (date: Date, known: Bool) {
        if let reported { return (reported, true) }
        if let previous, previous > now { return (previous, true) }
        return (placeholder, false)
    }

    /// The subscription month ending at `reset`: start–end of the
    /// subscription when that span is one month long and ends at the reset
    /// (the first month can be longer), else one calendar month in UTC+8.
    static func monthLength(endingAt reset: Date, subscription: QwenCloudSubscription?) -> TimeInterval {
        let day: TimeInterval = 24 * 60 * 60
        if let start = subscription?.startTime, let end = subscription?.endTime,
           abs(end.timeIntervalSince(reset)) < day {
            let span = end.timeIntervalSince(start)
            // The first month runs from the purchase day to the next reset day
            // (the spike account: bought Dec 7, first reset Jan 9 UTC+8).
            if span >= 27 * day && span <= 35 * day { return span }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = billingTimeZone
        if let start = calendar.date(byAdding: .month, value: -1, to: reset) {
            return reset.timeIntervalSince(start)
        }
        return 30 * day
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 100)
    }
}
