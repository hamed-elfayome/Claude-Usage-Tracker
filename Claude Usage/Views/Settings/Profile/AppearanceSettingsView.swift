//
//  AppearanceSettingsView.swift
//  Claude Usage - Menu Bar Appearance Settings
//
//  Created by Claude Code on 2025-12-27.
//

import SwiftUI

/// Menu bar icon appearance and customization with multi-metric support
struct AppearanceSettingsView: View {
    /// Opens Manage Profiles at Multi-Provider Display, where the menu bar
    /// look is set while several providers share the menu bar.
    var onOpenMultiProviderSettings: () -> Void = {}
    @ObservedObject private var profileManager = ProfileManager.shared
    @State private var configuration: MenuBarIconConfiguration = .default
    @State private var saveDebounceTimer: Timer?

    private var isMultiProfileMode: Bool {
        profileManager.displayMode == .multi
    }

    /// The active profile's last fetched usage reports no 5-hour session limit
    /// (e.g. Ultra). `false` until usage has been fetched once.
    private var isSessionLimitAbsent: Bool {
        profileManager.settingsProfile?.claudeUsage?.hasSessionLimit == false
    }

    /// The edited profile's provider, Claude when none is picked yet.
    private var providerDescriptor: ProviderDescriptor {
        (profileManager.settingsProfile?.provider ?? .anthropic).descriptor
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                // Page Header
                SettingsPageHeader(
                    title: "appearance.title".localized,
                    subtitle: "appearance.subtitle".localized
                )

                // Multi-profile mode warning
                if isMultiProfileMode {
                    MultiProfileModeWarningCard(
                        onOpenMultiProviderSettings: onOpenMultiProviderSettings,
                        onDisableMultiProfile: {
                            profileManager.updateDisplayMode(.single)
                            NotificationCenter.default.post(name: .displayModeChanged, object: nil)
                        }
                    )
                }

                // Global Settings
                SettingsSectionCard(
                    title: "appearance.global_settings".localized,
                    subtitle: "appearance.global_subtitle".localized
                ) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.cardPadding) {
                        SettingToggle(
                            title: "appearance.monochrome_title".localized,
                            description: "appearance.monochrome_description".localized,
                            isOn: Binding(
                                get: { configuration.colorMode == .monochrome },
                                set: { newValue in
                                    configuration.colorMode = newValue ? .monochrome : .multiColor
                                    saveConfiguration()
                                }
                            )
                        )

                        SettingToggle(
                            title: "appearance.show_labels_title".localized,
                            description: "appearance.show_labels_description".localized,
                            isOn: Binding(
                                get: { configuration.showIconNames },
                                set: { newValue in
                                    configuration.showIconNames = newValue
                                    saveConfiguration()
                                }
                            )
                        )

                        SettingToggle(
                            title: "appearance.show_remaining_title".localized,
                            description: "appearance.show_remaining_description".localized,
                            isOn: Binding(
                                get: { configuration.showRemainingPercentage },
                                set: { newValue in
                                    configuration.showRemainingPercentage = newValue
                                    saveConfiguration()
                                }
                            )
                        )

                        SettingToggle(
                            title: "appearance.show_time_marker_title".localized,
                            description: "appearance.show_time_marker_description".localized,
                            isOn: Binding(
                                get: { configuration.showTimeMarker },
                                set: { newValue in
                                    configuration.showTimeMarker = newValue
                                    saveConfiguration()
                                }
                            )
                        )

                        SettingToggle(
                            title: "appearance.show_pace_marker_title".localized,
                            description: "appearance.show_pace_marker_description".localized,
                            isOn: Binding(
                                get: { configuration.showPaceMarker },
                                set: { newValue in
                                    configuration.showPaceMarker = newValue
                                    saveConfiguration()
                                }
                            )
                        )

                        SettingToggle(
                            title: "appearance.pace_coloring_title".localized,
                            description: "appearance.pace_coloring_description".localized,
                            isOn: Binding(
                                get: { configuration.usePaceColoring },
                                set: { newValue in
                                    configuration.usePaceColoring = newValue
                                    saveConfiguration()
                                }
                            )
                        )

                        SettingToggle(
                            title: "appearance.exclude_weekends_title".localized,
                            description: configuration.workingTimeSchedule.active == nil
                                ? "appearance.exclude_weekends_description".localized
                                : "appearance.exclude_weekends_superseded".localized,
                            isOn: Binding(
                                get: { configuration.excludeWeekendsFromWeeklyPace },
                                set: { newValue in
                                    configuration.excludeWeekendsFromWeeklyPace = newValue
                                    saveConfiguration()
                                }
                            )
                        )
                        .disabled(configuration.workingTimeSchedule.active != nil)
                        .opacity(configuration.workingTimeSchedule.active == nil ? 1 : 0.55)

                        Divider()

                        WorkingTimeScheduleEditor(
                            schedule: Binding(
                                get: { configuration.workingTimeSchedule },
                                set: { configuration.workingTimeSchedule = $0 }
                            ),
                            onChange: saveConfiguration
                        )
                    }
                }
                .disabled(isMultiProfileMode)
                .opacity(isMultiProfileMode ? 0.5 : 1.0)

                // Metrics Configuration
                SettingsSectionCard(
                    title: "appearance.menu_bar_metrics".localized,
                    subtitle: "appearance.metrics_subtitle".localized
                ) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                        // Info message when all metrics are disabled
                        if configuration.metrics.filter({ $0.isEnabled }).isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "info.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(.blue)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("appearance.all_metrics_off_title".localized)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.primary)

                                    Text("appearance.all_metrics_off_description".localized)
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(DesignTokens.Spacing.small)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.blue.opacity(0.1))
                            )
                        }

                        // Session Usage (providers without a 5-hour window have no card)
                        if providerDescriptor.capabilities.sessionWindow,
                           let sessionIndex = configuration.metrics.firstIndex(where: { $0.metricType == .session }) {
                            // Without a session limit the card reads as off and collapses,
                            // but the saved isEnabled is kept for when a session limit returns
                            MetricIconCard(
                                metricType: .session,
                                config: Binding(
                                    get: {
                                        var config = configuration.metrics[sessionIndex]
                                        if isSessionLimitAbsent {
                                            config.isEnabled = false
                                        }
                                        return config
                                    },
                                    set: { newValue in
                                        configuration.metrics[sessionIndex] = newValue
                                    }
                                ),
                                onConfigChanged: { saveConfiguration() }
                            )
                            .disabled(isSessionLimitAbsent)
                            .opacity(isSessionLimitAbsent ? 0.5 : 1.0)
                        }

                        // Week Usage, or the provider's own long window ("Monthly Usage")
                        if let weekIndex = configuration.metrics.firstIndex(where: { $0.metricType == .week }) {
                            MetricIconCard(
                                metricType: .week,
                                title: providerDescriptor.longWindow.metricTitle,
                                subtitle: providerDescriptor.longWindow.metricDescription,
                                config: Binding(
                                    get: { configuration.metrics[weekIndex] },
                                    set: { newValue in
                                        configuration.metrics[weekIndex] = newValue
                                    }
                                ),
                                onConfigChanged: { saveConfiguration() }
                            )
                        }

                        // Fable weekly limit (Claude profiles only, #318)
                        if let limitingIndex = configuration.metrics.firstIndex(where: { $0.metricType == .limiting }) {
                            MetricIconCard(
                                metricType: .limiting,
                                config: Binding(
                                    get: { configuration.metrics[limitingIndex] },
                                    set: { newValue in
                                        configuration.metrics[limitingIndex] = newValue
                                    }
                                ),
                                onConfigChanged: { saveConfiguration() }
                            )
                        }

                        if profileManager.settingsProfile?.provider == .anthropic,
                           let fableIndex = configuration.metrics.firstIndex(where: { $0.metricType == .fable }) {
                            MetricIconCard(
                                metricType: .fable,
                                config: Binding(
                                    get: { configuration.metrics[fableIndex] },
                                    set: { newValue in
                                        configuration.metrics[fableIndex] = newValue
                                    }
                                ),
                                onConfigChanged: { saveConfiguration() }
                            )
                        }

                        // API Credits (console-billing providers only)
                        if profileManager.settingsProfile?.provider.descriptor.capabilities.consoleBilling ?? true,
                           let apiIndex = configuration.metrics.firstIndex(where: { $0.metricType == .api }) {
                            MetricIconCard(
                                metricType: .api,
                                config: Binding(
                                    get: { configuration.metrics[apiIndex] },
                                    set: { newValue in
                                        configuration.metrics[apiIndex] = newValue
                                    }
                                ),
                                onConfigChanged: { saveConfiguration() }
                            )
                        }
                    }
                }
                .disabled(isMultiProfileMode)
                .opacity(isMultiProfileMode ? 0.5 : 1.0)

                Spacer()
            }
            .padding()
        }
        .onAppear {
            // Load configuration from active profile
            if let activeProfile = profileManager.settingsProfile {
                configuration = activeProfile.iconConfig
            }
        }
        .onChangeCompat(of: profileManager.settingsProfile?.id) { newProfileId in
            // Reload configuration when profile changes
            if let activeProfile = profileManager.settingsProfile {
                configuration = activeProfile.iconConfig
            }
        }
    }

    // MARK: - Helper Methods

    private func saveConfiguration() {
        // Allow all metrics to be disabled - will show default app logo
        // No minimum enforcement needed

        // Save to active profile
        guard let profileId = profileManager.settingsProfile?.id else {
            LoggingService.shared.logError("Cannot save appearance: no active profile")
            return
        }

        profileManager.updateIconConfig(configuration, for: profileId)

        // Notify that config changed (for MenuBarManager to update)
        NotificationCenter.default.post(name: .menuBarIconConfigChanged, object: nil)

        let enabledCount = configuration.metrics.filter { $0.isEnabled }.count
        LoggingService.shared.log("Saved icon configuration to profile (enabled: \(enabledCount))")
    }
}

// MARK: - Multi-Profile Mode Warning Card

struct MultiProfileModeWarningCard: View {
    let onOpenMultiProviderSettings: () -> Void
    let onDisableMultiProfile: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            HStack(alignment: .top, spacing: DesignTokens.Spacing.small) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 16))
                    .foregroundColor(.orange)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("appearance.multiprofile_locked_title".localized)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.primary)

                    Text("appearance.multiprovider_locked_where".localized)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()
            }

            HStack(spacing: 14) {
                // Main action: where the look is actually set in this mode
                Button(action: onOpenMultiProviderSettings) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.right.circle")
                            .font(.system(size: 10))
                        Text("appearance.open_multiprovider_settings".localized)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(Color.black.opacity(0.85)) // ≥4.5:1 on orange; white is ~2.5:1
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange))
                }
                .buttonStyle(.plain)

                // Leaving the mode is secondary: it changes what the menu bar shows
                Button(action: onDisableMultiProfile) {
                    Text("appearance.disable_multiprofile".localized)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .underline()
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 24)
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                .fill(Color.orange.opacity(0.1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                .stroke(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }
}

// MARK: - Previews

#Preview {
    AppearanceSettingsView()
        .frame(width: 520, height: 600)
}
