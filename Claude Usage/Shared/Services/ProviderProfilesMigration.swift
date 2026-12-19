//
//  ProviderProfilesMigration.swift
//  Claude Usage
//
//  One-time move from one global active profile to one active profile per
//  provider. Additive and downgrade-safe: `profiles_v3` and the legacy
//  `activeProfileId` are left in place and keep being written.
//

import Foundation

enum ProviderProfilesMigration {

    /// What the migration decided, for logging and tests.
    struct Plan: Equatable {
        var activeProfileIds: [Provider: UUID]
        var primaryProvider: Provider?
        var iconConfigs: [Provider: MenuBarIconConfiguration]
    }

    /// Pure seeding logic. Existing values always win, so running it again
    /// (or after a partial run) never overwrites a choice.
    static func plan(
        profiles: [Profile],
        legacyActiveProfileId: UUID?,
        existingActiveIds: [Provider: UUID],
        existingPrimary: Provider?,
        existingIconConfigs: [Provider: MenuBarIconConfiguration]
    ) -> Plan {
        var active = existingActiveIds.filter { entry in
            profiles.contains { $0.id == entry.value && $0.provider == entry.key }
        }
        let legacyActive = legacyActiveProfileId.flatMap { id in profiles.first { $0.id == id } }

        if let legacyActive, active[legacyActive.provider] == nil {
            active[legacyActive.provider] = legacyActive.id
        }
        for provider in Provider.allCases where active[provider] == nil {
            if let pick = mostRecentlyUsed(profiles.filter { $0.provider == provider }) {
                active[provider] = pick.id
            }
        }

        var primary = existingPrimary
        if primary == nil {
            primary = legacyActive?.provider ?? profiles.first?.provider
        }

        var icons = existingIconConfigs
        for (provider, id) in active where icons[provider] == nil {
            if let profile = profiles.first(where: { $0.id == id }) {
                icons[provider] = profile.iconConfig
            }
        }

        return Plan(activeProfileIds: active, primaryProvider: primary, iconConfigs: icons)
    }

    /// Providers to show in the multi-mode menu bar: every provider with a
    /// profile marked `isSelectedForDisplay`, else just the primary provider.
    /// Whether an existing multi-mode setup shows two or more profiles of one
    /// provider side by side. Such a setup keeps every-profile display on upgrade,
    /// so nobody loses an item from the menu bar.
    static func showsSeveralProfilesOfOneProvider(profiles: [Profile], multiMode: Bool) -> Bool {
        guard multiMode else { return false }
        let counts = Dictionary(grouping: profiles.filter(\.isSelectedForDisplay), by: \.provider).mapValues(\.count)
        return counts.values.contains { $0 >= 2 }
    }

    static func seedShownProviders(profiles: [Profile], primary: Provider) -> [Provider] {
        let selected = Provider.allCases.filter { provider in
            profiles.contains { $0.provider == provider && $0.isSelectedForDisplay }
        }
        return selected.isEmpty ? [primary] : selected
    }

    /// Latest `lastUsedAt`, then latest `createdAt`, then list order.
    static func mostRecentlyUsed(_ profiles: [Profile]) -> Profile? {
        profiles.enumerated().max { a, b in
            if a.element.lastUsedAt != b.element.lastUsedAt { return a.element.lastUsedAt < b.element.lastUsedAt }
            if a.element.createdAt != b.element.createdAt { return a.element.createdAt < b.element.createdAt }
            return a.offset > b.offset   // earlier in the list wins a full tie
        }?.element
    }

    /// Runs once (flag `providerProfilesMigrationCompleted_v1`). The flag is
    /// set only after every written value reads back equal.
    @discardableResult
    static func performIfNeeded(
        profiles: [Profile],
        profileStore: ProfileStore,
        dataStore: SharedDataStore
    ) -> Bool {
        guard !dataStore.loadProviderProfilesMigrationCompleted() else { return true }
        guard !profiles.isEmpty else { return false }

        let plan = plan(
            profiles: profiles,
            legacyActiveProfileId: profileStore.loadActiveProfileId(),
            existingActiveIds: profileStore.loadActiveProfileIds(),
            existingPrimary: dataStore.loadStoredPrimaryProvider(),
            existingIconConfigs: dataStore.loadProviderIconConfigs()
        )

        profileStore.saveActiveProfileIds(plan.activeProfileIds)
        if let primary = plan.primaryProvider { dataStore.savePrimaryProvider(primary) }
        for (provider, config) in plan.iconConfigs { dataStore.saveIconConfig(config, for: provider) }

        let verified = profileStore.loadActiveProfileIds() == plan.activeProfileIds
            && dataStore.loadStoredPrimaryProvider() == plan.primaryProvider
            && plan.iconConfigs.allSatisfy { dataStore.loadIconConfig(for: $0.key) == $0.value }

        guard verified else {
            LoggingService.shared.logError("ProviderProfilesMigration: verification failed; will retry on next launch")
            return false
        }
        dataStore.saveProviderProfilesMigrationCompleted(true)
        LoggingService.shared.log("ProviderProfilesMigration: seeded \(plan.activeProfileIds.count) provider(s), primary=\(plan.primaryProvider?.rawValue ?? "none"), icon configs=\(plan.iconConfigs.count)")
        return true
    }
}
