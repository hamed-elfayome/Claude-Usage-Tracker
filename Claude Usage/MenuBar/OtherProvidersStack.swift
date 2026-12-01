//
//  OtherProvidersStack.swift
//  Claude Usage
//
//  Popover section listing the other providers' usage in single mode.
//

import SwiftUI

// MARK: - Other providers (single mode)

/// Single mode: the menu bar shows the primary provider; the popover lists
/// every other provider that has profiles, each with its own switcher and
/// its full usage.
struct OtherProvidersStack: View {
    @StateObject private var profileManager = ProfileManager.shared
    let primaryProvider: Provider
    let onManageProfiles: () -> Void

    private var providers: [Provider] {
        let others = profileManager.providersWithProfiles.filter { $0 != primaryProvider }
        // Shown providers first (their order), then the rest
        let shown = profileManager.shownProviders.filter { others.contains($0) }
        return shown + others.filter { !shown.contains($0) }
    }

    var body: some View {
        ForEach(providers, id: \.self) { provider in
            let profile = profileManager.activeProfile(for: provider)
            VStack(alignment: .leading, spacing: 4) {
                PopoverDivider()
                HStack(spacing: 6) {
                    ProviderLogoView(provider: provider, size: 11)
                        .foregroundColor(.secondary)
                    Text(provider.descriptor.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                    ProfileSwitcherCompact(provider: provider, onManageProfiles: onManageProfiles,
                                           font: .system(size: 11, weight: .bold))
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 6)

                if let usage = profile?.claudeUsage {
                    SmartUsageDashboard(usage: usage, apiUsage: nil, provider: provider,
                                        monthlySpendLimitCents: profile?.monthlySpendLimitCents)
                    if Date().timeIntervalSince(usage.lastUpdated) > max(profile?.refreshInterval ?? 30, 60) * 2 {
                        Text(String(format: "popover.provider_updated_ago".localized, Self.relative(usage.lastUpdated)))
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 14)
                    }
                } else {
                    Text("popover.provider_no_data".localized)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 14)
                }
            }
        }
    }

    private static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
