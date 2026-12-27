//
//  MenuBarIconRenderer.swift
//  Claude Usage
//
//  Created by Claude Code on 2025-12-27.
//

import Cocoa

/// Handles rendering of individual metric icons for the menu bar
final class MenuBarIconRenderer {

    /// One stateless renderer for the app's lifetime. Deallocating an instance aborts
    /// inside the Swift runtime's main-actor deinit back-deploy shim (seen in the test
    /// host), so the app never lets one go, including at quit.
    static let shared = MenuBarIconRenderer()

    // MARK: - Public Methods

    /// Creates an image for a specific metric
    func createImage(
        for metricType: MenuBarMetricType,
        config: MetricIconConfig,
        globalConfig: MenuBarIconConfiguration,
        usage: ClaudeUsage,
        actualUsage: ClaudeUsage?,
        apiUsage: APIUsage?,
        isDarkMode: Bool,
        colorMode: MenuBarColorMode,
        singleColorHex: String,
        showIconName: Bool,
        showNextSessionTime: Bool,
        monthlySpendTargetCents: Double? = nil
    ) -> NSImage? {
        // On plans whose only limit is the organization's monthly spend limit,
        // the week slot shows month-to-date spend against that limit instead.
        let monthlySpendPercentage = metricType == .week
            ? usage.reportedMonthlySpendPercentage(targetCents: monthlySpendTargetCents)
            : nil
        let limitingAssessment: QuotaAssessment? = metricType == .limiting
            ? LimitingQuotaEvaluator.select(
                usage: actualUsage,
                workingTimeSchedule: globalConfig.workingTimeSchedule,
                excludeWeekends: globalConfig.excludeWeekendsFromWeeklyPace
            )
            : nil
        guard metricType != .limiting || limitingAssessment != nil else { return nil }

        // Get the metric value and percentage
        guard let metricData = getMetricData(
            metricType: metricType,
            config: config,
            usage: usage,
            apiUsage: apiUsage,
            showRemaining: globalConfig.showRemainingPercentage,
            usePaceColoring: globalConfig.usePaceColoring,
            excludeWeekends: globalConfig.excludeWeekendsFromWeeklyPace,
            workingTimeSchedule: globalConfig.workingTimeSchedule,
            limitingAssessment: limitingAssessment,
            monthlySpendPercentage: monthlySpendPercentage
        ) else { return nil }

        // Calculate time marker fraction for session/week metrics
        let timeMarkerFraction: CGFloat? = globalConfig.showTimeMarker
            ? calculateTimeMarkerFraction(
                metricType: metricType,
                usage: usage,
                showRemaining: globalConfig.showRemainingPercentage,
                excludeWeekends: globalConfig.excludeWeekendsFromWeeklyPace,
                workingTimeSchedule: globalConfig.workingTimeSchedule,
                limitingAssessment: limitingAssessment,
                isMonthlySpend: monthlySpendPercentage != nil
            )
            : nil

        // Compute pace status from RAW values (not display-adjusted)
        let paceStatus: PaceStatus? = {
            guard globalConfig.showPaceMarker, metricType != .api else { return nil }
            // Get raw elapsed fraction (always non-inverted)
            guard let rawElapsed = calculateTimeMarkerFraction(
                metricType: metricType, usage: usage, showRemaining: false,
                excludeWeekends: globalConfig.excludeWeekendsFromWeeklyPace,
                workingTimeSchedule: globalConfig.workingTimeSchedule,
                limitingAssessment: limitingAssessment,
                isMonthlySpend: monthlySpendPercentage != nil
            ) else { return nil }
            // Get raw used percentage
            let rawUsed: Double = limitingAssessment?.candidate.usedPercentage ?? {
                switch metricType {
                case .session: return usage.sessionPercentage
                case .fable: return usage.fableWeeklyPercentage
                default: return monthlySpendPercentage ?? usage.weeklyPercentage
                }
            }()
            return PaceStatus.calculate(
                usedPercentage: rawUsed,
                elapsedFraction: Double(rawElapsed)
            )
        }()
        let showPaceMarker = globalConfig.showPaceMarker

        // API is ALWAYS text-based (no icon styles)
        if metricType == .api {
            return createAPITextStyle(
                metricData: metricData,
                isDarkMode: isDarkMode,
                colorMode: colorMode,
                singleColorHex: singleColorHex,
                showIconName: showIconName
            )
        }

        // Render based on icon style for Session and Week
        switch config.iconStyle {
        case .battery:
            return createBatteryStyle(
                metricType: metricType,
                metricData: metricData,
                isDarkMode: isDarkMode,
                colorMode: colorMode,
                singleColorHex: singleColorHex,
                showIconName: showIconName,
                showNextSessionTime: showNextSessionTime,
                usage: usage,
                timeMarkerFraction: timeMarkerFraction,
                paceStatus: paceStatus,
                showPaceMarker: showPaceMarker
            )
        case .progressBar:
            return createProgressBarStyle(
                metricType: metricType,
                metricData: metricData,
                isDarkMode: isDarkMode,
                colorMode: colorMode,
                singleColorHex: singleColorHex,
                showIconName: showIconName,
                showNextSessionTime: showNextSessionTime,
                usage: usage,
                timeMarkerFraction: timeMarkerFraction,
                paceStatus: paceStatus,
                showPaceMarker: showPaceMarker
            )
        case .percentageOnly:
            return createPercentageOnlyStyle(
                metricType: metricType,
                metricData: metricData,
                isDarkMode: isDarkMode,
                colorMode: colorMode,
                singleColorHex: singleColorHex,
                showIconName: showIconName,
                paceStatus: paceStatus,
                showPaceMarker: showPaceMarker
            )
        case .icon:
            return createIconWithBarStyle(
                metricType: metricType,
                metricData: metricData,
                isDarkMode: isDarkMode,
                colorMode: colorMode,
                singleColorHex: singleColorHex,
                showIconName: showIconName,
                showValueInRing: config.showValueInRing == true,
                timeMarkerFraction: timeMarkerFraction,
                paceStatus: paceStatus,
                showPaceMarker: showPaceMarker
            )
        case .compact:
            return createCompactStyle(
                metricType: metricType,
                metricData: metricData,
                isDarkMode: isDarkMode,
                colorMode: colorMode,
                singleColorHex: singleColorHex,
                showIconName: showIconName,
                paceStatus: paceStatus,
                showPaceMarker: showPaceMarker
            )
        }
    }

    // MARK: - Metric Data Extraction

    private struct MetricData {
        let percentage: Double
        let displayText: String
        let statusLevel: UsageStatusLevel
        let sessionResetTime: Date?  // Only populated for session metric
        let quotaKind: LimitingQuotaCandidate.Kind?
        /// The week slot is showing monthly spend against the spend limit (#372).
        var isMonthlySpend = false

        var graphicalPercentage: Double {
            quotaKind == nil ? percentage : min(max(percentage, 0), 100)
        }
    }

    private func getMetricData(
        metricType: MenuBarMetricType,
        config: MetricIconConfig,
        usage: ClaudeUsage,
        apiUsage: APIUsage?,
        showRemaining: Bool,
        usePaceColoring: Bool = true,
        excludeWeekends: Bool = false,
        workingTimeSchedule: WorkingTimeSchedule? = nil,
        limitingAssessment: QuotaAssessment? = nil,
        monthlySpendPercentage: Double? = nil
    ) -> MetricData? {
        if metricType == .week, let usedPercentage = monthlySpendPercentage {
            let displayPercentage = UsageStatusCalculator.getDisplayPercentage(
                usedPercentage: usedPercentage,
                showRemaining: showRemaining
            )
            let monthWindow = ClaudeUsage.currentMonthWindow()
            let monthElapsed: Double? = usePaceColoring
                ? UsageStatusCalculator.elapsedFraction(
                    resetTime: monthWindow?.resetTime,
                    duration: monthWindow?.duration ?? 0,
                    showRemaining: false
                )
                : nil
            return MetricData(
                percentage: displayPercentage,
                displayText: "\(Int(displayPercentage))%",
                statusLevel: UsageStatusCalculator.calculateStatus(
                    usedPercentage: usedPercentage,
                    showRemaining: showRemaining,
                    elapsedFraction: monthElapsed
                ),
                sessionResetTime: nil,
                quotaKind: nil,
                isMonthlySpend: true
            )
        }

        switch metricType {
        case .session:
            let usedPercentage = usage.effectiveSessionPercentage
            let displayPercentage = UsageStatusCalculator.getDisplayPercentage(
                usedPercentage: usedPercentage,
                showRemaining: showRemaining
            )
            let sessionElapsed: Double? = usePaceColoring
                ? UsageStatusCalculator.elapsedFraction(
                    resetTime: usage.knownSessionResetTime,
                    duration: Constants.sessionWindow,
                    showRemaining: false,
                    workingTimeSchedule: workingTimeSchedule
                )
                : nil
            let statusLevel = UsageStatusCalculator.calculateStatus(
                usedPercentage: usedPercentage,
                showRemaining: showRemaining,
                elapsedFraction: sessionElapsed
            )

            return MetricData(
                percentage: displayPercentage,
                displayText: "\(Int(displayPercentage))%",
                statusLevel: statusLevel,
                sessionResetTime: usage.knownSessionResetTime,
                quotaKind: nil
            )

        case .week:
            let usedPercentage = usage.weeklyPercentage
            let displayPercentage = UsageStatusCalculator.getDisplayPercentage(
                usedPercentage: usedPercentage,
                showRemaining: showRemaining
            )
            let weekElapsed: Double? = usePaceColoring
                ? UsageStatusCalculator.elapsedFraction(
                    resetTime: usage.knownWeeklyResetTime,
                    duration: usage.weeklyPeriodDuration,
                    showRemaining: false,
                    excludingWeekends: excludeWeekends,
                    workingTimeSchedule: workingTimeSchedule
                )
                : nil
            let statusLevel = UsageStatusCalculator.calculateStatus(
                usedPercentage: usedPercentage,
                showRemaining: showRemaining,
                elapsedFraction: weekElapsed
            )

            let displayText: String
            if config.weekDisplayMode == .percentage {
                displayText = "\(Int(displayPercentage))%"
            } else if usage.weeklyLimit > 0 {
                // Token display mode - smart formatting
                displayText = formatTokenCount(usage.weeklyTokensUsed, usage.weeklyLimit)
            } else {
                // Percentage-only providers (e.g. Codex) report no token limit —
                // falling through to formatTokenCount would render "0/0".
                displayText = "\(Int(displayPercentage))%"
            }

            return MetricData(
                percentage: displayPercentage,
                displayText: displayText,
                statusLevel: statusLevel,
                sessionResetTime: nil,
                quotaKind: nil
            )

        case .fable:
            let usedPercentage = usage.fableWeeklyPercentage
            let displayPercentage = UsageStatusCalculator.getDisplayPercentage(
                usedPercentage: usedPercentage,
                showRemaining: showRemaining
            )
            let fableElapsed: Double? = usePaceColoring
                ? UsageStatusCalculator.elapsedFraction(
                    resetTime: usage.fableWeeklyResetTime ?? usage.knownWeeklyResetTime,
                    duration: Constants.weeklyWindow,
                    showRemaining: false,
                    excludingWeekends: excludeWeekends,
                    workingTimeSchedule: workingTimeSchedule
                )
                : nil
            return MetricData(
                percentage: displayPercentage,
                displayText: "\(Int(displayPercentage))%",
                statusLevel: UsageStatusCalculator.calculateStatus(
                    usedPercentage: usedPercentage,
                    showRemaining: showRemaining,
                    elapsedFraction: fableElapsed
                ),
                sessionResetTime: nil,
                quotaKind: nil
            )

        case .limiting:
            guard let assessment = limitingAssessment else { return nil }
            let candidate = assessment.candidate
            let displayPercentage = UsageStatusCalculator.getDisplayPercentage(
                usedPercentage: candidate.usedPercentage,
                showRemaining: showRemaining
            )
            return MetricData(
                percentage: displayPercentage,
                displayText: "\(Int(displayPercentage))%",
                statusLevel: UsageStatusCalculator.calculateStatus(
                    usedPercentage: candidate.usedPercentage,
                    showRemaining: showRemaining,
                    elapsedFraction: usePaceColoring ? assessment.timeline?.elapsedFraction : nil
                ),
                sessionResetTime: nil,
                quotaKind: candidate.kind
            )

        case .api:
            guard let apiUsage = apiUsage else {
                return MetricData(
                    percentage: showRemaining ? 100 : 0,  // 100% remaining or 0% used when no data
                    displayText: "N/A",
                    statusLevel: .safe,
                    sessionResetTime: nil,
                    quotaKind: nil
                )
            }

            let usedPercentage = apiUsage.usagePercentage
            let displayPercentage = UsageStatusCalculator.getDisplayPercentage(
                usedPercentage: usedPercentage,
                showRemaining: showRemaining
            )
            let statusLevel = UsageStatusCalculator.calculateStatus(
                usedPercentage: usedPercentage,
                showRemaining: showRemaining
            )

            let displayText: String
            switch config.apiDisplayMode {
            case .remaining:
                displayText = apiUsage.formattedRemaining
            case .used:
                displayText = apiUsage.formattedUsed
            case .both:
                displayText = "\(apiUsage.formattedUsed)/\(apiUsage.formattedTotal)"
            }

            return MetricData(
                percentage: displayPercentage,
                displayText: displayText,
                statusLevel: statusLevel,
                sessionResetTime: nil,
                quotaKind: nil
            )
        }
    }

    private func resolvedPrefixText(
        for metricType: MenuBarMetricType,
        quotaKind: LimitingQuotaCandidate.Kind?
    ) -> String {
        guard metricType == .limiting, let quotaKind else { return metricType.prefixText }
        switch quotaKind {
        case .session: return "5H:"
        case .allModels: return "7D:"
        case .opus: return "O:"
        case .sonnet: return "S:"
        case .design: return "D:"
        case .fable: return "F:"
        }
    }

    private func resolvedShortLabel(
        for metricType: MenuBarMetricType,
        quotaKind: LimitingQuotaCandidate.Kind?
    ) -> String {
        guard metricType == .limiting, let quotaKind else {
            return metricType == .session ? "S" : "W"
        }
        switch quotaKind {
        case .session: return "5H"
        case .allModels: return "7D"
        case .opus: return "O"
        case .sonnet: return "S"
        case .design: return "D"
        case .fable: return "F"
        }
    }

    private func resolvedBatteryLabel(
        for metricType: MenuBarMetricType,
        quotaKind: LimitingQuotaCandidate.Kind?
    ) -> String {
        guard metricType == .limiting, let quotaKind else {
            switch metricType {
            case .session: return "Session"
            case .fable: return "Fable"
            case .week, .api: return "Week"
            case .limiting: return "L"
            }
        }
        switch quotaKind {
        case .session: return "Session"
        case .allModels: return "Week"
        case .opus: return "Opus"
        case .sonnet: return "Sonnet"
        case .design: return "Design"
        case .fable: return "Fable"
        }
    }

    // MARK: - Icon Style Renderers

    private func createBatteryStyle(
        metricType: MenuBarMetricType,
        metricData: MetricData,
        isDarkMode: Bool,
        colorMode: MenuBarColorMode,
        singleColorHex: String,
        showIconName: Bool,
        showNextSessionTime: Bool,
        usage: ClaudeUsage,
        timeMarkerFraction: CGFloat? = nil,
        paceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false
    ) -> NSImage {
        let percentage = CGFloat(metricData.graphicalPercentage) / 100.0

        // Battery style: NO prefix before the bar, label goes below
        let batteryWidth: CGFloat = 42  // Match original exactly
        let totalWidth = batteryWidth
        let totalHeight: CGFloat = 28  // Taller to fit bar on top, text below
        let barHeight: CGFloat = 10  // Match original

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        // Use isDarkMode to determine correct foreground color for menu bar
        let foregroundColor = menuBarForegroundColor(isDarkMode: isDarkMode)
        let outlineColor: NSColor = foregroundColor
        let textColor: NSColor = foregroundColor
        let fillColor: NSColor = getColorForMode(colorMode, statusLevel: metricData.statusLevel, singleColorHex: singleColorHex, isDarkMode: isDarkMode)

        let xOffset: CGFloat = 0

        // Battery bar at TOP (like original)
        let barY = totalHeight - barHeight - 4
        let barWidth = batteryWidth - 2
        let padding: CGFloat = 2.0

        // Outer container
        let containerPath = NSBezierPath(
            roundedRect: NSRect(x: xOffset + 1, y: barY, width: barWidth, height: barHeight),
            xRadius: 2.5,
            yRadius: 2.5
        )
        outlineColor.withAlphaComponent(0.5).setStroke()
        containerPath.lineWidth = 1.2
        containerPath.stroke()

        // Fill level
        let fillWidth = (barWidth - padding * 2) * percentage
        if fillWidth > 1 {
            let fillPath = NSBezierPath(
                roundedRect: NSRect(
                    x: xOffset + 1 + padding,
                    y: barY + padding,
                    width: fillWidth,
                    height: barHeight - padding * 2
                ),
                xRadius: 1.5,
                yRadius: 1.5
            )
            fillColor.setFill()
            fillPath.fill()
        }

        // Time-elapsed tick mark on the battery bar
        if let fraction = timeMarkerFraction {
            let tickX = round(xOffset + 1 + padding + (barWidth - padding * 2) * fraction)
            let tickPath = NSBezierPath()
            tickPath.move(to: NSPoint(x: tickX, y: barY))
            tickPath.line(to: NSPoint(x: tickX, y: barY + barHeight))
            drawPaceMarkerTick(tickPath, paceStatus: paceStatus, showPaceMarker: showPaceMarker, isDarkMode: isDarkMode)
        }

        // Label BELOW the battery (replaces percentage text)
        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .medium),
            .foregroundColor: textColor.withAlphaComponent(0.85)
        ]

        // Show metric label if enabled, otherwise show percentage
        let text: NSString
        if showNextSessionTime && metricType == .session, let resetTime = metricData.sessionResetTime {
            if showIconName {
                // Show "S (→2H)" when labels enabled
                text = "S (\(resetTime.timeRemainingHoursString()))" as NSString
            } else {
                // Percentage and time together, e.g. "45% →2H" (#195); before, the
                // time replaced the percentage.
                let hours = resetTime.timeRemainingHoursString().replacingOccurrences(of: "→", with: "")
                text = "\(Int(metricData.percentage))% \(hours)" as NSString
            }
        } else if showIconName {
            let word = metricData.isMonthlySpend ? "Month" : resolvedBatteryLabel(for: metricType, quotaKind: metricData.quotaKind)
            text = word as NSString
        } else {
            // No label mode - show percentage instead
            text = "\(Int(metricData.percentage))%" as NSString
        }

        // Long labels ("100% <1H") step down so they stay inside the battery.
        var labelAttributes = textAttributes
        for size: CGFloat in [8, 7] where text.size(withAttributes: labelAttributes).width > batteryWidth - 2 {
            labelAttributes[.font] = NSFont.systemFont(ofSize: size, weight: .medium)
        }
        let textSize = text.size(withAttributes: labelAttributes)
        let textX = xOffset + (batteryWidth - textSize.width) / 2
        let textY: CGFloat = 2
        text.draw(at: NSPoint(x: textX, y: textY), withAttributes: labelAttributes)

        return image
    }

    private func createProgressBarStyle(
        metricType: MenuBarMetricType,
        metricData: MetricData,
        isDarkMode: Bool,
        colorMode: MenuBarColorMode,
        singleColorHex: String,
        showIconName: Bool,
        showNextSessionTime: Bool,
        usage: ClaudeUsage,
        timeMarkerFraction: CGFloat? = nil,
        paceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false
    ) -> NSImage {
        // For progress bar: show "S" or "W" before the bar (not full prefix)
        let label = metricData.isMonthlySpend ? "M" : resolvedShortLabel(for: metricType, quotaKind: metricData.quotaKind)
        let labelWidth: CGFloat = showIconName ? (metricType == .limiting ? 16 : 10) : 0
        let barWidth: CGFloat = 40
        let spacing: CGFloat = showIconName ? 2 : 0
        let totalWidth = labelWidth + spacing + barWidth + 2
        let height: CGFloat = 18

        let image = NSImage(size: NSSize(width: totalWidth, height: height))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        // Use isDarkMode to determine correct foreground color for menu bar
        let foregroundColor = menuBarForegroundColor(isDarkMode: isDarkMode)
        let textColor: NSColor = foregroundColor
        let fillColor: NSColor = getColorForMode(colorMode, statusLevel: metricData.statusLevel, singleColorHex: singleColorHex, isDarkMode: isDarkMode)
        let backgroundColor: NSColor = foregroundColor.withAlphaComponent(0.2)

        var xOffset: CGFloat = 1

        // Draw label before bar (just "S" or "W")
        if showIconName {
            let labelAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: textColor.withAlphaComponent(0.9)
            ]
            let labelSize = (label as NSString).size(withAttributes: labelAttributes)
            (label as NSString).draw(
                at: NSPoint(x: xOffset, y: (height - labelSize.height) / 2),
                withAttributes: labelAttributes
            )
            xOffset += labelWidth + spacing
        }

        // Progress bar
        let barHeight: CGFloat = 9  // Slightly taller
        let barY = (height - barHeight) / 2

        // Background
        let bgPath = NSBezierPath(
            roundedRect: NSRect(x: xOffset, y: barY, width: barWidth, height: barHeight),
            xRadius: 4,
            yRadius: 4
        )
        backgroundColor.setFill()
        bgPath.fill()

        // Fill
        let fillWidth = barWidth * CGFloat(metricData.graphicalPercentage / 100.0)
        if fillWidth > 1 {
            let fillPath = NSBezierPath(
                roundedRect: NSRect(x: xOffset, y: barY, width: fillWidth, height: barHeight),
                xRadius: 4,
                yRadius: 4
            )
            fillColor.setFill()
            fillPath.fill()

            // Time-elapsed tick mark on the progress bar
            if let fraction = timeMarkerFraction {
                let tickX = round(xOffset + barWidth * fraction)
                let tickPath = NSBezierPath()
                tickPath.move(to: NSPoint(x: tickX, y: barY))
                tickPath.line(to: NSPoint(x: tickX, y: barY + barHeight))
                drawPaceMarkerTick(tickPath, paceStatus: paceStatus, showPaceMarker: showPaceMarker, isDarkMode: isDarkMode)
            }

            // Draw session reset time inside the fill area if enabled and this is a session metric
            if showNextSessionTime && metricType == .session, let resetTime = metricData.sessionResetTime {
                let timeString = resetTime.timeRemainingHoursString() as NSString
                let timeFont = NSFont.systemFont(ofSize: 5.5, weight: .medium)
                let timeAttributes: [NSAttributedString.Key: Any] = [
                    .font: timeFont,
                    .foregroundColor: NSColor.white
                ]

                let timeSize = timeString.size(withAttributes: timeAttributes)
                // Only draw if there's enough space in the fill area
                if fillWidth > timeSize.width + 2 {
                    // Right-align the text in the fill area
                    let timeX = xOffset + fillWidth - timeSize.width - 4
                    let timeY = barY + (barHeight - timeSize.height) / 2
                    timeString.draw(at: NSPoint(x: timeX, y: timeY), withAttributes: timeAttributes)
                }
            }
        }

        return image
    }

    private func createPercentageOnlyStyle(
        metricType: MenuBarMetricType,
        metricData: MetricData,
        isDarkMode: Bool,
        colorMode: MenuBarColorMode,
        singleColorHex: String,
        showIconName: Bool,
        paceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false
    ) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)  // Larger font
        let fillColor: NSColor = getColorForMode(colorMode, statusLevel: metricData.statusLevel, singleColorHex: singleColorHex, isDarkMode: isDarkMode)

        var fullText = ""

        if showIconName {
            let prefix = metricData.isMonthlySpend ? "M:" : resolvedPrefixText(for: metricType, quotaKind: metricData.quotaKind)
            fullText = "\(prefix) \(metricData.displayText)"
        } else {
            fullText = metricData.displayText
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: fillColor
        ]

        let textSize = fullText.size(withAttributes: attributes)
        let hasPaceDot = showPaceMarker && paceStatus != nil
        let paceDotExtra: CGFloat = hasPaceDot ? 8 : 0  // dot(4) + gaps(2+2)
        let image = NSImage(size: NSSize(width: textSize.width + 2 + paceDotExtra, height: 18))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        let textY = (18 - textSize.height) / 2
        fullText.draw(at: NSPoint(x: 2, y: textY), withAttributes: attributes)

        // Pace dot after text
        if showPaceMarker, let pace = paceStatus {
            let dotSize: CGFloat = 4.0
            let dotX = 2 + textSize.width + 2
            let dotY = (18 - dotSize) / 2
            let dotPath = NSBezierPath(ovalIn: NSRect(x: dotX, y: dotY, width: dotSize, height: dotSize))
            pace.color.setFill()
            dotPath.fill()
        }

        return image
    }

    private func createIconWithBarStyle(
        metricType: MenuBarMetricType,
        metricData: MetricData,
        isDarkMode: Bool,
        colorMode: MenuBarColorMode,
        singleColorHex: String,
        showIconName: Bool,
        showValueInRing: Bool = false,
        timeMarkerFraction: CGFloat? = nil,
        paceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false
    ) -> NSImage {
        // For circle: make it bigger to fit S/W (or the number) in center
        let circleSize: CGFloat = showIconName || showValueInRing ? 22 : 18  // Bigger when showing label
        let size: CGFloat = showIconName || showValueInRing ? 22 : 18
        let totalWidth = circleSize + 1

        let image = NSImage(size: NSSize(width: totalWidth, height: size))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        // Use isDarkMode to determine correct foreground color for menu bar
        let foregroundColor = menuBarForegroundColor(isDarkMode: isDarkMode)
        let textColor: NSColor = foregroundColor
        let fillColor: NSColor = getColorForMode(colorMode, statusLevel: metricData.statusLevel, singleColorHex: singleColorHex, isDarkMode: isDarkMode)

        let xOffset: CGFloat = 1

        // Progress arc
        let percentage = metricData.graphicalPercentage / 100.0
        let centerX = xOffset + circleSize / 2
        let center = NSPoint(x: centerX, y: size / 2)
        let radius = (circleSize - 4.0) / 2
        let startAngle: CGFloat = 90
        let endAngle = startAngle - (360 * CGFloat(percentage))

        // Background ring
        let bgArcPath = NSBezierPath()
        bgArcPath.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: 0,
            endAngle: 360,
            clockwise: false
        )
        textColor.withAlphaComponent(0.15).setStroke()
        bgArcPath.lineWidth = 3.0
        bgArcPath.lineCapStyle = .round
        bgArcPath.stroke()

        // Progress ring (clockwise from 12 o'clock)
        if percentage > 0 {
            let arcPath = NSBezierPath()
            arcPath.appendArc(
                withCenter: center,
                radius: radius,
                startAngle: startAngle,
                endAngle: endAngle,
                clockwise: true
            )
            fillColor.setStroke()
            arcPath.lineWidth = 3.0
            arcPath.lineCapStyle = .round
            arcPath.stroke()
        }

        // Time-elapsed tick mark on the ring (clockwise from 12 o'clock)
        if let fraction = timeMarkerFraction {
            let tickAngle = (90 - 360 * fraction) * .pi / 180
            let innerR = radius - 2.0
            let outerR = radius + 2.0
            let tickPath = NSBezierPath()
            tickPath.move(to: NSPoint(
                x: center.x + innerR * cos(tickAngle),
                y: center.y + innerR * sin(tickAngle)
            ))
            tickPath.line(to: NSPoint(
                x: center.x + outerR * cos(tickAngle),
                y: center.y + outerR * sin(tickAngle)
            ))
            drawPaceMarkerTick(tickPath, paceStatus: paceStatus, showPaceMarker: showPaceMarker, isDarkMode: isDarkMode)
        }

        // Draw the number (#184), or S/W, in the CENTER of the circle
        if showValueInRing {
            let value = "\(Int(metricData.percentage))" as NSString  // truncated, like every other label
            let valueAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: value.length > 2 ? 7 : 8.5, weight: .bold),
                .foregroundColor: textColor
            ]
            let valueSize = value.size(withAttributes: valueAttributes)
            value.draw(at: NSPoint(x: center.x - valueSize.width / 2, y: center.y - valueSize.height / 2),
                       withAttributes: valueAttributes)
        } else if showIconName {
            let labelAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9, weight: .bold),
                .foregroundColor: textColor
            ]
            let label = (metricData.isMonthlySpend ? "M" : resolvedShortLabel(for: metricType, quotaKind: metricData.quotaKind)) as NSString
            let labelSize = label.size(withAttributes: labelAttributes)
            let labelX = center.x - labelSize.width / 2
            let labelY = center.y - labelSize.height / 2
            label.draw(at: NSPoint(x: labelX, y: labelY), withAttributes: labelAttributes)
        }

        return image
    }

    private func createCompactStyle(
        metricType: MenuBarMetricType,
        metricData: MetricData,
        isDarkMode: Bool,
        colorMode: MenuBarColorMode,
        singleColorHex: String,
        showIconName: Bool,
        paceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false
    ) -> NSImage {
        let prefixWidth: CGFloat = showIconName ? 16 : 0
        let dotSize: CGFloat = 8
        let spacing: CGFloat = showIconName ? 1 : 0
        let hasPaceDot = showPaceMarker && paceStatus != nil
        let paceDotExtra: CGFloat = hasPaceDot ? 6 : 0  // gap(2) + dot(4)
        let totalWidth = prefixWidth + spacing + dotSize + paceDotExtra + 1
        let height: CGFloat = 18

        let image = NSImage(size: NSSize(width: totalWidth, height: height))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        // Use isDarkMode to determine correct foreground color for menu bar
        let foregroundColor = menuBarForegroundColor(isDarkMode: isDarkMode)
        let textColor: NSColor = foregroundColor
        let fillColor: NSColor = getColorForMode(colorMode, statusLevel: metricData.statusLevel, singleColorHex: singleColorHex, isDarkMode: isDarkMode)

        var xOffset: CGFloat = 1

        // Draw prefix if enabled
        if showIconName {
            let prefixAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9, weight: .medium),
                .foregroundColor: textColor.withAlphaComponent(0.85)
            ]
            let prefixText = (metricData.isMonthlySpend ? "M:" : resolvedPrefixText(for: metricType, quotaKind: metricData.quotaKind)) as NSString
            let prefixSize = prefixText.size(withAttributes: prefixAttributes)
            prefixText.draw(
                at: NSPoint(x: xOffset, y: (height - prefixSize.height) / 2),
                withAttributes: prefixAttributes
            )
            xOffset += prefixWidth + spacing
        }

        // Draw dot
        let dotY = (height - dotSize) / 2
        let dotRect = NSRect(x: xOffset, y: dotY, width: dotSize, height: dotSize)
        let dotPath = NSBezierPath(ovalIn: dotRect)
        fillColor.setFill()
        dotPath.fill()

        // Pace dot next to main dot
        if showPaceMarker, let pace = paceStatus {
            let paceDotSize: CGFloat = 4.0
            let paceDotX = xOffset + dotSize + 2
            let paceDotY = (height - paceDotSize) / 2
            let paceDotPath = NSBezierPath(ovalIn: NSRect(x: paceDotX, y: paceDotY, width: paceDotSize, height: paceDotSize))
            pace.color.setFill()
            paceDotPath.fill()
        }

        return image
    }

    // MARK: - API Text Style (Always Text-Based)

    private func createAPITextStyle(
        metricData: MetricData,
        isDarkMode: Bool,
        colorMode: MenuBarColorMode,
        singleColorHex: String,
        showIconName: Bool
    ) -> NSImage {
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)

        // Use isDarkMode to determine correct foreground color for menu bar
        let textColor: NSColor = menuBarForegroundColor(isDarkMode: isDarkMode)

        var fullText = ""

        if showIconName {
            fullText = "API: \(metricData.displayText)"
        } else {
            fullText = metricData.displayText
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]

        let textSize = fullText.size(withAttributes: attributes)
        let image = NSImage(size: NSSize(width: textSize.width + 4, height: 18))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        let textY = (18 - textSize.height) / 2
        fullText.draw(at: NSPoint(x: 2, y: textY), withAttributes: attributes)

        return image
    }

    // MARK: - Multi-Profile Concentric Icon

    /// Creates a compact concentric circle icon for multi-profile display mode
    /// - Parameters:
    ///   - sessionPercentage: Session usage percentage (0-100)
    ///   - weekPercentage: Week usage percentage (0-100)
    ///   - sessionStatus: Status level for session (for coloring)
    ///   - weekStatus: Status level for week (for coloring)
    ///   - profileGlyph: The profile's icon, drawn in the centre
    ///   - monochromeMode: If true, use foreground color for all elements
    ///   - isDarkMode: Whether the menu bar is in dark mode
    ///   - useSystemColor: If true, use system accent color instead of status colors
    /// - Returns: NSImage with concentric circles showing both metrics
    func createConcentricIcon(
        sessionPercentage: Double,
        weekPercentage: Double,
        sessionStatus: UsageStatusLevel,
        weekStatus: UsageStatusLevel,
        profileGlyph: ProfileGlyph,
        monochromeMode: Bool,
        isDarkMode: Bool,
        useSystemColor: Bool = false,
        sessionTimeMarker: CGFloat? = nil,
        weekTimeMarker: CGFloat? = nil,
        sessionPaceStatus: PaceStatus? = nil,
        weekPaceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false,
        showWeek: Bool = true
    ) -> NSImage {
        let size: CGFloat = 24
        let image = NSImage(size: NSSize(width: size, height: size))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        let center = NSPoint(x: size / 2, y: size / 2)

        // Use isDarkMode to determine correct foreground color for menu bar
        let foregroundColor = menuBarForegroundColor(isDarkMode: isDarkMode)
        let textColor: NSColor = foregroundColor
        let sessionColor: NSColor = getColor(for: sessionStatus, monochromeMode: monochromeMode, useSystemColor: useSystemColor, isDarkMode: isDarkMode)
        let weekColor: NSColor = getColor(for: weekStatus, monochromeMode: monochromeMode, useSystemColor: useSystemColor, isDarkMode: isDarkMode)
        let backgroundColor: NSColor = foregroundColor.withAlphaComponent(0.15)

        // Outer ring (Session) - larger radius, thicker stroke - Session is primary/more important
        let outerRadius: CGFloat = (size - 4) / 2  // 10pt radius
        let outerStrokeWidth: CGFloat = 3.0

        // Background ring for outer
        let outerBgPath = NSBezierPath()
        outerBgPath.appendArc(
            withCenter: center,
            radius: outerRadius,
            startAngle: 0,
            endAngle: 360,
            clockwise: false
        )
        backgroundColor.setStroke()
        outerBgPath.lineWidth = outerStrokeWidth
        outerBgPath.stroke()

        // Session progress ring (outer - primary metric, clockwise from 12 o'clock)
        if sessionPercentage > 0 {
            let sessionEndAngle = 90 - (360 * CGFloat(sessionPercentage / 100.0))
            let outerProgressPath = NSBezierPath()
            outerProgressPath.appendArc(
                withCenter: center,
                radius: outerRadius,
                startAngle: 90,
                endAngle: sessionEndAngle,
                clockwise: true
            )
            sessionColor.setStroke()
            outerProgressPath.lineWidth = outerStrokeWidth
            outerProgressPath.lineCapStyle = .round
            outerProgressPath.stroke()
        }

        // Session time marker on outer ring
        if let fraction = sessionTimeMarker {
            let tickAngle = (90 - 360 * fraction) * .pi / 180
            let innerR = outerRadius - 2.0
            let outerR = outerRadius + 2.0
            let tickPath = NSBezierPath()
            tickPath.move(to: NSPoint(x: center.x + innerR * cos(tickAngle), y: center.y + innerR * sin(tickAngle)))
            tickPath.line(to: NSPoint(x: center.x + outerR * cos(tickAngle), y: center.y + outerR * sin(tickAngle)))
            drawPaceMarkerTick(tickPath, paceStatus: sessionPaceStatus, showPaceMarker: showPaceMarker, isDarkMode: isDarkMode)
        }

        // Inner ring (Week) - smaller radius, thinner stroke - Week is secondary
        let innerRadius: CGFloat = outerRadius - 4.5  // 5.5pt radius
        let innerStrokeWidth: CGFloat = 2.0

        // Background ring for inner
        let innerBgPath = NSBezierPath()
        innerBgPath.appendArc(
            withCenter: center,
            radius: innerRadius,
            startAngle: 0,
            endAngle: 360,
            clockwise: false
        )
        backgroundColor.setStroke()
        innerBgPath.lineWidth = innerStrokeWidth
        if showWeek { innerBgPath.stroke() }

        // Week progress ring (inner - secondary metric, clockwise from 12 o'clock)
        if showWeek && weekPercentage > 0 {
            let weekEndAngle = 90 - (360 * CGFloat(weekPercentage / 100.0))
            let innerProgressPath = NSBezierPath()
            innerProgressPath.appendArc(
                withCenter: center,
                radius: innerRadius,
                startAngle: 90,
                endAngle: weekEndAngle,
                clockwise: true
            )
            weekColor.setStroke()
            innerProgressPath.lineWidth = innerStrokeWidth
            innerProgressPath.lineCapStyle = .round
            innerProgressPath.stroke()
        }

        // Week time marker on inner ring
        if showWeek, let fraction = weekTimeMarker {
            let tickAngle = (90 - 360 * fraction) * .pi / 180
            let innerR = innerRadius - 2.0
            let outerR = innerRadius + 2.0
            let tickPath = NSBezierPath()
            tickPath.move(to: NSPoint(x: center.x + innerR * cos(tickAngle), y: center.y + innerR * sin(tickAngle)))
            tickPath.line(to: NSPoint(x: center.x + outerR * cos(tickAngle), y: center.y + outerR * sin(tickAngle)))
            drawPaceMarkerTick(tickPath, paceStatus: weekPaceStatus, showPaceMarker: showPaceMarker, isDarkMode: isDarkMode)
        }

        // Profile glyph in center: inside the week ring when it is drawn
        // (clear radius ~4.5pt), else inside the session ring (~8.5pt).
        let glyphSide: CGFloat = showWeek ? 7 : 11
        drawProfileGlyph(
            profileGlyph,
            in: NSRect(x: center.x - glyphSide / 2, y: center.y - glyphSide / 2, width: glyphSide, height: glyphSide),
            color: textColor
        )

        return image
    }

    /// Creates a concentric icon with profile label below for multi-profile mode
    /// - Returns: NSImage with concentric circles and profile name label
    func createConcentricIconWithLabel(
        sessionPercentage: Double,
        weekPercentage: Double,
        sessionStatus: UsageStatusLevel,
        weekStatus: UsageStatusLevel,
        profileName: String,
        monochromeMode: Bool,
        isDarkMode: Bool,
        useSystemColor: Bool = false,
        sessionTimeMarker: CGFloat? = nil,
        weekTimeMarker: CGFloat? = nil,
        sessionPaceStatus: PaceStatus? = nil,
        weekPaceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false,
        showWeek: Bool = true
    ) -> NSImage {
        let circleSize: CGFloat = 20
        let labelHeight: CGFloat = 10
        let spacing: CGFloat = 1
        let totalHeight = circleSize + spacing + labelHeight
        let labelWidth: CGFloat = max(circleSize, 3 * 6 + 4)  // all 3 label characters, whatever the name
        let totalWidth = max(circleSize, labelWidth)

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        let circleCenter = NSPoint(x: totalWidth / 2, y: totalHeight - circleSize / 2)

        // Use isDarkMode to determine correct foreground color for menu bar
        let foregroundColor = menuBarForegroundColor(isDarkMode: isDarkMode)
        let textColor: NSColor = foregroundColor
        let sessionColor: NSColor = getColor(for: sessionStatus, monochromeMode: monochromeMode, useSystemColor: useSystemColor, isDarkMode: isDarkMode)
        let weekColor: NSColor = getColor(for: weekStatus, monochromeMode: monochromeMode, useSystemColor: useSystemColor, isDarkMode: isDarkMode)
        let backgroundColor: NSColor = foregroundColor.withAlphaComponent(0.15)

        // Outer ring (Session) - Session is primary/more important
        let outerRadius: CGFloat = (circleSize - 4) / 2
        let outerStrokeWidth: CGFloat = 2.5

        // Background ring for outer
        let outerBgPath = NSBezierPath()
        outerBgPath.appendArc(
            withCenter: circleCenter,
            radius: outerRadius,
            startAngle: 0,
            endAngle: 360,
            clockwise: false
        )
        backgroundColor.setStroke()
        outerBgPath.lineWidth = outerStrokeWidth
        outerBgPath.stroke()

        // Session progress ring (outer - primary metric, clockwise from 12 o'clock)
        if sessionPercentage > 0 {
            let sessionEndAngle = 90 - (360 * CGFloat(sessionPercentage / 100.0))
            let outerProgressPath = NSBezierPath()
            outerProgressPath.appendArc(
                withCenter: circleCenter,
                radius: outerRadius,
                startAngle: 90,
                endAngle: sessionEndAngle,
                clockwise: true
            )
            sessionColor.setStroke()
            outerProgressPath.lineWidth = outerStrokeWidth
            outerProgressPath.lineCapStyle = .round
            outerProgressPath.stroke()
        }

        // Session time marker on outer ring
        if let fraction = sessionTimeMarker {
            let tickAngle = (90 - 360 * fraction) * .pi / 180
            let innerR = outerRadius - 2.0
            let outerR = outerRadius + 2.0
            let tickPath = NSBezierPath()
            tickPath.move(to: NSPoint(x: circleCenter.x + innerR * cos(tickAngle), y: circleCenter.y + innerR * sin(tickAngle)))
            tickPath.line(to: NSPoint(x: circleCenter.x + outerR * cos(tickAngle), y: circleCenter.y + outerR * sin(tickAngle)))
            drawPaceMarkerTick(tickPath, paceStatus: sessionPaceStatus, showPaceMarker: showPaceMarker, isDarkMode: isDarkMode)
        }

        // Inner ring (Week) - Week is secondary
        let innerRadius: CGFloat = outerRadius - 3.5
        let innerStrokeWidth: CGFloat = 1.5

        // Background ring for inner
        let innerBgPath = NSBezierPath()
        innerBgPath.appendArc(
            withCenter: circleCenter,
            radius: innerRadius,
            startAngle: 0,
            endAngle: 360,
            clockwise: false
        )
        backgroundColor.setStroke()
        innerBgPath.lineWidth = innerStrokeWidth
        if showWeek { innerBgPath.stroke() }

        // Week progress ring (inner - secondary metric, clockwise from 12 o'clock)
        if showWeek && weekPercentage > 0 {
            let weekEndAngle = 90 - (360 * CGFloat(weekPercentage / 100.0))
            let innerProgressPath = NSBezierPath()
            innerProgressPath.appendArc(
                withCenter: circleCenter,
                radius: innerRadius,
                startAngle: 90,
                endAngle: weekEndAngle,
                clockwise: true
            )
            weekColor.setStroke()
            innerProgressPath.lineWidth = innerStrokeWidth
            innerProgressPath.lineCapStyle = .round
            innerProgressPath.stroke()
        }

        // Week time marker on inner ring
        if showWeek, let fraction = weekTimeMarker {
            let tickAngle = (90 - 360 * fraction) * .pi / 180
            let innerR = innerRadius - 2.0
            let outerR = innerRadius + 2.0
            let tickPath = NSBezierPath()
            tickPath.move(to: NSPoint(x: circleCenter.x + innerR * cos(tickAngle), y: circleCenter.y + innerR * sin(tickAngle)))
            tickPath.line(to: NSPoint(x: circleCenter.x + outerR * cos(tickAngle), y: circleCenter.y + outerR * sin(tickAngle)))
            drawPaceMarkerTick(tickPath, paceStatus: weekPaceStatus, showPaceMarker: showPaceMarker, isDarkMode: isDarkMode)
        }

        // Profile label below the circle (first 3 characters)
        let label = String(profileName.prefix(3))
        let labelAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8, weight: .medium),
            .foregroundColor: textColor.withAlphaComponent(0.85)
        ]
        let labelString = label as NSString
        let labelSize = labelString.size(withAttributes: labelAttributes)
        let labelX = (totalWidth - labelSize.width) / 2
        let labelY: CGFloat = 0
        labelString.draw(at: NSPoint(x: labelX, y: labelY), withAttributes: labelAttributes)

        return image
    }

    // MARK: - Multi-Profile Progress Bar Style

    /// Creates a progress bar style icon for multi-profile mode
    func createMultiProfileProgressBar(
        sessionPercentage: Double,
        weekPercentage: Double?,
        sessionStatus: UsageStatusLevel,
        weekStatus: UsageStatusLevel,
        profileName: String?,
        monochromeMode: Bool,
        isDarkMode: Bool,
        useSystemColor: Bool = false,
        sessionTimeMarker: CGFloat? = nil,
        weekTimeMarker: CGFloat? = nil,
        sessionPaceStatus: PaceStatus? = nil,
        weekPaceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false
    ) -> NSImage {
        let barWidth: CGFloat = 24
        let barHeight: CGFloat = 4
        let spacing: CGFloat = 2
        let labelHeight: CGFloat = profileName != nil ? 10 : 0
        let hasWeek = weekPercentage != nil

        let totalHeight = barHeight + (hasWeek ? spacing + barHeight : 0) + (profileName != nil ? spacing + labelHeight : 0)
        let totalWidth = barWidth

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        // Use isDarkMode to determine correct foreground color for menu bar
        let foregroundColor = menuBarForegroundColor(isDarkMode: isDarkMode)
        let sessionColor: NSColor = getColor(for: sessionStatus, monochromeMode: monochromeMode, useSystemColor: useSystemColor, isDarkMode: isDarkMode)
        let weekColor: NSColor = getColor(for: weekStatus, monochromeMode: monochromeMode, useSystemColor: useSystemColor, isDarkMode: isDarkMode)
        let backgroundColor: NSColor = foregroundColor.withAlphaComponent(0.2)

        var currentY = totalHeight

        // Session bar (top)
        currentY -= barHeight
        let sessionBgRect = NSRect(x: 0, y: currentY, width: barWidth, height: barHeight)
        backgroundColor.setFill()
        NSBezierPath(roundedRect: sessionBgRect, xRadius: 2, yRadius: 2).fill()

        let sessionFillWidth = barWidth * CGFloat(sessionPercentage / 100.0)
        let sessionFillRect = NSRect(x: 0, y: currentY, width: sessionFillWidth, height: barHeight)
        sessionColor.setFill()
        NSBezierPath(roundedRect: sessionFillRect, xRadius: 2, yRadius: 2).fill()

        // Session time marker tick
        if let fraction = sessionTimeMarker {
            let tickX = round(barWidth * fraction)
            let tickPath = NSBezierPath()
            tickPath.move(to: NSPoint(x: tickX, y: currentY))
            tickPath.line(to: NSPoint(x: tickX, y: currentY + barHeight))
            drawPaceMarkerTick(tickPath, paceStatus: sessionPaceStatus, showPaceMarker: showPaceMarker, isDarkMode: isDarkMode)
        }

        // Week bar (if shown)
        if let weekPct = weekPercentage {
            currentY -= (spacing + barHeight)
            let weekBgRect = NSRect(x: 0, y: currentY, width: barWidth, height: barHeight)
            backgroundColor.setFill()
            NSBezierPath(roundedRect: weekBgRect, xRadius: 2, yRadius: 2).fill()

            let weekFillWidth = barWidth * CGFloat(weekPct / 100.0)
            let weekFillRect = NSRect(x: 0, y: currentY, width: weekFillWidth, height: barHeight)
            weekColor.setFill()
            NSBezierPath(roundedRect: weekFillRect, xRadius: 2, yRadius: 2).fill()

            // Week time marker tick
            if let fraction = weekTimeMarker {
                let tickX = round(barWidth * fraction)
                let tickPath = NSBezierPath()
                tickPath.move(to: NSPoint(x: tickX, y: currentY))
                tickPath.line(to: NSPoint(x: tickX, y: currentY + barHeight))
                drawPaceMarkerTick(tickPath, paceStatus: weekPaceStatus, showPaceMarker: showPaceMarker, isDarkMode: isDarkMode)
            }
        }

        // Profile label (if shown)
        if let name = profileName {
            let label = String(name.prefix(3))
            let labelAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 8, weight: .medium),
                .foregroundColor: foregroundColor.withAlphaComponent(0.85)
            ]
            let labelString = label as NSString
            let labelSize = labelString.size(withAttributes: labelAttributes)
            let labelX = (totalWidth - labelSize.width) / 2
            labelString.draw(at: NSPoint(x: labelX, y: 0), withAttributes: labelAttributes)
        }

        return image
    }

    // MARK: - Multi-Profile Compact Dot Style

    /// Creates a minimal dot indicator for multi-profile mode
    func createCompactDot(
        percentage: Double,
        status: UsageStatusLevel,
        profileGlyph: ProfileGlyph?,
        monochromeMode: Bool,
        isDarkMode: Bool,
        useSystemColor: Bool = false,
        paceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false
    ) -> NSImage {
        let dotSize: CGFloat = 10
        let labelHeight: CGFloat = profileGlyph != nil ? 10 : 0
        let spacing: CGFloat = profileGlyph != nil ? 1 : 0
        let hasPaceDot = showPaceMarker && paceStatus != nil
        let paceDotExtra: CGFloat = hasPaceDot ? 6 : 0  // gap(2) + dot(4)

        let totalHeight = dotSize + spacing + labelHeight
        let totalWidth = max(dotSize + paceDotExtra, 16)

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        // Use isDarkMode to determine correct foreground color for menu bar
        let foregroundColor = menuBarForegroundColor(isDarkMode: isDarkMode)
        let dotColor: NSColor = getColor(for: status, monochromeMode: monochromeMode, useSystemColor: useSystemColor, isDarkMode: isDarkMode)

        // Draw main status dot
        let mainDotX = (totalWidth - dotSize - paceDotExtra) / 2
        let dotRect = NSRect(
            x: mainDotX,
            y: totalHeight - dotSize,
            width: dotSize,
            height: dotSize
        )
        dotColor.setFill()
        NSBezierPath(ovalIn: dotRect).fill()

        // Pace dot next to main dot
        if showPaceMarker, let pace = paceStatus {
            let paceDotSize: CGFloat = 4.0
            let paceDotX = mainDotX + dotSize + 2
            let paceDotY = totalHeight - dotSize + (dotSize - paceDotSize) / 2
            let paceDotPath = NSBezierPath(ovalIn: NSRect(x: paceDotX, y: paceDotY, width: paceDotSize, height: paceDotSize))
            pace.color.setFill()
            paceDotPath.fill()
        }

        // Profile glyph under the dot (if shown)
        if let glyph = profileGlyph {
            drawProfileGlyph(
                glyph,
                in: NSRect(x: (totalWidth - 8) / 2, y: 1, width: 8, height: 8),
                color: foregroundColor.withAlphaComponent(0.85)
            )
        }

        return image
    }

    // MARK: - Default App Logo (for profiles without credentials)

    /// Creates a default app logo icon for the menu bar when no credentials are configured
    func createDefaultAppLogo(isDarkMode: Bool) -> NSImage {
        // Try to load the app logo from assets
        if let logo = NSImage(named: "HeaderLogo") {
            // Create a copy to avoid modifying the original
            let resizedLogo = NSImage(size: NSSize(width: 20, height: 20))
            resizedLogo.lockFocusAtMenuBarScale()
            defer { resizedLogo.unlockFocusAtMenuBarScale() }

            // Draw the logo centered
            logo.draw(in: NSRect(x: 0, y: 0, width: 20, height: 20),
                     from: NSRect.zero,
                     operation: .sourceOver,
                     fraction: 1.0)

            return resizedLogo
        }

        // Fallback: Create a simple circle icon if logo not found
        let size: CGFloat = 20
        let image = NSImage(size: NSSize(width: size, height: size))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        // Use isDarkMode to determine correct foreground color for menu bar
        let color: NSColor = menuBarForegroundColor(isDarkMode: isDarkMode)

        // Draw a simple circle
        let circlePath = NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: size - 4, height: size - 4))
        color.withAlphaComponent(0.7).setStroke()
        circlePath.lineWidth = 2.0
        circlePath.stroke()

        // Draw a small dot in the center
        let dotPath = NSBezierPath(ovalIn: NSRect(x: size/2 - 2, y: size/2 - 2, width: 4, height: 4))
        color.setFill()
        dotPath.fill()

        return image
    }

    // MARK: - Multi-Profile Percentage Style

    /// Creates a percentage text icon for multi-profile mode
    /// Format: "30 · 4" (session · week) with status colors, optional profile label below
    func createMultiProfilePercentage(
        sessionPercentage: Double,
        weekPercentage: Double?,
        sessionStatus: UsageStatusLevel,
        weekStatus: UsageStatusLevel,
        profileName: String?,
        monochromeMode: Bool,
        isDarkMode: Bool,
        useSystemColor: Bool = false,
        sessionPaceStatus: PaceStatus? = nil,
        weekPaceStatus: PaceStatus? = nil,
        showPaceMarker: Bool = false,
        reserveWeekWidth: Bool? = nil
    ) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
        let foregroundColor = menuBarForegroundColor(isDarkMode: isDarkMode)
        let separatorColor = foregroundColor.withAlphaComponent(0.4)

        let sessionColor: NSColor = getColor(for: sessionStatus, monochromeMode: monochromeMode, useSystemColor: useSystemColor, isDarkMode: isDarkMode)
        let weekColor: NSColor = getColor(for: weekStatus, monochromeMode: monochromeMode, useSystemColor: useSystemColor, isDarkMode: isDarkMode)

        // Build the attributed string
        let attributed = NSMutableAttributedString()

        // Session number
        let sessionText = "\(Int(sessionPercentage))"
        attributed.append(NSAttributedString(string: sessionText, attributes: [
            .font: font,
            .foregroundColor: sessionColor
        ]))

        // Separator and week number (if shown)
        if let weekPct = weekPercentage {
            attributed.append(NSAttributedString(string: " · ", attributes: [
                .font: font,
                .foregroundColor: separatorColor
            ]))
            let weekText = "\(Int(weekPct))"
            attributed.append(NSAttributedString(string: weekText, attributes: [
                .font: font,
                .foregroundColor: weekColor
            ]))
        }

        let textSize = attributed.size()
        let hasPaceDot = showPaceMarker && sessionPaceStatus != nil
        let paceDotExtra: CGFloat = hasPaceDot ? 6 : 0  // gap(2) + dot(4)
        let labelHeight: CGFloat = profileName != nil ? 10 : 0
        let labelSpacing: CGFloat = profileName != nil ? 1 : 0
        // The status item's length is pinned to this image's width and must not
        // change between refreshes (macOS 26 crash, see StatusBarUIManager), so
        // reserve the widest text ("100", monospaced digits) and the pace dot
        // whenever it can appear, instead of measuring the current values.
        let widestNumber = NSAttributedString(string: "100", attributes: [.font: font]).size().width
        let separatorWidth = NSAttributedString(string: " · ", attributes: [.font: font]).size().width
        // Reserved from the settings, not from this reading: a weekly-only plan (or
        // the first, empty reading) must not change the item's width.
        let reservesWeek = reserveWeekWidth ?? (weekPercentage != nil)
        let reservedTextWidth = reservesWeek ? widestNumber * 2 + separatorWidth : widestNumber
        let reservedPaceExtra: CGFloat = showPaceMarker ? 6 : 0
        // The label shows up to 3 characters; reserve all 3 so a re-keyed item
        // (another profile's shorter name) keeps its width.
        let totalWidth = ceil(max(max(textSize.width, reservedTextWidth) + 2 + max(paceDotExtra, reservedPaceExtra),
                                  profileName != nil ? 3 * 6 + 4 : 0))
        let totalHeight = textSize.height + labelSpacing + labelHeight

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight))

        image.lockFocusAtMenuBarScale()
        defer { image.unlockFocusAtMenuBarScale() }

        // Draw percentage text at top, centered (shift left slightly if pace dot present)
        let textX = (totalWidth - textSize.width - paceDotExtra) / 2
        let textY = totalHeight - textSize.height
        attributed.draw(at: NSPoint(x: textX, y: textY))

        // Pace dot after the percentage text
        if showPaceMarker, let pace = sessionPaceStatus {
            let dotSize: CGFloat = 4.0
            let dotX = textX + textSize.width + 2
            let dotY = textY + (textSize.height - dotSize) / 2
            let dotPath = NSBezierPath(ovalIn: NSRect(x: dotX, y: dotY, width: dotSize, height: dotSize))
            pace.color.setFill()
            dotPath.fill()
        }

        // Profile label below (if shown)
        if let name = profileName {
            let label = String(name.prefix(3))
            let labelAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 8, weight: .medium),
                .foregroundColor: foregroundColor.withAlphaComponent(0.85)
            ]
            let labelString = label as NSString
            let labelSize = labelString.size(withAttributes: labelAttributes)
            let labelX = (totalWidth - labelSize.width) / 2
            labelString.draw(at: NSPoint(x: labelX, y: 0), withAttributes: labelAttributes)
        }

        return image
    }

    // MARK: - Helper Methods

    /// Returns the appropriate foreground color for menu bar icons based on appearance
    /// This is needed because NSColor.labelColor doesn't resolve correctly in image drawing contexts
    private func menuBarForegroundColor(isDarkMode: Bool) -> NSColor {
        return isDarkMode ? .white : .black
    }

    private func getColorForStatusLevel(_ level: UsageStatusLevel) -> NSColor {
        switch level {
        case .safe:
            return NSColor.systemGreen
        case .moderate:
            return NSColor.systemOrange
        case .critical:
            return NSColor.systemRed
        }
    }

    /// Returns the appropriate color based on the color mode setting
    /// - Parameters:
    ///   - colorMode: The color mode to use
    ///   - statusLevel: The usage status level (for multi-color mode)
    ///   - singleColorHex: The custom hex color (for single color mode)
    ///   - isDarkMode: Whether the menu bar is in dark mode
    /// - Returns: The color to use for rendering
    private func getColorForMode(_ colorMode: MenuBarColorMode, statusLevel: UsageStatusLevel, singleColorHex: String, isDarkMode: Bool) -> NSColor {
        switch colorMode {
        case .multiColor:
            return getColorForStatusLevel(statusLevel)
        case .monochrome:
            return menuBarForegroundColor(isDarkMode: isDarkMode)
        case .singleColor:
            return NSColor(hex: singleColorHex) ?? NSColor.systemBlue
        }
    }

    /// Returns the appropriate color based on mode settings
    /// - Parameters:
    ///   - status: The usage status level
    ///   - monochromeMode: If true, return foreground color based on isDarkMode
    ///   - useSystemColor: If true, return foreground color (same as monochrome)
    ///   - isDarkMode: Whether the menu bar is in dark mode
    /// - Returns: The color to use for rendering
    private func getColor(for status: UsageStatusLevel, monochromeMode: Bool, useSystemColor: Bool, isDarkMode: Bool) -> NSColor {
        if monochromeMode || useSystemColor {
            return menuBarForegroundColor(isDarkMode: isDarkMode)
        } else {
            return getColorForStatusLevel(status)
        }
    }

    /// Draws a pace-colored tick mark. When showPaceMarker is on and pace data is available,
    /// the tick color reflects the 6-tier pace urgency (green→purple) regardless of color mode.
    /// Otherwise falls back to the menu bar foreground color (current upstream behavior).
    private func drawPaceMarkerTick(
        _ path: NSBezierPath,
        paceStatus: PaceStatus?,
        showPaceMarker: Bool,
        isDarkMode: Bool
    ) {
        let color: NSColor
        if showPaceMarker, let pace = paceStatus {
            color = pace.color
        } else {
            color = menuBarForegroundColor(isDarkMode: isDarkMode)
        }
        color.setStroke()
        path.lineWidth = 2.0
        path.lineCapStyle = .round
        path.stroke()
    }

    /// Calculates the time marker fraction for a given metric type
    private func calculateTimeMarkerFraction(
        metricType: MenuBarMetricType,
        usage: ClaudeUsage,
        showRemaining: Bool,
        excludeWeekends: Bool = false,
        workingTimeSchedule: WorkingTimeSchedule? = nil,
        limitingAssessment: QuotaAssessment? = nil,
        isMonthlySpend: Bool = false
    ) -> CGFloat? {
        if isMonthlySpend {
            guard let month = ClaudeUsage.currentMonthWindow(),
                  let f = UsageStatusCalculator.elapsedFraction(
                    resetTime: month.resetTime,
                    duration: month.duration,
                    showRemaining: showRemaining
                  ) else { return nil }
            return CGFloat(f)
        }

        let resetTime: Date?
        let duration: TimeInterval

        switch metricType {
        case .session:
            resetTime = usage.knownSessionResetTime
            duration = Constants.sessionWindow
        case .week:
            resetTime = usage.knownWeeklyResetTime
            duration = usage.weeklyPeriodDuration
        case .fable:
            resetTime = usage.fableWeeklyResetTime ?? usage.knownWeeklyResetTime
            duration = Constants.weeklyWindow
        case .limiting:
            guard let fraction = limitingAssessment?.timeline?.elapsedFraction else { return nil }
            return CGFloat(showRemaining ? 1.0 - fraction : fraction)
        case .api:
            return nil
        }

        guard let f = UsageStatusCalculator.elapsedFraction(
            resetTime: resetTime,
            duration: duration,
            showRemaining: showRemaining,
            excludingWeekends: excludeWeekends && (metricType == .week || metricType == .fable),
            workingTimeSchedule: workingTimeSchedule
        ) else { return nil }
        return CGFloat(f)
    }

    /// Formats token count intelligently (e.g., 1M instead of 1000K)
    private func formatTokenCount(_ used: Int, _ limit: Int) -> String {
        func formatSingleValue(_ value: Int) -> String {
            if value >= 1_000_000 {
                let millions = Double(value) / 1_000_000.0
                if millions.truncatingRemainder(dividingBy: 1.0) == 0 {
                    return "\(Int(millions))M"
                } else {
                    return String(format: "%.1fM", millions)
                }
            } else if value >= 1_000 {
                let thousands = Double(value) / 1_000.0
                if thousands.truncatingRemainder(dividingBy: 1.0) == 0 {
                    return "\(Int(thousands))K"
                } else {
                    return String(format: "%.1fK", thousands)
                }
            } else {
                return "\(value)"
            }
        }

        return "\(formatSingleValue(used))/\(formatSingleValue(limit))"
    }
}
