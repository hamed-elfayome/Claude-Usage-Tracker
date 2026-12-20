//
//  ManageProfilesView.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-01-07.
//

import SwiftUI

struct ManageProfilesView: View {
    /// When true, the page scrolls to Multi-Provider Display (then resets it).
    @Binding var revealMultiProviderSettings: Bool
    @StateObject private var profileManager = ProfileManager.shared
    @State private var showingCreateProfile = false
    @State private var newProfileName = ""
    @State private var newProfileProvider: Provider = .anthropic
    @State private var newGrokHomePath = ""
    @State private var errorMessage: String?

    init(revealMultiProviderSettings: Binding<Bool> = .constant(false)) {
        _revealMultiProviderSettings = revealMultiProviderSettings
    }

    private static let multiProviderAnchor = "multiProviderDisplay"

    private var grokHomeInput: Binding<String>? {
        profileManager.hasGrokProfile && newProfileProvider == .grok ? $newGrokHomePath : nil
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                // Page Header
                SettingsPageHeader(
                    title: "profiles.title".localized,
                    subtitle: "profiles.subtitle".localized
                )

                // Profile list, grouped by provider
                ForEach(profileManager.providersWithProfiles, id: \.self) { provider in
                    let providerProfiles = profileManager.profiles(for: provider)
                    SettingsContentCard {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                            HStack(spacing: 6) {
                                ProviderLogoView(provider: provider, size: 12)
                                Text(provider.descriptor.displayName)
                                    .font(.system(size: 12, weight: .semibold))
                                Spacer()
                                if !provider.descriptor.capabilities.profileSwitching.allowsMultipleProfiles {
                                    Text("profiles.single_profile_provider".localized)
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                            }

                            ForEach(providerProfiles) { profile in
                                Divider()
                                ProfileRow(profile: profile)
                                    .padding(.vertical, DesignTokens.Spacing.extraSmall)
                            }
                        }
                    }
                }

                // Create New Profile Button
                SettingsButton(
                    title: "profiles.create_new".localized,
                    icon: "plus.circle.fill"
                ) {
                    newGrokHomePath = GrokHome.suggestedPath(in: profileManager.profiles)
                    errorMessage = nil
                    showingCreateProfile = true
                }

                // Multi-Provider Display Section
                Color.clear.frame(height: 0).id(Self.multiProviderAnchor)
                SettingsSectionCard(
                    title: "multiprofile.title".localized,
                    subtitle: "multiprofile.subtitle".localized
                ) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.cardPadding) {
                        // Main toggle
                        SettingToggle(
                            title: "multiprofile.enable_title".localized,
                            description: "multiprofile.enable_description".localized,
                            isOn: Binding(
                                get: { profileManager.displayMode == .multi },
                                set: { enabled in
                                    profileManager.updateDisplayMode(enabled ? .multi : .single)
                                    // Post notification for menu bar to update
                                    NotificationCenter.default.post(name: .displayModeChanged, object: nil)
                                }
                            )
                        )

                        // Primary provider: drives the single-mode menu bar item
                        if profileManager.providersWithProfiles.count > 1 {
                            Divider()
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                                Text("multiprofile.primary_provider".localized)
                                    .font(DesignTokens.Typography.caption)
                                    .foregroundColor(.secondary)
                                Picker("", selection: Binding(
                                    get: { profileManager.primaryProvider },
                                    set: { provider in
                                        profileManager.setPrimaryProvider(provider)
                                        NotificationCenter.default.post(name: .displayModeChanged, object: nil)
                                    }
                                )) {
                                    ForEach(profileManager.providersWithProfiles, id: \.self) { provider in
                                        Text(provider.descriptor.displayName).tag(provider)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                Text("multiprofile.primary_provider_description".localized)
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                            }
                        }

                        // Every selected profile (several of one provider side by side)
                        // instead of one item per provider.
                        if profileManager.displayMode == .multi {
                            Divider()

                            SettingToggle(
                                title: "multiprofile.every_profile".localized,
                                description: "multiprofile.every_profile_description".localized,
                                isOn: Binding(
                                    get: { profileManager.showsEveryProfile },
                                    set: { profileManager.setShowsEveryProfile($0) }
                                )
                            )
                        }

                        if profileManager.displayMode == .multi && profileManager.showsEveryProfile {
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                                Text("multiprofile.select_profiles".localized)
                                    .font(DesignTokens.Typography.caption)
                                    .foregroundColor(.secondary)

                                ForEach(profileManager.profiles) { profile in
                                    ProfileSelectionRow(
                                        profile: profile,
                                        isSelected: profile.isSelectedForDisplay,
                                        isActive: profileManager.activeProfile(for: profile.provider)?.id == profile.id,
                                        onToggle: { profileManager.toggleProfileSelection(profile.id) }
                                    )
                                }

                                if profileManager.profiles.filter(\.isSelectedForDisplay).count == 1 {
                                    HStack(alignment: .top, spacing: 6) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.system(size: 10))
                                            .foregroundColor(.orange)
                                        Text("multiprofile.at_least_one_profile".localized)
                                            .font(.system(size: 10))
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(.top, 4)
                                }
                            }
                        }

                        // Provider selection (visible when multi-profile is ON):
                        // one menu bar item per shown provider, showing its active profile
                        if profileManager.displayMode == .multi {
                            // One item per provider: choose the providers. (Every-profile
                            // mode lists profiles above; the settings below apply to both.)
                            if !profileManager.showsEveryProfile {
                                Divider()

                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                                    Text("multiprofile.select_providers".localized)
                                        .font(DesignTokens.Typography.caption)
                                        .foregroundColor(.secondary)

                                    ForEach(profileManager.providersWithProfiles, id: \.self) { provider in
                                        let isShown = profileManager.shownProviders.contains(provider)
                                        Toggle(isOn: Binding(
                                            get: { isShown },
                                            set: { _ in profileManager.toggleShownProvider(provider) }
                                        )) {
                                            HStack(spacing: 6) {
                                                ProviderLogoView(provider: provider, size: 11)
                                                Text(provider.descriptor.displayName)
                                                    .font(.system(size: 12, weight: .medium))
                                                if let active = profileManager.activeProfile(for: provider) {
                                                    Text(active.name)
                                                        .font(.system(size: 11))
                                                        .foregroundColor(.secondary)
                                                }
                                            }
                                        }
                                        .toggleStyle(.checkbox)
                                        .disabled(isShown && profileManager.shownProviders.count <= 1)
                                    }

                                    if profileManager.shownProviders.count == 1 {
                                        HStack(alignment: .top, spacing: 6) {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                                .font(.system(size: 10))
                                                .foregroundColor(.orange)
                                            Text("multiprofile.at_least_one".localized)
                                                .font(.system(size: 10))
                                                .foregroundColor(.secondary)
                                        }
                                        .padding(.top, 4)
                                    }
                                }
                            }

                            Divider()
                                .padding(.vertical, DesignTokens.Spacing.small)

                            // Icon Style Picker
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                                Text("multiprofile.icon_style".localized)
                                    .font(DesignTokens.Typography.caption)
                                    .foregroundColor(.secondary)

                                Picker("", selection: Binding(
                                    get: { profileManager.multiProfileConfig.iconStyle },
                                    set: { newStyle in
                                        var config = profileManager.multiProfileConfig
                                        config.iconStyle = newStyle
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )) {
                                    ForEach(MultiProfileIconStyle.allCases, id: \.self) { style in
                                        Text(style.shortNameKey.localized).tag(style)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            // Show Session Toggle (#373)
                            SettingToggle(
                                title: "multiprofile.show_session".localized,
                                description: "multiprofile.show_session_description".localized,
                                isOn: Binding(
                                    get: { profileManager.multiProfileConfig.showSession },
                                    set: { showSession in
                                        var config = profileManager.multiProfileConfig
                                        config.showSession = showSession
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )
                            )

                            // Show Week Toggle
                            SettingToggle(
                                title: "multiprofile.show_week".localized,
                                description: "multiprofile.show_week_description".localized,
                                isOn: Binding(
                                    get: { profileManager.multiProfileConfig.showWeek },
                                    set: { showWeek in
                                        var config = profileManager.multiProfileConfig
                                        config.showWeek = showWeek
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )
                            )
                            .disabled(!profileManager.multiProfileConfig.showSession)

                            // Show Profile Label Toggle
                            SettingToggle(
                                title: "multiprofile.show_label".localized,
                                description: "multiprofile.show_label_description".localized,
                                isOn: Binding(
                                    get: { profileManager.multiProfileConfig.showProfileLabel },
                                    set: { showLabel in
                                        var config = profileManager.multiProfileConfig
                                        config.showProfileLabel = showLabel
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )
                            )

                            // Use System Color Toggle
                            SettingToggle(
                                title: "multiprofile.use_system_color".localized,
                                description: "multiprofile.use_system_color_description".localized,
                                isOn: Binding(
                                    get: { profileManager.multiProfileConfig.useSystemColor },
                                    set: { useSystemColor in
                                        var config = profileManager.multiProfileConfig
                                        config.useSystemColor = useSystemColor
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )
                            )

                            // Show Time Marker Toggle
                            SettingToggle(
                                title: "appearance.show_time_marker_title".localized,
                                description: "appearance.show_time_marker_description".localized,
                                isOn: Binding(
                                    get: { profileManager.multiProfileConfig.showTimeMarker },
                                    set: { showMarker in
                                        var config = profileManager.multiProfileConfig
                                        config.showTimeMarker = showMarker
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )
                            )

                            // Pace Marker Toggle
                            SettingToggle(
                                title: "appearance.show_pace_marker_title".localized,
                                description: "appearance.show_pace_marker_description".localized,
                                isOn: Binding(
                                    get: { profileManager.multiProfileConfig.showPaceMarker },
                                    set: { showPace in
                                        var config = profileManager.multiProfileConfig
                                        config.showPaceMarker = showPace
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )
                            )

                            // Pace-Aware Bar Colors Toggle
                            SettingToggle(
                                title: "appearance.pace_coloring_title".localized,
                                description: "appearance.pace_coloring_description".localized,
                                isOn: Binding(
                                    get: { profileManager.multiProfileConfig.usePaceColoring },
                                    set: { usePace in
                                        var config = profileManager.multiProfileConfig
                                        config.usePaceColoring = usePace
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )
                            )

                            // Exclude Weekends from Weekly Pace Toggle
                            SettingToggle(
                                title: "appearance.exclude_weekends_title".localized,
                                description: profileManager.multiProfileConfig.workingTimeSchedule.active == nil
                                    ? "appearance.exclude_weekends_description".localized
                                    : "appearance.exclude_weekends_superseded".localized,
                                isOn: Binding(
                                    get: { profileManager.multiProfileConfig.excludeWeekendsFromWeeklyPace },
                                    set: { excludeWeekends in
                                        var config = profileManager.multiProfileConfig
                                        config.excludeWeekendsFromWeeklyPace = excludeWeekends
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )
                            )
                            .disabled(profileManager.multiProfileConfig.workingTimeSchedule.active != nil)
                            .opacity(profileManager.multiProfileConfig.workingTimeSchedule.active == nil ? 1 : 0.55)

                            Divider()

                            WorkingTimeScheduleEditor(
                                schedule: Binding(
                                    get: { profileManager.multiProfileConfig.workingTimeSchedule },
                                    set: updateMultiProfileSchedule
                                ),
                                onChange: {}
                            )

                            // Show Remaining Percentage Toggle
                            SettingToggle(
                                title: "appearance.show_remaining_title".localized,
                                description: "appearance.show_remaining_description".localized,
                                isOn: Binding(
                                    get: { profileManager.multiProfileConfig.showRemainingPercentage },
                                    set: { showRemaining in
                                        var config = profileManager.multiProfileConfig
                                        config.showRemainingPercentage = showRemaining
                                        profileManager.updateMultiProfileConfig(config)
                                        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
                                    }
                                )
                            )

                            // No "active profile indicator" toggle: each menu bar
                            // item is a provider showing its active profile, so
                            // there is no inactive item to tell apart.

                            // Info message
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "info.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(.blue)
                                Text("multiprofile.info".localized)
                                    .font(DesignTokens.Typography.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, DesignTokens.Spacing.small)
                        }
                    }
                }

                // Auto-Switch Profile Section
                SettingsSectionCard(
                    title: "auto_switch.title".localized,
                    subtitle: "auto_switch.subtitle".localized
                ) {
                    SettingToggle(
                        title: "auto_switch.enable_title".localized,
                        description: "auto_switch.enable_description".localized,
                        isOn: Binding(
                            get: { SharedDataStore.shared.loadAutoSwitchProfileEnabled() },
                            set: { enabled in
                                SharedDataStore.shared.saveAutoSwitchProfileEnabled(enabled)
                            }
                        )
                    )
                }

                // Info Card
                SettingsContentCard {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                        HStack(spacing: DesignTokens.Spacing.small) {
                            Image(systemName: "info.circle.fill")
                                .foregroundColor(.blue)
                                .font(.system(size: DesignTokens.Icons.standard))
                            Text("profiles.about_title".localized)
                                .font(DesignTokens.Typography.sectionTitle)
                        }

                        Text("profiles.about_description".localized)
                            .font(DesignTokens.Typography.caption)
                            .foregroundColor(.secondary)

                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                            BulletPoint("profiles.about_credentials".localized)
                            BulletPoint("profiles.about_api".localized)
                            BulletPoint("profiles.about_cli".localized)
                            BulletPoint("profiles.about_appearance".localized)
                            BulletPoint("profiles.about_notifications".localized)
                            BulletPoint("profiles.about_refresh".localized)
                        }
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.secondary)
                        .padding(.leading, DesignTokens.Spacing.small)
                    }
                }
            }
            .padding()
        }
        .onAppear { revealIfAsked(proxy) }
        .onChangeCompat(of: revealMultiProviderSettings) { _ in revealIfAsked(proxy) }
        }
        .sheet(isPresented: $showingCreateProfile) {
            CreateProfileSheet(
                profileName: $newProfileName,
                selectedProvider: $newProfileProvider,
                grokHomePath: grokHomeInput,
                homeAvailable: GrokUsageProvider.canConfigure(
                    profileID: nil, homePath: grokHomeInput?.wrappedValue, profiles: profileManager.profiles
                ),
                errorMessage: errorMessage,
                onSave: createNewProfile,
                onCancel: {
                    showingCreateProfile = false
                    newProfileName = ""
                    newProfileProvider = .anthropic
                }
            )
        }
    }

    private func revealIfAsked(_ proxy: ScrollViewProxy) {
        guard revealMultiProviderSettings else { return }
        revealMultiProviderSettings = false
        // After layout, so the anchor has a position to scroll to
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.25)) {
                proxy.scrollTo(Self.multiProviderAnchor, anchor: .top)
            }
        }
    }

    private func updateMultiProfileSchedule(_ schedule: WorkingTimeSchedule) {
        var config = profileManager.multiProfileConfig
        config.workingTimeSchedule = schedule
        profileManager.updateMultiProfileConfig(config)
        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
    }

    private func createNewProfile() {
        let name = newProfileName.isEmpty ? nil : newProfileName
        guard profileManager.createProfile(
            name: name, provider: newProfileProvider,
            grokHomePath: grokHomeInput?.wrappedValue
        ) != nil else {
            errorMessage = "grok.create_failed".localized
            return
        }
        showingCreateProfile = false
        newProfileName = ""
        newProfileProvider = .anthropic
    }
}

// MARK: - Profile Row

struct ProfileRow: View {
    let profile: Profile
    @StateObject private var profileManager = ProfileManager.shared
    @State private var isEditing = false
    @State private var editedName: String = ""
    @State private var showingDeleteConfirmation = false
    @State private var showingIconPicker = false

    var body: some View {
        HStack(spacing: 12) {
            // Profile icon: click to choose it
            Button { showingIconPicker = true } label: {
                profileIconBadge
            }
            .buttonStyle(.plain)
            .help("profile_icon.choose".localized)
            .popover(isPresented: $showingIconPicker, arrowEdge: .bottom) {
                ProfileIconPicker(
                    provider: profile.provider,
                    profileName: profile.name,
                    selection: profile.icon,
                    onSelect: { saveProfileIcon($0) }
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                if isEditing {
                    TextField("Profile Name", text: $editedName, onCommit: {
                        saveProfileName()
                    })
                    .textFieldStyle(.roundedBorder)
                } else {
                    HStack(spacing: 8) {
                        Text(profile.name)
                            .font(.system(size: 14, weight: .medium))

                        if profileManager.activeProfileIds[profile.provider] == profile.id {
                            Text("profiles.active_badge".localized)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor)
                                .cornerRadius(4)
                        }
                    }
                }

                Text(profileInfo)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            Spacer()

            // Actions
            HStack(spacing: 8) {
                if !isEditing {
                    // Rename Button
                    Button(action: {
                        editedName = profile.name
                        isEditing = true
                    }) {
                        Image(systemName: "pencil")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .help("profiles.rename".localized)

                    // Activate Button (if not active)
                    if profileManager.activeProfileIds[profile.provider] != profile.id {
                        Button(action: {
                            Task {
                                await profileManager.activateProfile(profile.id, setsPrimary: false, interactive: true)
                            }
                        }) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                        .help("profiles.activate".localized)
                    }

                    // Delete Button (if not the last profile)
                    if profileManager.profiles.count > 1 {
                        Button(action: {
                            showingDeleteConfirmation = true
                        }) {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.plain)
                        .help("profiles.delete".localized)
                    }
                } else {
                    // Save Button
                    Button(action: {
                        saveProfileName()
                    }) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12))
                            .foregroundColor(.green)
                    }
                    .buttonStyle(.plain)

                    // Cancel Button
                    Button(action: {
                        isEditing = false
                    }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12))
                            .foregroundColor(.red)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .alert("profiles.delete_title".localized, isPresented: $showingDeleteConfirmation) {
            Button("common.cancel".localized, role: .cancel) {}
            Button("common.delete".localized, role: .destructive) {
                deleteProfile()
            }
        } message: {
            Text(String(format: "profiles.delete_confirm".localized, profile.name))
        }
    }

    private var profileInfo: String {
        var parts: [String] = []

        parts.append(profile.provider.descriptor.displayName)

        if profile.hasCliAccount {
            parts.append("profiles.cli_synced".localized)
        }

        parts.append("\("profiles.created".localized) \(profile.createdAt.formatted(date: .abbreviated, time: .omitted))")

        return parts.joined(separator: " • ")
    }

    private var profileIconBadge: some View {
        let isActive = profileManager.activeProfile?.id == profile.id
        return ZStack {
            Circle()
                .fill((isActive ? Color.accentColor : Color.secondary).opacity(0.15))
            ProfileBadgeView(profile: profile, glyphSize: 13, initialsFontSize: 10)
                .foregroundColor(isActive ? .accentColor : .secondary)
        }
        .frame(width: 26, height: 26)
        .overlay(alignment: .bottomTrailing) {
            if profile.hasCliAccount {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundColor(.accentColor)
                    .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
                    .offset(x: 3, y: 3)
            }
        }
    }

    private func saveProfileIcon(_ icon: ProfileIcon) {
        showingIconPicker = false
        guard icon != profile.icon else { return }
        var updated = profile
        updated.icon = icon
        profileManager.updateProfile(updated)
        NotificationCenter.default.post(name: .multiProfileConfigChanged, object: nil)
    }

    private func saveProfileName() {
        if !editedName.isEmpty && editedName != profile.name {
            var updated = profile
            updated.name = editedName
            profileManager.updateProfile(updated)
        }
        isEditing = false
    }

    private func deleteProfile() {
        do {
            try profileManager.deleteProfile(profile.id)
        } catch {
            // Error handled by ProfileManager
        }
    }
}

// MARK: - Create Profile Sheet

struct CreateProfileSheet: View {
    @Binding var profileName: String
    @Binding var selectedProvider: Provider
    let grokHomePath: Binding<String>?
    let homeAvailable: Bool
    let errorMessage: String?
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("profiles.create_title".localized)
                .font(.system(size: 18, weight: .semibold))

            VStack(alignment: .leading, spacing: 8) {
                Text("profiles.name_label".localized)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)

                TextField("profiles.name_placeholder".localized, text: $profileName)
                    .textFieldStyle(.roundedBorder)

                Text("profiles.name_hint".localized)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("profiles.provider_label".localized)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)

                // Provider cards from the registry — new providers appear here
                // automatically once registered.
                HStack(spacing: 8) {
                    // A provider that allows one profile is offered only until it has one
                    ForEach(Provider.allCases.filter { provider in
                        provider.descriptor.capabilities.profileSwitching.allowsMultipleProfiles
                            || ProfileManager.shared.profiles(for: provider).isEmpty
                    }, id: \.self) { provider in
                        ProviderChoiceCard(
                            provider: provider,
                            isSelected: selectedProvider == provider
                        ) {
                            selectedProvider = provider
                        }
                    }
                }

                Text("profiles.provider_hint".localized)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            if let grokHomePath {
                GrokHomeField(path: grokHomePath, available: homeAvailable)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            HStack(spacing: 12) {
                Button("common.cancel".localized) {
                    onCancel()
                }
                .buttonStyle(.plain)

                Button("common.create".localized) {
                    onSave()
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedProvider == .grok && !homeAvailable)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}

/// Selectable provider card used in profile creation and the setup wizard.
struct ProviderChoiceCard: View {
    let provider: Provider
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ProviderLogoView(provider: provider, size: 20)
                Text(provider.descriptor.displayName)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Color.accentColor.opacity(0.15) : (isHovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.03)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: isSelected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// Provider mark: asset catalog image when present, SF Symbol fallback otherwise.
struct ProviderLogoView: View {
    let provider: Provider
    var size: CGFloat = 14

    var body: some View {
        if let image = NSImage(named: provider.descriptor.logoAssetName) {
            Image(nsImage: image)
                .resizable()
                .renderingMode(.template)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: provider.descriptor.logoSystemSymbolFallback)
                .font(.system(size: size * 0.85, weight: .medium))
                .frame(width: size, height: size)
        }
    }
}
