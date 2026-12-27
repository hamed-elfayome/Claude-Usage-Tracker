import Foundation

/// Main data model representing Claude Code usage statistics
struct ClaudeUsage: Codable, Equatable {
    // Session data (5-hour rolling window)
    var sessionTokensUsed: Int
    var sessionLimit: Int
    var sessionPercentage: Double
    var sessionResetTime: Date

    /// Whether the plan has a 5-hour session limit. `false` when the usage API
    /// reports no session window (e.g. `five_hour: null` on Ultra); the session
    /// fields then hold placeholders and consumers should hide the session metric.
    var hasSessionLimit: Bool = true

    /// Whether the plan reports a weekly limit. `false` when the usage API returns
    /// no weekly window and no limits at all, as it does for the free plan (#312).
    var hasWeeklyLimit: Bool = true

    /// Whether `sessionResetTime` / `weeklyResetTime` came from the provider. When the
    /// API sends no parseable reset (e.g. `resets_at: null` before a session starts,
    /// or a format the parser can't read, #391), those fields hold a synthesized
    /// placeholder that must not be shown or used for pace.
    var sessionResetKnown: Bool = true
    var weeklyResetKnown: Bool = true

    /// The session reset, or `nil` when the provider didn't report one.
    var knownSessionResetTime: Date? { sessionResetKnown ? sessionResetTime : nil }
    /// The weekly reset, or `nil` when the provider didn't report one.
    var knownWeeklyResetTime: Date? { weeklyResetKnown ? weeklyResetTime : nil }

    /// Room left for auto-switch: the session window when the plan has one, otherwise
    /// the weekly limit (weekly-only providers such as Grok).
    var hasCapacityForAutoSwitch: Bool {
        if hasSessionLimit { return effectiveSessionPercentage < 100 }
        return !hasWeeklyLimit || weeklyPercentage < 100
    }

    /// Returns 0% if there is no session limit or its window has expired, otherwise the raw percentage.
    var effectiveSessionPercentage: Double {
        !hasSessionLimit || sessionResetTime < Date() ? 0.0 : sessionPercentage
    }

    // Weekly data (all models)
    var weeklyTokensUsed: Int
    var weeklyLimit: Int
    var weeklyPercentage: Double
    var weeklyResetTime: Date

    /// Length of the secondary (long) window in seconds, for providers whose
    /// long window is not a week (QwenCloud's subscription month). `nil` means
    /// the usual 7 days. Pace and time markers use `weeklyPeriodDuration`.
    var weeklyWindowLength: TimeInterval? = nil

    /// Credits used and the credit allowance of the secondary window, for
    /// providers that meter in credits rather than tokens (QwenCloud). `nil`
    /// when not reported; the popover then shows no credits line.
    var weeklyCreditsUsed: Double? = nil
    var weeklyCreditsLimit: Double? = nil

    /// The secondary window's length: `weeklyWindowLength`, else 7 days.
    var weeklyPeriodDuration: TimeInterval {
        if let length = weeklyWindowLength, length > 0 { return length }
        return Constants.weeklyWindow
    }

    // Weekly data (Opus only)
    var opusWeeklyTokensUsed: Int
    var opusWeeklyPercentage: Double
    var opusWeeklyResetTime: Date? = nil

    // Weekly data (Sonnet only)
    var sonnetWeeklyTokensUsed: Int
    var sonnetWeeklyPercentage: Double
    var sonnetWeeklyResetTime: Date?

    // Weekly data (Design only)
    var designWeeklyTokensUsed: Int
    var designWeeklyPercentage: Double
    var designWeeklyResetTime: Date?

    // Weekly data (Fable only)
    var fableWeeklyTokensUsed: Int
    var fableWeeklyPercentage: Double
    var fableWeeklyResetTime: Date?

    // Extra usage data
    var costUsed: Double?
    var costLimit: Double?
    var costCurrency: String?

    // Overage credit grant balance
    var overageBalance: Double?
    var overageBalanceCurrency: String?

    // Member's own month-to-date spend from /usage/spend, in minor units
    // (see ClaudeAPIService.fetchPersonalSpend)
    var personalSpendUsed: Double?
    var personalSpendCurrency: String?
    /// Member's monthly spend limit as set by the organization, in cents.
    /// From the `/usage` response's `spend.limit`; `nil` when none is set.
    var personalSpendLimit: Double?

    // Provider plan/credits (populated by providers that report them, e.g. Codex)
    var planType: String?
    var creditsBalance: Double?
    var creditsUnlimited: Bool?

    /// Every quota the provider reports, in display order, for providers whose
    /// account has more limits than the session/weekly pair that drives the
    /// menu bar (e.g. Antigravity's per-model-group pools). When non-empty the
    /// popover lists these instead of the session/weekly rows. Empty for
    /// providers that report only the pair.
    var quotas: [UsageQuota] = []

    // Metadata
    var lastUpdated: Date
    var userTimezone: TimeZone

    /// Remaining percentage (100 - used percentage)
    var remainingPercentage: Double {
        max(0, 100 - effectiveSessionPercentage)
    }

    /// Returns the status level based on remaining percentage (like Mac battery indicator)
    /// DEPRECATED: Use UsageStatusCalculator.calculateStatus() instead for display-aware logic
    /// This property remains for backwards compatibility only
    /// - > 20% remaining: safe (green)
    /// - 10-20% remaining: moderate (orange)
    /// - < 10% remaining: critical (red)
    @available(*, deprecated, message: "Use UsageStatusCalculator.calculateStatus() with showRemaining parameter")
    var statusLevel: UsageStatusLevel {
        switch remainingPercentage {
        case 20...:
            return .safe
        case 10..<20:
            return .moderate
        default:
            return .critical
        }
    }

    /// Empty usage data (used when no data is available)
    static var empty: ClaudeUsage {
        ClaudeUsage(
            sessionTokensUsed: 0,
            sessionLimit: 0,
            sessionPercentage: 0,
            sessionResetTime: Date().addingTimeInterval(5 * 60 * 60),
            weeklyTokensUsed: 0,
            weeklyLimit: 1_000_000,
            weeklyPercentage: 0,
            weeklyResetTime: Date().nextMonday1259pm(),
            opusWeeklyTokensUsed: 0,
            opusWeeklyPercentage: 0,
            opusWeeklyResetTime: nil,
            sonnetWeeklyTokensUsed: 0,
            sonnetWeeklyPercentage: 0,
            sonnetWeeklyResetTime: nil,
            designWeeklyTokensUsed: 0,
            designWeeklyPercentage: 0,
            designWeeklyResetTime: nil,
            fableWeeklyTokensUsed: 0,
            fableWeeklyPercentage: 0,
            fableWeeklyResetTime: nil,
            costUsed: nil,
            costLimit: nil,
            costCurrency: nil,
            overageBalance: nil,
            overageBalanceCurrency: nil,
            lastUpdated: Date(),
            userTimezone: .current
        )
    }

    /// The monthly spend limit to measure against: the user's own target when
    /// set, otherwise the limit the organization reports for the member.
    func effectiveMonthlySpendLimit(targetCents: Double?) -> Double? {
        if let target = targetCents, target > 0, target.isFinite { return target }
        if let limit = personalSpendLimit, limit > 0, limit.isFinite { return limit }
        return nil
    }

    /// Month-to-date spend as a percentage of the monthly spend limit, for
    /// plans whose only reported limit is the organization's spend limit. The
    /// menu bar shows it in place of the weekly reading. `nil` when the plan
    /// reports a session or weekly limit, or no spend limit.
    func reportedMonthlySpendPercentage(targetCents: Double?) -> Double? {
        guard !hasSessionLimit, !hasWeeklyLimit, personalSpendLimit != nil,
              let used = personalSpendUsed, used.isFinite,
              let limit = effectiveMonthlySpendLimit(targetCents: targetCents) else {
            return nil
        }
        // Capped at 999: spend can pass a user's own target many times over, and a
        // fourth digit would widen a multi-profile item, whose width must not change
        // between refreshes on macOS 26 (#381). The popover shows the exact amount.
        return min(max(used / limit * 100.0, 0), 999)
    }

    /// Takes the `/usage/spend` total only when `/usage` did not report the member's
    /// spend itself. When `/usage` carries `spend.used`, that is the figure that sits
    /// next to the organization's limit, and `/usage/spend` has been seen to disagree
    /// with it (0.00 against claude.ai's $1.12, #375). A limit without a usable `used`
    /// still takes the `/usage/spend` figure.
    mutating func applyPersonalSpendFallback(_ personal: (usedMinorUnits: Double, currency: String)) {
        guard personalSpendLimit == nil || personalSpendUsed == nil else { return }
        personalSpendUsed = personal.usedMinorUnits
        personalSpendCurrency = personal.currency
    }

    /// The calendar month containing `now`, as the reset time (start of the
    /// next month) and the month's length. Spend is month-to-date in the local
    /// calendar (see ClaudeAPIService.fetchPersonalSpend).
    static func currentMonthWindow(now: Date = Date(), calendar: Calendar = .current) -> (resetTime: Date, duration: TimeInterval)? {
        guard let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)),
              let end = calendar.date(byAdding: .month, value: 1, to: start) else {
            return nil
        }
        return (end, end.timeIntervalSince(start))
    }

}

/// One quota window as the provider reports it, for the popover's full list
/// (`ClaudeUsage.quotas`).
struct UsageQuota: Codable, Equatable, Identifiable {
    enum Window: String, Codable {
        case session  // 5-hour rolling window
        case weekly
        case daily    // e.g. Gemini's per-model daily quota
    }

    /// The provider's id for the quota (e.g. agy's `3p-weekly`).
    let id: String
    /// Localization key of the quota's name (e.g. the model group).
    let titleKey: String
    let window: Window
    let usedPercentage: Double
    /// `nil` while the window has not started: no countdown is shown then.
    let resetTime: Date?
}

/// Usage status level for color coding
/// Thresholds depend on display mode (used vs remaining percentage)
enum UsageStatusLevel {
    case safe       // Used mode: 0-50% used | Remaining mode: >20% remaining
    case moderate   // Used mode: 50-80% used | Remaining mode: 10-20% remaining
    case critical   // Used mode: 80-100% used | Remaining mode: <10% remaining
}

// MARK: - Backward-compatible decoding
//
// Synthesized Codable makes every newly added non-optional field a decode
// REQUIREMENT for data written by older app versions. Profiles cache their
// last ClaudeUsage in profiles_v3, so a strict decoder here made
// ProfileStore.loadProfiles() throw on pre-upgrade data and return [] —
// wiping every profile on update (found via PR #271, thanks @yelloduxx).
// Every field decodes tolerantly with a neutral default, so new fields can
// be added without a migration. Lives in an extension so the struct keeps
// its memberwise initializer.
extension ClaudeUsage {
    private enum CodingKeys: String, CodingKey {
        case sessionTokensUsed, sessionLimit, sessionPercentage, sessionResetTime, hasSessionLimit, hasWeeklyLimit
        case sessionResetKnown, weeklyResetKnown
        case weeklyTokensUsed, weeklyLimit, weeklyPercentage, weeklyResetTime, weeklyWindowLength
        case weeklyCreditsUsed, weeklyCreditsLimit
        case opusWeeklyTokensUsed, opusWeeklyPercentage, opusWeeklyResetTime
        case sonnetWeeklyTokensUsed, sonnetWeeklyPercentage, sonnetWeeklyResetTime
        case designWeeklyTokensUsed, designWeeklyPercentage, designWeeklyResetTime
        case fableWeeklyTokensUsed, fableWeeklyPercentage, fableWeeklyResetTime
        case costUsed, costLimit, costCurrency
        case overageBalance, overageBalanceCurrency
        case personalSpendUsed, personalSpendCurrency, personalSpendLimit
        case planType, creditsBalance, creditsUnlimited
        case quotas
        case lastUpdated, userTimezone
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            sessionTokensUsed: try c.decodeIfPresent(Int.self, forKey: .sessionTokensUsed) ?? 0,
            sessionLimit: try c.decodeIfPresent(Int.self, forKey: .sessionLimit) ?? 0,
            sessionPercentage: try c.decodeIfPresent(Double.self, forKey: .sessionPercentage) ?? 0,
            sessionResetTime: try c.decodeIfPresent(Date.self, forKey: .sessionResetTime) ?? Date(),
            hasSessionLimit: try c.decodeIfPresent(Bool.self, forKey: .hasSessionLimit) ?? true,
            hasWeeklyLimit: try c.decodeIfPresent(Bool.self, forKey: .hasWeeklyLimit) ?? true,
            weeklyTokensUsed: try c.decodeIfPresent(Int.self, forKey: .weeklyTokensUsed) ?? 0,
            weeklyLimit: try c.decodeIfPresent(Int.self, forKey: .weeklyLimit) ?? 0,
            weeklyPercentage: try c.decodeIfPresent(Double.self, forKey: .weeklyPercentage) ?? 0,
            weeklyResetTime: try c.decodeIfPresent(Date.self, forKey: .weeklyResetTime) ?? Date(),
            weeklyWindowLength: (try? c.decodeIfPresent(TimeInterval.self, forKey: .weeklyWindowLength)) ?? nil,
            weeklyCreditsUsed: (try? c.decodeIfPresent(Double.self, forKey: .weeklyCreditsUsed)) ?? nil,
            weeklyCreditsLimit: (try? c.decodeIfPresent(Double.self, forKey: .weeklyCreditsLimit)) ?? nil,
            opusWeeklyTokensUsed: try c.decodeIfPresent(Int.self, forKey: .opusWeeklyTokensUsed) ?? 0,
            opusWeeklyPercentage: try c.decodeIfPresent(Double.self, forKey: .opusWeeklyPercentage) ?? 0,
            opusWeeklyResetTime: try c.decodeIfPresent(Date.self, forKey: .opusWeeklyResetTime),
            sonnetWeeklyTokensUsed: try c.decodeIfPresent(Int.self, forKey: .sonnetWeeklyTokensUsed) ?? 0,
            sonnetWeeklyPercentage: try c.decodeIfPresent(Double.self, forKey: .sonnetWeeklyPercentage) ?? 0,
            sonnetWeeklyResetTime: try c.decodeIfPresent(Date.self, forKey: .sonnetWeeklyResetTime),
            designWeeklyTokensUsed: try c.decodeIfPresent(Int.self, forKey: .designWeeklyTokensUsed) ?? 0,
            designWeeklyPercentage: try c.decodeIfPresent(Double.self, forKey: .designWeeklyPercentage) ?? 0,
            designWeeklyResetTime: try c.decodeIfPresent(Date.self, forKey: .designWeeklyResetTime),
            fableWeeklyTokensUsed: try c.decodeIfPresent(Int.self, forKey: .fableWeeklyTokensUsed) ?? 0,
            fableWeeklyPercentage: try c.decodeIfPresent(Double.self, forKey: .fableWeeklyPercentage) ?? 0,
            fableWeeklyResetTime: try c.decodeIfPresent(Date.self, forKey: .fableWeeklyResetTime),
            costUsed: try c.decodeIfPresent(Double.self, forKey: .costUsed),
            costLimit: try c.decodeIfPresent(Double.self, forKey: .costLimit),
            costCurrency: try c.decodeIfPresent(String.self, forKey: .costCurrency),
            overageBalance: try c.decodeIfPresent(Double.self, forKey: .overageBalance),
            overageBalanceCurrency: try c.decodeIfPresent(String.self, forKey: .overageBalanceCurrency),
            personalSpendUsed: try c.decodeIfPresent(Double.self, forKey: .personalSpendUsed),
            personalSpendCurrency: try c.decodeIfPresent(String.self, forKey: .personalSpendCurrency),
            personalSpendLimit: try c.decodeIfPresent(Double.self, forKey: .personalSpendLimit),
            planType: try c.decodeIfPresent(String.self, forKey: .planType),
            creditsBalance: try c.decodeIfPresent(Double.self, forKey: .creditsBalance),
            creditsUnlimited: try c.decodeIfPresent(Bool.self, forKey: .creditsUnlimited),
            quotas: (try? c.decodeIfPresent([UsageQuota].self, forKey: .quotas)) ?? [],
            lastUpdated: try c.decodeIfPresent(Date.self, forKey: .lastUpdated) ?? Date(),
            userTimezone: try c.decodeIfPresent(TimeZone.self, forKey: .userTimezone) ?? .current
        )
        sessionResetKnown = (try? c.decodeIfPresent(Bool.self, forKey: .sessionResetKnown)) ?? true
        weeklyResetKnown = (try? c.decodeIfPresent(Bool.self, forKey: .weeklyResetKnown)) ?? true
    }
}
