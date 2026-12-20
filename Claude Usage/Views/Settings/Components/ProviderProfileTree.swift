//
//  ProviderProfileTree.swift
//  Claude Usage
//
//  Settings sidebar tree: each provider with its profiles under it.
//

import SwiftUI

// MARK: - Provider → Profile Tree

/// Settings sidebar tree: each provider with its profiles. Selecting a profile
/// makes it the one the profile settings below edit (it is NOT activated);
/// "Set active" in the context menu activates it for its provider.
struct ProviderProfileTree: View {
    @Binding var selectedSection: SettingsSection
    var lastProfileSection: SettingsSection = .appearance
    @StateObject private var profileManager = ProfileManager.shared

    /// The provider whose profile the settings pages edit: only its group is
    /// expanded, the others fold to one row so the sidebar stays short.
    private var editingProvider: Provider? { profileManager.settingsProfile?.provider }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(profileManager.providersWithProfiles, id: \.self) { provider in
                if provider == editingProvider {
                    expandedGroup(provider)
                } else {
                    collapsedGroup(provider)
                }
            }

            Button {
                selectedSection = .manageProfiles
            } label: {
                Label("settings.tree.add_provider".localized, systemImage: "plus.circle")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .onChangeCompat(of: profileManager.profiles.map(\.id)) { ids in
            // A deleted profile can't stay selected for editing
            if let editing = profileManager.settingsProfileId, !ids.contains(editing) {
                profileManager.settingsProfileId = nil
            }
        }
    }
}

extension ProviderProfileTree {
    /// The edited provider: its header, every profile, and "Add profile".
    @ViewBuilder
    func expandedGroup(_ provider: Provider) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                // Provider node: its display settings (the menu bar look is per provider)
                profileManager.settingsProfileId = profileManager.activeProfile(for: provider)?.id
                selectedSection = SettingsSection.appearance.landingPage(
                    for: provider, appearanceLocked: profileManager.displayMode == .multi)
            } label: {
                providerHeader(provider, expanded: true)
            }
            .buttonStyle(.plain)
            .help("settings.tree.provider_help".localized)

            ForEach(profileManager.profiles(for: provider)) { profile in
                ProviderProfileTreeRow(profile: profile, provider: provider,
                                       selectedSection: $selectedSection,
                                       lastProfileSection: lastProfileSection)
            }

            if provider.descriptor.capabilities.profileSwitching.allowsMultipleProfiles {
                Button {
                    selectedSection = .manageProfiles
                } label: {
                    Label("settings.tree.add_profile".localized, systemImage: "plus")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.leading, 14)
            }
        }
    }

    /// Any other provider: one row. Clicking it edits that provider's active
    /// profile, the same way clicking the profile itself would.
    func collapsedGroup(_ provider: Provider) -> some View {
        Button {
            guard let profile = profileManager.activeProfile(for: provider)
                ?? profileManager.profiles(for: provider).first else { return }
            ProviderProfileTree.select(profile, of: provider,
                                       selectedSection: $selectedSection,
                                       lastProfileSection: lastProfileSection)
        } label: {
            providerHeader(provider, expanded: false)
        }
        .buttonStyle(.plain)
        .help(profileManager.profiles(for: provider).map(\.name).joined(separator: ", "))
    }

    func providerHeader(_ provider: Provider, expanded: Bool) -> some View {
        HStack(spacing: 5) {
            ProviderLogoView(provider: provider, size: 10)
                .foregroundColor(.secondary)
            Text(provider.descriptor.displayName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(.secondary)
            Spacer()
            Image(systemName: expanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 7, weight: .semibold))
                .foregroundColor(.secondary.opacity(0.7))
                .accessibilityHidden(true)
        }
        .padding(.top, 4)
        .padding(.bottom, expanded ? 0 : 2)
        .contentShape(Rectangle())
    }

    /// Edit `profile` (it is NOT activated). A sidebar selection always shows
    /// its content: from an app-wide page, reopen the last profile page; from
    /// another provider's credential page, this provider's own.
    static func select(_ profile: Profile, of provider: Provider,
                       selectedSection: Binding<SettingsSection>,
                       lastProfileSection: SettingsSection) {
        ProfileManager.shared.settingsProfileId = profile.id
        let current = selectedSection.wrappedValue
        let locked = ProfileManager.shared.displayMode == .multi
        if !current.isProfilePage {
            selectedSection.wrappedValue = lastProfileSection.landingPage(for: provider, appearanceLocked: locked)
        } else if current.isCredential {
            selectedSection.wrappedValue = current.landingPage(for: provider, appearanceLocked: locked)
        }
    }
}

private struct ProviderProfileTreeRow: View {
    let profile: Profile
    let provider: Provider
    @Binding var selectedSection: SettingsSection
    let lastProfileSection: SettingsSection
    @StateObject private var profileManager = ProfileManager.shared

    private var isEditing: Bool { profileManager.settingsProfile?.id == profile.id }
    /// The highlight is strong only while a profile page is open: on an
    /// app-wide page the selection is greyed, since the page is not this profile's.
    private var showsScope: Bool { selectedSection.isProfilePage }
    private var isActive: Bool { profileManager.activeProfileIds[provider] == profile.id }
    /// The green "active" dot only marks a choice when the provider has
    /// more than one profile.
    private var marksActive: Bool {
        isActive && profileManager.profiles.contains { $0.provider == provider && $0.id != profile.id }
    }

    var body: some View {
        Button {
            ProviderProfileTree.select(profile, of: provider,
                                       selectedSection: $selectedSection,
                                       lastProfileSection: lastProfileSection)
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(marksActive ? Color.adaptiveGreen : Color.clear)
                    .frame(width: 5, height: 5)
                Text(profile.name)
                    .font(.system(size: 11, weight: isEditing ? .semibold : .regular))
                    .foregroundColor(isEditing && showsScope ? .primary : .secondary)
                    .lineLimit(1)
                Spacer()
                if profile.hasCliAccount {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 8))
                        .foregroundColor(.green)
                }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(isEditing ? (showsScope ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06)) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 8)
        .help(marksActive ? "settings.tree.active".localized : "")
        .accessibilityValue(marksActive ? "settings.scope.active".localized : "")
        .contextMenu {
            if !isActive {
                Button("settings.tree.set_active".localized) {
                    Task {
                        // Never changes which provider the menu bar shows
                        await profileManager.activateProfile(profile.id, setsPrimary: false, interactive: true)
                    }
                }
            }
        }
    }
}
