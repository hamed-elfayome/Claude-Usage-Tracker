//
//  SharedDataStore.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-01-10.
//

import Foundation

/// Manages app-wide settings that are shared across all profiles
class SharedDataStore {
    static let shared = SharedDataStore()

    private let defaults: UserDefaults

    private enum Keys {
        // Language & Localization
        static let languageCode = "selectedLanguageCode"

        // Support reminder
        static let supportReminderLastShownAt = "supportReminderLastShownAt"
        static let supportReminderFirstLaunchAt = "supportReminderFirstLaunchAt"

        // Statusline Configuration
        static let statuslineShowModel = "statuslineShowModel"
        static let statuslineShowDirectory = "statuslineShowDirectory"
        static let statuslineShowBranch = "statuslineShowBranch"
        static let statuslineShowContext = "statuslineShowContext"
        static let statuslineContextAsTokens = "statuslineContextAsTokens"
        static let statuslineShowUsage = "statuslineShowUsage"
        static let statuslineShowProgressBar = "statuslineShowProgressBar"
        static let statuslineShowResetTime = "statuslineShowResetTime"
        static let statuslineShowProfile = "statuslineShowProfile"
        static let statuslineShowPaceMarker = "statuslineShowPaceMarker"
        static let statuslinePaceMarkerStepColors = "statuslinePaceMarkerStepColors"
        static let statuslineShowContextLabel = "statuslineShowContextLabel"
        static let statuslineUse24HourTime = "statuslineUse24HourTime"
        static let statuslineShowUsageLabel = "statuslineShowUsageLabel"
        static let statuslineShowResetLabel = "statuslineShowResetLabel"
        static let statuslineShowWeekly = "statuslineShowWeekly"
        static let statuslineShowWeeklyBar = "statuslineShowWeeklyBar"
        static let statuslineShowWeeklyPaceMarker = "statuslineShowWeeklyPaceMarker"
        static let statuslineShowWeeklyResetTime = "statuslineShowWeeklyResetTime"
        static let statuslineShowWeeklyLabel = "statuslineShowWeeklyLabel"
        static let statuslineShowExtraUsage = "statuslineShowExtraUsage"
        static let statuslineShowCache = "statuslineShowCache"
        static let statuslineShowFable = "statuslineShowFable"
        static let statuslineShowEffort = "statuslineShowEffort"
        static let statuslineColorMode = "statuslineColorMode"
        static let statuslineSingleColorHex = "statuslineSingleColorHex"
        static let statuslineElementColors = "statuslineElementColors"

        // Setup State
        static let hasCompletedSetup = "hasCompletedSetup"
        static let hasShownWizardOnce = "hasShownWizardOnce"

        // GitHub Star Tracking
        static let firstLaunchDate = "firstLaunchDate"
        static let lastGitHubStarPromptDate = "lastGitHubStarPromptDate"
        static let hasStarredGitHub = "hasStarredGitHub"
        static let neverShowGitHubPrompt = "neverShowGitHubPrompt"

        // Feedback Prompt Tracking
        static let lastFeedbackPromptDate = "lastFeedbackPromptDate"
        static let hasSubmittedFeedback = "hasSubmittedFeedback"
        static let neverShowFeedbackPrompt = "neverShowFeedbackPrompt"

        // Debug Settings
        static let debugAPILoggingEnabled = "debugAPILoggingEnabled"

        // Keyboard Shortcuts
        static let shortcutTogglePopover = "shortcutTogglePopover"
        static let shortcutRefresh = "shortcutRefresh"
        static let shortcutOpenSettings = "shortcutOpenSettings"
        static let shortcutNextProfile = "shortcutNextProfile"

        // Auto-Switch Profile
        static let autoSwitchProfileEnabled = "autoSwitchProfileEnabled"

        // Popover Settings
        static let popoverShowRemainingTime = "popoverShowRemainingTime" // legacy bool key
        static let popoverTimeDisplay = "popoverTimeDisplay"
        static let popoverHiddenModelRows = "popoverHiddenModelRows"
        static let timeFormatPreference = "timeFormatPreference"

        // Provider → profiles
        static let primaryProvider = "primaryProvider"
        static let providerIconConfigs = "providerIconConfigs"
        static let providerProfilesMigrationCompleted = "providerProfilesMigrationCompleted_v1"
        static let shownProviders = "shownProviders"
        static let multiDisplayEveryProfile = "multiDisplayEveryProfile"
        static let shownProvidersMigrationCompleted = "shownProvidersMigrationCompleted_v1"
    }

    /// `defaults` is injectable for tests; the app uses `.standard`.
    init(defaults: UserDefaults = .standard) {
        // Use standard UserDefaults (app container)
        self.defaults = defaults
        LoggingService.shared.log("SharedDataStore: Using standard app container storage")
    }

    // MARK: - Language & Localization

    // MARK: - Support Reminder

    func loadSupportReminderLastShownAt() -> Date? {
        defaults.object(forKey: Keys.supportReminderLastShownAt) as? Date
    }

    func saveSupportReminderLastShownAt(_ date: Date) {
        defaults.set(date, forKey: Keys.supportReminderLastShownAt)
    }

    /// First-launch timestamp, recorded lazily on first access so existing
    /// installs start their clock at update time rather than showing at once.
    func supportReminderFirstLaunchAt() -> Date {
        if let date = defaults.object(forKey: Keys.supportReminderFirstLaunchAt) as? Date {
            return date
        }
        let now = Date()
        defaults.set(now, forKey: Keys.supportReminderFirstLaunchAt)
        return now
    }

    func saveLanguageCode(_ code: String) {
        defaults.set(code, forKey: Keys.languageCode)
    }

    func loadLanguageCode() -> String? {
        return defaults.string(forKey: Keys.languageCode)
    }

    // MARK: - Claude Code Notch HUD

    func saveNotchHUDEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Constants.UserDefaultsKeys.notchHUDEnabled)
    }

    func loadNotchHUDEnabled() -> Bool {
        // Default false: enabling installs hooks into ~/.claude/settings.json,
        // which must be an explicit user choice.
        return defaults.bool(forKey: Constants.UserDefaultsKeys.notchHUDEnabled)
    }

    func saveNotchHUDAutoHide(_ autoHide: Bool) {
        defaults.set(autoHide, forKey: Constants.UserDefaultsKeys.notchHUDAutoHide)
    }

    func loadNotchHUDAutoHide() -> Bool {
        if defaults.object(forKey: Constants.UserDefaultsKeys.notchHUDAutoHide) == nil {
            return true
        }
        return defaults.bool(forKey: Constants.UserDefaultsKeys.notchHUDAutoHide)
    }

    /// Random URL path segment embedded in installed hook URLs so unrelated
    /// local processes can't spoof session events. Generated once.
    func notchHUDPathToken() -> String {
        if let token = defaults.string(forKey: Constants.UserDefaultsKeys.notchHUDPathToken),
           !token.isEmpty {
            return token
        }
        let token = String(UUID().uuidString.prefix(8)).lowercased()
        defaults.set(token, forKey: Constants.UserDefaultsKeys.notchHUDPathToken)
        return token
    }

    // MARK: - Keep Awake

    func saveKeepAwakeAutoEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Constants.UserDefaultsKeys.keepAwakeAutoEnabled)
    }

    func loadKeepAwakeAutoEnabled() -> Bool {
        // Default false: nothing is active until the user's first click on the
        // popover button (or the settings toggle), which enables auto mode and
        // installs the hooks — that click is the explicit opt-in. Once turned
        // off, it stays off until turned back on.
        return defaults.bool(forKey: Constants.UserDefaultsKeys.keepAwakeAutoEnabled)
    }

    func saveKeepAwakeSleepMode(_ rawValue: String) {
        defaults.set(rawValue, forKey: Constants.UserDefaultsKeys.keepAwakeSleepMode)
    }

    func loadKeepAwakeSleepMode() -> String? {
        return defaults.string(forKey: Constants.UserDefaultsKeys.keepAwakeSleepMode)
    }

    /// Default manual keep-awake duration in seconds. 0 means indefinite.
    func saveKeepAwakeDefaultDuration(_ duration: TimeInterval) {
        defaults.set(duration, forKey: Constants.UserDefaultsKeys.keepAwakeDefaultDuration)
    }

    func loadKeepAwakeDefaultDuration() -> TimeInterval {
        return defaults.double(forKey: Constants.UserDefaultsKeys.keepAwakeDefaultDuration)
    }

    /// How long auto mode keeps the Mac awake after Claude Code goes idle.
    func saveKeepAwakeAutoGracePeriod(_ period: TimeInterval) {
        defaults.set(period, forKey: Constants.UserDefaultsKeys.keepAwakeAutoGracePeriod)
    }

    /// Shortest (and default) grace period. A session with no hook events for two
    /// minutes is dropped from the session store, which happens during any long
    /// build or command, so a shorter grace would let the Mac sleep mid-task.
    static let keepAwakeMinimumGracePeriod: TimeInterval = 15 * 60

    func loadKeepAwakeAutoGracePeriod() -> TimeInterval {
        guard defaults.object(forKey: Constants.UserDefaultsKeys.keepAwakeAutoGracePeriod) != nil else {
            return Self.keepAwakeMinimumGracePeriod
        }
        return max(Self.keepAwakeMinimumGracePeriod,
                   defaults.double(forKey: Constants.UserDefaultsKeys.keepAwakeAutoGracePeriod))
    }

    // MARK: - Statusline Configuration

    func saveStatuslineShowModel(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowModel)
    }

    func loadStatuslineShowModel() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowModel) == nil {
            return true  // Default to true (checked)
        }
        return defaults.bool(forKey: Keys.statuslineShowModel)
    }

    func saveStatuslineShowDirectory(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowDirectory)
    }

    func loadStatuslineShowDirectory() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowDirectory) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowDirectory)
    }

    func saveStatuslineShowBranch(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowBranch)
    }

    func loadStatuslineShowBranch() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowBranch) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowBranch)
    }

    func saveStatuslineShowUsage(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowUsage)
    }

    func loadStatuslineShowUsage() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowUsage) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowUsage)
    }

    func saveStatuslineShowProgressBar(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowProgressBar)
    }

    func loadStatuslineShowProgressBar() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowProgressBar) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowProgressBar)
    }

    func saveStatuslineShowResetTime(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowResetTime)
    }

    func loadStatuslineShowResetTime() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowResetTime) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowResetTime)
    }

    func saveStatuslineShowContext(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowContext)
    }

    func loadStatuslineShowContext() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowContext) == nil {
            return true  // Default to true (checked)
        }
        return defaults.bool(forKey: Keys.statuslineShowContext)
    }

    func saveStatuslineContextAsTokens(_ asTokens: Bool) {
        defaults.set(asTokens, forKey: Keys.statuslineContextAsTokens)
    }

    func loadStatuslineContextAsTokens() -> Bool {
        if defaults.object(forKey: Keys.statuslineContextAsTokens) == nil {
            return false  // Default to false (percentage)
        }
        return defaults.bool(forKey: Keys.statuslineContextAsTokens)
    }

    func saveStatuslineShowProfile(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowProfile)
    }

    func loadStatuslineShowProfile() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowProfile) == nil {
            return false  // Default to false (new feature)
        }
        return defaults.bool(forKey: Keys.statuslineShowProfile)
    }

    func saveStatuslineShowPaceMarker(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowPaceMarker)
    }

    func loadStatuslineShowPaceMarker() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowPaceMarker) == nil {
            return true  // Default to true
        }
        return defaults.bool(forKey: Keys.statuslineShowPaceMarker)
    }

    func saveStatuslinePaceMarkerStepColors(_ useStepColors: Bool) {
        defaults.set(useStepColors, forKey: Keys.statuslinePaceMarkerStepColors)
    }

    func loadStatuslinePaceMarkerStepColors() -> Bool {
        if defaults.object(forKey: Keys.statuslinePaceMarkerStepColors) == nil {
            return false
        }
        return defaults.bool(forKey: Keys.statuslinePaceMarkerStepColors)
    }

    func saveStatuslineShowContextLabel(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowContextLabel)
    }

    func loadStatuslineShowContextLabel() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowContextLabel) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowContextLabel)
    }

    func saveStatuslineUse24HourTime(_ use24Hour: Bool) {
        defaults.set(use24Hour, forKey: Keys.statuslineUse24HourTime)
    }

    func loadStatuslineUse24HourTime() -> Bool {
        return defaults.bool(forKey: Keys.statuslineUse24HourTime)
    }

    func saveStatuslineShowUsageLabel(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowUsageLabel)
    }

    func loadStatuslineShowUsageLabel() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowUsageLabel) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowUsageLabel)
    }

    func saveStatuslineShowResetLabel(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowResetLabel)
    }

    func loadStatuslineShowResetLabel() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowResetLabel) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowResetLabel)
    }

    func saveStatuslineShowWeekly(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowWeekly)
    }

    func loadStatuslineShowWeekly() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowWeekly) == nil {
            return false
        }
        return defaults.bool(forKey: Keys.statuslineShowWeekly)
    }

    func saveStatuslineShowWeeklyBar(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowWeeklyBar)
    }

    func loadStatuslineShowWeeklyBar() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowWeeklyBar) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowWeeklyBar)
    }

    func saveStatuslineShowWeeklyPaceMarker(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowWeeklyPaceMarker)
    }

    func loadStatuslineShowWeeklyPaceMarker() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowWeeklyPaceMarker) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowWeeklyPaceMarker)
    }

    func saveStatuslineShowWeeklyResetTime(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowWeeklyResetTime)
    }

    func loadStatuslineShowWeeklyResetTime() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowWeeklyResetTime) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowWeeklyResetTime)
    }

    func saveStatuslineShowWeeklyLabel(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowWeeklyLabel)
    }

    func loadStatuslineShowWeeklyLabel() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowWeeklyLabel) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.statuslineShowWeeklyLabel)
    }

    func saveStatuslineShowExtraUsage(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowExtraUsage)
    }

    func loadStatuslineShowExtraUsage() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowExtraUsage) == nil {
            return false
        }
        return defaults.bool(forKey: Keys.statuslineShowExtraUsage)
    }

    func saveStatuslineShowFable(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowFable)
    }

    /// Off unless the user turned it on.
    func loadStatuslineShowFable() -> Bool {
        defaults.bool(forKey: Keys.statuslineShowFable)
    }

    /// Statusline: the session's live reasoning effort next to the model (#376).
    func saveStatuslineShowEffort(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowEffort)
    }

    /// Off unless the user turned it on.
    func loadStatuslineShowEffort() -> Bool {
        defaults.bool(forKey: Keys.statuslineShowEffort)
    }

    func saveStatuslineShowCache(_ show: Bool) {
        defaults.set(show, forKey: Keys.statuslineShowCache)
    }

    func loadStatuslineShowCache() -> Bool {
        if defaults.object(forKey: Keys.statuslineShowCache) == nil {
            return false
        }
        return defaults.bool(forKey: Keys.statuslineShowCache)
    }

    func saveStatuslineColorMode(_ mode: StatuslineColorMode) {
        defaults.set(mode.rawValue, forKey: Keys.statuslineColorMode)
    }

    func loadStatuslineColorMode() -> StatuslineColorMode {
        guard let raw = defaults.string(forKey: Keys.statuslineColorMode),
              let mode = StatuslineColorMode(rawValue: raw) else {
            return .colored
        }
        return mode
    }

    func saveStatuslineSingleColorHex(_ hex: String) {
        defaults.set(hex, forKey: Keys.statuslineSingleColorHex)
    }

    func loadStatuslineSingleColorHex() -> String {
        return defaults.string(forKey: Keys.statuslineSingleColorHex) ?? "#00BFFF"
    }

    /// Persists per-element color configuration as JSON data.
    /// - Parameter colors: The element colors to save.
    func saveStatuslineElementColors(_ colors: StatuslineElementColors) {
        if let data = try? JSONEncoder().encode(colors) {
            defaults.set(data, forKey: Keys.statuslineElementColors)
        }
    }

    /// Loads per-element color configuration. Returns defaults matching the ANSI
    /// `.colored` palette if no configuration has been saved yet.
    func loadStatuslineElementColors() -> StatuslineElementColors {
        guard let data = defaults.data(forKey: Keys.statuslineElementColors),
              let colors = try? JSONDecoder().decode(StatuslineElementColors.self, from: data) else {
            return StatuslineElementColors()
        }
        return colors
    }

    // MARK: - Setup State

    func saveHasCompletedSetup(_ completed: Bool) {
        defaults.set(completed, forKey: Keys.hasCompletedSetup)
    }

    func hasCompletedSetup() -> Bool {
        // Check if flag is set
        if defaults.bool(forKey: Keys.hasCompletedSetup) {
            return true
        }

        // Also check if session key file exists as fallback (legacy)
        let sessionKeyPath = Constants.ClaudePaths.homeDirectory
            .appendingPathComponent(".claude-session-key")

        if FileManager.default.fileExists(atPath: sessionKeyPath.path) {
            // Auto-mark as complete if session key exists
            saveHasCompletedSetup(true)
            return true
        }

        return false
    }

    func hasShownWizardOnce() -> Bool {
        return defaults.bool(forKey: Keys.hasShownWizardOnce)
    }

    func markWizardShown() {
        defaults.set(true, forKey: Keys.hasShownWizardOnce)
    }

    // MARK: - GitHub Star Prompt Tracking

    func saveFirstLaunchDate(_ date: Date) {
        defaults.set(date, forKey: Keys.firstLaunchDate)
    }

    func loadFirstLaunchDate() -> Date? {
        return defaults.object(forKey: Keys.firstLaunchDate) as? Date
    }

    func saveLastGitHubStarPromptDate(_ date: Date) {
        defaults.set(date, forKey: Keys.lastGitHubStarPromptDate)
    }

    func loadLastGitHubStarPromptDate() -> Date? {
        return defaults.object(forKey: Keys.lastGitHubStarPromptDate) as? Date
    }

    func saveHasStarredGitHub(_ starred: Bool) {
        defaults.set(starred, forKey: Keys.hasStarredGitHub)
    }

    func loadHasStarredGitHub() -> Bool {
        return defaults.bool(forKey: Keys.hasStarredGitHub)
    }

    func saveNeverShowGitHubPrompt(_ neverShow: Bool) {
        defaults.set(neverShow, forKey: Keys.neverShowGitHubPrompt)
    }

    func loadNeverShowGitHubPrompt() -> Bool {
        return defaults.bool(forKey: Keys.neverShowGitHubPrompt)
    }

    func shouldShowGitHubStarPrompt() -> Bool {
        // Don't show if user said "don't ask again"
        if loadNeverShowGitHubPrompt() {
            return false
        }

        // Don't show if user already starred
        if loadHasStarredGitHub() {
            return false
        }

        let now = Date()

        // Check if we have a first launch date
        guard let firstLaunch = loadFirstLaunchDate() else {
            // If no first launch date, save it now and don't show prompt yet
            saveFirstLaunchDate(now)
            return false
        }

        // Check if it's been at least 1 day since first launch
        let timeSinceFirstLaunch = now.timeIntervalSince(firstLaunch)
        if timeSinceFirstLaunch < Constants.GitHubPromptTiming.initialDelay {
            return false
        }

        // Check if we've ever shown the prompt before
        guard let lastPrompt = loadLastGitHubStarPromptDate() else {
            // Never shown before, and it's been 1+ days since first launch
            return true
        }

        // Has been shown before - check if enough time has passed for a reminder
        let timeSinceLastPrompt = now.timeIntervalSince(lastPrompt)
        return timeSinceLastPrompt >= Constants.GitHubPromptTiming.reminderInterval
    }

    // MARK: - Feedback Prompt Tracking

    func saveLastFeedbackPromptDate(_ date: Date) {
        defaults.set(date, forKey: Keys.lastFeedbackPromptDate)
    }

    func loadLastFeedbackPromptDate() -> Date? {
        return defaults.object(forKey: Keys.lastFeedbackPromptDate) as? Date
    }

    func saveHasSubmittedFeedback(_ submitted: Bool) {
        defaults.set(submitted, forKey: Keys.hasSubmittedFeedback)
    }

    func loadHasSubmittedFeedback() -> Bool {
        return defaults.bool(forKey: Keys.hasSubmittedFeedback)
    }

    func saveNeverShowFeedbackPrompt(_ neverShow: Bool) {
        defaults.set(neverShow, forKey: Keys.neverShowFeedbackPrompt)
    }

    func loadNeverShowFeedbackPrompt() -> Bool {
        return defaults.bool(forKey: Keys.neverShowFeedbackPrompt)
    }

    func shouldShowFeedbackPrompt() -> Bool {
        if loadNeverShowFeedbackPrompt() { return false }
        if loadHasSubmittedFeedback() { return false }

        guard let firstLaunch = loadFirstLaunchDate() else { return false }

        let now = Date()
        let timeSinceFirstLaunch = now.timeIntervalSince(firstLaunch)
        if timeSinceFirstLaunch < Constants.FeedbackPromptTiming.initialDelay {
            return false
        }

        guard let lastPrompt = loadLastFeedbackPromptDate() else {
            return true
        }

        let timeSinceLastPrompt = now.timeIntervalSince(lastPrompt)
        return timeSinceLastPrompt >= Constants.FeedbackPromptTiming.reminderInterval
    }

    func resetFeedbackPromptForTesting() {
        defaults.removeObject(forKey: Keys.lastFeedbackPromptDate)
        defaults.removeObject(forKey: Keys.hasSubmittedFeedback)
        defaults.removeObject(forKey: Keys.neverShowFeedbackPrompt)
    }

    // MARK: - Debug Settings

    func saveDebugAPILoggingEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.debugAPILoggingEnabled)
    }

    func loadDebugAPILoggingEnabled() -> Bool {
        return defaults.bool(forKey: Keys.debugAPILoggingEnabled)
    }

    // MARK: - Keyboard Shortcuts

    private func shortcutKey(for action: ShortcutAction) -> String {
        switch action {
        case .togglePopover: return Keys.shortcutTogglePopover
        case .refresh: return Keys.shortcutRefresh
        case .openSettings: return Keys.shortcutOpenSettings
        case .nextProfile: return Keys.shortcutNextProfile
        }
    }

    func saveShortcut(_ combo: KeyCombo?, for action: ShortcutAction) {
        let key = shortcutKey(for: action)
        if let combo = combo {
            if let data = try? JSONEncoder().encode(combo) {
                defaults.set(data, forKey: key)
            }
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    func loadShortcut(for action: ShortcutAction) -> KeyCombo? {
        let key = shortcutKey(for: action)
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(KeyCombo.self, from: data)
    }

    // MARK: - Auto-Switch Profile

    func saveAutoSwitchProfileEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.autoSwitchProfileEnabled)
    }

    func loadAutoSwitchProfileEnabled() -> Bool {
        return defaults.bool(forKey: Keys.autoSwitchProfileEnabled)
    }

    // MARK: - Popover Settings

    /// Model-specific weekly rows the popover can hide (#247). Shown unless hidden.
    enum PopoverModelRow: String, CaseIterable {
        case sonnet, design, fable
    }

    func isPopoverModelRowShown(_ row: PopoverModelRow) -> Bool {
        !(defaults.stringArray(forKey: Keys.popoverHiddenModelRows) ?? []).contains(row.rawValue)
    }

    func setPopoverModelRow(_ row: PopoverModelRow, shown: Bool) {
        var hidden = Set(defaults.stringArray(forKey: Keys.popoverHiddenModelRows) ?? [])
        if shown { hidden.remove(row.rawValue) } else { hidden.insert(row.rawValue) }
        defaults.set(hidden.sorted(), forKey: Keys.popoverHiddenModelRows)
    }

    func savePopoverTimeDisplay(_ display: PopoverTimeDisplay) {
        defaults.set(display.rawValue, forKey: Keys.popoverTimeDisplay)
    }

    func loadPopoverTimeDisplay() -> PopoverTimeDisplay {
        // Check new key first
        if let rawValue = defaults.string(forKey: Keys.popoverTimeDisplay),
           let display = PopoverTimeDisplay(rawValue: rawValue) {
            return display
        }
        // Migrate from old boolean key
        if defaults.object(forKey: Keys.popoverShowRemainingTime) != nil {
            let oldValue = defaults.bool(forKey: Keys.popoverShowRemainingTime)
            let migrated: PopoverTimeDisplay = oldValue ? .remainingTime : .resetTime
            savePopoverTimeDisplay(migrated)
            defaults.removeObject(forKey: Keys.popoverShowRemainingTime)
            return migrated
        }
        return .resetTime
    }

    func saveTimeFormatPreference(_ format: TimeFormatPreference) {
        defaults.set(format.rawValue, forKey: Keys.timeFormatPreference)
    }

    func loadTimeFormatPreference() -> TimeFormatPreference {
        guard let rawValue = defaults.string(forKey: Keys.timeFormatPreference),
              let preference = TimeFormatPreference(rawValue: rawValue) else {
            return .system
        }
        return preference
    }

    /// Returns whether 24-hour time should be used, resolving the system preference
    func uses24HourTime() -> Bool {
        switch loadTimeFormatPreference() {
        case .system:
            let formatter = DateFormatter()
            formatter.dateStyle = .none
            formatter.timeStyle = .short
            let timeString = formatter.string(from: Date())
            // If the system-formatted time contains AM/PM, it's 12-hour
            return !timeString.contains(formatter.amSymbol) && !timeString.contains(formatter.pmSymbol)
        case .twelveHour:
            return false
        case .twentyFourHour:
            return true
        }
    }

    // MARK: - Provider → profiles

    /// The provider that drives the single-mode menu bar item, the
    /// next-profile shortcut and `ProfileManager.activeProfile`. Nil when never
    /// stored or when the stored value is unknown to this build.
    func loadStoredPrimaryProvider() -> Provider? {
        defaults.string(forKey: Keys.primaryProvider).flatMap(Provider.init(rawValue:))
    }

    func loadPrimaryProvider() -> Provider {
        loadStoredPrimaryProvider() ?? .anthropic
    }

    func savePrimaryProvider(_ provider: Provider) {
        defaults.set(provider.rawValue, forKey: Keys.primaryProvider)
    }

    /// Menu bar icon configuration per provider. Malformed data or unknown
    /// providers are ignored (the profile's own iconConfig is the fallback).
    func loadProviderIconConfigs() -> [Provider: MenuBarIconConfiguration] {
        guard let data = defaults.data(forKey: Keys.providerIconConfigs) else { return [:] }
        return Self.decodeProviderIconConfigs(data)
    }

    static func decodeProviderIconConfigs(_ data: Data) -> [Provider: MenuBarIconConfiguration] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            LoggingService.shared.logWarning("SharedDataStore: providerIconConfigs is malformed; ignoring")
            return [:]
        }
        var result: [Provider: MenuBarIconConfiguration] = [:]
        for (key, value) in object {
            guard let provider = Provider(rawValue: key),
                  JSONSerialization.isValidJSONObject(value),
                  let raw = try? JSONSerialization.data(withJSONObject: value),
                  let config = try? JSONDecoder().decode(MenuBarIconConfiguration.self, from: raw) else { continue }
            result[provider] = config
        }
        return result
    }

    func loadIconConfig(for provider: Provider) -> MenuBarIconConfiguration? {
        loadProviderIconConfigs()[provider]
    }

    func saveIconConfig(_ config: MenuBarIconConfiguration, for provider: Provider) {
        var object = (defaults.data(forKey: Keys.providerIconConfigs))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        guard let encoded = try? JSONEncoder().encode(config),
              let value = try? JSONSerialization.jsonObject(with: encoded) else { return }
        object[provider.rawValue] = value
        if let data = try? JSONSerialization.data(withJSONObject: object) {
            defaults.set(data, forKey: Keys.providerIconConfigs)
        }
    }

    func loadProviderProfilesMigrationCompleted() -> Bool {
        defaults.bool(forKey: Keys.providerProfilesMigrationCompleted)
    }

    func saveProviderProfilesMigrationCompleted(_ done: Bool) {
        defaults.set(done, forKey: Keys.providerProfilesMigrationCompleted)
    }

    /// Ordered providers shown as menu bar items in multi mode. Nil when never
    /// stored; unknown raw values are dropped.
    func loadStoredShownProviders() -> [Provider]? {
        guard let raw = defaults.array(forKey: Keys.shownProviders) as? [String] else { return nil }
        var seen = Set<Provider>()
        return raw.compactMap(Provider.init(rawValue:)).filter { seen.insert($0).inserted }
    }

    func saveShownProviders(_ providers: [Provider]) {
        defaults.set(providers.map(\.rawValue), forKey: Keys.shownProviders)
    }

    /// Multi mode shows every selected profile (several of one provider side by
    /// side) instead of one item per provider. `nil` until decided on first launch.
    func loadMultiDisplayEveryProfile() -> Bool? {
        defaults.object(forKey: Keys.multiDisplayEveryProfile) as? Bool
    }

    func saveMultiDisplayEveryProfile(_ on: Bool) {
        defaults.set(on, forKey: Keys.multiDisplayEveryProfile)
    }

    func loadShownProvidersMigrationCompleted() -> Bool {
        defaults.bool(forKey: Keys.shownProvidersMigrationCompleted)
    }

    func saveShownProvidersMigrationCompleted(_ done: Bool) {
        defaults.set(done, forKey: Keys.shownProvidersMigrationCompleted)
    }

    // MARK: - Testing Helpers

    func resetGitHubStarPromptForTesting() {
        defaults.removeObject(forKey: Keys.firstLaunchDate)
        defaults.removeObject(forKey: Keys.lastGitHubStarPromptDate)
        defaults.removeObject(forKey: Keys.hasStarredGitHub)
        defaults.removeObject(forKey: Keys.neverShowGitHubPrompt)
    }
}
