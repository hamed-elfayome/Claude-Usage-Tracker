import Cocoa
import SwiftUI
import UserNotifications

class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var menuBarManager: MenuBarManager?
    private var setupWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hosted unit tests must not start timers, sync credentials, or contact accounts.
        guard NSClassFromString("XCTestCase") == nil else { return }

        // macOS only stops a second launch of the same copy. A second copy
        // (an installed build next to one run from Xcode, or an old build left
        // as a login item) would poll the same account, rewrite the same
        // history file and fight over the notch hook port.
        if let running = otherRunningInstance() {
            LoggingService.shared.log("Another instance is already running (pid \(running.processIdentifier)); quitting")
            NSApp.terminate(nil)
            return
        }

        prepareApplication()

        // Always create the menu bar manager up front. On macOS Tahoe the setup
        // wizard window may fail to display (see #197), and if the manager was
        // only instantiated inside the wizard's close handler the menu bar icon
        // would never appear. Creating it here guarantees the app has a working
        // `menuBarManager` reference even if the wizard never visibly opens.
        menuBarManager = MenuBarManager()

        // Start 24-hour heartbeat ping to track active app usage
        HeartbeatService.shared.start()

        // Keep Awake: manages the power assertion for manual and auto mode.
        KeepAwakeService.shared.start()

        // Claude Code notch HUD (opt-in): start the hook listener + HUD when
        // enabled, and react to the settings toggle at runtime. Keep Awake's
        // auto mode shares the hook listener, so its toggle re-evaluates too.
        updateNotchHUDServices()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleNotchHUDSettingChanged),
            name: .notchHUDSettingChanged,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeepAwakeSettingChanged),
            name: .keepAwakeSettingChanged,
            object: nil
        )

        // Notify! publishing (opt-in): push usage to the user's phone as a Live
        // Activity and two widgets, and react to the settings toggle at runtime.
        updateNotifyPublishing()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleNotifySettingChanged),
            name: .notifySettingsChanged,
            object: nil
        )

        if !shouldShowSetupWizard() {
            // Initialize menu bar with active profile
            menuBarManager?.setup()
        } else {
            showSetupWizardManually()
            // Mark that wizard has been shown once
            SharedDataStore.shared.markWizardShown()
        }

        // Track first launch date for GitHub star prompt
        if SharedDataStore.shared.loadFirstLaunchDate() == nil {
            SharedDataStore.shared.saveFirstLaunchDate(Date())
        }

        // TESTING: Check for launch argument to force GitHub star prompt
        if CommandLine.arguments.contains("--show-github-prompt") {
            SharedDataStore.shared.resetGitHubStarPromptForTesting()
            SharedDataStore.shared.saveFirstLaunchDate(Date().addingTimeInterval(-2 * 24 * 60 * 60))
        }

        // TESTING: Check for launch argument to force feedback prompt
        if CommandLine.arguments.contains("--show-feedback-prompt") {
            SharedDataStore.shared.resetFeedbackPromptForTesting()
            SharedDataStore.shared.saveFirstLaunchDate(Date().addingTimeInterval(-8 * 24 * 60 * 60))
        }

        // Check if we should show GitHub star prompt (with a slight delay to not interrupt app startup)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            if SharedDataStore.shared.shouldShowGitHubStarPrompt() {
                self?.menuBarManager?.showGitHubStarPrompt()
            }
        }

        // Check if we should show feedback prompt (after GitHub prompt, avoid overlap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            if SharedDataStore.shared.shouldShowFeedbackPrompt() {
                self?.menuBarManager?.showFeedbackPrompt()
            }
        }

        // Headless support: delayed retry for Remote Desktop scenarios
        // If status bar failed to initialize (headless Mac), retry after a delay when displays connect
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self = self else { return }

            // Only retry if we have screens now but status bar failed
            if !NSScreen.screens.isEmpty && self.menuBarManager?.hasValidStatusBar() == false {
                LoggingService.shared.log("AppDelegate: Delayed retry of status bar setup (headless support)")
                self.menuBarManager?.setup()
            }
        }
    }

    private func prepareApplication() {
        // Disable window restoration for menu bar app
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")

        // Set app icon early for Stage Manager and windows
        if let appIcon = NSImage(named: "AppIcon") {
            NSApp.applicationIconImage = appIcon
        }

        // Hide dock icon (menu bar app only)
        NSApp.setActivationPolicy(.accessory)

        // Load profiles into ProfileManager (synchronously)
        ProfileManager.shared.loadProfiles()

        // Regenerate installed statusline scripts so they pick up format changes
        // across app updates and re-embed fresh Cloudflare clearance cookies.
        try? StatuslineService.shared.updateScriptsIfInstalled()

        // Initialize update manager to enable automatic update checks
        _ = UpdateManager.shared

        // Monthly support reminder (first check is delayed past startup)
        SupportReminderService.shared.start()

        // Request notification permissions
        requestNotificationPermissions()

        // Listen for manual wizard trigger (for testing)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleShowSetupWizard),
            name: .showSetupWizard,
            object: nil
        )
    }

    /// Another running copy of the app, if any. Debug builds and test hosts
    /// are exempt so development can go on beside an installed copy.
    private func otherRunningInstance() -> NSRunningApplication? {
        #if DEBUG
        return nil
        #else
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              let bundleID = Bundle.main.bundleIdentifier else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first { $0.processIdentifier != ownPID && !$0.isTerminated }
        #endif
    }

    private func requestNotificationPermissions() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            // Silently request permissions
        }
    }

    private func shouldShowSetupWizard() -> Bool {
        // FORCE SHOW wizard on very first app launch (one-time)
        // This ensures users see the migration option if they have old data
        if !SharedDataStore.shared.hasShownWizardOnce() {
            LoggingService.shared.log("AppDelegate: First launch - forcing wizard to show migration option")
            return true
        }

        // After first launch, use normal checks:

        // activeProfile will always exist after loadProfiles() is called
        // (ProfileManager creates a default profile if none exist)
        guard let activeProfile = ProfileManager.shared.activeProfile else {
            return true  // Safety fallback, should never happen
        }

        // If profile already has any credentials, skip wizard
        if activeProfile.hasAnyCredentials {
            return false
        }

        // Check if valid CLI credentials exist in system Keychain
        // (Claude Code specific — only relevant for providers with CLI sync)
        if activeProfile.provider.descriptor.capabilities.cliAccountSync,
           hasValidSystemCLICredentials() {
            LoggingService.shared.log("AppDelegate: Found valid CLI credentials, skipping wizard")
            return false
        }

        // No credentials found - show wizard
        return true
    }

    /// Checks if valid Claude Code CLI credentials exist in system Keychain
    private func hasValidSystemCLICredentials() -> Bool {
        do {
            // Attempt to read credentials from system Keychain
            guard let jsonData = try ClaudeCodeSyncService.shared.readSystemCredentials() else {
                LoggingService.shared.log("AppDelegate: No CLI credentials found in system Keychain")
                return false
            }

            // Validate: not expired
            if ClaudeCodeSyncService.shared.isTokenExpired(jsonData) {
                LoggingService.shared.log("AppDelegate: CLI credentials found but expired")
                return false
            }

            // Validate: has valid access token
            guard ClaudeCodeSyncService.shared.extractAccessToken(from: jsonData) != nil else {
                LoggingService.shared.log("AppDelegate: CLI credentials found but missing access token")
                return false
            }

            LoggingService.shared.log("AppDelegate: Valid CLI credentials found in system Keychain")
            return true

        } catch {
            LoggingService.shared.logError("AppDelegate: Failed to check CLI credentials", error: error)
            return false
        }
    }

    /// Handles notification to show setup wizard
    @objc private func handleShowSetupWizard() {
        LoggingService.shared.log("AppDelegate: Received showSetupWizard notification")
        showSetupWizardManually()
    }

    /// Shows the setup wizard window (can be called manually for testing)
    func showSetupWizardManually() {
        LoggingService.shared.log("AppDelegate: showSetupWizardManually called")

        // Temporarily show dock icon for the setup window
        NSApp.setActivationPolicy(.regular)
        LoggingService.shared.log("AppDelegate: Set activation policy to regular")

        let setupView = SetupWizardView()
        let hostingController = NSHostingController(rootView: setupView)
        LoggingService.shared.log("AppDelegate: Created hosting controller")

        let window = NSWindow(contentViewController: hostingController)
        window.title = "Claude Usage Tracker Setup"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        LoggingService.shared.log("AppDelegate: Window created and made key")

        // Hide dock icon again when setup window closes
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            NSApp.setActivationPolicy(.accessory)
            self?.setupWindow = nil

            // Initialize status bar after setup completes. `menuBarManager` is
            // now always created in `applicationDidFinishLaunching`, so we only
            // need to call `setup()` if the status bar hasn't been configured yet.
            if self?.menuBarManager?.hasValidStatusBar() != true {
                self?.menuBarManager?.setup()
            }
        }

        setupWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard NSClassFromString("XCTestCase") == nil else { return }

        // Cleanup
        KeepAwakeService.shared.stop()
        NotchHookServer.shared.stop()
        NotchHUDController.shared.stop()
        NotifyPublishDriver.shared.stop()
        menuBarManager?.cleanup()
    }

    // MARK: - Claude Code Notch HUD / Keep Awake hook plumbing

    @objc private func handleNotchHUDSettingChanged() {
        updateNotchHUDServices()
    }

    @objc private func handleKeepAwakeSettingChanged() {
        updateNotchHUDServices()
        KeepAwakeService.shared.settingsChanged()
    }

    /// The hook listener (and session store lifecycle) is shared between the
    /// notch HUD and Keep Awake's auto mode: it runs while EITHER feature
    /// needs session events. The HUD window itself stays gated on its own toggle.
    private func updateNotchHUDServices() {
        let hudEnabled = SharedDataStore.shared.loadNotchHUDEnabled()
        let hooksNeeded = hudEnabled || SharedDataStore.shared.loadKeepAwakeAutoEnabled()

        if hooksNeeded {
            NotchHookServer.shared.start()
            NotchSessionStore.shared.startStaleSweep()
            // Self-heal hook config drift (e.g. legacy entries from an old build).
            if NotchHookInstaller.shared.checkStatus() != .installed {
                NotchHookInstaller.shared.install()
            }
        } else {
            NotchHookServer.shared.stop()
            NotchSessionStore.shared.reset()
        }

        if hudEnabled {
            NotchHUDController.shared.start()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--mock-notch") {
                NotchHUDController.shared.injectMockSessions()
            }
            #endif
        } else {
            NotchHUDController.shared.stop()
        }
    }

    /// Opening the app again (Finder, Spotlight, Launchpad) while it runs opens
    /// Settings. Without this, a menu bar item the user removed with Command-drag,
    /// or that macOS hides, left no way back into the app (#346). Unconditional:
    /// the notch HUD or a detached popover count as visible windows too.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        menuBarManager?.openSettings()
        return true
    }

    // MARK: - Notify!

    @objc private func handleNotifySettingChanged() {
        updateNotifyPublishing()
    }

    /// Brings publishing up and down with the master switch. The driver's own
    /// `start()` and `stop()` are idempotent, so this is safe to call on every
    /// save, including the ones that only changed a surface toggle.
    private func updateNotifyPublishing() {
        if NotifySettingsStore.shared.isEnabled() {
            NotifyPublishDriver.shared.start()
        } else {
            NotifyPublishDriver.shared.stop()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running even if all windows are closed
        return false
    }

    func application(_ application: NSApplication, willEncodeRestorableState coder: NSCoder) {
        // Prevent window restoration state from being saved
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        // Disable state restoration for menu bar app
        return false
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Show notifications even when app is in foreground (menu bar apps are always foreground)
        completionHandler([.banner, .sound])
    }
}
