import XCTest
@testable import Claude_Usage

/// The seam between `ClaudeUsage` and the flat readings the payload builder
/// takes: which windows a provider actually reports, and what each one says.
///
/// `@MainActor` because the app target builds with
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, so everything under test is
/// main-actor isolated while the test target's own default is not. Same
/// reason `NotchHUDCoreTests` and `NotchHookServerTests` carry it.
@MainActor
final class NotifyUsageReadingsTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func usage(_ configure: (inout ClaudeUsage) -> Void = { _ in }) -> ClaudeUsage {
        var usage = ClaudeUsage.empty
        usage.sessionResetTime = now.addingTimeInterval(3600)
        usage.weeklyResetTime = now.addingTimeInterval(4 * 86400)
        configure(&usage)
        return usage
    }

    private func keys(_ readings: [NotifyQuotaReading]) -> [String] {
        readings.map { $0.quota.key }
    }

    private func quota(_ readings: [NotifyQuotaReading], _ key: String) -> NotifyQuota? {
        readings.first { $0.quota.key == key }?.quota
    }

    // MARK: - The session and weekly windows

    func testTheSessionAndWeeklyWindowsAreReportedWhenThePlanHasThem() {
        let readings = NotifyUsageReadings.readings(from: usage(), provider: .anthropic, now: now)
        XCTAssertTrue(keys(readings).contains(NotifyUsageReadings.QuotaKey.session))
        XCTAssertTrue(keys(readings).contains(NotifyUsageReadings.QuotaKey.weekly))
    }

    /// The app publishes remaining, not used, so a 30% used window reaches the
    /// phone as 70.
    func testPercentagesArriveAsRemaining() {
        let readings = NotifyUsageReadings.readings(
            from: usage { $0.sessionPercentage = 30 },
            provider: .anthropic,
            now: now
        )
        XCTAssertEqual(quota(readings, NotifyUsageReadings.QuotaKey.session)?.percentRemaining, 70)
    }

    /// A provider that reports more than 100% used should read as an empty
    /// window rather than as a negative one.
    func testAnOverrunWindowClampsToEmpty() {
        let readings = NotifyUsageReadings.readings(
            from: usage { $0.sessionPercentage = 130 },
            provider: .anthropic,
            now: now
        )
        XCTAssertEqual(quota(readings, NotifyUsageReadings.QuotaKey.session)?.percentRemaining, 0)
    }

    /// A window that rolled over while the Mac was asleep is full again, and
    /// publishing the stale percentage would put a red ring on a phone for a
    /// limit that no longer applies.
    func testAnExpiredSessionWindowReadsAsFull() {
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.sessionPercentage = 95
                $0.sessionResetTime = now.addingTimeInterval(-60)
            },
            provider: .anthropic,
            now: now
        )
        let session = quota(readings, NotifyUsageReadings.QuotaKey.session)
        XCTAssertEqual(session?.percentRemaining, 100)
        XCTAssertNil(session?.resetsAt)
    }

    /// Grok reports a weekly quota and no session window. A placeholder 5h at
    /// 100% would read on the phone as a real, untouched limit.
    func testAPlanWithoutASessionWindowPublishesNone() {
        let readings = NotifyUsageReadings.readings(
            from: usage { $0.hasSessionLimit = false },
            provider: .grok,
            now: now
        )
        XCTAssertFalse(keys(readings).contains(NotifyUsageReadings.QuotaKey.session))
        XCTAssertTrue(keys(readings).contains(NotifyUsageReadings.QuotaKey.weekly))
    }

    func testAPlanWithoutAWeeklyWindowPublishesNone() {
        let readings = NotifyUsageReadings.readings(
            from: usage { $0.hasWeeklyLimit = false },
            provider: .anthropic,
            now: now
        )
        XCTAssertFalse(keys(readings).contains(NotifyUsageReadings.QuotaKey.weekly))
    }

    /// A reset the provider did not report is a placeholder: it can neither
    /// be counted down to nor say that the window has rolled over.
    func testAnUnknownResetIsNeitherShownNorTakenAsARollover() {
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.sessionPercentage = 40
                $0.sessionResetTime = now.addingTimeInterval(-60)
                $0.sessionResetKnown = false
                $0.weeklyResetKnown = false
            },
            provider: .anthropic,
            now: now
        )
        let session = quota(readings, NotifyUsageReadings.QuotaKey.session)
        XCTAssertEqual(session?.percentRemaining, 60)
        XCTAssertNil(session?.resetsAt)
        XCTAssertNil(quota(readings, NotifyUsageReadings.QuotaKey.weekly)?.resetsAt)
    }

    // MARK: - A provider's own quota list

    /// Gemini and Antigravity report more limits than the session/weekly pair.
    /// The popover lists those instead of the pair, and so does the phone.
    func testAProvidersOwnQuotasReplaceTheSessionAndWeeklyPair() {
        let reset = now.addingTimeInterval(3600)
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.hasWeeklyLimit = false
                $0.quotas = [
                    UsageQuota(id: "gemini-2.5-pro", titleKey: "Gemini 2.5 Pro", window: .daily, usedPercentage: 25, resetTime: reset),
                    UsageQuota(id: "gemini-2.5-flash", titleKey: "Gemini 2.5 Flash", window: .daily, usedPercentage: 5, resetTime: nil),
                ]
            },
            provider: .gemini,
            now: now
        )
        XCTAssertEqual(keys(readings), ["quota.gemini-2.5-pro", "quota.gemini-2.5-flash"])

        let pro = quota(readings, "quota.gemini-2.5-pro")
        XCTAssertEqual(pro?.percentRemaining, 75)
        XCTAssertEqual(pro?.resetsAt, reset)
        XCTAssertEqual(pro?.label, "Gemini 2.5 Pro \("notify.window.daily".localized)")
        XCTAssertNil(quota(readings, "quota.gemini-2.5-flash")?.resetsAt)
    }

    /// Antigravity reports one model group in two windows, so the window is
    /// what tells the two labels apart.
    func testAQuotasLabelNamesItsWindow() {
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.quotas = [
                    UsageQuota(id: "3p-session", titleKey: "Claude & GPT", window: .session, usedPercentage: 10, resetTime: nil),
                    UsageQuota(id: "3p-weekly", titleKey: "Claude & GPT", window: .weekly, usedPercentage: 10, resetTime: nil),
                ]
            },
            provider: .antigravity,
            now: now
        )
        XCTAssertEqual(
            readings.map { $0.quota.label },
            [
                "Claude & GPT \("notify.window.session".localized)",
                "Claude & GPT \("notify.window.weekly".localized)",
            ]
        )
    }

    // MARK: - Monthly spend

    /// A plan whose only limit is the organization's monthly spend limit: the
    /// menu bar shows month-to-date spend against it, and so does the phone.
    func testASpendOnlyPlanPublishesItsMonthlySpend() {
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.hasSessionLimit = false
                $0.hasWeeklyLimit = false
                $0.personalSpendUsed = 2_500
                $0.personalSpendLimit = 10_000
            },
            provider: .anthropic,
            now: now
        )
        XCTAssertEqual(keys(readings), [NotifyUsageReadings.QuotaKey.monthlySpend])
        let spend = quota(readings, NotifyUsageReadings.QuotaKey.monthlySpend)
        XCTAssertEqual(spend?.percentRemaining, 75)
        XCTAssertEqual(spend?.resetsAt, ClaudeUsage.currentMonthWindow(now: now)?.resetTime)
    }

    /// The profile's own target wins over the organization's limit, as it does
    /// in the menu bar.
    func testTheProfilesSpendTargetIsWhatMonthlySpendIsMeasuredAgainst() {
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.hasSessionLimit = false
                $0.hasWeeklyLimit = false
                $0.personalSpendUsed = 2_500
                $0.personalSpendLimit = 10_000
            },
            provider: .anthropic,
            monthlySpendTargetCents: 5_000,
            now: now
        )
        XCTAssertEqual(quota(readings, NotifyUsageReadings.QuotaKey.monthlySpend)?.percentRemaining, 50)
    }

    func testAPlanWithASessionWindowPublishesNoMonthlySpend() {
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.personalSpendUsed = 2_500
                $0.personalSpendLimit = 10_000
            },
            provider: .anthropic,
            now: now
        )
        XCTAssertFalse(keys(readings).contains(NotifyUsageReadings.QuotaKey.monthlySpend))
    }

    // MARK: - Per-model windows

    /// A model the account has never used has no window, and a placeholder
    /// 100% would take a slot on the tile away from a number that matters.
    func testAnUnusedModelWindowIsLeftOut() {
        let readings = NotifyUsageReadings.readings(from: usage(), provider: .anthropic, now: now)
        XCTAssertFalse(keys(readings).contains(NotifyUsageReadings.QuotaKey.opusWeekly))
        XCTAssertFalse(keys(readings).contains(NotifyUsageReadings.QuotaKey.sonnetWeekly))
    }

    func testAReportingModelWindowIsIncluded() {
        let readings = NotifyUsageReadings.readings(
            from: usage { $0.opusWeeklyPercentage = 40 },
            provider: .anthropic,
            now: now
        )
        XCTAssertEqual(quota(readings, NotifyUsageReadings.QuotaKey.opusWeekly)?.percentRemaining, 60)
    }

    /// A provider without per-model reporting never gets those windows, even if
    /// the struct happens to carry numbers in those fields.
    func testAProviderWithoutPerModelReportingGetsNoModelWindows() {
        let readings = NotifyUsageReadings.readings(
            from: usage { $0.opusWeeklyPercentage = 40 },
            provider: .codex,
            now: now
        )
        XCTAssertFalse(keys(readings).contains(NotifyUsageReadings.QuotaKey.opusWeekly))
    }

    /// A model window with a reset time of its own uses it; one without falls
    /// back to the shared weekly reset.
    func testAModelWindowFallsBackToTheSharedWeeklyReset() {
        let ownReset = now.addingTimeInterval(2 * 86400)
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.opusWeeklyPercentage = 10
                $0.sonnetWeeklyPercentage = 10
                $0.sonnetWeeklyResetTime = ownReset
            },
            provider: .anthropic,
            now: now
        )
        XCTAssertEqual(
            quota(readings, NotifyUsageReadings.QuotaKey.opusWeekly)?.resetsAt,
            now.addingTimeInterval(4 * 86400)
        )
        XCTAssertEqual(
            quota(readings, NotifyUsageReadings.QuotaKey.sonnetWeekly)?.resetsAt,
            ownReset
        )
    }

    // MARK: - Money

    /// A spend allowance with a ceiling is a percentage like any other window,
    /// so it draws a bar.
    func testASpendAllowanceWithACeilingIsAPercentage() {
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.costUsed = 25
                $0.costLimit = 100
                $0.costCurrency = "USD"
            },
            provider: .anthropic,
            now: now
        )
        XCTAssertEqual(quota(readings, NotifyUsageReadings.QuotaKey.cost)?.percentRemaining, 75)
    }

    /// Without a ceiling there is nothing to divide by, and a bare "spent so
    /// far" number answers no question the user is asking a Lock Screen.
    func testASpendWithNoCeilingIsNotPublished() {
        let readings = NotifyUsageReadings.readings(
            from: usage { $0.costUsed = 25 },
            provider: .anthropic,
            now: now
        )
        XCTAssertFalse(keys(readings).contains(NotifyUsageReadings.QuotaKey.cost))
    }

    func testAnOverageBalanceIsMoneyWithNoRing() {
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.overageBalance = 40
                $0.overageBalanceCurrency = "USD"
            },
            provider: .anthropic,
            now: now
        )
        let overage = quota(readings, NotifyUsageReadings.QuotaKey.overage)
        XCTAssertEqual(overage?.dollarRemaining, 40)
        XCTAssertNil(overage?.percentRemaining)
        XCTAssertTrue(overage?.isDollarBased == true)
    }

    func testACreditsBalanceIsPublishedForProvidersThatReportOne() {
        let readings = NotifyUsageReadings.readings(
            from: usage { $0.creditsBalance = 18.25 },
            provider: .codex,
            now: now
        )
        XCTAssertEqual(quota(readings, NotifyUsageReadings.QuotaKey.credits)?.dollarRemaining, 18.25)
    }

    /// "Unlimited" on a ring is not a number, so the window is left out.
    func testAnUnlimitedPlanPublishesNoCreditsWindow() {
        let readings = NotifyUsageReadings.readings(
            from: usage {
                $0.creditsBalance = 0
                $0.creditsUnlimited = true
            },
            provider: .codex,
            now: now
        )
        XCTAssertFalse(keys(readings).contains(NotifyUsageReadings.QuotaKey.credits))
    }

    func testCreditsAreNotPublishedForAProviderThatDoesNotReportThem() {
        let readings = NotifyUsageReadings.readings(
            from: usage { $0.creditsBalance = 18.25 },
            provider: .anthropic,
            now: now
        )
        XCTAssertFalse(keys(readings).contains(NotifyUsageReadings.QuotaKey.credits))
    }

    // MARK: - Identity

    func testEveryReadingCarriesTheProvidersIdAndName() {
        let readings = NotifyUsageReadings.readings(from: usage(), provider: .anthropic, now: now)
        XCTAssertTrue(readings.allSatisfy { $0.providerId == "anthropic" })
        XCTAssertTrue(readings.allSatisfy { $0.providerName == "Anthropic" })
    }

    /// The keys are persisted in the gauge selection, so renaming one would
    /// silently drop a user's chosen window back to automatic.
    func testTheQuotaKeysAreTheOnesTheGaugeSelectionStores() {
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.session, "session")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.weekly, "weekly")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.opusWeekly, "opus_weekly")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.sonnetWeekly, "sonnet_weekly")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.designWeekly, "design_weekly")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.fableWeekly, "fable_weekly")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.cost, "cost")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.overage, "overage")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.credits, "credits")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.monthlySpend, "monthly_spend")
        XCTAssertEqual(NotifyUsageReadings.QuotaKey.quota("3p-weekly"), "quota.3p-weekly")
    }

    // MARK: - Which profiles

    private func profile(_ name: String, _ provider: Provider, usage: ClaudeUsage? = nil) -> Profile {
        Profile(name: name, provider: provider, claudeUsage: usage)
    }

    /// Multi mode: one item per shown provider, each its active profile, in
    /// the menu bar's order.
    func testEveryShownProviderIsPublishedInTheMenuBarsOrder() {
        let codex = profile("Work", .codex)
        let claude = profile("Personal", .anthropic)
        let published = NotifyUsageReadings.publishedProfiles(
            selected: [codex, claude],
            activeProfileIds: [codex.id, claude.id]
        )
        XCTAssertEqual(published.map(\.id), [codex.id, claude.id])
    }

    /// Two accounts of one provider side by side would put two identical
    /// "Claude 5h" labels on the tile, so the provider's active one stands
    /// for it, wherever it sits in the menu bar.
    func testOneProviderIsPublishedOnceAsItsActiveProfile() {
        let first = profile("Personal", .anthropic)
        let active = profile("Work", .anthropic)
        let codex = profile("Codex", .codex)
        let published = NotifyUsageReadings.publishedProfiles(
            selected: [first, codex, active],
            activeProfileIds: [active.id, codex.id]
        )
        XCTAssertEqual(published.map(\.id), [active.id, codex.id])
    }

    func testWithTheActiveProfileNotShownTheFirstShownOneStandsIn() {
        let first = profile("Personal", .anthropic)
        let second = profile("Work", .anthropic)
        let published = NotifyUsageReadings.publishedProfiles(
            selected: [first, second],
            activeProfileIds: [UUID()]
        )
        XCTAssertEqual(published.map(\.id), [first.id])
    }

    func testAProfileWithNoUsageYetContributesNothing() {
        let readings = NotifyUsageReadings.readings(
            for: [profile("New", .codex), profile("Personal", .anthropic, usage: usage())],
            now: now
        )
        XCTAssertFalse(readings.isEmpty)
        XCTAssertTrue(readings.allSatisfy { $0.providerId == "anthropic" })
    }

    /// Readings from two providers keep their own names, which is what lets
    /// the builder put the provider back into each label.
    func testReadingsFromTwoProvidersKeepTheirOwnNames() {
        let readings = NotifyUsageReadings.readings(
            for: [
                profile("Personal", .anthropic, usage: usage()),
                profile("Grok", .grok, usage: usage { $0.hasSessionLimit = false }),
            ],
            now: now
        )
        XCTAssertEqual(Set(readings.map(\.providerId)), ["anthropic", "grok"])
        XCTAssertEqual(readings.filter { $0.providerId == "grok" }.map { $0.quota.key }, [NotifyUsageReadings.QuotaKey.weekly])
    }
}
