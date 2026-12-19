import XCTest
@testable import Claude_Usage

final class UsageStatusCalculatorTests: XCTestCase {

    // MARK: - Used-Based Thresholds (showRemaining = false)

    func testUsedBasedThresholds_Safe() {
        // 0-69% used should be safe (green)
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 0, showRemaining: false),
            .safe
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 50, showRemaining: false),
            .safe
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 69, showRemaining: false),
            .safe
        )
    }

    func testUsedBasedThresholds_Moderate() {
        // 70-89% used should be moderate (yellow)
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 70, showRemaining: false),
            .moderate
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 85, showRemaining: false),
            .moderate
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 89, showRemaining: false),
            .moderate
        )
    }

    func testUsedBasedThresholds_Critical() {
        // 90-100% used should be critical (red)
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 90, showRemaining: false),
            .critical
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 95, showRemaining: false),
            .critical
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 100, showRemaining: false),
            .critical
        )
    }

    // MARK: - Remaining-Based Thresholds (showRemaining = true)

    func testRemainingBasedThresholds_Safe() {
        // >=30% remaining (0-70% used) should be safe
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 0, showRemaining: true),
            .safe
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 50, showRemaining: true),
            .safe
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 70, showRemaining: true),
            .safe
        )
    }

    func testRemainingBasedThresholds_Moderate() {
        // 10-29% remaining (71-90% used) should be moderate
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 71, showRemaining: true),
            .moderate
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 85, showRemaining: true),
            .moderate
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 90, showRemaining: true),
            .moderate
        )
    }

    func testRemainingBasedThresholds_Critical() {
        // <10% remaining (>90% used) should be critical
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 91, showRemaining: true),
            .critical
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 95, showRemaining: true),
            .critical
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 100, showRemaining: true),
            .critical
        )
    }

    // MARK: - Display Percentage Calculation

    func testGetDisplayPercentage_UsedMode() {
        XCTAssertEqual(
            UsageStatusCalculator.getDisplayPercentage(usedPercentage: 65, showRemaining: false),
            65.0
        )
        XCTAssertEqual(
            UsageStatusCalculator.getDisplayPercentage(usedPercentage: 0, showRemaining: false),
            0.0
        )
        XCTAssertEqual(
            UsageStatusCalculator.getDisplayPercentage(usedPercentage: 100, showRemaining: false),
            100.0
        )
    }

    func testGetDisplayPercentage_RemainingMode() {
        XCTAssertEqual(
            UsageStatusCalculator.getDisplayPercentage(usedPercentage: 65, showRemaining: true),
            35.0
        )
        XCTAssertEqual(
            UsageStatusCalculator.getDisplayPercentage(usedPercentage: 0, showRemaining: true),
            100.0
        )
        XCTAssertEqual(
            UsageStatusCalculator.getDisplayPercentage(usedPercentage: 100, showRemaining: true),
            0.0
        )
    }

    // MARK: - Popover Percentage Labels

    @MainActor
    func testUsageRowLabelsMatchDisplayMode() {
        for usedPercentage in [0.0, 65.0, 100.0, 110.0] {
            let usedRow = UsageRow(
                title: "Session", subtitle: nil, usedPercentage: usedPercentage,
                showRemaining: false, resetTime: nil, periodDuration: nil
            )
            let remainingRow = UsageRow(
                title: "Session", subtitle: nil, usedPercentage: usedPercentage,
                showRemaining: true, resetTime: nil, periodDuration: nil
            )

            XCTAssertEqual(usedRow.percentageText, "\(Int(usedPercentage))% \("menubar.used".localized)")
            XCTAssertEqual(remainingRow.percentageText, "\(Int(max(0, 100 - usedPercentage)))% \("menubar.remaining".localized)")
        }
    }

    @MainActor
    func testLimitingQuotaPopoverDistinguishesActualAndPredictedDates() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reset = now.addingTimeInterval(4 * 3600)
        let prediction = now.addingTimeInterval(90 * 60)
        let candidate = LimitingQuotaCandidate(
            kind: .session,
            usedPercentage: 100,
            resetTime: reset,
            duration: Constants.sessionWindow,
            isWeekly: false
        )
        let actual = QuotaAssessment(
            candidate: candidate,
            projectedAtReset: nil,
            state: .exhausted,
            timeline: nil,
            noForecastReason: nil
        )
        let predicted = QuotaAssessment(
            candidate: candidate,
            projectedAtReset: 1.5,
            state: .predictedExhaustion(prediction),
            timeline: nil,
            noForecastReason: nil
        )

        XCTAssertEqual(LimitingQuotaPopoverFormatter.statusText(for: actual), "popover.limiting.exhausted".localized)
        XCTAssertEqual(
            LimitingQuotaPopoverFormatter.detailText(for: actual, now: now),
            "menubar.resets_time".localized(with: reset.resetTimeString(from: now))
        )
        XCTAssertEqual(LimitingQuotaPopoverFormatter.statusText(for: predicted), "popover.limiting.predicted".localized)
        XCTAssertEqual(
            LimitingQuotaPopoverFormatter.detailText(for: predicted, now: now),
            prediction.resetTimeString(from: now)
        )
        XCTAssertNotEqual(
            LimitingQuotaPopoverFormatter.detailText(for: predicted, now: now),
            reset.resetTimeString(from: now)
        )

        let labels: [(LimitingQuotaCandidate.Kind, String)] = [
            (.session, "menubar.session_usage"),
            (.allModels, "menubar.all_models"),
            (.opus, "menubar.opus_usage"),
            (.sonnet, "menubar.sonnet_usage"),
            (.design, "menubar.design_usage"),
            (.fable, "menubar.fable_usage")
        ]
        for (kind, key) in labels {
            XCTAssertEqual(LimitingQuotaPopoverFormatter.quotaName(for: kind), key.localized)
        }
    }

    @MainActor
    func testLimitingQuotaPopoverNoForecastRequiresProjection() {
        let candidate = LimitingQuotaCandidate(
            kind: .allModels,
            usedPercentage: 40,
            resetTime: nil,
            duration: Constants.weeklyWindow,
            isWeekly: true
        )

        for reason in [QuotaAssessment.NoForecastReason.zeroUsage, .exhaustionAtReset, .notExhaustedBeforeReset] {
            let assessment = QuotaAssessment(
                candidate: candidate,
                projectedAtReset: 0.8,
                state: .noForecast,
                timeline: nil,
                noForecastReason: reason
            )
            XCTAssertEqual(
                LimitingQuotaPopoverFormatter.statusText(for: assessment),
                "popover.limiting.no_forecast".localized
            )
            XCTAssertNil(LimitingQuotaPopoverFormatter.detailText(for: assessment))
        }

        let missingProjection = QuotaAssessment(
            candidate: candidate,
            projectedAtReset: nil,
            state: .noForecast,
            timeline: nil,
            noForecastReason: .notExhaustedBeforeReset
        )
        XCTAssertEqual(
            LimitingQuotaPopoverFormatter.statusText(for: missingProjection),
            "popover.limiting.pacing_unavailable".localized
        )
    }

    @MainActor
    func testLimitingQuotaPopoverReportsMissingResetAndPacingData() {
        let candidate = LimitingQuotaCandidate(
            kind: .opus,
            usedPercentage: 40,
            resetTime: nil,
            duration: Constants.weeklyWindow,
            isWeekly: true
        )
        let reasons: [(QuotaAssessment.NoForecastReason, String)] = [
            (.missingReset, "popover.limiting.reset_unavailable"),
            (.pacingUnavailable, "popover.limiting.pacing_unavailable"),
            (.noElapsedPacedTime, "popover.limiting.pacing_unavailable"),
            (.noRemainingPacedTime, "popover.limiting.pacing_unavailable")
        ]

        for (reason, expectedKey) in reasons {
            let assessment = QuotaAssessment(
                candidate: candidate,
                projectedAtReset: reason == .noRemainingPacedTime ? 0.8 : nil,
                state: .noForecast,
                timeline: nil,
                noForecastReason: reason
            )
            XCTAssertEqual(LimitingQuotaPopoverFormatter.statusText(for: assessment), expectedKey.localized)
            XCTAssertNil(LimitingQuotaPopoverFormatter.detailText(for: assessment))
        }
    }

    @MainActor
    func testLimitingQuotaPopoverNeverFormatsExpiredResetAsForecast() {
        let expiredReset = Date(timeIntervalSince1970: 1)
        let candidate = LimitingQuotaCandidate(
            kind: .sonnet,
            usedPercentage: 40,
            resetTime: expiredReset,
            duration: Constants.weeklyWindow,
            isWeekly: true
        )
        let pending = QuotaAssessment(
            candidate: candidate,
            projectedAtReset: nil,
            state: .resetPending,
            timeline: nil,
            noForecastReason: nil
        )
        let unavailable = QuotaAssessment(
            candidate: candidate,
            projectedAtReset: nil,
            state: .unavailable,
            timeline: nil,
            noForecastReason: nil
        )

        XCTAssertEqual(
            LimitingQuotaPopoverFormatter.statusText(for: pending),
            "popover.limiting.reset_pending".localized
        )
        XCTAssertNil(LimitingQuotaPopoverFormatter.detailText(for: pending))
        XCTAssertNil(LimitingQuotaPopoverFormatter.statusText(for: unavailable))
        XCTAssertNil(LimitingQuotaPopoverFormatter.detailText(for: unavailable))
    }

    // MARK: - Edge Cases

    func testBoundaryConditions_UsedMode() {
        // Test exact boundary values for used-based thresholds
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 69.9, showRemaining: false),
            .safe
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 70.0, showRemaining: false),
            .moderate
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 89.9, showRemaining: false),
            .moderate
        )
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 90.0, showRemaining: false),
            .critical
        )
    }

    func testBoundaryConditions_RemainingMode() {
        // Test exact boundary values for remaining-based thresholds
        // 31% remaining (69% used) = safe
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 69, showRemaining: true),
            .safe
        )
        // 30% remaining (70% used) = safe (30 is included in 30... range)
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 70, showRemaining: true),
            .safe
        )
        // 29% remaining (71% used) = moderate
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 71, showRemaining: true),
            .moderate
        )
        // 10% remaining (90% used) = moderate (10 is included in 10..<30 range)
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 90, showRemaining: true),
            .moderate
        )
        // 9% remaining (91% used) = critical
        XCTAssertEqual(
            UsageStatusCalculator.calculateStatus(usedPercentage: 91, showRemaining: true),
            .critical
        )
    }

    func testNegativePercentage() {
        // Should handle negative used percentages gracefully (edge case, shouldn't happen in practice)
        // With -10% used, remaining would be 110%, clamped to 110 (max doesn't apply here)
        XCTAssertEqual(
            UsageStatusCalculator.getDisplayPercentage(usedPercentage: -10, showRemaining: true),
            110.0  // max(0, 100 - (-10)) = max(0, 110) = 110
        )
    }

    func testOverOneHundredPercentage() {
        // Should handle over 100% gracefully
        XCTAssertEqual(
            UsageStatusCalculator.getDisplayPercentage(usedPercentage: 110, showRemaining: true),
            0.0  // max(0, 100 - 110) = 0
        )
    }

    // MARK: - Elapsed Fraction Excluding Weekends

    func testExcludingWeekends_FridayNightIsHalfwayThroughWorkWeek() {
        // Weekly reset on Wednesday at noon: by Friday midnight 2.5 of the 5 weekdays have passed
        let calendar = makeCalendar()
        let reset = makeDate(calendar, month: 9, day: 16, hour: 12)  // Wednesday
        let fridayMidnight = makeDate(calendar, month: 9, day: 12)

        XCTAssertEqual(weeklyFraction(reset: reset, now: fridayMidnight, calendar: calendar), 0.5, accuracy: 1e-9)
        // Counting weekends, only 2.5 of 7 days have passed
        XCTAssertEqual(
            weeklyFraction(reset: reset, now: fridayMidnight, calendar: calendar, excludingWeekends: false),
            2.5 / 7,
            accuracy: 1e-9
        )
    }

    func testExcludingWeekends_HoldsStillOverWeekend() {
        let calendar = makeCalendar()
        let reset = makeDate(calendar, month: 9, day: 16, hour: 12)
        let saturdayMorning = makeDate(calendar, month: 9, day: 12, hour: 9)
        let sundayNight = makeDate(calendar, month: 9, day: 13, hour: 23)
        let mondayMidnight = makeDate(calendar, month: 9, day: 14)

        for now in [saturdayMorning, sundayNight, mondayMidnight] {
            XCTAssertEqual(weeklyFraction(reset: reset, now: now, calendar: calendar), 0.5, accuracy: 1e-9)
        }
    }

    func testExcludingWeekends_AdvancesOnWeekdays() {
        let calendar = makeCalendar()
        let reset = makeDate(calendar, month: 9, day: 16, hour: 12)
        let thursdayMidnight = makeDate(calendar, month: 9, day: 10)
        let mondayNoon = makeDate(calendar, month: 9, day: 14, hour: 12)
        let wednesdayMidnight = makeDate(calendar, month: 9, day: 16)

        XCTAssertEqual(weeklyFraction(reset: reset, now: thursdayMidnight, calendar: calendar), 0.1, accuracy: 1e-9)
        XCTAssertEqual(weeklyFraction(reset: reset, now: mondayNoon, calendar: calendar), 0.6, accuracy: 1e-9)
        XCTAssertEqual(weeklyFraction(reset: reset, now: wednesdayMidnight, calendar: calendar), 0.9, accuracy: 1e-9)
    }

    func testExcludingWeekends_ResetDuringWeekend() {
        // Reset on Sunday at 10:00: the fraction stays at 0 until Monday and reaches 1 by Saturday
        let calendar = makeCalendar()
        let reset = makeDate(calendar, month: 9, day: 13, hour: 10)
        let sundayEvening = makeDate(calendar, month: 9, day: 6, hour: 20)
        let mondayNoon = makeDate(calendar, month: 9, day: 7, hour: 12)
        let saturdayMorning = makeDate(calendar, month: 9, day: 12, hour: 9)

        XCTAssertEqual(weeklyFraction(reset: reset, now: sundayEvening, calendar: calendar), 0.0, accuracy: 1e-9)
        XCTAssertEqual(weeklyFraction(reset: reset, now: mondayNoon, calendar: calendar), 0.1, accuracy: 1e-9)
        XCTAssertEqual(weeklyFraction(reset: reset, now: saturdayMorning, calendar: calendar), 1.0, accuracy: 1e-9)
    }

    func testExcludingWeekends_ShowRemainingInverts() {
        let calendar = makeCalendar()
        let reset = makeDate(calendar, month: 9, day: 16, hour: 12)
        let mondayNoon = makeDate(calendar, month: 9, day: 14, hour: 12)

        XCTAssertEqual(
            weeklyFraction(reset: reset, now: mondayNoon, calendar: calendar, showRemaining: true),
            0.4,
            accuracy: 1e-9
        )
    }

    func testExcludingWeekends_ExpiredOrMissingReset() {
        let calendar = makeCalendar()
        let reset = makeDate(calendar, month: 9, day: 16, hour: 12)
        let afterReset = makeDate(calendar, month: 9, day: 17)

        XCTAssertEqual(weeklyFraction(reset: reset, now: afterReset, calendar: calendar), 1.0)
        XCTAssertEqual(weeklyFraction(reset: reset, now: afterReset, calendar: calendar, showRemaining: true), 0.0)
        XCTAssertNil(UsageStatusCalculator.elapsedFraction(
            resetTime: nil,
            duration: 7 * 24 * 60 * 60,
            showRemaining: false,
            excludingWeekends: true
        ))
    }

    func testExcludingWeekends_FollowsRegionalWeekend() {
        // In Israel the weekend is Friday–Saturday, so Sunday counts as a weekday
        let calendar = makeCalendar(timeZone: "Asia/Jerusalem", locale: "he_IL")
        let reset = makeDate(calendar, month: 9, day: 16, hour: 12)
        let sundayMidnight = makeDate(calendar, month: 9, day: 13)
        let sundayNoon = makeDate(calendar, month: 9, day: 13, hour: 12)

        // Half of Wednesday and all of Thursday: 36 of the 120 weekday hours
        XCTAssertEqual(weeklyFraction(reset: reset, now: sundayMidnight, calendar: calendar), 36.0 / 120.0, accuracy: 1e-9)
        XCTAssertEqual(weeklyFraction(reset: reset, now: sundayNoon, calendar: calendar), 48.0 / 120.0, accuracy: 1e-9)
    }

    func testExcludingWeekends_HandlesDaylightSavingTransition() {
        // Paris falls back an hour on Sunday Oct 25, 2026: the 168-hour window
        // opens Wednesday at 13:00 CEST and holds 119 weekday hours
        let calendar = makeCalendar()
        let reset = makeDate(calendar, month: 10, day: 28, hour: 12)
        let saturdayMidnight = makeDate(calendar, month: 10, day: 24)
        let mondayMidnight = makeDate(calendar, month: 10, day: 26)
        let expected = 59.0 / 119.0  // 11h on Wednesday + Thursday + Friday

        XCTAssertEqual(weeklyFraction(reset: reset, now: saturdayMidnight, calendar: calendar), expected, accuracy: 1e-9)
        XCTAssertEqual(weeklyFraction(reset: reset, now: mondayMidnight, calendar: calendar), expected, accuracy: 1e-9)
    }

    func testWeekdayTime_SkipsWeekendDays() {
        let calendar = makeCalendar()
        let fridayNoon = makeDate(calendar, month: 9, day: 11, hour: 12)
        let saturdayNoon = makeDate(calendar, month: 9, day: 12, hour: 12)
        let sundayNoon = makeDate(calendar, month: 9, day: 13, hour: 12)
        let mondayNoon = makeDate(calendar, month: 9, day: 14, hour: 12)

        XCTAssertEqual(
            UsageStatusCalculator.weekdayTime(from: fridayNoon, to: mondayNoon, calendar: calendar),
            24 * 60 * 60,
            accuracy: 1e-6
        )
        XCTAssertEqual(UsageStatusCalculator.weekdayTime(from: saturdayNoon, to: sundayNoon, calendar: calendar), 0)
        XCTAssertEqual(UsageStatusCalculator.weekdayTime(from: mondayNoon, to: fridayNoon, calendar: calendar), 0)
    }

    // MARK: - Working Time Schedule

    func testWorkingTimeScheduleDefaultsAndValidation() throws {
        let schedule = WorkingTimeSchedule()
        XCTAssertFalse(schedule.isEnabled)
        XCTAssertEqual(schedule.workingDays, [2, 3, 4, 5, 6])
        XCTAssertEqual(schedule.startMinute, 480)
        XCTAssertEqual(schedule.endMinute, 990)
        XCTAssertTrue(schedule.isValid)
        XCTAssertNil(schedule.active)

        let decoded = try JSONDecoder().decode(WorkingTimeSchedule.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, schedule)
        XCTAssertEqual(try JSONDecoder().decode(
            WorkingTimeSchedule.self,
            from: JSONEncoder().encode(WorkingTimeSchedule(isEnabled: true))
        ), WorkingTimeSchedule(isEnabled: true))

        XCTAssertNil(WorkingTimeSchedule(isEnabled: true, workingDays: []).active)
        XCTAssertNil(WorkingTimeSchedule(isEnabled: true, workingDays: [0, 2]).active)
        XCTAssertNil(WorkingTimeSchedule(isEnabled: true, workingDays: [8]).active)
        XCTAssertNil(WorkingTimeSchedule(isEnabled: true, startMinute: -1).active)
        XCTAssertNil(WorkingTimeSchedule(isEnabled: true, startMinute: 990, endMinute: 480).active)
        XCTAssertNil(WorkingTimeSchedule(isEnabled: true, startMinute: 480, endMinute: 480).active)
        XCTAssertNil(WorkingTimeSchedule(isEnabled: true, endMinute: 1441).active)
        XCTAssertNotNil(WorkingTimeSchedule(isEnabled: true, startMinute: 0, endMinute: 1440).active)
    }

    func testWorkingSeconds_BeforeStartBoundariesAndAfterHours() {
        let calendar = makeCalendar()
        let schedule = WorkingTimeSchedule(isEnabled: true)
        let monday = makeDate(calendar, month: 9, day: 7)

        XCTAssertEqual(schedule.workingSeconds(
            from: makeDate(calendar, month: 9, day: 7, hour: 6),
            to: makeDate(calendar, month: 9, day: 7, hour: 8),
            calendar: calendar
        ), 0)
        XCTAssertEqual(schedule.workingSeconds(
            from: makeDate(calendar, month: 9, day: 7, hour: 8),
            to: makeDate(calendar, month: 9, day: 7, hour: 8, minute: 30),
            calendar: calendar
        ), 1800, accuracy: 1e-9)
        XCTAssertEqual(schedule.workingSeconds(
            from: makeDate(calendar, month: 9, day: 7, hour: 16),
            to: makeDate(calendar, month: 9, day: 7, hour: 16, minute: 30),
            calendar: calendar
        ), 1800, accuracy: 1e-9)
        XCTAssertEqual(schedule.workingSeconds(
            from: makeDate(calendar, month: 9, day: 7, hour: 8),
            to: makeDate(calendar, month: 9, day: 7, hour: 16, minute: 30),
            calendar: calendar
        ), 8.5 * 3600, accuracy: 1e-9)
        XCTAssertEqual(schedule.workingSeconds(
            from: monday,
            to: makeDate(calendar, month: 9, day: 7, hour: 18),
            calendar: calendar
        ), 8.5 * 3600, accuracy: 1e-9)
        XCTAssertEqual(schedule.workingSeconds(
            from: makeDate(calendar, month: 9, day: 7, hour: 16, minute: 30),
            to: makeDate(calendar, month: 9, day: 8, hour: 8),
            calendar: calendar
        ), 0)
    }

    func testWorkingSecondsAndAdvancement_FridayToMonday() {
        let calendar = makeCalendar()
        let schedule = WorkingTimeSchedule(isEnabled: true)
        let friday16 = makeDate(calendar, month: 9, day: 11, hour: 16)
        let monday9 = makeDate(calendar, month: 9, day: 14, hour: 9)

        XCTAssertEqual(
            schedule.workingSeconds(from: friday16, to: monday9, calendar: calendar),
            1.5 * 3600,
            accuracy: 1e-9
        )

        let friday15 = makeDate(calendar, month: 9, day: 11, hour: 15)
        let expected = makeDate(calendar, month: 9, day: 14, hour: 8, minute: 30)
        let sunday = makeDate(calendar, month: 9, day: 13)
        XCTAssertEqual(schedule.dateByAdvancingWorkingSeconds(
            2 * 3600,
            from: friday15,
            notAfter: expected,
            calendar: calendar
        ), expected)
        XCTAssertNil(schedule.dateByAdvancingWorkingSeconds(
            2 * 3600,
            from: friday15,
            notAfter: sunday,
            calendar: calendar
        ))
    }

    func testWorkingTimeSchedule_CustomDaysHoursAndMidnightEnd() throws {
        let calendar = makeCalendar()
        let custom = WorkingTimeSchedule(
            isEnabled: true,
            workingDays: [3, 5],
            startMinute: 600,
            endMinute: 720
        )
        XCTAssertEqual(custom.workingSeconds(
            from: makeDate(calendar, month: 9, day: 7),
            to: makeDate(calendar, month: 9, day: 12),
            calendar: calendar
        ), 4 * 3600, accuracy: 1e-9)
        let timeline = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(
            resetTime: makeDate(calendar, month: 9, day: 12),
            duration: 5 * 86400,
            now: makeDate(calendar, month: 9, day: 9, hour: 12),
            calendar: calendar,
            workingTimeSchedule: custom
        ))
        XCTAssertEqual(timeline.totalPacedSeconds, 4 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.elapsedPacedSeconds, 2 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.elapsedFraction, 0.5, accuracy: 1e-9)

        let throughMidnight = WorkingTimeSchedule(
            isEnabled: true,
            workingDays: [2],
            startMinute: 1320,
            endMinute: 1440
        )
        XCTAssertEqual(throughMidnight.workingSeconds(
            from: makeDate(calendar, month: 9, day: 7, hour: 21),
            to: makeDate(calendar, month: 9, day: 8, hour: 8),
            calendar: calendar
        ), 2 * 3600, accuracy: 1e-9)
        XCTAssertEqual(throughMidnight.dateByAdvancingWorkingSeconds(
            3600,
            from: makeDate(calendar, month: 9, day: 7, hour: 22),
            notAfter: makeDate(calendar, month: 9, day: 8),
            calendar: calendar
        ), makeDate(calendar, month: 9, day: 7, hour: 23))
    }

    func testWorkingTimeTimeline_ZeroScheduleOverlapUsesSafeLinearFallback() throws {
        let calendar = makeCalendar()
        let schedule = WorkingTimeSchedule(isEnabled: true, workingDays: [2])
        let reset = makeDate(calendar, month: 9, day: 14)
        let now = makeDate(calendar, month: 9, day: 13)
        let timeline = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(
            resetTime: reset,
            duration: 2 * 86400,
            now: now,
            calendar: calendar,
            workingTimeSchedule: schedule
        ))

        XCTAssertEqual(timeline.mode, .workingTime)
        XCTAssertFalse(timeline.isForecastable)
        XCTAssertEqual(timeline.totalPacedSeconds, 0)
        XCTAssertEqual(timeline.elapsedFraction, 0.5, accuracy: 1e-9)
        XCTAssertEqual(UsageStatusCalculator.elapsedFraction(
            resetTime: reset,
            duration: 2 * 86400,
            showRemaining: false,
            now: now,
            calendar: calendar,
            workingTimeSchedule: schedule
        ), 0.5)
        XCTAssertEqual(UsageStatusCalculator.elapsedFraction(
            resetTime: reset,
            duration: 2 * 86400,
            showRemaining: true,
            now: now,
            calendar: calendar,
            workingTimeSchedule: schedule
        ), 0.5)
    }

    func testWorkingTimeElapsedFractionBoundariesAndResetOutsideWorkingHours() throws {
        let calendar = makeCalendar()
        let schedule = WorkingTimeSchedule(isEnabled: true)
        let reset = makeDate(calendar, month: 9, day: 7, hour: 18)
        let duration = 12 * 3600.0
        let cases = [
            (makeDate(calendar, month: 9, day: 7, hour: 7), 0.0),
            (makeDate(calendar, month: 9, day: 7, hour: 8), 0.0),
            (makeDate(calendar, month: 9, day: 7, hour: 12, minute: 15), 0.5),
            (makeDate(calendar, month: 9, day: 7, hour: 16, minute: 30), 1.0),
            (makeDate(calendar, month: 9, day: 7, hour: 17), 1.0)
        ]

        for (now, expected) in cases {
            let fraction = try XCTUnwrap(UsageStatusCalculator.elapsedFraction(
                resetTime: reset,
                duration: duration,
                showRemaining: false,
                now: now,
                calendar: calendar,
                workingTimeSchedule: schedule
            ))
            XCTAssertEqual(fraction, expected, accuracy: 1e-9)
        }

        let midday = makeDate(calendar, month: 9, day: 7, hour: 12, minute: 15)
        let remainingFraction = try XCTUnwrap(UsageStatusCalculator.elapsedFraction(
            resetTime: reset,
            duration: duration,
            showRemaining: true,
            now: midday,
            calendar: calendar,
            workingTimeSchedule: schedule
        ))
        XCTAssertEqual(remainingFraction, 0.5, accuracy: 1e-9)

        let timeline = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(
            resetTime: reset,
            duration: duration,
            now: midday,
            calendar: calendar,
            workingTimeSchedule: schedule
        ))
        XCTAssertEqual(timeline.windowStart, makeDate(calendar, month: 9, day: 7, hour: 6))
        XCTAssertEqual(timeline.totalPacedSeconds, 8.5 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.elapsedPacedSeconds, 4.25 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.remainingPacedSeconds, 4.25 * 3600, accuracy: 1e-9)
        XCTAssertTrue(timeline.isForecastable)
    }

    func testWorkingTimeScheduleReplacesWeekendExclusion() throws {
        let calendar = makeCalendar()
        let schedule = WorkingTimeSchedule(isEnabled: true)
        let reset = makeDate(calendar, month: 9, day: 16, hour: 12)
        let saturdayMorning = makeDate(calendar, month: 9, day: 12, hour: 9)
        let timeline = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(
            resetTime: reset,
            duration: 7 * 86400,
            excludingWeekends: true,
            now: saturdayMorning,
            calendar: calendar,
            workingTimeSchedule: schedule
        ))

        XCTAssertEqual(timeline.mode, .workingTime)
        XCTAssertEqual(timeline.totalPacedSeconds, 42.5 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.elapsedPacedSeconds, 21.5 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.elapsedFraction, 21.5 / 42.5, accuracy: 1e-9)
        XCTAssertEqual(weeklyFraction(reset: reset, now: saturdayMorning, calendar: calendar), 0.5, accuracy: 1e-9)
        XCTAssertEqual(UsageStatusCalculator.elapsedFraction(
            resetTime: reset,
            duration: 7 * 86400,
            showRemaining: false,
            excludingWeekends: false,
            now: saturdayMorning,
            calendar: calendar,
            workingTimeSchedule: schedule
        ), timeline.elapsedFraction)
    }

    func testPacingTimelineAdvancementUsesSelectedModeAndCap() throws {
        let calendar = makeCalendar()
        let friday23 = makeDate(calendar, month: 9, day: 11, hour: 23)
        let reset = makeDate(calendar, month: 9, day: 16, hour: 12)
        let cap = friday23.addingTimeInterval(1800)
        let linear = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(
            resetTime: reset,
            duration: 7 * 86400,
            now: friday23,
            calendar: calendar
        ))
        let weekdays = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(
            resetTime: reset,
            duration: 7 * 86400,
            excludingWeekends: true,
            now: friday23,
            calendar: calendar
        ))
        let workingTime = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(
            resetTime: reset,
            duration: 7 * 86400,
            now: friday23,
            calendar: calendar,
            workingTimeSchedule: WorkingTimeSchedule(isEnabled: true)
        ))

        XCTAssertEqual(linear.dateByAdvancingPacedSeconds(
            2 * 3600,
            notAfter: reset
        ), makeDate(calendar, month: 9, day: 12, hour: 1))
        XCTAssertEqual(weekdays.dateByAdvancingPacedSeconds(
            2 * 3600,
            notAfter: reset
        ), makeDate(calendar, month: 9, day: 14, hour: 1))
        XCTAssertEqual(workingTime.dateByAdvancingPacedSeconds(
            2 * 3600,
            notAfter: reset
        ), makeDate(calendar, month: 9, day: 14, hour: 10))
        XCTAssertNil(linear.dateByAdvancingPacedSeconds(2 * 3600, notAfter: cap))
        XCTAssertNil(weekdays.dateByAdvancingPacedSeconds(2 * 3600, notAfter: cap))
        XCTAssertNil(workingTime.dateByAdvancingPacedSeconds(2 * 3600, notAfter: cap))
    }

    func testWorkingTimeScheduleExpiredResetMatchesLegacyResultAndIsNotForecastable() throws {
        let calendar = makeCalendar()
        let reset = makeDate(calendar, month: 9, day: 7, hour: 18)
        let now = makeDate(calendar, month: 9, day: 7, hour: 19)
        let schedule = WorkingTimeSchedule(isEnabled: true)
        let timeline = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(
            resetTime: reset,
            duration: 12 * 3600,
            now: now,
            calendar: calendar,
            workingTimeSchedule: schedule
        ))

        XCTAssertEqual(timeline.totalPacedSeconds, 8.5 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.elapsedPacedSeconds, 8.5 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.remainingPacedSeconds, 0)
        XCTAssertFalse(timeline.isForecastable)
        XCTAssertEqual(UsageStatusCalculator.elapsedFraction(
            resetTime: reset,
            duration: 12 * 3600,
            showRemaining: false,
            now: now,
            calendar: calendar,
            workingTimeSchedule: schedule
        ), 1)
        XCTAssertEqual(UsageStatusCalculator.elapsedFraction(
            resetTime: reset,
            duration: 12 * 3600,
            showRemaining: true,
            now: now,
            calendar: calendar,
            workingTimeSchedule: schedule
        ), 0)
    }

    func testDisabledWorkingTimeScheduleExactlyMatchesLegacyPacing() {
        let calendar = makeCalendar()
        let disabled = WorkingTimeSchedule()
        let reset = makeDate(calendar, month: 9, day: 16, hour: 12)

        for now in [
            makeDate(calendar, month: 9, day: 12, hour: 9),
            makeDate(calendar, month: 9, day: 14, hour: 12),
            makeDate(calendar, month: 9, day: 17)
        ] {
            for excludingWeekends in [false, true] {
                for showRemaining in [false, true] {
                    XCTAssertEqual(UsageStatusCalculator.elapsedFraction(
                        resetTime: reset,
                        duration: 7 * 86400,
                        showRemaining: showRemaining,
                        excludingWeekends: excludingWeekends,
                        now: now,
                        calendar: calendar
                    ), UsageStatusCalculator.elapsedFraction(
                        resetTime: reset,
                        duration: 7 * 86400,
                        showRemaining: showRemaining,
                        excludingWeekends: excludingWeekends,
                        now: now,
                        calendar: calendar,
                        workingTimeSchedule: disabled
                    ))
                }
            }
        }
    }

    func testWorkingTimeScheduleAndTimelineObserveDSTDayIntervals() throws {
        let calendar = makeCalendar()
        let sundayOnly = WorkingTimeSchedule(
            isEnabled: true,
            workingDays: [1],
            startMinute: 0,
            endMinute: 1440
        )
        let sunday = makeDate(calendar, month: 10, day: 25)
        let monday = makeDate(calendar, month: 10, day: 26)
        XCTAssertEqual(
            sundayOnly.workingSeconds(from: sunday, to: monday, calendar: calendar),
            25 * 3600,
            accuracy: 1e-9
        )

        let timeline = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(
            resetTime: monday,
            duration: 2 * 86400,
            now: makeDate(calendar, month: 10, day: 25, hour: 12),
            calendar: calendar,
            workingTimeSchedule: sundayOnly
        ))
        XCTAssertEqual(timeline.totalPacedSeconds, 25 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.elapsedPacedSeconds, 13 * 3600, accuracy: 1e-9)
        XCTAssertEqual(timeline.elapsedFraction, 13.0 / 25.0, accuracy: 1e-9)
    }

    // MARK: - Helpers

    /// Gregorian calendar pinned to a time zone and locale, so weekend days are deterministic
    private func makeCalendar(timeZone: String = "Europe/Paris", locale: String = "en_US") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone)!
        calendar.locale = Locale(identifier: locale)
        return calendar
    }

    private func makeDate(_ calendar: Calendar, month: Int, day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Elapsed fraction of a 7-day window, or NaN (which fails any comparison) when unavailable
    private func weeklyFraction(
        reset: Date,
        now: Date,
        calendar: Calendar,
        excludingWeekends: Bool = true,
        showRemaining: Bool = false
    ) -> Double {
        UsageStatusCalculator.elapsedFraction(
            resetTime: reset,
            duration: 7 * 24 * 60 * 60,
            showRemaining: showRemaining,
            excludingWeekends: excludingWeekends,
            now: now,
            calendar: calendar
        ) ?? .nan
    }

    // MARK: - Pace offset (#306)

    func testPaceOffsetIsTimeAheadOrBehindEvenPace() {
        // 60% used, 40% of a 5-hour window gone: 20% of 5h = 1h ahead.
        XCTAssertEqual(UsageStatusCalculator.paceOffset(usedPercentage: 60, elapsedFraction: 0.4, period: 5 * 3600), 3600, accuracy: 1)
        // 10% used, half the window gone: 2h of 5h to spare.
        XCTAssertEqual(UsageStatusCalculator.paceOffset(usedPercentage: 10, elapsedFraction: 0.5, period: 5 * 3600), -7200, accuracy: 1)
    }

    func testPaceOffsetCountsOnlyWeekdaysWhenWeekendsAreExcluded() {
        let week: TimeInterval = 7 * 24 * 3600
        // 20% ahead of a weekday-only week = 20% of 5 days = 1 day.
        XCTAssertEqual(UsageStatusCalculator.paceOffset(usedPercentage: 50, elapsedFraction: 0.3, period: week, excludeWeekends: true), 24 * 3600, accuracy: 1)
    }

    func testPaceOffsetClampsUsageAbove100() {
        XCTAssertEqual(UsageStatusCalculator.paceOffset(usedPercentage: 150, elapsedFraction: 0.5, period: 100), 50, accuracy: 0.001)
    }
}
