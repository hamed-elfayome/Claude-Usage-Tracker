import Foundation

struct PacingTimeline: Equatable {
    enum Mode: Equatable {
        case linear
        case weekdays
        case workingTime
    }

    let mode: Mode
    let windowStart: Date
    let resetTime: Date
    let referenceDate: Date
    let totalPacedSeconds: TimeInterval
    let elapsedPacedSeconds: TimeInterval
    let remainingPacedSeconds: TimeInterval
    let elapsedFraction: Double
    let isForecastable: Bool
    fileprivate let calendar: Calendar
    fileprivate let schedule: WorkingTimeSchedule?

    var remainingWallClockSeconds: TimeInterval {
        max(0, resetTime.timeIntervalSince(referenceDate))
    }

    func dateByAdvancingPacedSeconds(
        _ seconds: TimeInterval,
        notAfter limit: Date
    ) -> Date? {
        guard seconds.isFinite, seconds >= 0, limit >= referenceDate else { return nil }

        switch mode {
        case .linear:
            let result = referenceDate.addingTimeInterval(seconds)
            return result <= limit ? result : nil
        case .weekdays:
            return UsageStatusCalculator.dateByAdvancingWeekdaySeconds(
                seconds,
                from: referenceDate,
                notAfter: limit,
                calendar: calendar
            )
        case .workingTime:
            return schedule?.dateByAdvancingWorkingSeconds(
                seconds,
                from: referenceDate,
                notAfter: limit,
                calendar: calendar
            )
        }
    }
}

/// Centralized utility for calculating usage status levels with configurable display modes
final class UsageStatusCalculator {

    /// Calculate status level based on percentage, display mode, and optional pacing
    /// - Parameters:
    ///   - usedPercentage: The percentage used (0-100)
    ///   - showRemaining: If true, use remaining-based thresholds; if false, use used-based thresholds
    ///   - elapsedFraction: Optional fraction (0-1) of time elapsed in the period; enables pace-aware coloring
    /// - Returns: The appropriate status level
    static func calculateStatus(
        usedPercentage: Double,
        showRemaining: Bool,
        elapsedFraction: Double? = nil
    ) -> UsageStatusLevel {
        // Pace-aware logic: project end-of-period usage when enough time has elapsed
        let u = usedPercentage / 100.0
        if let t = elapsedFraction, t >= 0.15, t < 1.0, u > 0 {
            let projected = u / t
            switch projected {
            case ..<0.70:     return .safe
            case 0.70..<0.90: return .moderate
            default:          return .critical
            }
        }

        if showRemaining {
            let remainingPercentage = max(0, 100 - usedPercentage)
            switch remainingPercentage {
            case 30...:
                return .safe
            case 10..<30:
                return .moderate
            default:
                return .critical
            }
        } else {
            switch usedPercentage {
            case 0..<70:
                return .safe
            case 70..<90:
                return .moderate
            default:
                return .critical
            }
        }
    }

    /// Fraction (0...1) of elapsed time within a period, adjusted for display mode
    /// - Parameters:
    ///   - resetTime: When the period resets
    ///   - duration: Total period duration in seconds
    ///   - showRemaining: If true, returns inverted fraction (1 - elapsed)
    ///   - excludingWeekends: If true, only weekday time counts, so the fraction holds still over the weekend
    ///   - now: Reference date (defaults to the current date)
    ///   - calendar: Calendar whose time zone and locale define days and weekend days
    ///   - workingTimeSchedule: Optional working-time pace; an active schedule replaces weekend exclusion
    /// - Returns: Elapsed fraction, or nil if inputs are invalid
    /// How far usage is from the even-pace line, as time (#306). Positive: usage is
    /// ahead of the window's elapsed time by that long (about the break needed to
    /// be back on pace). Negative: that much time to spare. `period` is the window's
    /// length; with weekends excluded only weekday time counts toward it.
    static func paceOffset(
        usedPercentage: Double,
        elapsedFraction: Double,
        period: TimeInterval,
        excludeWeekends: Bool = false
    ) -> TimeInterval {
        let countedPeriod = excludeWeekends ? period * 5.0 / 7.0 : period
        return (min(max(usedPercentage, 0), 100) / 100.0 - elapsedFraction) * countedPeriod
    }

    static func elapsedFraction(
        resetTime: Date?,
        duration: TimeInterval,
        showRemaining: Bool,
        excludingWeekends: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current,
        workingTimeSchedule: WorkingTimeSchedule? = nil
    ) -> Double? {
        guard let fraction = pacingTimeline(
            resetTime: resetTime,
            duration: duration,
            excludingWeekends: excludingWeekends,
            now: now,
            calendar: calendar,
            workingTimeSchedule: workingTimeSchedule
        )?.elapsedFraction else { return nil }
        return showRemaining ? 1.0 - fraction : fraction
    }

    static func pacingTimeline(
        resetTime: Date?,
        duration: TimeInterval,
        excludingWeekends: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current,
        workingTimeSchedule: WorkingTimeSchedule? = nil
    ) -> PacingTimeline? {
        guard let reset = resetTime, duration > 0 else { return nil }

        let start = reset.addingTimeInterval(-duration)
        let activeSchedule = workingTimeSchedule?.active
        let linearElapsed = reset > now
            ? min(max(duration - reset.timeIntervalSince(now), 0), duration)
            : duration
        let linearFraction = duration > 0 ? linearElapsed / duration : 0

        func timeline(
            mode: PacingTimeline.Mode,
            total: TimeInterval,
            elapsed: TimeInterval,
            fraction: Double,
            isForecastable: Bool
        ) -> PacingTimeline {
            PacingTimeline(
                mode: mode,
                windowStart: start,
                resetTime: reset,
                referenceDate: now,
                totalPacedSeconds: total,
                elapsedPacedSeconds: elapsed,
                remainingPacedSeconds: max(0, total - elapsed),
                elapsedFraction: min(max(fraction, 0), 1),
                isForecastable: isForecastable,
                calendar: calendar,
                schedule: activeSchedule
            )
        }

        if let schedule = activeSchedule {
            let total = schedule.workingSeconds(from: start, to: reset, calendar: calendar)
            guard total > 0 else {
                return timeline(
                    mode: .workingTime,
                    total: 0,
                    elapsed: 0,
                    fraction: linearFraction,
                    isForecastable: false
                )
            }
            let elapsed = min(
                schedule.workingSeconds(from: start, to: min(now, reset), calendar: calendar),
                total
            )
            return timeline(
                mode: .workingTime,
                total: total,
                elapsed: elapsed,
                fraction: elapsed / total,
                isForecastable: reset > now
            )
        }

        if excludingWeekends {
            let total = weekdayTime(from: start, to: reset, calendar: calendar)
            // An all-weekend period retains the legacy linear pacing and advancement.
            if total > 0 {
                let elapsed = min(weekdayTime(from: start, to: now, calendar: calendar), total)
                return timeline(
                    mode: .weekdays,
                    total: total,
                    elapsed: elapsed,
                    fraction: elapsed / total,
                    isForecastable: reset > now
                )
            }
        }

        return timeline(
            mode: .linear,
            total: duration,
            elapsed: linearElapsed,
            fraction: linearFraction,
            isForecastable: reset > now
        )
    }

    /// Seconds between two dates that fall on weekdays, i.e. outside the weekend
    /// defined by the calendar's locale (Saturday and Sunday in most regions)
    /// - Parameters:
    ///   - start: Start of the interval
    ///   - end: End of the interval
    ///   - calendar: Calendar whose time zone and locale define days and weekend days
    /// - Returns: Weekday seconds in the interval, or 0 if `end` is not after `start`
    static func weekdayTime(from start: Date, to end: Date, calendar: Calendar) -> TimeInterval {
        var total: TimeInterval = 0
        var cursor = start
        // Walk day by day; day intervals follow DST, so 23- and 25-hour days are measured exactly
        while cursor < end, let day = calendar.dateInterval(of: .day, for: cursor), day.end > cursor {
            let segmentEnd = min(day.end, end)
            if !calendar.isDateInWeekend(cursor) {
                total += segmentEnd.timeIntervalSince(cursor)
            }
            cursor = segmentEnd
        }
        return total
    }

    fileprivate static func dateByAdvancingWeekdaySeconds(
        _ seconds: TimeInterval,
        from start: Date,
        notAfter limit: Date,
        calendar: Calendar
    ) -> Date? {
        guard seconds.isFinite, seconds >= 0, limit >= start else { return nil }
        if seconds == 0 { return start }

        var remaining = seconds
        var cursor = start
        while cursor < limit,
              let day = calendar.dateInterval(of: .day, for: cursor),
              day.end > cursor {
            if !calendar.isDateInWeekend(cursor) {
                let available = day.end.timeIntervalSince(cursor)
                if remaining <= available {
                    let result = cursor.addingTimeInterval(remaining)
                    return result <= limit ? result : nil
                }
                remaining -= available
            }
            cursor = day.end
        }
        return nil
    }

    /// Get the display percentage based on mode
    /// - Parameters:
    ///   - usedPercentage: The percentage used (0-100)
    ///   - showRemaining: If true, return remaining percentage; if false, return used percentage
    /// - Returns: The percentage to display
    static func getDisplayPercentage(
        usedPercentage: Double,
        showRemaining: Bool
    ) -> Double {
        if showRemaining {
            return max(0, 100 - usedPercentage)
        } else {
            return usedPercentage
        }
    }
}
