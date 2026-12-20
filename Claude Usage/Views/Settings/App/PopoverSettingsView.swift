//
//  PopoverSettingsView.swift
//  Claude Usage
//
//  Popover display settings (app-wide, applies to both single and multi-profile)
//

import SwiftUI

struct PopoverSettingsView: View {
    @State private var timeDisplay: PopoverTimeDisplay = SharedDataStore.shared.loadPopoverTimeDisplay()
    @State private var timeFormat: TimeFormatPreference = SharedDataStore.shared.loadTimeFormatPreference()
    @State private var showSonnet = SharedDataStore.shared.isPopoverModelRowShown(.sonnet)
    @State private var showDesign = SharedDataStore.shared.isPopoverModelRowShown(.design)
    @State private var showFable = SharedDataStore.shared.isPopoverModelRowShown(.fable)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                SettingsPageHeader(
                    title: "popover.title".localized,
                    subtitle: "popover.subtitle".localized
                )

                SettingsSectionCard(title: "popover.time_display".localized, subtitle: "popover.time_display_desc".localized) {
                    Picker("", selection: $timeDisplay) {
                        Text("popover.time_display_reset".localized).tag(PopoverTimeDisplay.resetTime)
                        Text("popover.time_display_remaining".localized).tag(PopoverTimeDisplay.remainingTime)
                        Text("popover.time_display_both".localized).tag(PopoverTimeDisplay.both)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                SettingsSectionCard(title: "popover.time_format".localized, subtitle: "popover.time_format_desc".localized) {
                    Picker("", selection: $timeFormat) {
                        Text("popover.time_format_system".localized).tag(TimeFormatPreference.system)
                        Text("popover.time_format_12h".localized).tag(TimeFormatPreference.twelveHour)
                        Text("popover.time_format_24h".localized).tag(TimeFormatPreference.twentyFourHour)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                // #247: hide model-specific rows the user doesn't use
                SettingsSectionCard(title: "popover.model_rows".localized, subtitle: "popover.model_rows_desc".localized) {
                    SettingToggle(title: "menubar.sonnet_usage".localized, isOn: $showSonnet)
                    SettingToggle(title: "menubar.design_usage".localized, isOn: $showDesign)
                    SettingToggle(title: "menubar.fable_usage".localized, isOn: $showFable)
                }
            }
            .padding()
        }
        .onChangeCompat(of: timeDisplay) { newValue in
            SharedDataStore.shared.savePopoverTimeDisplay(newValue)
        }
        .onChangeCompat(of: timeFormat) { newValue in
            SharedDataStore.shared.saveTimeFormatPreference(newValue)
        }
        .onChangeCompat(of: showSonnet) { SharedDataStore.shared.setPopoverModelRow(.sonnet, shown: $0) }
        .onChangeCompat(of: showDesign) { SharedDataStore.shared.setPopoverModelRow(.design, shown: $0) }
        .onChangeCompat(of: showFable) { SharedDataStore.shared.setPopoverModelRow(.fable, shown: $0) }
    }
}
