//
//  StatusBarUIManager.swift
//  Claude Usage
//
//  Created by Claude Code on 2025-12-27.
//

import Cocoa
import Combine

/// Manages multiple menu bar status items for different metrics
final class StatusBarUIManager {
    // Dictionary to hold multiple status items keyed by metric type (single profile mode)
    private var statusItems: [MenuBarMetricType: NSStatusItem] = [:]
    private var defaultLogoStatusItem: NSStatusItem?

    // Dictionary to hold status items keyed by profile ID (multi-profile mode)
    private var multiProfileStatusItems: [UUID: NSStatusItem] = [:]


    // Current display mode
    private var isMultiProfileMode: Bool = false

    private var appearanceObservers: [NSKeyValueObservation] = []
    private var buttonAppearanceObservers: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var appearanceTracker = MenuBarAppearanceTracker()
    private var appearanceDebounceTimer: Timer?

    // Image cache to avoid redundant button.image assignments (which trigger KVO)
    private var lastImageData: [ObjectIdentifier: Data] = [:]

    // Icon renderer for creating menu bar images
    private let renderer = MenuBarIconRenderer.shared
    private weak var statusItemTarget: AnyObject?
    private var statusItemAction: Selector?

    weak var delegate: StatusBarUIManagerDelegate?

    // MARK: - Stable autosaveName helpers

    /// Base prefix for all status item autosave names.
    /// Ice (icemenubar.app) and macOS use autosaveName to persist item positions.
    private static let autosavePrefix = "claudeUsageTracker"

    /// Returns a stable autosaveName for a single-profile metric item
    private static func autosaveName(for metricType: MenuBarMetricType) -> NSStatusItem.AutosaveName {
        return "\(autosavePrefix).metric.\(metricType.rawValue)"
    }

    /// Returns a stable autosaveName for a multi-profile item by profile ID
    private static func autosaveName(forProfileId id: UUID) -> NSStatusItem.AutosaveName {
        return "\(autosavePrefix).multiProfile.\(id.uuidString)"
    }
    /// Returns a stable autosaveName for the default logo (no credentials)
    private static let defaultLogoAutosaveName: NSStatusItem.AutosaveName = "\(autosavePrefix).defaultLogo"

    /// Fixed placeholder length for freshly-created multi-profile status items. Creating
    /// them at a concrete length (rather than .variableLength) avoids the macOS 26 (Tahoe)
    /// recursive variable-width NSISEngine solve during a multi-item rebuild (profile
    /// switch). updateMultiProfileButtons replaces it with the real coarse-rounded width.
    private static let multiProfilePlaceholderLength: CGFloat = 32

    // MARK: - Multi-profile identity helpers

    /// Well-known placeholder UUID used for the default logo in multi-profile mode
    private static let defaultLogoPlaceholderUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    // MARK: - Initialization

    init() {}

    // MARK: - Setup

    /// Sets up status bar items based on configuration
    func setup(target: AnyObject, action: Selector, config: MenuBarIconConfiguration) {
        statusItemTarget = target
        statusItemAction = action

        // Remove all existing items first
        cleanup()

        // Check if there are any enabled metrics
        if config.enabledMetrics.isEmpty {
            createDefaultLogoStatusItem()
            LoggingService.shared.logUIEvent("Status bar initialized with default app logo (no credentials)")
        } else {
            // Create status items for enabled metrics
            for metricConfig in config.enabledMetrics where metricConfig.metricType != .limiting {
                let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                statusItem.autosaveName = Self.autosaveName(for: metricConfig.metricType)
                // Override any persisted false from a prior cmd-drag.
                statusItem.isVisible = true

                if let button = statusItem.button {
                    button.action = action
                    button.target = target
                    button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                } else {
                    LoggingService.shared.logWarning("Status bar button is nil for \(metricConfig.metricType.displayName) - screens: \(NSScreen.screens.count)")
                }

                statusItems[metricConfig.metricType] = statusItem
            }

            LoggingService.shared.logUIEvent("Status bar initialized with \(config.enabledMetrics.count) metrics")
        }

        reconcileDefaultLogoStatusItem()
        observeAppearanceChanges()
    }

    /// Updates status bar items based on new configuration (incremental approach)
    func updateConfiguration(target: AnyObject, action: Selector, config: MenuBarIconConfiguration) {
        statusItemTarget = target
        statusItemAction = action

        // Determine what the new set of items should be
        let newMetricTypes: Set<MenuBarMetricType>
        if config.enabledMetrics.isEmpty {
            // No credentials/metrics - show default app logo using .session as placeholder
            newMetricTypes = [.session]
        } else {
            newMetricTypes = Set(config.enabledMetrics.map { $0.metricType })
        }

        if config.enabledMetrics.isEmpty, let statusItem = statusItems[.session] {
            defaultLogoStatusItem = statusItem
            statusItem.autosaveName = Self.defaultLogoAutosaveName
        } else if newMetricTypes.contains(.session), let statusItem = defaultLogoStatusItem {
            statusItem.autosaveName = Self.autosaveName(for: .session)
            defaultLogoStatusItem = nil
        }

        let currentMetricTypes = Set(statusItems.keys)

        // Step 1: Remove items that are no longer needed
        let itemsToRemove = currentMetricTypes.subtracting(newMetricTypes)
        for metricType in itemsToRemove {
            removeStatusItem(for: metricType)
        }

        // Step 2: Add items that are new
        let itemsToAdd = newMetricTypes.subtracting(currentMetricTypes).subtracting([.limiting])
        for metricType in itemsToAdd {
            if config.enabledMetrics.isEmpty {
                createDefaultLogoStatusItem()
                continue
            }

            let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            statusItem.autosaveName = Self.autosaveName(for: metricType)
            // Override any persisted false from a prior cmd-drag.
            statusItem.isVisible = true

            if let button = statusItem.button {
                button.action = action
                button.target = target
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }

            statusItems[metricType] = statusItem
            LoggingService.shared.logUIEvent("Created status item for \(metricType.displayName)")
        }

        // Step 3: Items that already exist don't need recreation, just keep them
        // Their images will be updated by updateAllButtons() or updateButton()

        reconcileDefaultLogoStatusItem()
        LoggingService.shared.logUIEvent("Status bar configuration updated: removed=\(itemsToRemove.count), added=\(itemsToAdd.count), kept=\(currentMetricTypes.intersection(newMetricTypes).count)")
    }

    func cleanup() {
        appearanceObservers.forEach { $0.invalidate() }
        appearanceObservers.removeAll()

        // Clean up single profile status items
        for (_, statusItem) in statusItems {
            // Clear button references first
            if let button = statusItem.button {
                button.image = nil
                button.action = nil
                button.target = nil
            }
            // Then remove from status bar
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItems.removeAll()
        defaultLogoStatusItem = nil

        // Clean up multi-profile status items
        for (_, statusItem) in multiProfileStatusItems {
            if let button = statusItem.button {
                button.image = nil
                button.action = nil
                button.target = nil
            }
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        multiProfileStatusItems.removeAll()

        isMultiProfileMode = false

        LoggingService.shared.logUIEvent("Status bar cleaned up")
    }

    // MARK: - Multi-Profile Mode

    /// Sets up status bar for multi-profile display mode
    func setupMultiProfile(profiles: [Profile], target: AnyObject, action: Selector) {
        // Clean up existing items
        cleanup()

        isMultiProfileMode = true

        // Filter to only profiles selected for display
        let selectedProfiles = profiles.filter { $0.isSelectedForDisplay }

        if selectedProfiles.isEmpty {
            // No profiles selected - show default logo
            let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            statusItem.autosaveName = Self.defaultLogoAutosaveName
            // Override any persisted false from a prior cmd-drag.
            statusItem.isVisible = true
            if let button = statusItem.button {
                button.action = action
                button.target = target
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                button.title = ""
            } else {
                LoggingService.shared.logWarning("Multi-profile status bar button is nil - screens: \(NSScreen.screens.count)")
            }
            // Use a well-known placeholder UUID for default logo (stable across calls)
            multiProfileStatusItems[Self.defaultLogoPlaceholderUUID] = statusItem
            LoggingService.shared.logUIEvent("Multi-profile: No profiles selected, showing default logo")
        } else {
            // Create one status item per selected profile.
            // macOS 26 (Tahoe): creating these with .variableLength makes AppKit run a
            // recursive multi-item variable-width solve (NSISEngine) that overflows the
            // stack when a full setup rebuilds 2+ items — e.g. on profile switch. Start
            // them at a fixed placeholder length; updateMultiProfileButtons then pins the
            // real (coarse-rounded, stable) width. No variable-width solve, no recursion.
            for profile in selectedProfiles {
                let statusItem = NSStatusBar.system.statusItem(withLength: Self.multiProfilePlaceholderLength)
                statusItem.autosaveName = uniqueMultiProfileAutosaveName(for: profile.id)
                // Override any persisted false from a prior cmd-drag.
                statusItem.isVisible = true

                if let button = statusItem.button {
                    button.action = action
                    button.target = target
                    button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                } else {
                    LoggingService.shared.logWarning("Multi-profile status bar button is nil for \(profile.name) - screens: \(NSScreen.screens.count)")
                }

                multiProfileStatusItems[profile.id] = statusItem
            }

            LoggingService.shared.logUIEvent("Multi-profile: Created \(selectedProfiles.count) status items")
        }

        observeAppearanceChanges()
    }

    /// Incrementally updates multi-profile status items without destroying existing ones.
    /// Only adds/removes items when the set of selected profiles changes.
    func updateMultiProfileConfiguration(profiles: [Profile], target: AnyObject, action: Selector) {
        guard isMultiProfileMode else {
            // Not in multi-profile mode yet - do a full setup
            setupMultiProfile(profiles: profiles, target: target, action: action)
            return
        }

        let selectedProfiles = profiles.filter { $0.isSelectedForDisplay }
        let newProfileIds: Set<UUID> = selectedProfiles.isEmpty
            ? [Self.defaultLogoPlaceholderUUID]
            : Set(selectedProfiles.map { $0.id })
        let currentProfileIds = Set(multiProfileStatusItems.keys)

        // Step 1: Remove items that are no longer needed
        let idsToRemove = currentProfileIds.subtracting(newProfileIds)
        for profileId in idsToRemove {
            if let statusItem = multiProfileStatusItems[profileId] {
                if let button = statusItem.button {
                    button.image = nil
                    button.action = nil
                    button.target = nil
                }
                NSStatusBar.system.removeStatusItem(statusItem)
                LoggingService.shared.logUIEvent("Multi-profile: Removed status item for profile \(profileId)")
            }
            multiProfileStatusItems.removeValue(forKey: profileId)
        }

        // Step 2: Add items that are new
        let idsToAdd = newProfileIds.subtracting(currentProfileIds)

        if selectedProfiles.isEmpty && idsToAdd.contains(Self.defaultLogoPlaceholderUUID) {
            // Need to add default logo
            let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            statusItem.autosaveName = Self.defaultLogoAutosaveName
            // Override any persisted false from a prior cmd-drag.
            statusItem.isVisible = true
            if let button = statusItem.button {
                button.action = action
                button.target = target
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                button.title = ""
            }
            multiProfileStatusItems[Self.defaultLogoPlaceholderUUID] = statusItem
            LoggingService.shared.logUIEvent("Multi-profile: Added default logo")
        } else {
            for profile in selectedProfiles where idsToAdd.contains(profile.id) {
                // Fixed placeholder length (see setupMultiProfile) — avoids the macOS 26
                // recursive variable-width solve; updateMultiProfileButtons pins the real width.
                let statusItem = NSStatusBar.system.statusItem(withLength: Self.multiProfilePlaceholderLength)
                statusItem.autosaveName = uniqueMultiProfileAutosaveName(for: profile.id)
                // Override any persisted false from a prior cmd-drag.
                statusItem.isVisible = true
                if let button = statusItem.button {
                    button.action = action
                    button.target = target
                    button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                }
                multiProfileStatusItems[profile.id] = statusItem
                LoggingService.shared.logUIEvent("Multi-profile: Added status item for profile \(profile.name)")
            }
        }

        LoggingService.shared.logUIEvent("Multi-profile config updated: removed=\(idsToRemove.count), added=\(idsToAdd.count), kept=\(currentProfileIds.intersection(newProfileIds).count)")
    }

    /// Adds a thin green underline to an image to indicate the active profile
    private func addGreenUnderline(to image: NSImage) -> NSImage {
        let newImage = NSImage(size: image.size)
        newImage.lockFocusAtMenuBarScale()
        defer { newImage.unlockFocusAtMenuBarScale() }
        // Shift content up 2px to create a 1px gap above the underline
        image.draw(at: NSPoint(x: 0, y: 2), from: .zero, operation: .copy, fraction: 1.0)
        NSColor.systemGreen.setFill()
        NSBezierPath(rect: NSRect(x: 1, y: 0, width: image.size.width - 2, height: 1)).fill()
        return newImage
    }

    /// Updates all multi-profile status items
    func updateMultiProfileButtons(profiles: [Profile], config: MultiProfileDisplayConfig, activeProfileId: UUID? = nil) {
        guard isMultiProfileMode else { return }

        for profile in profiles where profile.isSelectedForDisplay {
            guard let statusItem = multiProfileStatusItems[profile.id],
                  let button = statusItem.button else {
                continue
            }

            // Get actual menu bar appearance from the button (based on wallpaper, not system mode)
            let menuBarIsDark = resolveMenuBarIsDark(for: button)

            // Get usage data for this profile
            let usage = profile.claudeUsage ?? ClaudeUsage.empty
            let showRemaining = config.showRemainingPercentage
            let workingTimeSchedule = config.workingTimeSchedule.active

            // Plans without a 5-hour window (e.g. Ultra) draw weekly in the
            // session (primary) slot and drop the secondary week value, so
            // weekly isn't drawn twice. The session* values below then hold weekly.
            // Plans whose only limit is the organization's monthly spend limit
            // draw month-to-date spend against that limit in that slot.
            // Hiding the session (#373) draws the profile the same way: weekly alone.
            let hasSessionLimit = usage.hasSessionLimit && config.showSession
            let showWeek = config.showWeek && hasSessionLimit
            let monthlySpendPercentage = usage.reportedMonthlySpendPercentage(targetCents: profile.monthlySpendLimitCents)
            let monthWindow = monthlySpendPercentage != nil ? ClaudeUsage.currentMonthWindow() : nil

            // Calculate percentages
            let sessionUsed = hasSessionLimit
                ? usage.effectiveSessionPercentage
                : monthlySpendPercentage ?? usage.weeklyPercentage
            let weekUsed = usage.weeklyPercentage

            let sessionDisplay = UsageStatusCalculator.getDisplayPercentage(
                usedPercentage: sessionUsed,
                showRemaining: showRemaining
            )
            let weekDisplay = UsageStatusCalculator.getDisplayPercentage(
                usedPercentage: weekUsed,
                showRemaining: showRemaining
            )

            let sessionElapsed: Double?
            if hasSessionLimit {
                sessionElapsed = UsageStatusCalculator.elapsedFraction(
                    resetTime: usage.knownSessionResetTime,
                    duration: Constants.sessionWindow,
                    showRemaining: false,
                    workingTimeSchedule: workingTimeSchedule
                )
            } else if let monthWindow {
                sessionElapsed = UsageStatusCalculator.elapsedFraction(
                    resetTime: monthWindow.resetTime,
                    duration: monthWindow.duration,
                    showRemaining: false
                )
            } else {
                sessionElapsed = UsageStatusCalculator.elapsedFraction(
                    resetTime: usage.knownWeeklyResetTime,
                    duration: usage.weeklyPeriodDuration,
                    showRemaining: false,
                    excludingWeekends: config.excludeWeekendsFromWeeklyPace,
                    workingTimeSchedule: workingTimeSchedule
                )
            }
            let weekElapsed = UsageStatusCalculator.elapsedFraction(
                resetTime: usage.knownWeeklyResetTime,
                duration: usage.weeklyPeriodDuration,
                showRemaining: false,
                excludingWeekends: config.excludeWeekendsFromWeeklyPace,
                workingTimeSchedule: workingTimeSchedule
            )
            let sessionStatus = UsageStatusCalculator.calculateStatus(
                usedPercentage: sessionUsed,
                showRemaining: showRemaining,
                elapsedFraction: config.usePaceColoring ? sessionElapsed : nil
            )
            let weekStatus = UsageStatusCalculator.calculateStatus(
                usedPercentage: weekUsed,
                showRemaining: showRemaining,
                elapsedFraction: config.usePaceColoring ? weekElapsed : nil
            )

            // Use multi-profile config's useSystemColor as monochrome mode
            // When useSystemColor is ON, icons will be white (like single-profile monochrome)
            let useMonochrome = config.useSystemColor

            // Calculate time marker fractions for multi-profile display
            let sessionMarker: CGFloat? = config.showTimeMarker
                ? sessionElapsed.map { CGFloat(showRemaining ? 1.0 - $0 : $0) }
                : nil
            let weekMarker: CGFloat? = config.showTimeMarker
                ? weekElapsed.map { CGFloat(showRemaining ? 1.0 - $0 : $0) }
                : nil

            // Compute pace status for multi-profile rendering
            let sessionPaceStatus: PaceStatus? = {
                guard config.showPaceMarker, let elapsed = sessionElapsed else { return nil }
                return PaceStatus.calculate(usedPercentage: sessionUsed, elapsedFraction: elapsed)
            }()
            let weekPaceStatus: PaceStatus? = {
                guard config.showPaceMarker, let elapsed = weekElapsed else { return nil }
                return PaceStatus.calculate(usedPercentage: weekUsed, elapsedFraction: elapsed)
            }()

            // Create icon based on selected style
            let image: NSImage
            switch config.iconStyle {
            case .concentric:
                if config.showProfileLabel {
                    image = renderer.createConcentricIconWithLabel(
                        sessionPercentage: sessionDisplay,
                        weekPercentage: showWeek ? weekDisplay : 0,
                        sessionStatus: sessionStatus,
                        weekStatus: weekStatus,
                        profileName: profile.name,
                        monochromeMode: useMonochrome,
                        isDarkMode: menuBarIsDark,
                        useSystemColor: false,
                        sessionTimeMarker: sessionMarker,
                        weekTimeMarker: showWeek ? weekMarker : nil,
                        sessionPaceStatus: sessionPaceStatus,
                        weekPaceStatus: showWeek ? weekPaceStatus : nil,
                        showPaceMarker: config.showPaceMarker,
                        showWeek: showWeek
                    )
                } else {
                    image = renderer.createConcentricIcon(
                        sessionPercentage: sessionDisplay,
                        weekPercentage: showWeek ? weekDisplay : 0,
                        sessionStatus: sessionStatus,
                        weekStatus: weekStatus,
                        profileGlyph: ProfileGlyph(profile: profile),
                        monochromeMode: useMonochrome,
                        isDarkMode: menuBarIsDark,
                        useSystemColor: false,
                        sessionTimeMarker: sessionMarker,
                        weekTimeMarker: showWeek ? weekMarker : nil,
                        sessionPaceStatus: sessionPaceStatus,
                        weekPaceStatus: showWeek ? weekPaceStatus : nil,
                        showPaceMarker: config.showPaceMarker,
                        showWeek: showWeek
                    )
                }
            case .progressBar:
                image = renderer.createMultiProfileProgressBar(
                    sessionPercentage: sessionDisplay,
                    weekPercentage: showWeek ? weekDisplay : nil,
                    sessionStatus: sessionStatus,
                    weekStatus: weekStatus,
                    profileName: config.showProfileLabel ? profile.name : nil,
                    monochromeMode: useMonochrome,
                    isDarkMode: menuBarIsDark,
                    useSystemColor: false,
                    sessionTimeMarker: sessionMarker,
                    weekTimeMarker: showWeek ? weekMarker : nil,
                    sessionPaceStatus: sessionPaceStatus,
                    weekPaceStatus: showWeek ? weekPaceStatus : nil,
                    showPaceMarker: config.showPaceMarker
                )
            case .compact:
                image = renderer.createCompactDot(
                    percentage: sessionDisplay,
                    status: sessionStatus,
                    profileGlyph: config.showProfileLabel ? ProfileGlyph(profile: profile) : nil,
                    monochromeMode: useMonochrome,
                    isDarkMode: menuBarIsDark,
                    useSystemColor: false,
                    paceStatus: sessionPaceStatus,
                    showPaceMarker: config.showPaceMarker
                )
            case .percentage:
                image = renderer.createMultiProfilePercentage(
                    sessionPercentage: sessionDisplay,
                    weekPercentage: showWeek ? weekDisplay : nil,
                    sessionStatus: sessionStatus,
                    weekStatus: weekStatus,
                    profileName: config.showProfileLabel ? profile.name : nil,
                    monochromeMode: useMonochrome,
                    isDarkMode: menuBarIsDark,
                    useSystemColor: false,
                    sessionPaceStatus: sessionPaceStatus,
                    weekPaceStatus: showWeek ? weekPaceStatus : nil,
                    showPaceMarker: config.showPaceMarker,
                    reserveWeekWidth: config.showWeek && config.showSession
                )
            }

            let finalImage: NSImage
            if profile.id == activeProfileId && config.showActiveProfileIndicator {
                let underlinedImage = addGreenUnderline(to: image)
                underlinedImage.isTemplate = false
                finalImage = underlinedImage
            } else {
                image.isTemplate = useMonochrome && !config.showPaceMarker
                finalImage = image
            }

            // macOS 26 (Tahoe) crash fix: with NSStatusItem.variableLength, AppKit
            // recomputes each item's width from its image inside a shared status-bar
            // NSISEngine layout pass. With 2+ profile items this recurses without
            // termination — a stack overflow (___chkstk_darwin in NSISEngine
            // _coreReplaceMarker:withMarkerPlusDelta:). We pin an explicit length so
            // AppKit skips the recursive variable-width solve.
            //
            // Crucially the length must stay CONSTANT across refreshes: *changing* a
            // status item's length is itself the recursing op (the "PlusDelta"). Every
            // multi-profile image therefore has a width that never depends on usage
            // data (the percentage style reserves its widest text), so the length can
            // simply be the image width. AppKit adds its standard 8pt on each side of
            // a pinned length too, exactly as for a variable-length item; adding our
            // own margin (or rounding up to a grid, as before) made these items about
            // 1.5x as wide as their neighbours.
            let stableLength = MenuBarItemLength.stable(imageWidth: finalImage.size.width)
            if abs(statusItem.length - stableLength) > 0.5 {
                statusItem.length = stableLength
            }
            button.image = finalImage
        }
    }

    /// Checks if currently in multi-profile mode
    var isInMultiProfileMode: Bool {
        return isMultiProfileMode
    }

    /// Checks if status bar has at least one valid button (for headless mode detection)
    var hasValidStatusBar: Bool {
        // Check single-profile status items
        for (_, statusItem) in statusItems {
            if statusItem.button != nil {
                return true
            }
        }
        // Check multi-profile status items
        for (_, statusItem) in multiProfileStatusItems {
            if statusItem.button != nil {
                return true
            }
        }
        return false
    }

    /// Get button for a specific profile (multi-profile mode)
    /// Moves a multi-mode status item to another profile id without
    /// recreating it, so switching a provider's active profile keeps the same
    /// menu bar item (and any popover anchored to it).
    /// A re-keyed item keeps the autosave name of the profile it was created for
    /// (renaming a live item can make macOS move it). A new item for that profile
    /// then gets a distinct name, so two live items never share saved state.
    private func uniqueMultiProfileAutosaveName(for id: UUID) -> NSStatusItem.AutosaveName {
        let base = Self.autosaveName(forProfileId: id)
        let inUse = Set(multiProfileStatusItems.values.map(\.autosaveName))
        guard inUse.contains(base) else { return base }
        var n = 2
        while inUse.contains("\(base).\(n)") { n += 1 }
        return "\(base).\(n)"
    }

    func rekeyMultiProfileItem(from oldId: UUID, to newId: UUID) {
        guard oldId != newId, multiProfileStatusItems[newId] == nil,
              let item = multiProfileStatusItems.removeValue(forKey: oldId) else { return }
        multiProfileStatusItems[newId] = item
    }

    func button(for profileId: UUID) -> NSStatusBarButton? {
        return multiProfileStatusItems[profileId]?.button
    }

    /// Find which profile ID owns the given button (multi-profile mode)
    func profileId(for sender: NSStatusBarButton?) -> UUID? {
        guard let sender = sender else { return nil }

        for (profileId, statusItem) in multiProfileStatusItems {
            if statusItem.button === sender {
                return profileId
            }
        }
        return nil
    }

    // MARK: - UI Updates

    private func removeStatusItem(for metricType: MenuBarMetricType) {
        guard let statusItem = statusItems.removeValue(forKey: metricType) else { return }
        if defaultLogoStatusItem === statusItem {
            defaultLogoStatusItem = nil
        }
        if let button = statusItem.button {
            button.image = nil
            button.action = nil
            button.target = nil
        }
        NSStatusBar.system.removeStatusItem(statusItem)
        LoggingService.shared.logUIEvent("Removed status item for \(metricType.displayName)")
    }

    private func createDefaultLogoStatusItem() {
        guard defaultLogoStatusItem == nil,
              let target = statusItemTarget,
              let action = statusItemAction else { return }

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = Self.defaultLogoAutosaveName
        statusItem.isVisible = true
        defaultLogoStatusItem = statusItem
        statusItems[.session] = statusItem

        if let button = statusItem.button {
            button.action = action
            button.target = target
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.title = ""
            let logoImage = renderer.createDefaultAppLogo(isDarkMode: resolveMenuBarIsDark(for: button))
            logoImage.isTemplate = true
            setButtonImage(button, image: logoImage)
        } else {
            LoggingService.shared.logWarning("Status bar button is nil - screens: \(NSScreen.screens.count)")
        }
        LoggingService.shared.logUIEvent("Created default app logo status item")
    }

    private func removeDefaultLogoStatusItem() {
        guard defaultLogoStatusItem != nil else { return }
        removeStatusItem(for: .session)
    }

    private func reconcileDefaultLogoStatusItem() {
        let hasMetricItems = statusItems.contains { $0.value !== defaultLogoStatusItem }
        if hasMetricItems {
            removeDefaultLogoStatusItem()
        } else if defaultLogoStatusItem == nil {
            createDefaultLogoStatusItem()
        }
    }

    private func reconcileLimitingStatusItem(
        config: MenuBarIconConfiguration,
        actualUsage: ClaudeUsage?
    ) {
        let isEnabled = config.config(for: .limiting)?.isEnabled == true
        let assessment = isEnabled
            ? LimitingQuotaEvaluator.select(
                usage: actualUsage,
                workingTimeSchedule: config.workingTimeSchedule,
                excludeWeekends: config.excludeWeekendsFromWeeklyPace
            )
            : nil
        guard assessment != nil else {
            removeStatusItem(for: .limiting)
            return
        }
        removeDefaultLogoStatusItem()
        guard statusItems[.limiting] == nil,
              let target = statusItemTarget,
              let action = statusItemAction else { return }

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = Self.autosaveName(for: .limiting)
        statusItem.isVisible = true
        if let button = statusItem.button {
            button.action = action
            button.target = target
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.title = ""
        }
        statusItems[.limiting] = statusItem
        LoggingService.shared.logUIEvent("Created status item for \(MenuBarMetricType.limiting.displayName)")
    }

    func reconcileVisibleStatusItems(
        config: MenuBarIconConfiguration,
        actualUsage: ClaudeUsage?
    ) {
        reconcileLimitingStatusItem(config: config, actualUsage: actualUsage)
        reconcileDefaultLogoStatusItem()
    }

    /// Updates all status bar buttons based on current usage data
    func updateAllButtons(
        usage: ClaudeUsage,
        actualUsage: ClaudeUsage?,
        apiUsage: APIUsage?
    ) {
        // Get config from active profile, adjusted for the plan's limits
        let profile = ProfileManager.shared.activeProfile
        let config = (profile?.iconConfig ?? .default).effective(for: usage)

        // Keep the render path aligned with ClaudeAPIService/MenuBarManager auth
        // fallback logic so users authenticated only via `claude login` don't
        // periodically repaint to the default logo after successful refreshes.
        let hasAnyCredentials = hasAnyAvailableCredentials(for: profile)
        reconcileVisibleStatusItems(
            config: config,
            actualUsage: hasAnyCredentials ? actualUsage : nil
        )
        if !hasAnyCredentials || config.enabledMetrics.isEmpty {
            // Show default app logo
            if let statusItem = statusItems[.session],  // We use .session as placeholder key
               let button = statusItem.button {
                // Get actual menu bar appearance from the button
                let menuBarIsDark = resolveMenuBarIsDark(for: button)
                let logoImage = renderer.createDefaultAppLogo(isDarkMode: menuBarIsDark)
                logoImage.isTemplate = true  // Let macOS handle the color
                setButtonImage(button, image: logoImage)
            }
            return
        }

        // Normal metric display
        for metricConfig in config.enabledMetrics {
            guard let statusItem = statusItems[metricConfig.metricType],
                  let button = statusItem.button else {
                continue
            }

            // Get actual menu bar appearance from the button
            let menuBarIsDark = resolveMenuBarIsDark(for: button)

            // Create image directly using our renderer
            guard let image = renderer.createImage(
                for: metricConfig.metricType,
                config: metricConfig,
                globalConfig: config,
                usage: usage,
                actualUsage: actualUsage,
                apiUsage: apiUsage,
                isDarkMode: menuBarIsDark,
                colorMode: config.colorMode,
                singleColorHex: config.singleColorHex,
                showIconName: config.showIconNames,
                showNextSessionTime: metricConfig.showNextSessionTime,
                monthlySpendTargetCents: profile?.monthlySpendLimitCents
            ) else {
                if metricConfig.metricType == .limiting {
                    removeStatusItem(for: .limiting)
                }
                continue
            }

            image.isTemplate = config.colorMode == .monochrome && !config.showPaceMarker
            button.image = image
        }
        reconcileDefaultLogoStatusItem()
    }

    /// Updates a specific metric's button
    func updateButton(
        for metricType: MenuBarMetricType,
        usage: ClaudeUsage,
        actualUsage: ClaudeUsage?,
        apiUsage: APIUsage?
    ) {
        // Get config from active profile, adjusted for the plan's limits
        let profile = ProfileManager.shared.activeProfile
        let config = (profile?.iconConfig ?? .default).effective(for: usage)
        guard let metricConfig = config.config(for: metricType) else {
            return
        }
        if metricType == .limiting {
            reconcileVisibleStatusItems(
                config: config,
                actualUsage: hasAnyAvailableCredentials(for: profile) ? actualUsage : nil
            )
        }
        guard let statusItem = statusItems[metricType],
              let button = statusItem.button else {
            return
        }

        // Get the actual menu bar appearance from the button's effective appearance
        let menuBarIsDark = resolveMenuBarIsDark(for: button)

        // Create image directly using our renderer
        guard let image = renderer.createImage(
            for: metricType,
            config: metricConfig,
            globalConfig: config,
            usage: usage,
            actualUsage: actualUsage,
            apiUsage: apiUsage,
            isDarkMode: menuBarIsDark,
            colorMode: config.colorMode,
            singleColorHex: config.singleColorHex,
            showIconName: config.showIconNames,
            showNextSessionTime: metricConfig.showNextSessionTime,
            monthlySpendTargetCents: profile?.monthlySpendLimitCents
        ) else {
            if metricType == .limiting {
                removeStatusItem(for: .limiting)
                reconcileDefaultLogoStatusItem()
            }
            return
        }

        image.isTemplate = config.colorMode == .monochrome && !config.showPaceMarker
        button.image = image
    }

    /// Mirrors the auth fallback used for actual usage fetches so UI gating does
    /// not disagree with the network layer.
    private func hasAnyAvailableCredentials(for profile: Profile?) -> Bool {
        guard let profile else { return false }

        if profile.hasUsageCredentials { return true }

        do {
            if let systemCreds = try ClaudeCodeSyncService.shared.readSystemCredentials(),
               !ClaudeCodeSyncService.shared.isTokenExpired(systemCreds),
               ClaudeCodeSyncService.shared.extractAccessToken(from: systemCreds) != nil {
                return true
            }
        } catch {
            LoggingService.shared.log("StatusBarUIManager.hasAnyAvailableCredentials: system keychain check failed: \(error.localizedDescription)")
        }

        return false
    }

    /// Get button for a specific metric (used for popover positioning)
    func button(for metricType: MenuBarMetricType) -> NSStatusBarButton? {
        return statusItems[metricType]?.button
    }

    /// Get the first enabled metric's button (for backwards compatibility)
    var primaryButton: NSStatusBarButton? {
        let config = DataStore.shared.loadMenuBarIconConfiguration()
        // The session item is hidden on plans without a session limit, so take
        // the first enabled metric that has an item, then the week fallback.
        let metricTypes = config.enabledMetrics.map(\.metricType) + [.week]
        return metricTypes.lazy.compactMap { self.statusItems[$0]?.button }.first
    }

    /// Find which metric type owns the given button (sender)
    func metricType(for sender: NSStatusBarButton?) -> MenuBarMetricType? {
        guard let sender = sender else { return nil }

        // Find which status item has this button
        for (metricType, statusItem) in statusItems {
            if statusItem.button === sender {
                return metricType
            }
        }
        return nil
    }

    // MARK: - Appearance Observation

    private var lastObservedAppearanceName: NSAppearance.Name?

    private func observeAppearanceChanges() {
        appearanceObservers.forEach { $0.invalidate() }
        appearanceObservers.removeAll()

        // System-wide light/dark switch. Per-button observation (below) covers
        // the menu bar's own tint changing without the system theme changing.
        let appObserver = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, change in
            guard let self = self else { return }
            let newName = change.newValue?.name
            guard newName != self.lastObservedAppearanceName else { return }
            self.lastObservedAppearanceName = newName
            // Clear image cache so next update re-renders with new appearance
            self.lastImageData.removeAll()
            self.delegate?.statusBarAppearanceDidChange()
        }
        appearanceObservers.append(appObserver)
    }

    /// Resolves the light/dark appearance the menu bar is actually showing
    /// behind `button` (which follows the wallpaper of the current Space, not
    /// just the system theme), records it as the value this render bakes in,
    /// and makes sure the button is being watched for future flips.
    private func resolveMenuBarIsDark(for button: NSStatusBarButton) -> Bool {
        let isDark = Self.isDark(button.effectiveAppearance)
        appearanceTracker.recordRender(for: ObjectIdentifier(button), isDark: isDark)
        observeButtonAppearance(button)
        return isDark
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Watches a single button's effectiveAppearance so a Space switch onto a
    /// differently-tinted menu bar recolors the digits immediately instead of
    /// waiting for the next usage refresh tick.
    ///
    /// The value visible *inside* the KVO callback is not trustworthy: while
    /// `button.image` is being assigned, AppKit transiently resolves the button
    /// to the app's own appearance (e.g. `darkAqua` on a dark-mode system) and
    /// fires this observer before settling back on the menu bar's real
    /// vibrant appearance. Acting on that transient value is what turned
    /// per-button observation into an infinite redraw loop before. So the
    /// callback never reads or decides anything; it just asks for a
    /// debounced re-check, which reads the settled appearance and redraws
    /// only if it differs from what each button was last rendered with.
    private func observeButtonAppearance(_ button: NSStatusBarButton) {
        let buttonId = ObjectIdentifier(button)
        guard buttonAppearanceObservers[buttonId] == nil else { return }

        buttonAppearanceObservers[buttonId] = button.observe(\.effectiveAppearance) { [weak self] _, _ in
            self?.scheduleSettledAppearanceCheck()
        }
    }

    /// Coalesces bursts of per-button KVO into one check after the appearance
    /// has settled.
    private func scheduleSettledAppearanceCheck() {
        appearanceDebounceTimer?.invalidate()
        appearanceDebounceTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            self?.redrawIfMenuBarTintChanged()
        }
    }

    /// Re-reads every tracked button's settled appearance and triggers one
    /// redraw if any of them no longer matches the appearance it was drawn with.
    private func redrawIfMenuBarTintChanged() {
        pruneButtonAppearanceObservers()
        let liveButtons = (Array(statusItems.values) + Array(multiProfileStatusItems.values)).compactMap { $0.button }
        let stale = liveButtons.filter {
            appearanceTracker.needsRedraw(for: ObjectIdentifier($0), currentIsDark: Self.isDark($0.effectiveAppearance))
        }
        guard !stale.isEmpty else { return }
        LoggingService.shared.logUIEvent("Menu bar tint changed under \(stale.count) status item(s); redrawing")
        lastImageData.removeAll()
        delegate?.statusBarAppearanceDidChange()
    }

    /// Drop observers and bookkeeping for buttons whose status items are gone.
    private func pruneButtonAppearanceObservers() {
        let liveButtons = (Array(statusItems.values) + Array(multiProfileStatusItems.values)).compactMap { $0.button }
        let liveIds = Set(liveButtons.map { ObjectIdentifier($0) })
        for (id, observer) in buttonAppearanceObservers where !liveIds.contains(id) {
            observer.invalidate()
            buttonAppearanceObservers[id] = nil
        }
        appearanceTracker.retain(only: liveIds)
    }

    /// Only sets button.image if the image data actually changed.
    /// This prevents triggering effectiveAppearance KVO when the image is identical.
    private func setButtonImage(_ button: NSStatusBarButton, image: NSImage) {
        let buttonId = ObjectIdentifier(button)
        // Avoid NSImage.tiffRepresentation: macOS 26 SDK crashes in
        // SetupTIFFErrorHandler dispatch_once. Hash via CGImage bytes instead.
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let newData = cg.dataProvider?.data as Data? else {
            button.image = image
            return
        }
        if lastImageData[buttonId] == newData { return }
        lastImageData[buttonId] = newData
        button.image = image
    }
}

// MARK: - Delegate Protocol

protocol StatusBarUIManagerDelegate: AnyObject {
    func statusBarAppearanceDidChange()
}
