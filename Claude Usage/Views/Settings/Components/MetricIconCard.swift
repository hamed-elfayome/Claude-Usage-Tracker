//
//  MetricIconCard.swift
//  Claude Usage
//
//  Created by Claude Code on 2025-12-27.
//

import SwiftUI

/// Card component for configuring a metric's icon appearance
struct MetricIconCard: View {
    let metricType: MenuBarMetricType
    /// Overrides the metric's own name, e.g. "Monthly Usage" for the long
    /// window of a provider whose quota resets monthly.
    var title: String? = nil
    var subtitle: String? = nil
    @Binding var config: MetricIconConfig
    let onConfigChanged: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            // Header with enable toggle
            HStack {
                Image(systemName: metricType.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(SettingsColors.primary)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title ?? metricType.displayName)
                        .font(Typography.sectionHeader)

                    Text(subtitle ?? metricType.description)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { config.isEnabled },
                    set: { newValue in
                        config.isEnabled = newValue
                        onConfigChanged()
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }

            if config.isEnabled {
                // Icon style selector (only for Session and Week, not API)
                if metricType != .api {
                    Divider()
                        .padding(.vertical, Spacing.xs)

                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("ui.icon_style".localized)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)

                        IconStylePicker(selectedStyle: Binding(
                            get: { config.iconStyle },
                            set: { newValue in
                                config.iconStyle = newValue
                                onConfigChanged()
                            }
                        ))
                    }
                }

                // Metric-specific options
                if metricType == .session && (config.iconStyle == .battery || config.iconStyle == .progressBar) {
                    Divider()
                        .padding(.vertical, Spacing.xs)

                    SessionDisplayOptions(config: $config, onConfigChanged: onConfigChanged)
                } else if metricType == .week && config.iconStyle == .percentageOnly {
                    Divider()
                        .padding(.vertical, Spacing.xs)

                    WeekDisplayOptions(config: $config, onConfigChanged: onConfigChanged)
                } else if config.iconStyle == .icon && metricType != .api {
                    Divider()
                        .padding(.vertical, Spacing.xs)

                    RingDisplayOptions(config: $config, onConfigChanged: onConfigChanged)
                } else if metricType == .api {
                    Divider()
                        .padding(.vertical, Spacing.xs)

                    APIDisplayOptions(config: $config, onConfigChanged: onConfigChanged)
                }
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: Spacing.radiusMedium)
                .fill(DesignTokens.Colors.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Spacing.radiusMedium)
                .strokeBorder(
                    config.isEnabled ? SettingsColors.success.opacity(0.3) : DesignTokens.Colors.cardBorder,
                    lineWidth: 1
                )
        )
    }
}

// MARK: - Session Display Options

private struct SessionDisplayOptions: View {
    @Binding var config: MetricIconConfig
    let onConfigChanged: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Toggle(isOn: Binding(
                get: { config.showNextSessionTime },
                set: { newValue in
                    config.showNextSessionTime = newValue
                    onConfigChanged()
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("metric.show_countdown".localized)
                        .font(.system(size: 11, weight: .medium))
                    Text("metric.countdown_description".localized)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
            }
            .toggleStyle(.switch)
        }
    }
}

// MARK: - Ring Display Options (#184)

private struct RingDisplayOptions: View {
    @Binding var config: MetricIconConfig
    let onConfigChanged: () -> Void

    var body: some View {
        Toggle(isOn: Binding(
            get: { config.showValueInRing == true },
            set: { newValue in
                config.showValueInRing = newValue
                onConfigChanged()
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text("metric.ring_value".localized)
                    .font(.system(size: 11, weight: .medium))
                Text("metric.ring_value_description".localized)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
        }
        .toggleStyle(.switch)
    }
}

// MARK: - Week Display Options

private struct WeekDisplayOptions: View {
    @Binding var config: MetricIconConfig
    let onConfigChanged: () -> Void

    /// Token display mode requires a provider that reports token counts —
    /// percentage-only providers (e.g. Codex) would render "0/0".
    private var availableModes: [WeekDisplayMode] {
        let supportsTokens = ProfileManager.shared.settingsProfile?
            .provider.descriptor.capabilities.tokenCounts ?? true
        return WeekDisplayMode.allCases.filter { supportsTokens || $0 != .tokens }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("ui.display_mode".localized)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)

            Picker("", selection: Binding(
                get: { config.weekDisplayMode },
                set: { newValue in
                    config.weekDisplayMode = newValue
                    onConfigChanged()
                }
            )) {
                ForEach(availableModes, id: \.self) { mode in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.displayName)
                        Text(mode.description)
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                    .tag(mode)
                }
            }
            .pickerStyle(.radioGroup)
        }
        .onAppear {
            // A stored .tokens mode can predate the provider filter (e.g. a
            // Codex profile created with settings copied from an Anthropic
            // profile). An out-of-options Picker selection renders nothing
            // selected — migrate it to .percentage.
            if !availableModes.contains(config.weekDisplayMode) {
                config.weekDisplayMode = .percentage
                onConfigChanged()
            }
        }
    }
}

// MARK: - API Display Options

private struct APIDisplayOptions: View {
    @Binding var config: MetricIconConfig
    let onConfigChanged: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("ui.display_mode".localized)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)

            Picker("", selection: Binding(
                get: { config.apiDisplayMode },
                set: { newValue in
                    config.apiDisplayMode = newValue
                    onConfigChanged()
                }
            )) {
                ForEach(APIDisplayMode.allCases, id: \.self) { mode in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.displayName)
                        Text(mode.description)
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                    .tag(mode)
                }
            }
            .pickerStyle(.radioGroup)
        }
    }
}

// MARK: - Previews

#Preview("Session Card - Enabled") {
    MetricIconCard(
        metricType: .session,
        config: .constant(.sessionDefault),
        onConfigChanged: {}
    )
    .frame(width: 500)
    .padding()
}

#Preview("Week Card - Enabled") {
    MetricIconCard(
        metricType: .week,
        config: .constant(MetricIconConfig(
            metricType: .week,
            isEnabled: true,
            iconStyle: .battery,
            order: 1,
            weekDisplayMode: .percentage
        )),
        onConfigChanged: {}
    )
    .frame(width: 500)
    .padding()
}

#Preview("API Card - Disabled") {
    MetricIconCard(
        metricType: .api,
        config: .constant(.apiDefault),
        onConfigChanged: {}
    )
    .frame(width: 500)
    .padding()
}
