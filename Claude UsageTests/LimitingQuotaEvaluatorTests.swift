import XCTest
@testable import Claude_Usage

@MainActor
final class LimitingQuotaEvaluatorTests: XCTestCase {
    func testCandidateConstructionUsesApplicabilityAndStableKindOrder() {
        let now = makeDate(month: 9, day: 7, hour: 12)
        var usage = ClaudeUsage.empty
        usage.sessionPercentage = 10
        usage.sessionResetTime = now.addingTimeInterval(3600)
        usage.weeklyPercentage = 20
        usage.weeklyResetTime = now.addingTimeInterval(2 * 86400)
        usage.opusWeeklyTokensUsed = 1
        usage.opusWeeklyPercentage = 30
        usage.opusWeeklyResetTime = nil
        usage.sonnetWeeklyTokensUsed = 1
        usage.sonnetWeeklyPercentage = 40
        usage.sonnetWeeklyResetTime = now.addingTimeInterval(3 * 86400)
        usage.designWeeklyTokensUsed = 1
        usage.designWeeklyPercentage = 50
        usage.designWeeklyResetTime = now.addingTimeInterval(4 * 86400)
        usage.fableWeeklyTokensUsed = 1
        usage.fableWeeklyPercentage = 60
        usage.fableWeeklyResetTime = now.addingTimeInterval(5 * 86400)

        let candidates = LimitingQuotaEvaluator.candidates(from: usage)
        XCTAssertEqual(candidates.map(\.kind), [.session, .allModels, .opus, .sonnet, .design, .fable])
        XCTAssertEqual(candidates.map(\.usedPercentage), [10, 20, 30, 40, 50, 60])
        XCTAssertEqual(candidates[0].duration, Constants.sessionWindow)
        XCTAssertFalse(candidates[0].isWeekly)
        XCTAssertTrue(candidates.dropFirst().allSatisfy { $0.isWeekly && $0.duration == Constants.weeklyWindow })
        XCTAssertNil(candidates.first { $0.kind == .opus }?.resetTime)
        XCTAssertNotNil(candidates.first { $0.kind == .allModels }?.resetTime)
        XCTAssertTrue(LimitingQuotaEvaluator.candidates(from: nil).isEmpty)

        let opus = LimitingQuotaEvaluator.assess(candidates[2], now: now, calendar: calendar)
        XCTAssertEqual(opus.state, .noForecast)
        XCTAssertEqual(opus.noForecastReason, .missingReset)

        usage.hasSessionLimit = false
        usage.hasWeeklyLimit = false
        usage.opusWeeklyTokensUsed = 0
        usage.sonnetWeeklyTokensUsed = 0
        usage.designWeeklyTokensUsed = 0
        usage.fableWeeklyTokensUsed = 0
        XCTAssertNil(LimitingQuotaEvaluator.select(usage: usage, now: now, calendar: calendar))
    }

    /// A provider with a monthly long window (QwenCloud) sets `weeklyWindowLength`;
    /// the all-models candidate must use it, not 7 days.
    func testAllModelsCandidateUsesReportedLongWindowLength() {
        let month: TimeInterval = 31 * 86400
        var usage = ClaudeUsage.empty
        usage.hasSessionLimit = false
        usage.weeklyPercentage = 20
        usage.weeklyResetTime = now.addingTimeInterval(20 * 86400)
        usage.weeklyWindowLength = month

        let candidates = LimitingQuotaEvaluator.candidates(from: usage)
        XCTAssertEqual(candidates.map(\.kind), [.allModels])
        XCTAssertEqual(candidates.first?.duration, month)

        usage.weeklyWindowLength = nil
        XCTAssertEqual(LimitingQuotaEvaluator.candidates(from: usage).first?.duration, Constants.weeklyWindow)
    }

    func testSelectionReturnsNilForMissingUsage() {
        XCTAssertNil(LimitingQuotaEvaluator.select(usage: nil, now: now, calendar: calendar))
    }

    func testEmptyPlaceholdersCannotInventPredictions() {
        var placeholder = ClaudeUsage.empty
        placeholder.sessionResetTime = future(Constants.sessionWindow)
        placeholder.weeklyResetTime = future(Constants.weeklyWindow)
        let assessments = LimitingQuotaEvaluator.assessments(
            for: LimitingQuotaEvaluator.candidates(from: placeholder),
            now: now,
            calendar: calendar
        )
        XCTAssertFalse(assessments.isEmpty)
        for assessment in assessments {
            XCTAssertEqual(assessment.state, .noForecast)
            if case .predictedExhaustion = assessment.state {
                XCTFail("Placeholder reset dates must not produce predictions")
            }
        }
    }

    func testActualExhaustionIncludesOver100AndDoesNotRequireReset() {
        for percentage in [100.0, 125.0] {
            let assessment = LimitingQuotaEvaluator.assess(
                candidate(used: percentage, reset: nil),
                now: now,
                calendar: calendar
            )
            XCTAssertEqual(assessment.state, .exhausted)
            XCTAssertNil(assessment.projectedAtReset)
        }

        let modelWithoutReset = LimitingQuotaEvaluator.assess(
            candidate(kind: .opus, used: 110, reset: nil, isWeekly: true),
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(modelWithoutReset.state, .exhausted)
    }

    func testExpiredResetWinsOverActualUsageAndInvalidUsageIsUnavailable() {
        let expired = candidate(used: 120, reset: now)
        XCTAssertEqual(
            LimitingQuotaEvaluator.assess(expired, now: now, calendar: calendar).state,
            .resetPending
        )
        XCTAssertEqual(
            LimitingQuotaEvaluator.assess(
                candidate(used: 50, reset: now.addingTimeInterval(-1)),
                now: now,
                calendar: calendar
            ).state,
            .resetPending
        )

        for percentage in [-1.0, .nan, .infinity, -.infinity] {
            XCTAssertEqual(
                LimitingQuotaEvaluator.assess(candidate(used: percentage, reset: future(3600)), now: now, calendar: calendar).state,
                .unavailable
            )
        }
        XCTAssertNil(LimitingQuotaEvaluator.select(from: [
            LimitingQuotaEvaluator.assess(expired, now: now, calendar: calendar),
            LimitingQuotaEvaluator.assess(candidate(used: .nan, reset: future(10)), now: now, calendar: calendar)
        ]))
    }

    func testMissingEarlyZeroAndNoRemainingPacingAreNoForecast() throws {
        let missing = LimitingQuotaEvaluator.assess(candidate(used: 20, reset: nil), now: now, calendar: calendar)
        XCTAssertEqual(missing.state, .noForecast)
        XCTAssertEqual(missing.noForecastReason, .missingReset)

        let early = LimitingQuotaEvaluator.assess(candidate(used: 20, reset: future(6 * 3600)), now: now, calendar: calendar)
        XCTAssertEqual(early.state, .noForecast)
        XCTAssertEqual(early.noForecastReason, .noElapsedPacedTime)
        XCTAssertNil(early.projectedAtReset)

        let zero = LimitingQuotaEvaluator.assess(candidate(used: 0, reset: future(2.5 * 3600)), now: now, calendar: calendar)
        XCTAssertEqual(zero.state, .noForecast)
        XCTAssertEqual(zero.noForecastReason, .zeroUsage)
        XCTAssertEqual(try XCTUnwrap(zero.projectedAtReset), 0)

        let monday17 = makeDate(month: 9, day: 7, hour: 17)
        let schedule = WorkingTimeSchedule(isEnabled: true)
        let closedForDay = LimitingQuotaEvaluator.assess(
            candidate(used: 50, reset: monday17.addingTimeInterval(3600)),
            workingTimeSchedule: schedule,
            now: monday17,
            calendar: calendar
        )
        XCTAssertEqual(closedForDay.state, .noForecast)
        XCTAssertEqual(closedForDay.noForecastReason, .noRemainingPacedTime)
        XCTAssertEqual(try XCTUnwrap(closedForDay.projectedAtReset), 0.5, accuracy: 1e-9)
    }

    func testActualExhaustionBeatsPredictionRegardlessOfResetOrdering() {
        let predictedSession = candidate(used: 40, reset: future(4 * 3600))
        for actualReset in [future(1800), future(86400)] {
            let actual = weeklyCandidate(used: 105, reset: actualReset)
            let assessments = LimitingQuotaEvaluator.assessments(
                for: [predictedSession, actual],
                now: now,
                calendar: calendar
            )
            XCTAssertEqual(LimitingQuotaEvaluator.select(from: assessments)?.candidate.kind, .allModels)
            XCTAssertEqual(
                LimitingQuotaEvaluator.select(from: Array(assessments.reversed()))?.candidate.kind,
                .allModels
            )
        }
    }

    func testActualExhaustionOrderingUsesLaterResetThenKind() {
        let soonerActual = candidate(used: 100, reset: future(3600))
        let laterActual = weeklyCandidate(used: 105, reset: future(86400))
        let assessments = LimitingQuotaEvaluator.assessments(
            for: [soonerActual, laterActual],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: assessments)?.candidate.kind, .allModels)
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: Array(assessments.reversed()))?.candidate.kind, .allModels)

        let tiedReset = future(3600)
        let tied = LimitingQuotaEvaluator.assessments(
            for: [
                weeklyCandidate(used: 100, reset: tiedReset),
                candidate(used: 100, reset: tiedReset)
            ],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: tied)?.candidate.kind, .session)
    }

    func testActualExhaustionPrefersKnownResetOverMissingReset() {
        let missingReset = candidate(used: 125, reset: nil)
        let knownReset = candidate(kind: .opus, used: 100, reset: future(1800), isWeekly: true)
        let assessments = LimitingQuotaEvaluator.assessments(
            for: [missingReset, knownReset],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: assessments)?.candidate.kind, .opus)
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: Array(assessments.reversed()))?.candidate.kind, .opus)
    }

    func testWeekly90PercentRiskBeatsUnusedSession() {
        var usage = ClaudeUsage.empty
        usage.sessionPercentage = 0
        usage.sessionResetTime = future(2.5 * 3600)
        usage.weeklyPercentage = 90
        usage.weeklyResetTime = future(86400)

        let selected = LimitingQuotaEvaluator.select(usage: usage, now: now, calendar: calendar)
        XCTAssertEqual(selected?.candidate.kind, .allModels)
        XCTAssertEqual(selected?.state, .predictedExhaustion(now.addingTimeInterval(16 * 3600)))
    }

    func testSession80PercentResettingInTenMinutesIsNotPredicted() throws {
        let assessment = LimitingQuotaEvaluator.assess(
            candidate(used: 80, reset: future(600)),
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(assessment.state, .noForecast)
        XCTAssertEqual(assessment.noForecastReason, .notExhaustedBeforeReset)
        XCTAssertEqual(try XCTUnwrap(assessment.projectedAtReset), 80.0 / (290.0 / 300.0) / 100.0, accuracy: 1e-9)
    }

    func testEarlierLowerPercentageForecastBeatsHigherPercentageNoRisk() {
        let lowerPercentagePrediction = candidate(used: 40, reset: future(4 * 3600))
        let higherPercentageNoRisk = weeklyCandidate(used: 90, reset: future(600))
        let assessments = LimitingQuotaEvaluator.assessments(
            for: [higherPercentageNoRisk, lowerPercentagePrediction],
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(assessments[0].state, .predictedExhaustion(now.addingTimeInterval(1.5 * 3600)))
        XCTAssertEqual(assessments[1].state, .noForecast)
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: assessments)?.candidate.kind, .session)
    }

    func testEarliestPredictedWallClockWinsEvenWithLowerRawPercentage() {
        let earlierLowerUsage = candidate(used: 40, reset: future(4 * 3600))
        let laterHigherUsage = weeklyCandidate(used: 80, reset: future(2 * 86400))
        let assessments = LimitingQuotaEvaluator.assessments(
            for: [laterHigherUsage, earlierLowerUsage],
            now: now,
            calendar: calendar
        )
        let selected = LimitingQuotaEvaluator.select(from: assessments)

        XCTAssertEqual(selected?.candidate.kind, .session)
        XCTAssertEqual(selected?.state, .predictedExhaustion(now.addingTimeInterval(1.5 * 3600)))
        XCTAssertEqual(
            LimitingQuotaEvaluator.select(from: Array(assessments.reversed()))?.candidate.kind,
            .session
        )
    }

    func testExhaustionExactlyAtResetIsNoForecast() throws {
        let assessment = LimitingQuotaEvaluator.assess(
            candidate(used: 60, reset: future(2 * 3600)),
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(assessment.state, .noForecast)
        XCTAssertEqual(assessment.noForecastReason, .exhaustionAtReset)
        XCTAssertEqual(try XCTUnwrap(assessment.projectedAtReset), 1, accuracy: 1e-9)
        XCTAssertNil(LimitingQuotaEvaluator.select(from: [assessment])?.state.predictedDate)
    }

    func testFiveHourProjectionAtResetToleratesRoundoffInLinearAndScheduledTime() throws {
        let usedPercentage = Double(15) / Double(18000) * 100
        let schedules: [WorkingTimeSchedule?] = [
            nil,
            WorkingTimeSchedule(
                isEnabled: true,
                workingDays: Set(1...7),
                startMinute: 0,
                endMinute: 1440
            )
        ]

        for schedule in schedules {
            let assessment = LimitingQuotaEvaluator.assess(
                candidate(used: usedPercentage, reset: future(5 * 3600 - 15)),
                workingTimeSchedule: schedule,
                now: now,
                calendar: calendar
            )
            XCTAssertEqual(assessment.state, .noForecast)
            XCTAssertEqual(assessment.noForecastReason, .exhaustionAtReset)
            XCTAssertEqual(try XCTUnwrap(assessment.projectedAtReset), 1, accuracy: 1e-12)
            XCTAssertEqual(assessment.timeline?.mode, schedule == nil ? .linear : .workingTime)
        }
    }

    func testMinusculeBeforeResetDiffersFromMateriallyEarlyPrediction() throws {
        let boundaryPercentage = Double(15) / Double(18000) * 100
        let reset = future(5 * 3600 - 15)
        let minusculeBefore = LimitingQuotaEvaluator.assess(
            candidate(used: boundaryPercentage.nextUp, reset: reset),
            now: now,
            calendar: calendar
        )
        XCTAssertGreaterThan(try XCTUnwrap(minusculeBefore.projectedAtReset), 1)
        XCTAssertEqual(minusculeBefore.state, .noForecast)
        XCTAssertEqual(minusculeBefore.noForecastReason, .exhaustionAtReset)

        let materiallyBefore = LimitingQuotaEvaluator.assess(
            candidate(used: 0.1, reset: reset),
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(materiallyBefore.state, .predictedExhaustion(now.addingTimeInterval(14985)))
        XCTAssertEqual(try XCTUnwrap(materiallyBefore.projectedAtReset), 1.2, accuracy: 1e-12)
    }

    func testPredictionAdvancesThroughWorkingTimeAcrossWeekend() throws {
        let friday23 = makeDate(month: 9, day: 11, hour: 23)
        let reset = makeDate(month: 9, day: 16, hour: 12)
        let expected = makeDate(month: 9, day: 15, hour: 13, minute: 50)
        let assessment = LimitingQuotaEvaluator.assess(
            weeklyCandidate(used: 60, reset: reset),
            workingTimeSchedule: WorkingTimeSchedule(isEnabled: true),
            now: friday23,
            calendar: calendar
        )

        XCTAssertEqual(assessment.state, .predictedExhaustion(expected))
        XCTAssertEqual(try XCTUnwrap(assessment.timeline?.elapsedPacedSeconds), 21.5 * 3600, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(assessment.timeline?.remainingPacedSeconds), 21 * 3600, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(assessment.projectedAtReset), 0.6 / (21.5 / 42.5), accuracy: 1e-9)
        XCTAssertNotEqual(assessment.state.predictedDate, friday23.addingTimeInterval(14 * 3600 + 20 * 60))
    }

    func testZeroScheduleOverlapCannotProduceForecast() throws {
        let sunday = makeDate(month: 9, day: 13)
        let reset = makeDate(month: 9, day: 14)
        let weekendOnly = LimitingQuotaCandidate(
            kind: .allModels,
            usedPercentage: 90,
            resetTime: reset,
            duration: 2 * 86400,
            isWeekly: true
        )
        let assessment = LimitingQuotaEvaluator.assess(
            weekendOnly,
            workingTimeSchedule: WorkingTimeSchedule(isEnabled: true, workingDays: [2]),
            now: sunday,
            calendar: calendar
        )
        XCTAssertEqual(assessment.state, .noForecast)
        XCTAssertEqual(assessment.noForecastReason, .pacingUnavailable)
        XCTAssertNil(assessment.projectedAtReset)
        XCTAssertEqual(assessment.timeline?.isForecastable, false)
        XCTAssertEqual(try XCTUnwrap(assessment.timeline?.elapsedFraction), 0.5, accuracy: 1e-9)
    }

    func testNoRiskSelectionUsesProjectedPressureNotRawPercentage() throws {
        let lowerRawHigherPressure = candidate(used: 70, reset: future(1.5 * 3600))
        let higherRawLowerPressure = weeklyCandidate(used: 90, reset: future(600))
        let assessments = LimitingQuotaEvaluator.assessments(
            for: [higherRawLowerPressure, lowerRawHigherPressure],
            now: now,
            calendar: calendar
        )
        let selected = try XCTUnwrap(LimitingQuotaEvaluator.select(from: assessments))

        XCTAssertEqual(selected.candidate.kind, .session)
        XCTAssertEqual(selected.candidate.usedPercentage, 70)
        XCTAssertEqual(try XCTUnwrap(selected.projectedAtReset), 1, accuracy: 1e-9)
        XCTAssertEqual(assessments[1].state, .noForecast)
        XCTAssertLessThan(try XCTUnwrap(assessments[1].projectedAtReset), 1)
    }

    func testNoRiskPressureTieUsesEarlierResetThenKind() {
        let session = candidate(used: 50, reset: future(2.5 * 3600))
        let weekly = weeklyCandidate(used: 50, reset: future(3.5 * 86400))
        let assessments = LimitingQuotaEvaluator.assessments(for: [weekly, session], now: now, calendar: calendar)
        XCTAssertEqual(assessments.map(\.projectedAtReset), [1, 1])
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: assessments)?.candidate.kind, .session)

        let sharedReset = future(3600)
        let tiedSession = QuotaAssessment(
            candidate: candidate(used: 50, reset: sharedReset),
            projectedAtReset: 1,
            state: .noForecast,
            timeline: nil,
            noForecastReason: .notExhaustedBeforeReset
        )
        let tiedWeekly = QuotaAssessment(
            candidate: weeklyCandidate(used: 50, reset: sharedReset),
            projectedAtReset: 1,
            state: .noForecast,
            timeline: nil,
            noForecastReason: .notExhaustedBeforeReset
        )
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: [tiedWeekly, tiedSession])?.candidate.kind, .session)
    }

    func testPredictionTieUsesGreaterProjectionThenKind() {
        let exhaustion = future(3600)
        let session = QuotaAssessment(
            candidate: candidate(used: 40, reset: future(4 * 3600)),
            projectedAtReset: 2,
            state: .predictedExhaustion(exhaustion),
            timeline: nil,
            noForecastReason: nil
        )
        let weekly = QuotaAssessment(
            candidate: weeklyCandidate(used: 60, reset: future(7 * 86400)),
            projectedAtReset: 3,
            state: .predictedExhaustion(exhaustion),
            timeline: nil,
            noForecastReason: nil
        )
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: [session, weekly])?.candidate.kind, .allModels)

        let equalPressure = QuotaAssessment(
            candidate: weekly.candidate,
            projectedAtReset: session.projectedAtReset,
            state: weekly.state,
            timeline: nil,
            noForecastReason: nil
        )
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: [session, equalPressure])?.candidate.kind, .session)
    }

    func testSelectionIsDeterministicForShuffledAndRepeatedInput() {
        let candidates = [
            weeklyCandidate(used: 90, reset: future(2 * 86400)),
            candidate(used: 80, reset: future(600)),
            candidate(used: 40, reset: future(4 * 3600)),
            candidate(kind: .opus, used: 20, reset: nil, isWeekly: true)
        ]
        let assessments = LimitingQuotaEvaluator.assessments(for: candidates, now: now, calendar: calendar)
        let expected = LimitingQuotaEvaluator.select(from: assessments)
        let rotated = Array(assessments.dropFirst()) + Array(assessments.prefix(1))
        let shuffled = [assessments[2], assessments[0], assessments[3], assessments[1]]

        XCTAssertEqual(LimitingQuotaEvaluator.select(from: Array(assessments.reversed())), expected)
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: rotated), expected)
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: shuffled), expected)
        for _ in 0..<10 {
            XCTAssertEqual(LimitingQuotaEvaluator.select(from: assessments), expected)
            XCTAssertEqual(LimitingQuotaEvaluator.select(from: assessments.shuffled()), expected)
        }
    }

    func testInsufficientDataSelectionUsesKindOrder() {
        let opus = candidate(kind: .opus, used: 20, reset: nil, isWeekly: true)
        let sonnet = candidate(kind: .sonnet, used: 20, reset: nil, isWeekly: true)
        let assessments = LimitingQuotaEvaluator.assessments(for: [sonnet, opus], now: now, calendar: calendar)
        let selected = LimitingQuotaEvaluator.select(from: assessments)
        XCTAssertEqual(selected?.candidate.kind, .opus)
        XCTAssertEqual(selected?.state, .noForecast)
        XCTAssertNil(selected?.projectedAtReset)

        let laterReset = weeklyCandidate(kind: .sonnet, used: 20, reset: future(9 * 86400))
        let earlierReset = weeklyCandidate(kind: .fable, used: 20, reset: future(8 * 86400))
        let earlyAssessments = LimitingQuotaEvaluator.assessments(
            for: [laterReset, earlierReset],
            now: now,
            calendar: calendar
        )
        XCTAssertTrue(earlyAssessments.allSatisfy {
            $0.state == .noForecast && $0.projectedAtReset == nil
        })
        XCTAssertEqual(LimitingQuotaEvaluator.select(from: earlyAssessments)?.candidate.kind, .fable)
    }

    func testFutureWindowStartHasNoElapsedTimeInWeekendAndScheduleModes() {
        let weekly = weeklyCandidate(used: 50, reset: future(9 * 86400))
        let weekdays = LimitingQuotaEvaluator.assess(
            weekly,
            excludeWeekends: true,
            now: now,
            calendar: calendar
        )
        let scheduled = LimitingQuotaEvaluator.assess(
            weekly,
            workingTimeSchedule: WorkingTimeSchedule(isEnabled: true),
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(weekdays.timeline?.mode, .weekdays)
        XCTAssertEqual(scheduled.timeline?.mode, .workingTime)
        for assessment in [weekdays, scheduled] {
            XCTAssertEqual(assessment.state, .noForecast)
            XCTAssertEqual(assessment.noForecastReason, .noElapsedPacedTime)
            XCTAssertNil(assessment.projectedAtReset)
        }
    }

    func testScheduleDisabledLinearEquivalenceAndWeekendExclusionAdvancement() throws {
        let fridayNoon = makeDate(month: 9, day: 11, hour: 12)
        let reset = makeDate(month: 9, day: 16, hour: 12)
        let candidate = weeklyCandidate(used: 60, reset: reset)
        let linear = LimitingQuotaEvaluator.assess(candidate, now: fridayNoon, calendar: calendar)
        let disabled = LimitingQuotaEvaluator.assess(
            candidate,
            workingTimeSchedule: WorkingTimeSchedule(),
            now: fridayNoon,
            calendar: calendar
        )
        let weekdays = LimitingQuotaEvaluator.assess(
            candidate,
            excludeWeekends: true,
            now: fridayNoon,
            calendar: calendar
        )

        XCTAssertEqual(linear, disabled)
        XCTAssertEqual(linear.state, .predictedExhaustion(makeDate(month: 9, day: 12, hour: 20)))
        XCTAssertEqual(weekdays.state, .predictedExhaustion(makeDate(month: 9, day: 14, hour: 20)))
        XCTAssertEqual(try XCTUnwrap(weekdays.projectedAtReset), 1.5, accuracy: 1e-9)
    }

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private var now: Date {
        makeDate(month: 9, day: 7, hour: 12)
    }

    private func makeDate(month: Int, day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func future(_ interval: TimeInterval) -> Date {
        now.addingTimeInterval(interval)
    }

    private func candidate(
        kind: LimitingQuotaCandidate.Kind = .session,
        used: Double,
        reset: Date?,
        isWeekly: Bool = false
    ) -> LimitingQuotaCandidate {
        LimitingQuotaCandidate(
            kind: kind,
            usedPercentage: used,
            resetTime: reset,
            duration: isWeekly ? Constants.weeklyWindow : Constants.sessionWindow,
            isWeekly: isWeekly
        )
    }

    private func weeklyCandidate(
        kind: LimitingQuotaCandidate.Kind = .allModels,
        used: Double,
        reset: Date?
    ) -> LimitingQuotaCandidate {
        candidate(kind: kind, used: used, reset: reset, isWeekly: true)
    }
}

private extension QuotaAssessment.State {
    var predictedDate: Date? {
        if case let .predictedExhaustion(date) = self { return date }
        return nil
    }
}
