//
//  ProfileSelectionRow.swift
//  Claude Usage
//
//  One profile's "show in the menu bar" checkbox for Multi-Profile Display when
//  every selected profile gets an item (several of one provider side by side).
//

import SwiftUI

struct ProfileSelectionRow: View {
    let profile: Profile
    let isSelected: Bool
    let isActive: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: DesignTokens.Spacing.small) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14))
                    .foregroundColor(isSelected ? .accentColor : .secondary)

                ProviderLogoView(provider: profile.provider, size: 11)
                    .foregroundColor(.secondary)

                Text(profile.name)
                    .font(DesignTokens.Typography.body)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if isActive {
                    Text("settings.scope.active".localized)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor)
                        .cornerRadius(4)
                }

                Spacer()
            }
            .padding(.vertical, DesignTokens.Spacing.extraSmall)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
