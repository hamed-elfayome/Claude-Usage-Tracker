import Foundation

struct LimitingQuotaCandidate: Equatable {
    enum Kind: String, CaseIterable, Equatable {
        case session
        case allModels
        case opus
        case sonnet
        case design
        case fable

        var deterministicOrder: Int {
            Self.allCases.firstIndex(of: self) ?? 0
        }
    }

    let kind: Kind
    let usedPercentage: Double
    let resetTime: Date?
    let duration: TimeInterval
    let isWeekly: Bool

    init(
        kind: Kind,
        usedPercentage: Double,
        resetTime: Date?,
        duration: TimeInterval,
        isWeekly: Bool
    ) {
        self.kind = kind
        self.usedPercentage = usedPercentage
        self.resetTime = resetTime
        self.duration = duration
        self.isWeekly = isWeekly
    }
}

struct QuotaAssessment: Equatable {
    enum State: Equatable {
        case exhausted
        case predictedExhaustion(Date)
        case noForecast
        case resetPending
        case unavailable
    }

    enum NoForecastReason: Equatable {
        case missingReset
        case pacingUnavailable
        case zeroUsage
        case noElapsedPacedTime
        case noRemainingPacedTime
        case exhaustionAtReset
        case notExhaustedBeforeReset
    }

    let candidate: LimitingQuotaCandidate
    /// Projected utilization at reset as a fraction, where 1.0 is 100%.
    let projectedAtReset: Double?
    let state: State
    let timeline: PacingTimeline?
    let noForecastReason: NoForecastReason?
}

enum LimitingQuotaEvaluator {
    static func candidates(from usage: ClaudeUsage?) -> [LimitingQuotaCandidate] {
        guard let usage else { return [] }
        var result: [LimitingQuotaCandidate] = []

        if usage.hasSessionLimit {
            result.append(LimitingQuotaCandidate(
                kind: .session,
                usedPercentage: usage.sessionPercentage,
                resetTime: usage.knownSessionResetTime,
                duration: Constants.sessionWindow,
                isWeekly: false
            ))
        }
        if usage.hasWeeklyLimit {
            result.append(LimitingQuotaCandidate(
                kind: .allModels,
                usedPercentage: usage.weeklyPercentage,
                resetTime: usage.knownWeeklyResetTime,
                duration: usage.weeklyPeriodDuration,
                isWeekly: true
            ))
        }
        if usage.opusWeeklyTokensUsed > 0 {
            result.append(LimitingQuotaCandidate(
                kind: .opus,
                usedPercentage: usage.opusWeeklyPercentage,
                resetTime: usage.opusWeeklyResetTime,
                duration: Constants.weeklyWindow,
                isWeekly: true
            ))
        }
        if usage.sonnetWeeklyTokensUsed > 0 {
            result.append(LimitingQuotaCandidate(
                kind: .sonnet,
                usedPercentage: usage.sonnetWeeklyPercentage,
                resetTime: usage.sonnetWeeklyResetTime,
                duration: Constants.weeklyWindow,
                isWeekly: true
            ))
        }
        if usage.designWeeklyTokensUsed > 0 {
            result.append(LimitingQuotaCandidate(
                kind: .design,
                usedPercentage: usage.designWeeklyPercentage,
                resetTime: usage.designWeeklyResetTime,
                duration: Constants.weeklyWindow,
                isWeekly: true
            ))
        }
        if usage.fableWeeklyTokensUsed > 0 {
            result.append(LimitingQuotaCandidate(
                kind: .fable,
                usedPercentage: usage.fableWeeklyPercentage,
                resetTime: usage.fableWeeklyResetTime,
                duration: Constants.weeklyWindow,
                isWeekly: true
            ))
        }
        return result
    }

    static func assess(
        _ candidate: LimitingQuotaCandidate,
        workingTimeSchedule: WorkingTimeSchedule? = nil,
        excludeWeekends: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> QuotaAssessment {
        guard candidate.usedPercentage.isFinite, candidate.usedPercentage >= 0 else {
            return assessment(candidate, state: .unavailable)
        }
        if let reset = candidate.resetTime, reset <= now {
            return assessment(candidate, state: .resetPending)
        }
        guard candidate.usedPercentage < 100 else {
            return assessment(candidate, state: .exhausted)
        }
        guard let reset = candidate.resetTime else {
            return assessment(candidate, state: .noForecast, reason: .missingReset)
        }
        guard let timeline = UsageStatusCalculator.pacingTimeline(
            resetTime: reset,
            duration: candidate.duration,
            excludingWeekends: candidate.isWeekly && excludeWeekends,
            now: now,
            calendar: calendar,
            workingTimeSchedule: workingTimeSchedule
        ) else {
            return assessment(candidate, state: .noForecast, reason: .pacingUnavailable)
        }
        guard timeline.isForecastable else {
            return assessment(candidate, state: .noForecast, timeline: timeline, reason: .pacingUnavailable)
        }

        let utilization = candidate.usedPercentage / 100
        let hasProjection = timeline.totalPacedSeconds.isFinite
            && timeline.totalPacedSeconds > 0
            && timeline.elapsedPacedSeconds.isFinite
            && timeline.elapsedPacedSeconds > 0
            && timeline.elapsedFraction.isFinite
            && timeline.elapsedFraction > 0
        let calculatedProjection = hasProjection
            ? utilization / timeline.elapsedFraction
            : nil
        let projected = calculatedProjection?.isFinite == true ? calculatedProjection : nil

        func noForecast(_ reason: QuotaAssessment.NoForecastReason) -> QuotaAssessment {
            assessment(
                candidate,
                projectedAtReset: projected,
                state: .noForecast,
                timeline: timeline,
                reason: reason
            )
        }

        if hasProjection, projected == nil {
            return noForecast(.pacingUnavailable)
        }
        guard utilization > 0 else { return noForecast(.zeroUsage) }
        guard hasProjection else { return noForecast(.noElapsedPacedTime) }
        guard timeline.remainingPacedSeconds.isFinite,
              timeline.remainingPacedSeconds > 0 else {
            return noForecast(.noRemainingPacedTime)
        }

        let pacedSecondsToLimit = (1 - utilization) * timeline.elapsedPacedSeconds / utilization
        guard pacedSecondsToLimit.isFinite, pacedSecondsToLimit >= 0 else {
            return noForecast(.pacingUnavailable)
        }
        // ULP-scaled slack absorbs roundoff without masking meaningful early exhaustion.
        let resetTolerance = 16 * TimeInterval.ulpOfOne * max(
            1,
            abs(pacedSecondsToLimit),
            timeline.remainingPacedSeconds
        )
        if abs(pacedSecondsToLimit - timeline.remainingPacedSeconds) <= resetTolerance {
            return noForecast(.exhaustionAtReset)
        }

        if pacedSecondsToLimit < timeline.remainingPacedSeconds,
           let exhaustionDate = timeline.dateByAdvancingPacedSeconds(
               pacedSecondsToLimit,
               notAfter: reset
           ),
           exhaustionDate.timeIntervalSinceReferenceDate.isFinite,
           exhaustionDate >= now,
           exhaustionDate < reset {

            return assessment(
                candidate,
                projectedAtReset: projected,
                state: .predictedExhaustion(exhaustionDate),
                timeline: timeline
            )
        }

        if pacedSecondsToLimit < timeline.remainingPacedSeconds {
            return noForecast(.pacingUnavailable)
        }
        return noForecast(.notExhaustedBeforeReset)
    }

    static func assessments(
        for candidates: [LimitingQuotaCandidate],
        workingTimeSchedule: WorkingTimeSchedule? = nil,
        excludeWeekends: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [QuotaAssessment] {
        candidates
            .sorted { deterministicCandidateOrder($0, $1) }
            .map {
                assess(
                    $0,
                    workingTimeSchedule: workingTimeSchedule,
                    excludeWeekends: excludeWeekends,
                    now: now,
                    calendar: calendar
                )
            }
    }

    static func select(
        usage: ClaudeUsage?,
        workingTimeSchedule: WorkingTimeSchedule? = nil,
        excludeWeekends: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> QuotaAssessment? {
        select(from: assessments(
            for: candidates(from: usage),
            workingTimeSchedule: workingTimeSchedule,
            excludeWeekends: excludeWeekends,
            now: now,
            calendar: calendar
        ))
    }

    static func select(from assessments: [QuotaAssessment]) -> QuotaAssessment? {
        let exhausted = assessments.filter { $0.state == .exhausted }
        if let selected = exhausted.sorted(by: { actualExhaustionOrder($0, $1) }).first {
            return selected
        }

        let predicted = assessments.filter {
            if case .predictedExhaustion = $0.state { return true }
            return false
        }
        if let selected = predicted.sorted(by: { predictedExhaustionOrder($0, $1) }).first {
            return selected
        }

        let noForecast = assessments.filter { $0.state == .noForecast }
        let evaluated = noForecast.filter { $0.projectedAtReset != nil }
        if let selected = evaluated.sorted(by: { noRiskPressureOrder($0, $1) }).first {
            return selected
        }
        return noForecast.sorted(by: { insufficientDataOrder($0, $1) }).first
    }

    private static func assessment(
        _ candidate: LimitingQuotaCandidate,
        projectedAtReset: Double? = nil,
        state: QuotaAssessment.State,
        timeline: PacingTimeline? = nil,
        reason: QuotaAssessment.NoForecastReason? = nil
    ) -> QuotaAssessment {
        QuotaAssessment(
            candidate: candidate,
            projectedAtReset: projectedAtReset,
            state: state,
            timeline: timeline,
            noForecastReason: reason
        )
    }

    private static func actualExhaustionOrder(_ lhs: QuotaAssessment, _ rhs: QuotaAssessment) -> Bool {
        if lhs.candidate.resetTime != rhs.candidate.resetTime {
            return optionalDateOrder(lhs.candidate.resetTime, rhs.candidate.resetTime, ascending: false)
        }
        return deterministicCandidateOrder(lhs.candidate, rhs.candidate)
    }

    private static func predictedExhaustionOrder(_ lhs: QuotaAssessment, _ rhs: QuotaAssessment) -> Bool {
        guard case let .predictedExhaustion(lhsDate) = lhs.state,
              case let .predictedExhaustion(rhsDate) = rhs.state else {
            return false
        }
        if lhsDate != rhsDate { return lhsDate < rhsDate }
        if lhs.projectedAtReset != rhs.projectedAtReset {
            return (lhs.projectedAtReset ?? -.infinity) > (rhs.projectedAtReset ?? -.infinity)
        }
        return deterministicCandidateOrder(lhs.candidate, rhs.candidate)
    }

    private static func noRiskPressureOrder(_ lhs: QuotaAssessment, _ rhs: QuotaAssessment) -> Bool {
        if lhs.projectedAtReset != rhs.projectedAtReset {
            return (lhs.projectedAtReset ?? -.infinity) > (rhs.projectedAtReset ?? -.infinity)
        }
        if lhs.candidate.resetTime != rhs.candidate.resetTime {
            return optionalDateOrder(lhs.candidate.resetTime, rhs.candidate.resetTime, ascending: true)
        }
        return deterministicCandidateOrder(lhs.candidate, rhs.candidate)
    }

    private static func insufficientDataOrder(_ lhs: QuotaAssessment, _ rhs: QuotaAssessment) -> Bool {
        if lhs.candidate.resetTime != rhs.candidate.resetTime {
            return optionalDateOrder(lhs.candidate.resetTime, rhs.candidate.resetTime, ascending: true)
        }
        return deterministicCandidateOrder(lhs.candidate, rhs.candidate)
    }

    private static func optionalDateOrder(_ lhs: Date?, _ rhs: Date?, ascending: Bool) -> Bool {
        switch (lhs, rhs) {
        case let (lhs?, rhs?):
            return ascending ? lhs < rhs : lhs > rhs
        case (.some, .none):
            return !ascending
        case (.none, .some):
            return ascending
        case (.none, .none):
            return false
        }
    }

    private static func deterministicCandidateOrder(
        _ lhs: LimitingQuotaCandidate,
        _ rhs: LimitingQuotaCandidate
    ) -> Bool {
        if lhs.kind != rhs.kind {
            return lhs.kind.deterministicOrder < rhs.kind.deterministicOrder
        }
        if lhs.usedPercentage != rhs.usedPercentage {
            return lhs.usedPercentage < rhs.usedPercentage
        }
        if lhs.resetTime != rhs.resetTime {
            return optionalDateOrder(lhs.resetTime, rhs.resetTime, ascending: true)
        }
        if lhs.duration != rhs.duration { return lhs.duration < rhs.duration }
        if lhs.isWeekly != rhs.isWeekly { return !lhs.isWeekly }
        return false
    }
}
