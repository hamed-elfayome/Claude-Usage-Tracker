//
//  ProfileIconPicker.swift
//  Claude Usage
//
//  Grid of profile icon choices: provider logo, initial letter and the
//  curated SF Symbols. Shown in a popover from the Manage Profiles row.
//

import SwiftUI

struct ProfileIconPicker: View {
    let provider: Provider
    let profileName: String
    let selection: ProfileIcon
    let onSelect: (ProfileIcon) -> Void

    private let columns = Array(repeating: GridItem(.fixed(34), spacing: 6), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("profile_icon.title".localized)
                .font(.system(size: 12, weight: .semibold))

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(ProfileIcon.allChoices, id: \.id) { icon in
                    ProfileIconCell(
                        icon: icon,
                        provider: provider,
                        profileName: profileName,
                        isSelected: icon == selection,
                        action: { onSelect(icon) }
                    )
                }
            }

            Text("profile_icon.hint".localized)
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
        .padding(12)
    }
}

private struct ProfileIconCell: View {
    let icon: ProfileIcon
    let provider: Provider
    let profileName: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var label: String {
        switch icon {
        case .providerLogo: return "profile_icon.logo".localized(with: ProviderRegistry.descriptor(for: provider).displayName)
        case .initial: return "profile_icon.initial".localized
        case .symbol(let s): return s.label
        }
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Color.accentColor.opacity(0.15)
                          : (isHovered ? Color.primary.opacity(0.06) : Color.clear))
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1),
                                  lineWidth: isSelected ? 1.5 : 1)
                // `.initial` previews the single letter the menu bar draws.
                if icon == .initial {
                    Text(ProfileIconImage.initial(of: profileName).isEmpty ? "A" : ProfileIconImage.initial(of: profileName))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                } else {
                    ProfileBadgeView(icon: icon, provider: provider, name: profileName, glyphSize: 16)
                }
            }
            .foregroundColor(isSelected ? .accentColor : .primary)
            .frame(width: 34, height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .onHover { isHovered = $0 }
    }
}
