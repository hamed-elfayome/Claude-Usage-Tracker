import Foundation

struct WorkingTimeSchedule: Codable, Equatable {
    var isEnabled: Bool
    var workingDays: Set<Int>
    var startMinute: Int
    var endMinute: Int

    init(
        isEnabled: Bool = false,
        workingDays: Set<Int> = [2, 3, 4, 5, 6],
        startMinute: Int = 480,
        endMinute: Int = 990
    ) {
        self.isEnabled = isEnabled
        self.workingDays = workingDays
        self.startMinute = startMinute
        self.endMinute = endMinute
    }

    var isValid: Bool {
        !workingDays.isEmpty
            && workingDays.allSatisfy { (1...7).contains($0) }
            && startMinute >= 0
            && startMinute < endMinute
            && endMinute <= 1440
    }

    var active: WorkingTimeSchedule? {
        isEnabled && isValid ? self : nil
    }

    func workingSeconds(
        from start: Date,
        to end: Date,
        calendar: Calendar = .current
    ) -> TimeInterval {
        guard isValid, end > start else { return 0 }

        var total: TimeInterval = 0
        var cursor = start
        while cursor < end,
              let day = calendar.dateInterval(of: .day, for: cursor),
              day.end > cursor {
            if workingDays.contains(calendar.component(.weekday, from: day.start)),
               let interval = workingInterval(for: day, calendar: calendar) {
                let overlapStart = max(start, interval.start)
                let overlapEnd = min(end, interval.end)
                if overlapEnd > overlapStart {
                    total += overlapEnd.timeIntervalSince(overlapStart)
                }
            }
            cursor = day.end
        }
        return total
    }

    func dateByAdvancingWorkingSeconds(
        _ seconds: TimeInterval,
        from start: Date,
        notAfter limit: Date,
        calendar: Calendar = .current
    ) -> Date? {
        guard isValid, seconds.isFinite, seconds >= 0, limit >= start else { return nil }
        if seconds == 0 { return start }

        var remaining = seconds
        var cursor = start
        while cursor < limit,
              let day = calendar.dateInterval(of: .day, for: cursor),
              day.end > cursor {
            if workingDays.contains(calendar.component(.weekday, from: day.start)),
               let interval = workingInterval(for: day, calendar: calendar) {
                let segmentStart = max(cursor, interval.start)
                if segmentStart < interval.end {
                    let available = interval.end.timeIntervalSince(segmentStart)
                    if remaining <= available {
                        let result = segmentStart.addingTimeInterval(remaining)
                        return result <= limit ? result : nil
                    }
                    remaining -= available
                }
            }
            cursor = day.end
        }
        return nil
    }

    private func workingInterval(
        for day: DateInterval,
        calendar: Calendar
    ) -> DateInterval? {
        guard let start = localTime(on: day, minute: startMinute, calendar: calendar),
              let end = localTime(on: day, minute: endMinute, calendar: calendar),
              end > start else {
            return nil
        }
        return DateInterval(start: start, end: end)
    }

    private func localTime(
        on day: DateInterval,
        minute: Int,
        calendar: Calendar
    ) -> Date? {
        guard minute < 1440 else { return day.end }
        return calendar.date(
            bySettingHour: minute / 60,
            minute: minute % 60,
            second: 0,
            of: day.start
        )
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled, workingDays, startMinute, endMinute
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false,
            workingDays: try container.decodeIfPresent(Set<Int>.self, forKey: .workingDays) ?? [2, 3, 4, 5, 6],
            startMinute: try container.decodeIfPresent(Int.self, forKey: .startMinute) ?? 480,
            endMinute: try container.decodeIfPresent(Int.self, forKey: .endMinute) ?? 990
        )
    }
}
