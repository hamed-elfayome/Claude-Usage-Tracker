import SwiftUI

struct WorkingTimeScheduleEditor: View {
    @Binding var schedule: WorkingTimeSchedule
    let onChange: () -> Void

    private var calendar: Calendar { .current }

    private var orderedWeekdays: [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            SettingToggle(
                title: "working_time.title".localized,
                description: "working_time.description".localized,
                isOn: Binding(
                    get: { schedule.isEnabled },
                    set: { enabled in
                        schedule.isEnabled = enabled
                        onChange()
                    }
                )
            )

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                Text("working_time.days".localized)
                    .font(DesignTokens.Typography.caption)
                    .foregroundColor(.secondary)

                HStack(spacing: DesignTokens.Spacing.extraSmall) {
                    ForEach(orderedWeekdays, id: \.self) { weekday in
                        let isSelected = schedule.workingDays.contains(weekday)
                        Button {
                            toggleWeekday(weekday)
                        } label: {
                            Text(calendar.veryShortStandaloneWeekdaySymbols[weekday - 1])
                                .font(.system(size: 10, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.04))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .strokeBorder(isSelected ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.1), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(isSelected ? .accentColor : .secondary)
                        .accessibilityLabel(Text(calendar.standaloneWeekdaySymbols[weekday - 1]))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }

                HStack {
                    Text("working_time.start".localized)
                        .font(DesignTokens.Typography.caption)
                    Spacer()
                    DatePicker(
                        "",
                        selection: minuteBinding(for: \WorkingTimeSchedule.startMinute),
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                }

                HStack {
                    Text("working_time.end".localized)
                        .font(DesignTokens.Typography.caption)
                    Spacer()
                    if schedule.endMinute == 1440 {
                        Text("working_time.end_of_day".localized)
                            .font(DesignTokens.Typography.caption)
                            .foregroundColor(.secondary)
                    } else {
                        DatePicker(
                            "",
                            selection: minuteBinding(for: \WorkingTimeSchedule.endMinute),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                    }
                }

                Toggle("working_time.end_of_day".localized, isOn: Binding(
                    get: { schedule.endMinute == 1440 },
                    set: { enabled in
                        var updated = schedule
                        if enabled {
                            updated.endMinute = 1440
                        } else {
                            updated.startMinute = min(updated.startMinute, 1438)
                            updated.endMinute = 1439
                        }
                        commit(updated)
                    }
                ))
                .toggleStyle(.checkbox)
                .font(DesignTokens.Typography.caption)
            }
            .disabled(!schedule.isEnabled)
            .opacity(schedule.isEnabled ? 1 : 0.55)
        }
    }

    private func toggleWeekday(_ weekday: Int) {
        var updated = schedule
        if updated.workingDays.contains(weekday) {
            guard updated.workingDays.count > 1 else { return }
            updated.workingDays.remove(weekday)
        } else {
            updated.workingDays.insert(weekday)
        }
        commit(updated)
    }

    private func minuteBinding(for keyPath: WritableKeyPath<WorkingTimeSchedule, Int>) -> Binding<Date> {
        Binding(
            get: { date(for: schedule[keyPath: keyPath]) },
            set: { newDate in
                let components = calendar.dateComponents([.hour, .minute], from: newDate)
                let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
                var updated = schedule
                if keyPath == \WorkingTimeSchedule.startMinute {
                    updated.startMinute = min(max(0, minute), max(0, updated.endMinute - 1))
                } else {
                    updated.endMinute = min(1439, max(updated.startMinute + 1, minute))
                }
                commit(updated)
            }
        )
    }

    private func date(for minute: Int) -> Date {
        let clampedMinute = min(max(minute, 0), 1439)
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = 2001
        components.month = 1
        components.day = 1
        components.hour = clampedMinute / 60
        components.minute = clampedMinute % 60
        return calendar.date(from: components) ?? Date(timeIntervalSinceReferenceDate: 0)
    }

    private func commit(_ updated: WorkingTimeSchedule) {
        guard updated.isValid else { return }
        schedule = updated
        onChange()
    }
}
