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
    @StateObject private var profileManager = ProfileManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(profileManager.providersWithProfiles, id: \.self) { provider in
                HStack(spacing: 5) {
                    ProviderLogoView(provider: provider, size: 10)
                        .foregroundColor(.secondary)
                    Text(provider.descriptor.displayName)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.top, 4)
                .contentShape(Rectangle())
                .onTapGesture {
                    // Provider node: its display settings (the menu bar look is per provider)
                    profileManager.settingsProfileId = profileManager.activeProfile(for: provider)?.id
                    selectedSection = .appearance
                }
                .help("settings.tree.provider_help".localized)

                ForEach(profileManager.profiles(for: provider)) { profile in
                    ProviderProfileTreeRow(profile: profile, provider: provider)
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

private struct ProviderProfileTreeRow: View {
    let profile: Profile
    let provider: Provider
    @StateObject private var profileManager = ProfileManager.shared

    private var isEditing: Bool { profileManager.settingsProfile?.id == profile.id }
    private var isActive: Bool { profileManager.activeProfileIds[provider] == profile.id }

    var body: some View {
        Button {
            profileManager.settingsProfileId = profile.id
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(isActive ? Color.adaptiveGreen : Color.clear)
                    .frame(width: 5, height: 5)
                Text(profile.name)
                    .font(.system(size: 11, weight: isEditing ? .semibold : .regular))
                    .foregroundColor(isEditing ? .primary : .secondary)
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
                    .fill(isEditing ? Color.accentColor.opacity(0.15) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 8)
        .help(isActive ? "settings.tree.active".localized : "")
        .contextMenu {
            if !isActive {
                Button("settings.tree.set_active".localized) {
                    Task {
                        // Never changes which provider the menu bar shows
                        await profileManager.activateProfile(profile.id, setsPrimary: false)
                    }
                }
            }
        }
    }
}
