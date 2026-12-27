//
//  ProfileManager.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-01-07.
//

import Foundation
import Combine

@MainActor
class ProfileManager: ObservableObject {
    static let shared = ProfileManager()

    @Published var profiles: [Profile] = []
    /// The primary provider's active profile (falls back to the first provider
    /// that has one). Kept as a stored property so every existing reader keeps
    /// working; per-provider state lives in `activeProfileIds`.
    @Published var activeProfile: Profile?
    /// One active profile per provider, held at the same time.
    @Published private(set) var activeProfileIds: [Provider: UUID] = [:]
    /// Drives the single-mode menu bar, the next-profile shortcut and `activeProfile`.
    @Published private(set) var primaryProvider: Provider = .anthropic
    /// Providers shown as menu bar items in multi mode, in order.
    @Published private(set) var shownProviders: [Provider] = [.anthropic]

    /// Multi mode shows every profile whose "show in menu bar" flag is set, several
    /// of one provider side by side, instead of one item per provider (the
    /// display before provider profiles; kept for people who track two accounts).
    @Published private(set) var showsEveryProfile = false
    /// The profile the Settings window is editing (picked in its provider →
    /// profile tree). Editing a profile never activates it. Nil means the
    /// primary provider's active profile.
    @Published var settingsProfileId: UUID?

    /// The active profile of the provider whose switch rewrites a CLI login
    /// (`profileSwitching == .cliSwap`): the account that CLI is using now.
    /// Services for that CLI (its API client, the statusline) read this, not
    /// `activeProfile`, which follows the primary provider.
    var cliSwapProfile: Profile? {
        Provider.allCases
            .first { $0.descriptor.capabilities.profileSwitching.swapsCLI && !profiles(for: $0).isEmpty }
            .flatMap { activeProfile(for: $0) }
            ?? activeProfile
    }

    /// The profile per-profile settings views read and write.
    var settingsProfile: Profile? {
        settingsProfileId.flatMap { id in profiles.first { $0.id == id } } ?? activeProfile
    }
    @Published var displayMode: ProfileDisplayMode = .single
    @Published var multiProfileConfig: MultiProfileDisplayConfig = .default
    @Published var isSwitchingProfile: Bool = false

    private let profileStore: ProfileStore
    private let dataStore: SharedDataStore
    /// Whether the manager may touch the system outside its stores: copy the
    /// live Claude Code login into a first default profile, swap CLI logins,
    /// and update the statusline. Tests turn it off.
    private let integratesWithSystem: Bool
    private let cliSyncService = ClaudeCodeSyncService.shared

    private var switchingSemaphore = false

    private convenience init() {
        self.init(profileStore: .shared, dataStore: .shared, integratesWithSystem: true)
    }

    /// For tests: a manager over isolated stores (suite-scoped UserDefaults).
    init(profileStore: ProfileStore, dataStore: SharedDataStore, integratesWithSystem: Bool) {
        self.profileStore = profileStore
        self.dataStore = dataStore
        self.integratesWithSystem = integratesWithSystem
    }

    // MARK: - Initialization

    func loadProfiles() {
        // Before anything saves: a secret-free copy of what the previous
        // version stored, once per app version.
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            profileStore.backupRawProfilesIfNeeded(appVersion: version)
        }

        let result = profileStore.loadProfilesResult()
        profiles = result.profiles
        if profiles.isEmpty, result.hadStoredData, result.failedCount > 0 {
            // Undecodable entries are spliced back on every save, so a default
            // profile can be added without losing them. Data that is not a
            // JSON array can't be spliced: set it aside first.
            LoggingService.shared.logError("ProfileManager: stored profiles could not be decoded; starting with a default profile and keeping the stored data")
            if result.unreadable {
                profileStore.quarantineUnreadableProfiles()
            }
        }

        // Ensure minimum 1 profile
        if profiles.isEmpty {
            let defaultProfile = createDefaultProfile()
            profiles = [defaultProfile]
            profileStore.saveProfiles(profiles)

            // On first launch, try to sync CLI credentials to the new default profile
            if integratesWithSystem {
                syncCLICredentialsToDefaultProfile(defaultProfile.id)
            }
        }

        // Per-provider active profiles (one-time seeding from the legacy single id)
        ProviderProfilesMigration.performIfNeeded(profiles: profiles, profileStore: profileStore, dataStore: dataStore)
        primaryProvider = dataStore.loadPrimaryProvider()
        activeProfileIds = profileStore.loadActiveProfileIds()
        if activeProfileIds.isEmpty,
           let legacyId = profileStore.loadActiveProfileId(),
           let legacy = profiles.first(where: { $0.id == legacyId }) {
            activeProfileIds[legacy.provider] = legacy.id
        }
        // This build always writes the legacy id as the resolved activeProfile,
        // so a legacy id that disagrees with the map was set by an older build
        // (downgrade, switch, re-upgrade): adopt it, like that build's global switch.
        if let legacyId = profileStore.loadActiveProfileId(),
           let legacy = profiles.first(where: { $0.id == legacyId }),
           activeProfileIds[legacy.provider] != legacyId,
           dataStore.loadProviderProfilesMigrationCompleted() {
            LoggingService.shared.log("ProfileManager: adopting the active profile an older version selected")
            activeProfileIds[legacy.provider] = legacyId
            profileStore.saveActiveProfileIds(activeProfileIds)
            primaryProvider = legacy.provider
            dataStore.savePrimaryProvider(legacy.provider)
        }
        normalizeActiveProfileIds()
        applyProviderIconConfigs()

        // Multi-mode menu bar: which providers get an item (one-time seeding
        // from the per-profile isSelectedForDisplay flags)
        if !dataStore.loadShownProvidersMigrationCompleted() {
            let seeded = ProviderProfilesMigration.seedShownProviders(profiles: profiles, primary: primaryProvider)
            dataStore.saveShownProviders(seeded)
            if dataStore.loadStoredShownProviders() == seeded {
                dataStore.saveShownProvidersMigrationCompleted(true)
                LoggingService.shared.log("ProfileManager: seeded \(seeded.count) shown provider(s)")
            }
        }
        shownProviders = dataStore.loadStoredShownProviders().flatMap { $0.isEmpty ? nil : $0 } ?? [primaryProvider]
        // Decided once, BEFORE the first sync can rewrite the per-profile flags: a
        // multi-mode setup that shows two profiles of one provider keeps doing so.
        if let decided = dataStore.loadMultiDisplayEveryProfile() {
            showsEveryProfile = decided
        } else {
            let keep = ProviderProfilesMigration.showsSeveralProfilesOfOneProvider(
                profiles: profiles, multiMode: profileStore.loadDisplayMode() == .multi)
            dataStore.saveMultiDisplayEveryProfile(keep)
            showsEveryProfile = keep
            if keep {
                LoggingService.shared.log("ProfileManager: keeping side-by-side profiles in multi mode")
            }
        }
        syncDisplaySelection()

        // Resolve the primary provider's active profile
        refreshActiveProfile()
        if let active = activeProfile {
            profileStore.saveActiveProfileId(active.id)
        }

        displayMode = profileStore.loadDisplayMode()
        multiProfileConfig = profileStore.loadMultiProfileConfig()

        LoggingService.shared.log("ProfileManager: Loaded \(profiles.count) profile(s), active: \(activeProfile?.name ?? "none")")
    }

    // MARK: - Profile Operations

    var hasGrokProfile: Bool { profiles.contains { $0.provider == .grok } }

    /// `nil` only for a Grok profile whose CLI directory is missing or already
    /// used by another profile (each Grok account needs its own GROK_HOME).
    @discardableResult
    func createProfile(name: String? = nil, provider: Provider = .anthropic, grokHomePath: String? = nil, copySettingsFrom: Profile? = nil) -> Profile? {
        // A provider that allows one profile never gets a second: hand back the existing one.
        if !provider.descriptor.capabilities.profileSwitching.allowsMultipleProfiles,
           let existing = profiles.first(where: { $0.provider == provider }) {
            LoggingService.shared.log("ProfileManager: \(provider.rawValue) allows one profile; returning the existing one")
            return existing
        }

        var grokHome: URL?
        if provider == .grok {
            guard let directory = GrokHome.available(for: nil, path: grokHomePath, in: profiles) else { return nil }
            grokHome = directory
        }

        let usedNames = profiles.map { $0.name }
        let profileName = name ?? FunnyNameGenerator.getRandomName(excluding: usedNames)

        // Copied icon settings may reference displays the new provider can't
        // render (e.g. token counts) — sanitize against its capabilities.
        var iconConfig = dataStore.loadIconConfig(for: provider) ?? copySettingsFrom?.iconConfig ?? .default
        if !provider.descriptor.capabilities.tokenCounts {
            for index in iconConfig.metrics.indices where iconConfig.metrics[index].weekDisplayMode == .tokens {
                iconConfig.metrics[index].weekDisplayMode = .percentage
            }
        }

        let newProfile = Profile(
            id: UUID(),
            name: profileName,
            provider: provider,
            grokHomePath: grokHome?.path,
            hasCliAccount: false,
            iconConfig: iconConfig,
            refreshInterval: copySettingsFrom?.refreshInterval ?? 30.0,
            autoStartSessionEnabled: copySettingsFrom?.autoStartSessionEnabled ?? false,
            checkOverageLimitEnabled: copySettingsFrom?.checkOverageLimitEnabled ?? true,
            notificationSettings: copySettingsFrom?.notificationSettings ?? NotificationSettings(),
            isSelectedForDisplay: false  // set by syncDisplaySelection below
        )

        profiles.append(newProfile)
        profileStore.saveProfiles(profiles)

        // First profile of its provider becomes that provider's active profile.
        if activeProfileIds[provider] == nil {
            // A provider's first profile also gets a multi-mode menu bar item.
            if !shownProviders.contains(provider) {
                shownProviders.append(provider)
                dataStore.saveShownProviders(shownProviders)
            }
            setActiveProfileId(newProfile.id, for: provider)
            if dataStore.loadIconConfig(for: provider) == nil {
                dataStore.saveIconConfig(iconConfig, for: provider)
            }
        }
        syncDisplaySelection()

        LoggingService.shared.log("Created new profile: \(newProfile.name)")
        return newProfile
    }

    func updateProfile(_ profile: Profile) {
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile

            if activeProfile?.id == profile.id {
                activeProfile = profile

                // Detailed logging for credential state
                LoggingService.shared.log("ProfileManager.updateProfile: Updated ACTIVE profile '\(profile.name)'")
                LoggingService.shared.log("  - claudeSessionKey: \(profile.claudeSessionKey == nil ? "NIL" : "EXISTS (len: \(profile.claudeSessionKey!.count))")")
                LoggingService.shared.log("  - organizationId: \(profile.organizationId == nil ? "NIL" : "EXISTS")")
                LoggingService.shared.log("  - hasClaudeAI: \(profile.hasClaudeAI)")
                LoggingService.shared.log("  - hasAnyCredentials: \(profile.hasAnyCredentials)")
                LoggingService.shared.log("  - claudeUsage: \(profile.claudeUsage == nil ? "NIL" : "EXISTS")")
            } else {
                LoggingService.shared.log("Updated profile: \(profile.name) (not active)")
            }

            profileStore.saveProfiles(profiles)
        }
    }

    func deleteProfile(_ id: UUID) throws {
        guard profiles.count > 1 else {
            throw ProfileError.cannotDeleteLastProfile
        }

        let profileName = profiles.first(where: { $0.id == id })?.name ?? "unknown"

        // Remove the profile's terminal launcher script, if any (the launcher's
        // config dir and login are left in place — see TerminalLauncherService).
        if integratesWithSystem, let profile = profiles.first(where: { $0.id == id }) {
            TerminalLauncherService.shared.uninstall(profile)
        }

        // Clean up usage history for this profile
        if integratesWithSystem {
            UsageHistoryService.shared.deleteHistory(for: id)
        }
        LoggingService.shared.log("Successfully deleted usage history for profile: \(profileName)")

        let deletedProvider = profiles.first(where: { $0.id == id })?.provider
        let wasActiveForProvider = deletedProvider.map { activeProfile(for: $0)?.id == id } ?? false
        profiles.removeAll { $0.id == id }

        // Remove the profile's credentials from the Keychain (they no longer live
        // in the profiles plist — #267).
        profileStore.deleteProfileSecrets(id)

        // Replace the deleted profile as its provider's active profile, with
        // another profile of the SAME provider (or none).
        if wasActiveForProvider, let provider = deletedProvider {
            activeProfileIds.removeValue(forKey: provider)
            profileStore.saveActiveProfileIds(activeProfileIds)
            let wasPrimaryShown = activeProfile?.id == id
            // Until the replacement is activated, resolve to it right away so
            // nothing keeps pointing at the deleted profile.
            refreshActiveProfile()
            syncDisplaySelection()
            if let next = ProviderProfilesMigration.mostRecentlyUsed(profiles.filter { $0.provider == provider }) {
                Task {
                    // The deleted profile is gone, so a dead login on `next` must not leave it
                    // as the active profile: activate anyway, without writing the snapshot.
                    let switched = await activateProfile(next.id, cancelIfLoginExpired: false, setsPrimary: wasPrimaryShown)
                    if !switched, profiles.contains(where: { $0.id == next.id }), activeProfileIds[provider] == nil {
                        // Another switch held the lock: record the replacement without the CLI swap.
                        setActiveProfileId(next.id, for: provider)
                    }
                }
            } else {
                // The provider has no profiles left: drop its menu bar item and
                // show another provider.
                if shownProviders.contains(provider) {
                    let remaining = shownProviders.filter { $0 != provider }
                    shownProviders = remaining.isEmpty ? [profiles.first?.provider ?? primaryProvider] : remaining
                    dataStore.saveShownProviders(shownProviders)
                }
                if wasPrimaryShown, let other = profiles.first?.provider {
                    setPrimaryProvider(other)
                }
                refreshActiveProfile()
                syncDisplaySelection()
                NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
            }
        }

        // Every-profile mode: the deleted profile's own item must go, and at least
        // one profile stays selected.
        if showsEveryProfile {
            if !profiles.contains(where: \.isSelectedForDisplay),
               let keep = activeProfile.flatMap({ a in profiles.firstIndex(where: { $0.id == a.id }) }) ?? profiles.indices.first {
                profiles[keep].isSelectedForDisplay = true
            }
            NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
        }

        profileStore.saveProfiles(profiles)
        LoggingService.shared.log("Deleted profile: \(profileName)")
    }

    /// Toggles whether the profile's PROVIDER is shown in the multi-mode menu bar.
    func toggleProfileSelection(_ id: UUID) {
        if showsEveryProfile {
            DispatchQueue.main.async { [weak self] in
                guard let self, let index = self.profiles.firstIndex(where: { $0.id == id }) else { return }
                let selectedCount = self.profiles.filter(\.isSelectedForDisplay).count
                if self.profiles[index].isSelectedForDisplay && selectedCount <= 1 { return }  // keep one item
                self.profiles[index].isSelectedForDisplay.toggle()
                self.profileStore.saveProfiles(self.profiles)
                NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
            }
            return
        }
        guard let provider = profiles.first(where: { $0.id == id })?.provider else { return }
        toggleShownProvider(provider)
    }

    /// Switches multi mode between one item per provider and every selected profile.
    func setShowsEveryProfile(_ on: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.showsEveryProfile != on else { return }
            self.showsEveryProfile = on
            self.dataStore.saveMultiDisplayEveryProfile(on)
            // Turning it on starts from what is shown now (the flags already match);
            // turning it off goes back to the active profile of each shown provider.
            self.syncDisplaySelection()
            NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
        }
    }

    func toggleShownProvider(_ provider: Provider) {
        // Use async to avoid "Publishing changes from within view updates" warning
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            var shown = self.shownProviders
            if let index = shown.firstIndex(of: provider) {
                guard shown.count > 1 else { return }  // keep at least one item
                shown.remove(at: index)
            } else {
                shown.append(provider)
            }
            self.setShownProviders(shown)
        }
    }

    func setShownProviders(_ providers: [Provider]) {
        var seen = Set<Provider>()
        let cleaned = providers.filter { seen.insert($0).inserted }
        shownProviders = cleaned.isEmpty ? [primaryProvider] : cleaned
        dataStore.saveShownProviders(shownProviders)
        syncDisplaySelection()
        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
    }

    /// Single mode: the primary provider's active profile. Multi mode: the active
    /// profile of each shown provider, in `shownProviders` order.
    func getSelectedProfiles() -> [Profile] {
        if displayMode == .single { return [activeProfile].compactMap { $0 } }
        if showsEveryProfile { return profiles.filter(\.isSelectedForDisplay) }
        return shownProviders.compactMap { activeProfile(for: $0) }
    }

    /// Keeps the per-profile `isSelectedForDisplay` flag equal to "active
    /// profile of a shown provider". The status bar reads it, and an older app
    /// version's multi mode then shows the same items.
    private func syncDisplaySelection() {
        // Every-profile mode: the user picks each profile; leave the flags alone.
        guard !showsEveryProfile else { return }
        var changed = false
        for index in profiles.indices {
            let profile = profiles[index]
            let selected = shownProviders.contains(profile.provider) && activeProfile(for: profile.provider)?.id == profile.id
            if profile.isSelectedForDisplay != selected {
                profiles[index].isSelectedForDisplay = selected
                changed = true
            }
        }
        if changed {
            if let active = activeProfile, let refreshed = profiles.first(where: { $0.id == active.id }) {
                activeProfile = refreshed
            }
            profileStore.saveProfiles(profiles)
        }
    }

    func updateDisplayMode(_ mode: ProfileDisplayMode) {
        // Use async to avoid "Publishing changes from within view updates" warning
        DispatchQueue.main.async { [weak self] in
            self?.displayMode = mode
            self?.profileStore.saveDisplayMode(mode)
            LoggingService.shared.log("Updated display mode to: \(mode.rawValue)")
        }
    }

    func updateMultiProfileConfig(_ config: MultiProfileDisplayConfig) {
        // Use async to avoid "Publishing changes from within view updates" warning
        DispatchQueue.main.async { [weak self] in
            self?.multiProfileConfig = config
            self?.profileStore.saveMultiProfileConfig(config)
            LoggingService.shared.log("Updated multi-profile config: style=\(config.iconStyle.rawValue), showWeek=\(config.showWeek)")
        }
    }

    // MARK: - Profile Activation (Centralized)

    /// Returns whether `id` is the active profile when this returns. `false` means the switch
    /// did not happen (another switch in flight, unknown profile, or cancelled because the
    /// target's saved CLI login is dead). With `cancelIfLoginExpired: false` a dead login does
    /// not cancel: the profile is still activated, but its snapshot is not written to the
    /// keychain (used when the active profile was deleted and something must take its place).
    ///
    /// When the target's saved login is dead and the live login is a different account, a
    /// user-initiated switch (`interactive: true`) asks whether to switch anyway — without
    /// applying the dead snapshot — so the profile can be re-linked with `/login` (#363).
    /// Programmatic switches (auto-switch) cancel as before.
    @discardableResult
    ///
    /// Activation is scoped to the profile's provider: other providers keep their
    /// active profile. `setsPrimary` also makes the profile's provider the
    /// primary one (the provider the single-mode menu bar shows).
    func activateProfile(_ id: UUID, cancelIfLoginExpired: Bool = true, setsPrimary: Bool, interactive: Bool = false) async -> Bool {
        guard !switchingSemaphore else {
            LoggingService.shared.log("Profile switch already in progress, ignoring")
            return false
        }

        guard let profile = profiles.first(where: { $0.id == id }) else {
            LoggingService.shared.log("Profile not found: \(id)")
            return false
        }

        if activeProfileIds[profile.provider] == id {
            if setsPrimary, primaryProvider != profile.provider {
                setPrimaryProvider(profile.provider)
            }
            LoggingService.shared.log("Profile already active: \(profile.name)")
            return true
        }

        let switching = profile.provider.descriptor.capabilities.profileSwitching
        let swapsCLI = switching.swapsCLI && integratesWithSystem

        switchingSemaphore = true
        isSwitchingProfile = true

        LoggingService.shared.log("Switching to profile: \(profile.name)")

        // Re-sync the provider's current profile before leaving (cliSwap only:
        // other providers never touch a CLI login)
        if swapsCLI,
           let currentId = activeProfileIds[profile.provider],
           let currentProfile = profiles.first(where: { $0.id == currentId }),
           currentProfile.cliCredentialsJSON != nil {
            do {
                try cliSyncService.resyncBeforeSwitching(for: currentProfile.id)
                // Reload profiles to get the updated data in memory
                reloadProfilesFromStore()
                LoggingService.shared.log("✓ Re-synced current profile before switching")
            } catch {
                LoggingService.shared.logError("Failed to re-sync current profile (non-fatal)", error: error)
            }
        }

        // Reload profiles from disk to get latest data (including any resyncs from other profiles)
        reloadProfilesFromStore()

        // Get the updated target profile from the reloaded data
        guard let updatedProfile = profiles.first(where: { $0.id == id }) else {
            LoggingService.shared.log("Profile not found after reload: \(id)")
            switchingSemaphore = false
            isSwitchingProfile = false
            return false
        }

        // Apply new profile's CLI credentials (if available; Anthropic-only —
        // switching to e.g. a Codex profile must not rewrite ~/.claude.json
        // or the Claude Code keychain entry)
        LoggingService.shared.log("Checking CLI credentials for profile '\(updatedProfile.name)': hasJSON=\(updatedProfile.cliCredentialsJSON != nil)")

        if swapsCLI,
           updatedProfile.cliCredentialsJSON != nil {
            // Refresh the OAuth token before applying. Stored tokens expire (~8h),
            // so applying a stale snapshot would write a dead access token to the
            // keychain and Claude Code would 401 ("Please run /login"). This refreshes
            // via the refresh_token grant and persists the rotated tokens back to the
            // profile, so applyProfileCredentials below writes a valid token.
            var applySnapshot = true
            var refreshRejected = false
            if let refreshed = await cliSyncService.ensureFreshCredentials(
                for: updatedProfile.id,
                allowRotation: true,
                onRefreshRejected: { refreshRejected = true }
            ) {
                LoggingService.shared.log("✓ Ensured fresh credentials before apply for: \(updatedProfile.name)")
                _ = refreshed
                // Reload so applyProfileCredentials picks up the refreshed token.
                reloadProfilesFromStore()
            } else if refreshRejected {
                // #331: the token endpoint answered invalid_grant (the saved refresh token was
                // consumed or has expired), so the snapshot is dead. Writing it would replace the
                // live login every running Claude Code session shares and log them all out, so
                // the keychain is left alone. Other refresh failures (offline, 5xx, 429) fall
                // through to the apply below: the refresh token may still be good, and Claude
                // Code refreshes the expired access token itself.
                var adopted = false
                if cliSyncService.systemHoldsAccount(of: updatedProfile) {
                    // The live login already is this account (the user ran /login with it): adopt it.
                    do {
                        try cliSyncService.syncToProfile(updatedProfile.id)
                        reloadProfilesFromStore()
                        adopted = true
                        LoggingService.shared.log("✓ Adopted the live CLI login for '\(updatedProfile.name)' in place of its dead snapshot")
                    } catch {
                        LoggingService.shared.logError("Failed to adopt the live CLI login", error: error)
                    }
                }
                if adopted {
                    applySnapshot = false
                } else if cancelIfLoginExpired {
                    // The snapshot is dead and the live login is not (provably) this
                    // account, so writing the snapshot would log out every running
                    // Claude Code session. A user-initiated switch is offered the
                    // alternative of switching WITHOUT applying the snapshot: the target
                    // becomes active so its owner can run /login and re-link it. Without
                    // this the suggested recovery was unreachable — you cannot log in as
                    // the target account while another profile is active (#363).
                    if interactive, ErrorPresenter.shared.confirmExpiredLoginSwitch(profileName: updatedProfile.name) {
                        LoggingService.shared.logError("Activating '\(updatedProfile.name)' without its saved CLI login (user chose to switch anyway); the live login was left untouched")
                        applySnapshot = false
                    } else {
                        LoggingService.shared.logError("Switch to '\(updatedProfile.name)' cancelled: its saved CLI login could not be refreshed, and the live login was left untouched")
                        switchingSemaphore = false
                        isSwitchingProfile = false
                        if !interactive {
                            ErrorPresenter.shared.showAlert(for: AppError(
                                code: .providerAuthRefreshFailed,
                                message: String(format: "error.cli_login_expired".localized, updatedProfile.name),
                                recoverySuggestion: String(format: "error.cli_login_expired_suggestion".localized, updatedProfile.name, updatedProfile.name)
                            ))
                        }
                        return false
                    }
                } else {
                    LoggingService.shared.logError("Activating '\(updatedProfile.name)' without its saved CLI login (could not be refreshed); the live login was left untouched")
                    applySnapshot = false
                }
            }
            if applySnapshot {
                do {
                    try cliSyncService.applyProfileCredentials(updatedProfile.id)
                    LoggingService.shared.log("✓ Applied CLI credentials for: \(updatedProfile.name)")
                } catch {
                    LoggingService.shared.logError("Failed to apply CLI credentials (non-fatal)", error: error)
                }
            }
        } else {
            LoggingService.shared.log("⚠️ Profile '\(updatedProfile.name)' has no CLI credentials JSON")
        }

        // Update last used timestamp
        // Start from the reloaded copy: the CLI steps above may have rotated
        // tokens or saved usage; the copy taken before them is stale.
        guard var updated = profiles.first(where: { $0.id == id }) else {
            // Deleted while the CLI work was awaited
            LoggingService.shared.log("Profile disappeared during switch: \(id)")
            switchingSemaphore = false
            isSwitchingProfile = false
            return false
        }
        updated.lastUsedAt = Date()

        if let index = profiles.firstIndex(where: { $0.id == updatedProfile.id }) {
            profiles[index] = updated
        }

        activeProfileIds[updated.provider] = id
        profileStore.saveActiveProfileIds(activeProfileIds)
        syncDisplaySelection()
        if setsPrimary, primaryProvider != updated.provider {
            primaryProvider = updated.provider
            dataStore.savePrimaryProvider(updated.provider)
        }
        refreshActiveProfile()
        profileStore.saveProfiles(profiles)

        // Update statusline script if the new profile has credentials
        // (statusline is Claude Code infrastructure — capability-gated)
        if swapsCLI,
           updated.claudeSessionKey != nil && updated.organizationId != nil {
            do {
                try StatuslineService.shared.updateScriptsIfInstalled()
                LoggingService.shared.log("✓ Updated statusline for profile: \(updated.name)")
            } catch {
                LoggingService.shared.logError("Failed to update statusline (non-fatal)", error: error)
            }
        }

        // Update profile name in statusline config (the statusline belongs to
        // the CLI the profile swaps into)
        if swapsCLI {
            do {
                try StatuslineService.shared.updateProfileNameInConfig(updated.name)
            } catch {
                LoggingService.shared.logError("Failed to update statusline profile name (non-fatal)", error: error)
            }
        }

        switchingSemaphore = false
        isSwitchingProfile = false

        LoggingService.shared.log("Successfully activated profile: \(updatedProfile.name)")
        return true
    }

    // MARK: - Credentials

    func loadCredentials(for profileId: UUID) throws -> ProfileCredentials {
        return try profileStore.loadProfileCredentials(profileId)
    }

    func saveCredentials(for profileId: UUID, credentials: ProfileCredentials) throws {
        try profileStore.saveProfileCredentials(profileId, credentials: credentials)

        // Update profile in memory
        if let index = profiles.firstIndex(where: { $0.id == profileId }) {
            profiles[index].claudeSessionKey = credentials.claudeSessionKey
            profiles[index].organizationId = credentials.organizationId
            profiles[index].apiSessionKey = credentials.apiSessionKey
            profiles[index].apiOrganizationId = credentials.apiOrganizationId
            profiles[index].cliCredentialsJSON = credentials.cliCredentialsJSON

            if activeProfile?.id == profileId {
                activeProfile = profiles[index]
            }
        }
    }

    /// Removes Claude.ai credentials for a profile
    func removeClaudeAICredentials(for profileId: UUID) throws {
        // Load and clear credentials from Keychain
        var creds = try profileStore.loadProfileCredentials(profileId)
        creds.claudeSessionKey = nil
        creds.organizationId = nil
        try profileStore.saveProfileCredentials(profileId, credentials: creds)

        // Update Profile model in memory
        if let index = profiles.firstIndex(where: { $0.id == profileId }) {
            profiles[index].claudeSessionKey = nil
            profiles[index].organizationId = nil
            profiles[index].claudeUsage = nil  // Clear saved usage data

            if activeProfile?.id == profileId {
                activeProfile = profiles[index]
            }

            profileStore.saveProfiles(profiles)
        }

        LoggingService.shared.log("ProfileManager: Removed Claude.ai credentials for profile \(profileId)")

        // Post single notification for credential change
        NotificationCenter.default.post(name: .credentialsChanged, object: nil)
    }

    /// Removes API Console credentials for a profile
    func removeAPICredentials(for profileId: UUID) throws {
        // Load and clear credentials from Keychain
        var creds = try profileStore.loadProfileCredentials(profileId)
        creds.apiSessionKey = nil
        creds.apiOrganizationId = nil
        try profileStore.saveProfileCredentials(profileId, credentials: creds)

        // Update Profile model in memory
        if let index = profiles.firstIndex(where: { $0.id == profileId }) {
            profiles[index].apiSessionKey = nil
            profiles[index].apiOrganizationId = nil
            profiles[index].apiUsage = nil  // Clear saved usage data

            if activeProfile?.id == profileId {
                activeProfile = profiles[index]
            }

            profileStore.saveProfiles(profiles)
        }

        LoggingService.shared.log("ProfileManager: Removed API credentials for profile \(profileId)")

        // Post single notification for credential change
        NotificationCenter.default.post(name: .credentialsChanged, object: nil)
    }

    // MARK: - Usage Data

    /// Saves Claude usage data for a specific profile
    func saveClaudeUsage(_ usage: ClaudeUsage, for profileId: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == profileId }) else {
            LoggingService.shared.logError("saveClaudeUsage: Profile not found with ID: \(profileId)")
            return
        }

        profiles[index].claudeUsage = usage

        // Update activeProfile reference if it's the same profile
        if activeProfile?.id == profileId {
            activeProfile = profiles[index]
        }

        // Save to persistent storage
        profileStore.saveProfiles(profiles)
        LoggingService.shared.log("Saved Claude usage for profile: \(profiles[index].name)")
    }

    /// Loads Claude usage data for a specific profile
    func loadClaudeUsage(for profileId: UUID) -> ClaudeUsage? {
        return profiles.first(where: { $0.id == profileId })?.claudeUsage
    }

    /// Saves API usage data for a specific profile
    func saveAPIUsage(_ usage: APIUsage, for profileId: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == profileId }) else {
            LoggingService.shared.logError("saveAPIUsage: Profile not found with ID: \(profileId)")
            return
        }

        profiles[index].apiUsage = usage

        // Update activeProfile reference if it's the same profile
        if activeProfile?.id == profileId {
            activeProfile = profiles[index]
        }

        // Save to persistent storage
        profileStore.saveProfiles(profiles)
        LoggingService.shared.log("Saved API usage for profile: \(profiles[index].name)")
    }

    /// Loads API usage data for a specific profile
    func loadAPIUsage(for profileId: UUID) -> APIUsage? {
        return profiles.first(where: { $0.id == profileId })?.apiUsage
    }

    // MARK: - Profile Settings

    /// Updates icon configuration for a profile
    ///
    /// The menu bar look belongs to the provider: the config is stored for the
    /// profile's provider and mirrored into every profile of that provider, so
    /// an older app version (which reads per-profile configs) sees it too.
    func updateIconConfig(_ config: MenuBarIconConfiguration, for profileId: UUID) {
        guard let provider = profiles.first(where: { $0.id == profileId })?.provider else { return }
        updateIconConfig(config, forProvider: provider)
    }

    func updateIconConfig(_ config: MenuBarIconConfiguration, forProvider provider: Provider) {
        dataStore.saveIconConfig(config, for: provider)
        for index in profiles.indices where profiles[index].provider == provider {
            profiles[index].iconConfig = config
        }
        if let active = activeProfile, let refreshed = profiles.first(where: { $0.id == active.id }) {
            activeProfile = refreshed
        }
        profileStore.saveProfiles(profiles)
    }

    /// The provider's menu bar icon configuration.
    func iconConfig(for provider: Provider) -> MenuBarIconConfiguration {
        dataStore.loadIconConfig(for: provider)
            ?? activeProfile(for: provider)?.iconConfig
            ?? .default
    }

    /// Updates refresh interval for a profile
    func updateRefreshInterval(_ interval: TimeInterval, for profileId: UUID) {
        if let index = profiles.firstIndex(where: { $0.id == profileId }) {
            profiles[index].refreshInterval = interval

            if activeProfile?.id == profileId {
                activeProfile = profiles[index]
            }

            profileStore.saveProfiles(profiles)
        }
    }

    /// Updates auto-start session setting for a profile
    func updateAutoStartSessionEnabled(_ enabled: Bool, for profileId: UUID) {
        if let index = profiles.firstIndex(where: { $0.id == profileId }) {
            profiles[index].autoStartSessionEnabled = enabled

            if activeProfile?.id == profileId {
                activeProfile = profiles[index]
            }

            profileStore.saveProfiles(profiles)
        }
    }

    /// Updates check overage limit setting for a profile
    func updateCheckOverageLimitEnabled(_ enabled: Bool, for profileId: UUID) {
        if let index = profiles.firstIndex(where: { $0.id == profileId }) {
            profiles[index].checkOverageLimitEnabled = enabled

            if activeProfile?.id == profileId {
                activeProfile = profiles[index]
            }

            profileStore.saveProfiles(profiles)
        }
    }

    /// Updates notification settings for a profile
    func updateNotificationSettings(_ settings: NotificationSettings, for profileId: UUID) {
        if let index = profiles.firstIndex(where: { $0.id == profileId }) {
            profiles[index].notificationSettings = settings

            if activeProfile?.id == profileId {
                activeProfile = profiles[index]
            }

            profileStore.saveProfiles(profiles)
        }
    }

    /// Updates organization ID for a profile
    func updateOrganizationId(_ orgId: String?, for profileId: UUID) {
        if let index = profiles.firstIndex(where: { $0.id == profileId }) {
            profiles[index].organizationId = orgId

            if activeProfile?.id == profileId {
                activeProfile = profiles[index]
            }

            profileStore.saveProfiles(profiles)
        }
    }

    /// Updates API organization ID for a profile
    func updateAPIOrganizationId(_ orgId: String?, for profileId: UUID) {
        if let index = profiles.firstIndex(where: { $0.id == profileId }) {
            profiles[index].apiOrganizationId = orgId

            if activeProfile?.id == profileId {
                activeProfile = profiles[index]
            }

            profileStore.saveProfiles(profiles)
        }
    }

    // MARK: - Provider → profiles

    /// Re-reads the profiles from disk and re-applies the provider icon
    /// configs (which may live only in memory until the next save).
    private func reloadProfilesFromStore() {
        profiles = profileStore.loadProfiles()
        applyProviderIconConfigs()
    }

    /// The provider's active profile. A missing or stale id falls back to the
    /// provider's most recently used profile.
    func activeProfile(for provider: Provider) -> Profile? {
        if let id = activeProfileIds[provider],
           let profile = profiles.first(where: { $0.id == id && $0.provider == provider }) {
            return profile
        }
        return ProviderProfilesMigration.mostRecentlyUsed(profiles.filter { $0.provider == provider })
    }

    func profiles(for provider: Provider) -> [Profile] {
        profiles.filter { $0.provider == provider }
    }

    /// Providers that have at least one profile, in `Provider.allCases` order.
    var providersWithProfiles: [Provider] {
        Provider.allCases.filter { provider in profiles.contains { $0.provider == provider } }
    }

    func setPrimaryProvider(_ provider: Provider) {
        primaryProvider = provider
        dataStore.savePrimaryProvider(provider)
        refreshActiveProfile()
        syncDisplaySelection()
    }

    /// The profile that already holds `provider` when the provider allows only one
    /// profile (`profileSwitching == .none`), other than `profileId`. Moving
    /// `profileId` to `provider` would make a second one, so callers refuse it.
    func soleProfile(of provider: Provider, otherThan profileId: UUID?) -> Profile? {
        guard !provider.descriptor.capabilities.profileSwitching.allowsMultipleProfiles else { return nil }
        return profiles.first { $0.provider == provider && $0.id != profileId }
    }

    /// Moves a profile to another provider (the setup wizard does this for the
    /// first profile) and carries the per-provider state with it.
    ///
    /// Returns `false`, changing nothing, when the profile is missing or `provider`
    /// allows one profile and another profile already has it (see `soleProfile`).
    @discardableResult
    func changeProvider(of profileId: UUID, to provider: Provider) -> Bool {
        guard let index = profiles.firstIndex(where: { $0.id == profileId }) else { return false }
        let old = profiles[index].provider
        guard old != provider else { return true }
        if let existing = soleProfile(of: provider, otherThan: profileId) {
            LoggingService.shared.log("ProfileManager: \(provider.rawValue) allows one profile and '\(existing.name)' has it; not converting another")
            return false
        }
        // The profile the user is setting up (the wizard edits the active profile)
        // stays the one shown: active for its new provider, which becomes primary.
        let wasShownProfile = activeProfile?.id == profileId
        profiles[index].provider = provider
        profileStore.saveProfiles(profiles)

        if activeProfileIds[old] == profileId {
            activeProfileIds.removeValue(forKey: old)
            // The old provider keeps an active profile if it has another one.
            if let next = ProviderProfilesMigration.mostRecentlyUsed(profiles(for: old)) {
                activeProfileIds[old] = next.id
            }
        }
        if wasShownProfile || activeProfileIds[provider] == nil {
            // Taking over a CLI-swapping provider's active slot: first save the live
            // login back to the profile that owned it, as a switch does, so its
            // rotated tokens aren't lost when it is switched to later.
            if integratesWithSystem, provider.descriptor.capabilities.profileSwitching == .cliSwap,
               let currentId = activeProfileIds[provider], currentId != profileId,
               profiles.first(where: { $0.id == currentId })?.cliCredentialsJSON != nil {
                do {
                    try cliSyncService.resyncBeforeSwitching(for: currentId)
                    let moved = profiles[index]
                    reloadProfilesFromStore()
                    if let i = profiles.firstIndex(where: { $0.id == profileId }) { profiles[i] = moved }
                } catch {
                    LoggingService.shared.logError("changeProvider: could not save the live login back (non-fatal)", error: error)
                }
            }
            activeProfileIds[provider] = profileId
        }
        profileStore.saveActiveProfileIds(activeProfileIds)
        if wasShownProfile || (primaryProvider == old && profiles(for: old).isEmpty) {
            primaryProvider = provider
            dataStore.savePrimaryProvider(provider)
        }
        if let i = shownProviders.firstIndex(of: old), profiles(for: old).isEmpty {
            shownProviders[i] = provider
        } else if !shownProviders.contains(provider) {
            shownProviders.append(provider)
        }
        var seen = Set<Provider>()
        shownProviders = shownProviders.filter { seen.insert($0).inserted }
        dataStore.saveShownProviders(shownProviders)
        if let config = dataStore.loadIconConfig(for: provider) {
            profiles[index].iconConfig = config
        } else {
            dataStore.saveIconConfig(profiles[index].iconConfig, for: provider)
        }
        refreshActiveProfile()
        syncDisplaySelection()
        profileStore.saveProfiles(profiles)
        return true
    }

    private func setActiveProfileId(_ id: UUID, for provider: Provider) {
        activeProfileIds[provider] = id
        profileStore.saveActiveProfileIds(activeProfileIds)
        syncDisplaySelection()
        refreshActiveProfile()
    }

    /// Drops ids of deleted profiles or of profiles under another provider,
    /// and fills providers without an entry.
    private func normalizeActiveProfileIds() {
        var changed = false
        for (provider, id) in activeProfileIds
        where !profiles.contains(where: { $0.id == id && $0.provider == provider }) {
            activeProfileIds.removeValue(forKey: provider)
            changed = true
        }
        for provider in providersWithProfiles where activeProfileIds[provider] == nil {
            if let pick = ProviderProfilesMigration.mostRecentlyUsed(profiles(for: provider)) {
                activeProfileIds[provider] = pick.id
                changed = true
            }
        }
        if changed { profileStore.saveActiveProfileIds(activeProfileIds) }
    }

    /// Loads each provider's stored icon config into its profiles (in memory),
    /// so every reader of `profile.iconConfig` sees the provider's look.
    private func applyProviderIconConfigs() {
        let configs = dataStore.loadProviderIconConfigs()
        for index in profiles.indices {
            if let config = configs[profiles[index].provider] {
                profiles[index].iconConfig = config
            }
        }
    }

    /// Recomputes `activeProfile` (primary provider's active profile, else the
    /// first provider that has one) and writes the legacy `activeProfileId`
    /// so a downgraded app opens on the same profile.
    private func refreshActiveProfile() {
        let resolved = activeProfile(for: primaryProvider)
            ?? providersWithProfiles.lazy.compactMap { self.activeProfile(for: $0) }.first
        if activeProfile != resolved {
            activeProfile = resolved
        }
        if let resolved {
            profileStore.saveActiveProfileId(resolved.id)
        }
    }

    // MARK: - Private Helpers

    /// Syncs CLI credentials to default profile on first launch only
    private func syncCLICredentialsToDefaultProfile(_ profileId: UUID) {
        do {
            // Attempt to read credentials from system Keychain
            guard let jsonData = try cliSyncService.readSystemCredentials() else {
                LoggingService.shared.log("ProfileManager: No CLI credentials found in system Keychain")
                return
            }

            // Validate: not expired
            if cliSyncService.isTokenExpired(jsonData) {
                LoggingService.shared.log("ProfileManager: CLI credentials found but expired")
                return
            }

            // Validate: has valid access token
            guard cliSyncService.extractAccessToken(from: jsonData) != nil else {
                LoggingService.shared.log("ProfileManager: CLI credentials found but missing access token")
                return
            }

            // Sync to the newly created default profile
            try cliSyncService.syncToProfile(profileId)

            // Reload the profile to get updated credentials
            reloadProfilesFromStore()

            LoggingService.shared.log("ProfileManager: ✅ Successfully synced CLI credentials to default profile on first launch")

        } catch {
            LoggingService.shared.logError("ProfileManager: Failed to sync CLI credentials on first launch (non-fatal)", error: error)
            // Non-fatal: profile will be created without credentials
            // User can manually sync in settings
        }
    }

    private func createDefaultProfile() -> Profile {
        Profile(
            name: FunnyNameGenerator.getRandomName(excluding: []),
            iconConfig: .default,
            refreshInterval: 30.0,
            autoStartSessionEnabled: false,
            checkOverageLimitEnabled: true,
            notificationSettings: NotificationSettings()
        )
    }

}

// MARK: - ProfileError

enum ProfileError: LocalizedError {
    case cannotDeleteLastProfile

    var errorDescription: String? {
        switch self {
        case .cannotDeleteLastProfile:
            return "Cannot delete the last profile. At least one profile is required."
        }
    }
}
