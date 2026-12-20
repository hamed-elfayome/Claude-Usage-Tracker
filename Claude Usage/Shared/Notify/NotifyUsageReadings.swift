//
//  NotifyUsageReadings.swift
//  Claude Usage
//
//  Flattens a profile's usage into the readings the payload builder takes.
//

import Foundation

/// Turns the shown profiles' `ClaudeUsage` into the flat readings the payload
/// builder works on.
///
/// This is the seam between the app's model and the Notify! feature. `ClaudeUsage`
/// is a wide struct of named windows, some of which a given provider never
/// fills in; `NotifyQuotaReading` is a flat list of windows that are actually
/// reporting something. Keeping the translation in one pure function means the
/// builder never has to know which provider it is looking at, and the whole
/// mapping is testable without a network or a profile.
///
/// Only windows the provider genuinely reports are included. A per-model
/// weekly window that a provider never fills in would otherwise sort as a
/// healthy 100% and take one of the tile's six slots away from a number that
/// matters.
enum NotifyUsageReadings {

    /// The profiles whose usage goes to the phone: what the menu bar shows,
    /// one profile per provider.
    ///
    /// Each provider has an active profile of its own. Single mode shows the
    /// primary provider's, multi mode one item per shown provider, and that list
    /// (`ProfileManager.getSelectedProfiles()`) is what arrives here, so the
    /// phone and the menu bar agree about what is being watched.
    ///
    /// One per provider because a reading is named by its provider: the tile's
    /// labels read "Claude 5h" and the gauge selection is stored as provider
    /// plus window. Two Claude accounts side by side (Manage Profiles → Show
    /// every selected profile) would put two identical "Claude 5h" labels on
    /// the tile and make the gauge's choice ambiguous, so the provider's active
    /// profile stands for it, or the first one shown when the active one is not.
    ///
    /// - Parameters:
    ///   - selected: the profiles the menu bar shows, in its order.
    ///   - activeProfileIds: each provider's active profile.
    static func publishedProfiles(
        selected: [Profile],
        activeProfileIds: Set<UUID>
    ) -> [Profile] {
        var providers: [Provider] = []
        var chosen: [Provider: Profile] = [:]
        for profile in selected {
            guard let current = chosen[profile.provider] else {
                providers.append(profile.provider)
                chosen[profile.provider] = profile
                continue
            }
            if !activeProfileIds.contains(current.id), activeProfileIds.contains(profile.id) {
                chosen[profile.provider] = profile
            }
        }
        return providers.compactMap { chosen[$0] }
    }

    /// Every reading for the given profiles, in their order. A profile with no
    /// usage fetched yet contributes nothing.
    static func readings(for profiles: [Profile], now: Date = Date()) -> [NotifyQuotaReading] {
        profiles.flatMap { profile -> [NotifyQuotaReading] in
            guard let usage = profile.claudeUsage else { return [] }
            return readings(
                from: usage,
                provider: profile.provider,
                monthlySpendTargetCents: profile.monthlySpendLimitCents,
                now: now
            )
        }
    }

    /// Every quota window worth publishing for one profile's usage.
    ///
    /// - Parameters:
    ///   - usage: the profile's most recent usage.
    ///   - provider: which provider produced it, for the label and capabilities.
    ///   - monthlySpendTargetCents: the profile's own monthly spend target, which
    ///     a plan whose only limit is monthly spend measures against, as the menu
    ///     bar does.
    ///   - now: the moment to measure expiry against, injected for tests.
    static func readings(
        from usage: ClaudeUsage,
        provider: Provider,
        monthlySpendTargetCents: Double? = nil,
        now: Date = Date()
    ) -> [NotifyQuotaReading] {
        let descriptor = provider.descriptor
        let providerId = provider.rawValue
        let providerName = descriptor.displayName
        var quotas: [NotifyQuota] = []

        if !usage.quotas.isEmpty {
            // A provider with more limits than the session/weekly pair (Gemini's
            // per-model daily quotas, Antigravity's model groups) reports them
            // all here, and the pair then only drives the menu bar. The popover
            // lists these instead of the pair, and so does the phone.
            for quota in usage.quotas {
                quotas.append(
                    NotifyQuota(
                        key: QuotaKey.quota(quota.id),
                        label: "\(quota.titleKey.localized) \(windowLabel(for: quota.window))",
                        percentRemaining: remaining(from: quota.usedPercentage),
                        resetsAt: quota.resetTime.flatMap { $0 > now ? $0 : nil }
                    )
                )
            }
        } else {
            appendSessionAndWeekly(to: &quotas, from: usage, now: now)
        }

        // A plan whose only limit is the organization's monthly spend limit has
        // neither window above. The menu bar shows month-to-date spend against
        // that limit instead, and a phone showing nothing would disagree with it.
        if let spentPercentage = usage.reportedMonthlySpendPercentage(targetCents: monthlySpendTargetCents) {
            quotas.append(
                NotifyQuota(
                    key: QuotaKey.monthlySpend,
                    label: "notify.window.monthly_spend".localized,
                    percentRemaining: remaining(from: spentPercentage),
                    resetsAt: ClaudeUsage.currentMonthWindow(now: now)?.resetTime
                )
            )
        }

        // Per-model weekly windows, for the providers that report them. Each is
        // included only when it is actually reporting: a model the account has
        // never used has no window, and a placeholder 100% would take a slot on
        // the tile away from a number the user needs.
        if descriptor.capabilities.perModelBreakdown {
            let weeklyReset = usage.knownWeeklyResetTime.flatMap { $0 > now ? $0 : nil }

            appendModelWindow(
                to: &quotas,
                key: QuotaKey.opusWeekly,
                labelKey: "notify.window.opus",
                usedPercentage: usage.opusWeeklyPercentage,
                resetsAt: usage.opusWeeklyResetTime ?? weeklyReset,
                now: now
            )
            appendModelWindow(
                to: &quotas,
                key: QuotaKey.sonnetWeekly,
                labelKey: "notify.window.sonnet",
                usedPercentage: usage.sonnetWeeklyPercentage,
                resetsAt: usage.sonnetWeeklyResetTime ?? weeklyReset,
                now: now
            )
            appendModelWindow(
                to: &quotas,
                key: QuotaKey.designWeekly,
                labelKey: "notify.window.design",
                usedPercentage: usage.designWeeklyPercentage,
                resetsAt: usage.designWeeklyResetTime ?? weeklyReset,
                now: now
            )
            appendModelWindow(
                to: &quotas,
                key: QuotaKey.fableWeekly,
                labelKey: "notify.window.fable",
                usedPercentage: usage.fableWeeklyPercentage,
                resetsAt: usage.fableWeeklyResetTime ?? weeklyReset,
                now: now
            )
        }

        // A spend allowance with a ceiling is a percentage like any other
        // window, so it draws a bar. Without a ceiling there is nothing to
        // divide by and it is not published at all: a bare "spent so far" number
        // answers no question the user is asking a Lock Screen.
        if let costUsed = usage.costUsed, let costLimit = usage.costLimit, costLimit > 0 {
            quotas.append(
                NotifyQuota(
                    key: QuotaKey.cost,
                    label: "notify.window.spend".localized,
                    percentRemaining: remaining(from: (costUsed / costLimit) * 100),
                    currencyCode: usage.costCurrency,
                    resetsAt: usage.knownWeeklyResetTime.flatMap { $0 > now ? $0 : nil }
                )
            )
        }

        // Money with no ceiling: an overage grant and a prepaid credits balance
        // both publish their formatted balance and no ring, because there is no
        // percentage to draw one from.
        if let overage = usage.overageBalance {
            quotas.append(
                NotifyQuota(
                    key: QuotaKey.overage,
                    label: "notify.window.extra_usage".localized,
                    dollarRemaining: overage,
                    currencyCode: usage.overageBalanceCurrency
                )
            )
        }

        // An unlimited plan has no balance to report, and "unlimited" on a ring
        // is not a number, so the window is left out entirely.
        if descriptor.capabilities.credits,
           usage.creditsUnlimited != true,
           let credits = usage.creditsBalance {
            quotas.append(
                NotifyQuota(
                    key: QuotaKey.credits,
                    label: "notify.window.credits".localized,
                    dollarRemaining: credits,
                    currencyCode: "USD"
                )
            )
        }

        return quotas.map {
            NotifyQuotaReading(providerId: providerId, providerName: providerName, quota: $0)
        }
    }

    /// Stable keys for the gauge selection. Persisted in UserDefaults, so a
    /// value here must never be renamed: a user who picked "Opus 7d" for their
    /// Lock Screen would silently fall back to automatic if it were.
    enum QuotaKey {
        static let session = "session"
        static let weekly = "weekly"
        static let opusWeekly = "opus_weekly"
        static let sonnetWeekly = "sonnet_weekly"
        static let designWeekly = "design_weekly"
        static let fableWeekly = "fable_weekly"
        static let cost = "cost"
        static let overage = "overage"
        static let credits = "credits"
        static let monthlySpend = "monthly_spend"

        /// A quota from the provider's own list, keyed by the provider's id
        /// for it (agy's `3p-weekly`, a Gemini model id), which is stable for
        /// as long as the provider reports that quota at all.
        static func quota(_ id: String) -> String { "quota.\(id)" }
    }

    // MARK: - Helpers

    /// The rolling session window and the weekly window across all models, each
    /// only when the plan has it: Grok has no session window, the free plan
    /// neither, and a placeholder 100% would read as a real, untouched limit.
    private static func appendSessionAndWeekly(
        to quotas: inout [NotifyQuota],
        from usage: ClaudeUsage,
        now: Date
    ) {
        if usage.hasSessionLimit {
            // A window that rolled over while the Mac was asleep is full again,
            // and publishing the stale percentage would put a red ring on a phone
            // for a limit that no longer applies. Only a reset the provider
            // actually reported can say that: an unknown one is a placeholder.
            let sessionReset = usage.knownSessionResetTime
            let sessionUsed = (sessionReset.map { $0 < now } ?? false) ? 0 : usage.sessionPercentage
            quotas.append(
                NotifyQuota(
                    key: QuotaKey.session,
                    label: "notify.window.session".localized,
                    percentRemaining: remaining(from: sessionUsed),
                    resetsAt: sessionReset.flatMap { $0 > now ? $0 : nil }
                )
            )
        }

        if usage.hasWeeklyLimit {
            quotas.append(
                NotifyQuota(
                    key: QuotaKey.weekly,
                    label: "notify.window.weekly".localized,
                    percentRemaining: remaining(from: usage.weeklyPercentage),
                    resetsAt: usage.knownWeeklyResetTime.flatMap { $0 > now ? $0 : nil }
                )
            )
        }
    }

    /// "5h", "7d" or "1d", after a quota's own name.
    private static func windowLabel(for window: UsageQuota.Window) -> String {
        switch window {
        case .session: return "notify.window.session".localized
        case .weekly: return "notify.window.weekly".localized
        case .daily: return "notify.window.daily".localized
        }
    }

    /// A per-model window, included only when the provider is reporting one.
    ///
    /// "Reporting" means either some of it has been used, or it carries a reset
    /// time of its own. A model with neither has no window on this account.
    private static func appendModelWindow(
        to quotas: inout [NotifyQuota],
        key: String,
        labelKey: String,
        usedPercentage: Double,
        resetsAt: Date?,
        now: Date
    ) {
        guard usedPercentage > 0 else { return }
        quotas.append(
            NotifyQuota(
                key: key,
                label: labelKey.localized,
                percentRemaining: remaining(from: usedPercentage),
                resetsAt: resetsAt.flatMap { $0 > now ? $0 : nil }
            )
        )
    }

    /// Used percent to remaining percent, clamped, because a provider that
    /// reports more than 100% used should read as an empty window rather than
    /// as a negative one.
    private static func remaining(from usedPercentage: Double) -> Double {
        guard usedPercentage.isFinite else { return 100 }
        return min(100, max(0, 100 - usedPercentage))
    }
}
