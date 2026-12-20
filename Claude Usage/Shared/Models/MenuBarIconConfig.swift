//
//  MenuBarIconConfig.swift
//  Claude Usage
//
//  Created by Claude Code on 2025-12-27.
//

import Foundation

/// Types of metrics that can be displayed in the menu bar
enum MenuBarMetricType: String, Codable, CaseIterable, Identifiable {
    case session
    case week
    case api
    case fable
    case limiting

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .session:
            return "Session Usage"
        case .week:
            return "Week Usage"
        case .api:
            return "API Credits"
        case .fable:
            return "Fable Weekly Usage"
        case .limiting:
            return "metric.limiting_name".localized
        }
    }

    var prefixText: String {
        switch self {
        case .session:
            return "S:"
        case .week:
            return "W:"
        case .api:
            return "API:"
        case .fable:
            return "F:"
        case .limiting:
            return "L:"
        }
    }

    var description: String {
        switch self {
        case .session:
            return "5-hour rolling window usage"
        case .week:
            return "Weekly token usage (all models)"
        case .api:
            return "API Console billing credits"
        case .fable:
            return "Weekly Fable usage (plans with a Fable limit)"
        case .limiting:
            return "metric.limiting_description".localized
        }
    }

    var icon: String {
        switch self {
        case .session:
            return "clock.fill"
        case .week:
            return "calendar.badge.clock"
        case .api:
            return "dollarsign.circle.fill"
        case .fable:
            return "sparkles"
        case .limiting:
            return "speedometer"
        }
    }
}

/// Color mode for menu bar icons
enum MenuBarColorMode: String, Codable, CaseIterable {
    case multiColor = "multiColor"
    case monochrome = "monochrome"
    case singleColor = "singleColor"

    var displayName: String {
        switch self {
        case .multiColor:
            return "Multi-Color"
        case .monochrome:
            return "Greyscale"
        case .singleColor:
            return "Single Color"
        }
    }

    var description: String {
        switch self {
        case .multiColor:
            return "Green, orange, red based on usage level"
        case .monochrome:
            return "Adapts to menu bar appearance"
        case .singleColor:
            return "Custom color of your choice"
        }
    }

    var icon: String {
        switch self {
        case .multiColor:
            return "paintpalette.fill"
        case .monochrome:
            return "circle.lefthalf.filled"
        case .singleColor:
            return "paintbrush.fill"
        }
    }
}

/// Display mode for API usage
enum APIDisplayMode: String, Codable, CaseIterable {
    case remaining
    case used
    case both

    var displayName: String {
        switch self {
        case .remaining:
            return "Remaining Credits"
        case .used:
            return "Used Amount"
        case .both:
            return "Both (Used / Total)"
        }
    }

    var description: String {
        switch self {
        case .remaining:
            return "Show only remaining credits"
        case .used:
            return "Show only amount spent"
        case .both:
            return "Show both used and total"
        }
    }
}

/// Display mode for week usage
enum WeekDisplayMode: String, Codable, CaseIterable {
    case percentage
    case tokens

    var displayName: String {
        switch self {
        case .percentage:
            return "Percentage"
        case .tokens:
            return "Token Count"
        }
    }

    var description: String {
        switch self {
        case .percentage:
            return "Show as percentage (e.g., 60%)"
        case .tokens:
            return "Show token numbers (e.g., 600K/1M)"
        }
    }
}

/// Configuration for a single metric icon
struct MetricIconConfig: Codable, Equatable {
    var metricType: MenuBarMetricType
    var isEnabled: Bool
    var iconStyle: MenuBarIconStyle
    var order: Int

    /// Week-specific configuration
    var weekDisplayMode: WeekDisplayMode

    /// API-specific configuration
    var apiDisplayMode: APIDisplayMode

    /// Session-specific configuration
    var showNextSessionTime: Bool

    /// "Icon with Bar" style: draw the percentage inside the ring (#184). Optional so
    /// settings saved before it existed still decode; nil means off.
    var showValueInRing: Bool?

    init(
        metricType: MenuBarMetricType,
        isEnabled: Bool = false,
        iconStyle: MenuBarIconStyle = .battery,
        order: Int = 0,
        weekDisplayMode: WeekDisplayMode = .percentage,
        apiDisplayMode: APIDisplayMode = .remaining,
        showNextSessionTime: Bool = false
    ) {
        self.metricType = metricType
        self.isEnabled = isEnabled
        self.iconStyle = iconStyle
        self.order = order
        self.weekDisplayMode = weekDisplayMode
        self.apiDisplayMode = apiDisplayMode
        self.showNextSessionTime = showNextSessionTime
    }

    /// Default config for session (enabled by default)
    static var sessionDefault: MetricIconConfig {
        MetricIconConfig(
            metricType: .session,
            isEnabled: true,
            iconStyle: .battery,
            order: 0,
            showNextSessionTime: false
        )
    }

    /// Default config for week (disabled by default)
    static var weekDefault: MetricIconConfig {
        MetricIconConfig(
            metricType: .week,
            isEnabled: false,
            iconStyle: .battery,
            order: 1,
            weekDisplayMode: .percentage
        )
    }

    /// Default config for the Fable weekly limit (disabled by default, #318)
    static var fableDefault: MetricIconConfig {
        MetricIconConfig(
            metricType: .fable,
            isEnabled: false,
            iconStyle: .battery,
            order: 3
        )
    }

    /// Default config for API (disabled by default)
    static var apiDefault: MetricIconConfig {
        MetricIconConfig(
            metricType: .api,
            isEnabled: false,
            iconStyle: .battery,
            order: 2,
            apiDisplayMode: .remaining
        )
    }

    static var limitingDefault: MetricIconConfig {
        MetricIconConfig(
            metricType: .limiting,
            isEnabled: false,
            iconStyle: .battery,
            order: 4
        )
    }
}

/// Icon style for multi-profile display
enum MultiProfileIconStyle: String, Codable, CaseIterable {
    case concentric   // Concentric circles (session inner, week outer)
    case progressBar  // Horizontal progress bars stacked
    case compact      // Minimal dot indicators
    case percentage   // Percentage text (e.g. "30 · 4")

    var displayName: String {
        switch self {
        case .concentric:
            return "Concentric Circles"
        case .progressBar:
            return "Progress Bars"
        case .compact:
            return "Compact Dots"
        case .percentage:
            return "Percentage"
        }
    }

    /// Localization key for short segmented picker label
    var shortNameKey: String {
        switch self {
        case .concentric:
            return "multiprofile.style_circles"
        case .progressBar:
            return "multiprofile.style_bars"
        case .compact:
            return "multiprofile.style_dots"
        case .percentage:
            return "multiprofile.style_percent"
        }
    }

    var description: String {
        switch self {
        case .concentric:
            return "Session inside, week outside ring"
        case .progressBar:
            return "Horizontal bars stacked vertically"
        case .compact:
            return "Minimal colored dots"
        case .percentage:
            return "Session and week as colored numbers"
        }
    }

    var icon: String {
        switch self {
        case .concentric:
            return "circle.circle"
        case .progressBar:
            return "chart.bar.fill"
        case .compact:
            return "circle.fill"
        case .percentage:
            return "percent"
        }
    }
}

/// Configuration for multi-profile display mode
struct MultiProfileDisplayConfig: Codable, Equatable {
    var iconStyle: MultiProfileIconStyle
    var showSession: Bool     // If false, show weekly only, in the primary slot (#373)
    var showWeek: Bool        // If false, only show session
    var showProfileLabel: Bool // Show profile name below icon
    var useSystemColor: Bool  // If true, use system accent color instead of status colors
    var showTimeMarker: Bool  // If true, show time-elapsed tick mark on progress indicators
    var showPaceMarker: Bool  // If true, color time marker by projected usage pace (6-tier)
    var usePaceColoring: Bool // If true, color indicators based on projected usage pace
    var excludeWeekendsFromWeeklyPace: Bool // If true, weekly time progress only advances on weekdays
    var showRemainingPercentage: Bool // If true, show remaining capacity instead of used percentage
    var showActiveProfileIndicator: Bool // If true, show a green underline on the active profile's icon
    var workingTimeSchedule: WorkingTimeSchedule

    init(
        iconStyle: MultiProfileIconStyle = .concentric,
        showSession: Bool = true,
        showWeek: Bool = true,
        showProfileLabel: Bool = true,
        useSystemColor: Bool = false,
        showTimeMarker: Bool = true,
        showPaceMarker: Bool = true,
        usePaceColoring: Bool = true,
        excludeWeekendsFromWeeklyPace: Bool = false,
        showRemainingPercentage: Bool = false,
        showActiveProfileIndicator: Bool = false,
        workingTimeSchedule: WorkingTimeSchedule = .init()
    ) {
        self.iconStyle = iconStyle
        self.showSession = showSession
        self.showWeek = showWeek
        self.showProfileLabel = showProfileLabel
        self.useSystemColor = useSystemColor
        self.showTimeMarker = showTimeMarker
        self.showPaceMarker = showPaceMarker
        self.usePaceColoring = usePaceColoring
        self.excludeWeekendsFromWeeklyPace = excludeWeekendsFromWeeklyPace
        self.showRemainingPercentage = showRemainingPercentage
        self.showActiveProfileIndicator = showActiveProfileIndicator
        self.workingTimeSchedule = workingTimeSchedule
    }

    // MARK: - Codable (Custom decoder for backwards compatibility)

    enum CodingKeys: String, CodingKey {
        case iconStyle
        case showSession
        case showWeek
        case showProfileLabel
        case useSystemColor
        case showTimeMarker
        case showPaceMarker
        case usePaceColoring
        case excludeWeekendsFromWeeklyPace
        case showRemainingPercentage
        case showActiveProfileIndicator
        case workingTimeSchedule
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        iconStyle = try container.decode(MultiProfileIconStyle.self, forKey: .iconStyle)
        showSession = try container.decodeIfPresent(Bool.self, forKey: .showSession) ?? true
        showWeek = try container.decode(Bool.self, forKey: .showWeek)
        showProfileLabel = try container.decode(Bool.self, forKey: .showProfileLabel)
        // New properties - provide default values if missing (backwards compatibility)
        useSystemColor = try container.decodeIfPresent(Bool.self, forKey: .useSystemColor) ?? false
        showTimeMarker = try container.decodeIfPresent(Bool.self, forKey: .showTimeMarker) ?? true
        showPaceMarker = try container.decodeIfPresent(Bool.self, forKey: .showPaceMarker) ?? false
        usePaceColoring = try container.decodeIfPresent(Bool.self, forKey: .usePaceColoring) ?? false
        excludeWeekendsFromWeeklyPace = try container.decodeIfPresent(Bool.self, forKey: .excludeWeekendsFromWeeklyPace) ?? false
        showRemainingPercentage = try container.decodeIfPresent(Bool.self, forKey: .showRemainingPercentage) ?? false
        showActiveProfileIndicator = try container.decodeIfPresent(Bool.self, forKey: .showActiveProfileIndicator) ?? false
        workingTimeSchedule = try container.decodeIfPresent(WorkingTimeSchedule.self, forKey: .workingTimeSchedule) ?? .init()
    }

    static var `default`: MultiProfileDisplayConfig {
        MultiProfileDisplayConfig()
    }
}

/// Global menu bar icon configuration
struct MenuBarIconConfiguration: Codable, Equatable {
    var colorMode: MenuBarColorMode
    var singleColorHex: String
    var showIconNames: Bool
    var showRemainingPercentage: Bool
    var showTimeMarker: Bool
    var showPaceMarker: Bool
    var usePaceColoring: Bool
    var excludeWeekendsFromWeeklyPace: Bool
    var workingTimeSchedule: WorkingTimeSchedule
    var metrics: [MetricIconConfig]

    init(
        colorMode: MenuBarColorMode = .multiColor,
        singleColorHex: String = "#00BFFF",
        showIconNames: Bool = true,
        showRemainingPercentage: Bool = false,
        showTimeMarker: Bool = true,
        showPaceMarker: Bool = true,
        usePaceColoring: Bool = true,
        excludeWeekendsFromWeeklyPace: Bool = false,
        workingTimeSchedule: WorkingTimeSchedule = .init(),
        metrics: [MetricIconConfig] = [
            .sessionDefault,
            .weekDefault,
            .apiDefault,
            .fableDefault,
            .limitingDefault
        ]
    ) {
        self.colorMode = colorMode
        self.singleColorHex = singleColorHex
        self.showIconNames = showIconNames
        self.showRemainingPercentage = showRemainingPercentage
        self.showTimeMarker = showTimeMarker
        self.showPaceMarker = showPaceMarker
        self.usePaceColoring = usePaceColoring
        self.excludeWeekendsFromWeeklyPace = excludeWeekendsFromWeeklyPace
        self.workingTimeSchedule = workingTimeSchedule
        self.metrics = metrics
    }

    // MARK: - Codable (Custom decoder for backwards compatibility)

    enum CodingKeys: String, CodingKey {
        case monochromeMode  // Legacy key for backwards compatibility
        case colorMode
        case singleColorHex
        case showIconNames
        case showRemainingPercentage
        case showTimeMarker
        case showPaceMarker
        case usePaceColoring
        case excludeWeekendsFromWeeklyPace
        case workingTimeSchedule
        case metrics
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // Handle backwards compatibility: if old monochromeMode exists, convert it
        if let monochromeMode = try container.decodeIfPresent(Bool.self, forKey: .monochromeMode) {
            colorMode = monochromeMode ? .monochrome : .multiColor
        } else {
            colorMode = try container.decodeIfPresent(MenuBarColorMode.self, forKey: .colorMode) ?? .multiColor
        }

        singleColorHex = try container.decodeIfPresent(String.self, forKey: .singleColorHex) ?? "#00BFFF"
        showIconNames = try container.decode(Bool.self, forKey: .showIconNames)
        showRemainingPercentage = try container.decodeIfPresent(Bool.self, forKey: .showRemainingPercentage) ?? false
        showTimeMarker = try container.decodeIfPresent(Bool.self, forKey: .showTimeMarker) ?? true
        showPaceMarker = try container.decodeIfPresent(Bool.self, forKey: .showPaceMarker) ?? false
        usePaceColoring = try container.decodeIfPresent(Bool.self, forKey: .usePaceColoring) ?? false
        excludeWeekendsFromWeeklyPace = try container.decodeIfPresent(Bool.self, forKey: .excludeWeekendsFromWeeklyPace) ?? false
        workingTimeSchedule = try container.decodeIfPresent(WorkingTimeSchedule.self, forKey: .workingTimeSchedule) ?? .init()
        metrics = try container.decode([MetricIconConfig].self, forKey: .metrics)
        // Configurations saved before the Fable metric existed gain it, switched off.
        if !metrics.contains(where: { $0.metricType == .fable }) {
            metrics.append(.fableDefault)
        }
        if !metrics.contains(where: { $0.metricType == .limiting }) {
            metrics.append(.limitingDefault)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(colorMode, forKey: .colorMode)
        try container.encode(singleColorHex, forKey: .singleColorHex)
        try container.encode(showIconNames, forKey: .showIconNames)
        try container.encode(showRemainingPercentage, forKey: .showRemainingPercentage)
        try container.encode(showTimeMarker, forKey: .showTimeMarker)
        try container.encode(showPaceMarker, forKey: .showPaceMarker)
        try container.encode(usePaceColoring, forKey: .usePaceColoring)
        try container.encode(excludeWeekendsFromWeeklyPace, forKey: .excludeWeekendsFromWeeklyPace)
        try container.encode(workingTimeSchedule, forKey: .workingTimeSchedule)
        try container.encode(metrics, forKey: .metrics)
        // Note: We don't encode monochromeMode anymore - it's only for reading legacy data
    }

    /// Get enabled metrics sorted by order
    var enabledMetrics: [MetricIconConfig] {
        metrics
            .filter { $0.isEnabled }
            .sorted { $0.order < $1.order }
    }

    /// The configuration to display for the given usage. Plans without a 5-hour
    /// session limit (e.g. Ultra) hide the session icon, and if that leaves no
    /// icon the week icon shows instead. The saved configuration is unchanged,
    /// so the session icon comes back on its own when a session limit returns.
    func effective(for usage: ClaudeUsage) -> MenuBarIconConfiguration {
        guard !usage.hasSessionLimit,
              let sessionIndex = metrics.firstIndex(where: { $0.metricType == .session && $0.isEnabled }) else {
            return self
        }

        var adjusted = self
        adjusted.metrics[sessionIndex].isEnabled = false
        if adjusted.enabledMetrics.isEmpty,
           let weekIndex = adjusted.metrics.firstIndex(where: { $0.metricType == .week }) {
            adjusted.metrics[weekIndex].isEnabled = true
        }
        return adjusted
    }

    /// Get config for specific metric type
    func config(for metricType: MenuBarMetricType) -> MetricIconConfig? {
        metrics.first { $0.metricType == metricType }
    }

    /// Update config for specific metric
    mutating func updateConfig(_ config: MetricIconConfig) {
        if let index = metrics.firstIndex(where: { $0.metricType == config.metricType }) {
            metrics[index] = config
        }
    }

    /// Default configuration (session only, like current behavior)
    static var `default`: MenuBarIconConfiguration {
        MenuBarIconConfiguration()
    }
}
