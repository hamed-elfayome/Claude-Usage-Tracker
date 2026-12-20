//
//  Notification+Extensions.swift
//  Claude Usage
//
//  Created by Claude Code on 2025-12-20.
//

import Foundation

extension Notification.Name {
    /// Posted when the menu bar icon configuration changes (metrics enabled/disabled, order, styling, etc.)
    static let menuBarIconConfigChanged = Notification.Name("menuBarIconConfigChanged")

    /// Posted when credentials are added, removed, or changed (Claude.ai or API Console)
    static let credentialsChanged = Notification.Name("credentialsChanged")

    /// Posted when the setup wizard should be shown manually (for testing)
    static let showSetupWizard = Notification.Name("showSetupWizard")

    /// Posted when the display mode changes (single/multi profile)
    static let displayModeChanged = Notification.Name("displayModeChanged")

    /// Posted when multi-profile visual config changes (icon style, show week, labels, etc.)
    /// Unlike displayModeChanged, this does NOT recreate status items — only updates their icons.
    static let multiProfileConfigChanged = Notification.Name("multiProfileConfigChanged")

    /// Posted when auto-switch profile is triggered (for UI reactivity)
    static let autoSwitchProfileTriggered = Notification.Name("autoSwitchProfileTriggered")

    /// Posted when a Claude Code notch HUD setting is toggled (enabled/auto-hide)
    static let notchHUDSettingChanged = Notification.Name("notchHUDSettingChanged")

    /// Posted when a Keep Awake setting changes (auto mode, sleep mode, grace period)
    static let keepAwakeSettingChanged = Notification.Name("keepAwakeSettingChanged")

    /// Posted when a Notify! setting is saved: the device link, a surface
    /// switch, or the gauge selection. The publish driver holds those outside
    /// published state, so this is the only way it hears about a change.
    static let notifySettingsChanged = Notification.Name("notifySettingsChanged")
}
