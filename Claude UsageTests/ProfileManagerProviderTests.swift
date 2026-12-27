import XCTest
@testable import Claude_Usage

/// ProfileManager over isolated stores (suite-scoped UserDefaults, no system
/// integration): per-provider activation, the primary provider, the legacy
/// active id, shown providers and load safety.
@MainActor
final class ProfileManagerProviderTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!
    /// Deallocating main-actor classes created in tests crashes the Swift
    /// runtime (isolated deinit back-deploy); keep them alive for the run.
    private static var retained: [AnyObject] = []

    override func setUp() {
        super.setUp()
        suiteName = "ProfileManagerProviderTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeManager() -> (ProfileManager, ProfileStore, SharedDataStore) {
        let store = ProfileStore(defaults: defaults)
        let data = SharedDataStore(defaults: defaults)
        let manager = ProfileManager(profileStore: store, dataStore: data, integratesWithSystem: false)
        Self.retained.append(contentsOf: [store, data, manager] as [AnyObject])
        return (manager, store, data)
    }

    private func seed(_ profiles: [Profile], active: UUID?) throws {
        defaults.set(try JSONEncoder().encode(profiles), forKey: "profiles_v3")
        if let active { defaults.set(active.uuidString, forKey: "activeProfileId") }
    }

    private func profile(_ name: String, _ provider: Provider, lastUsed: TimeInterval = 0, selected: Bool = true) -> Profile {
        Profile(name: name, provider: provider, isSelectedForDisplay: selected,
                lastUsedAt: Date(timeIntervalSince1970: lastUsed))
    }

    // MARK: - Upgrade

    func testUpgradeSeedsPerProviderStateAndKeepsLegacyId() throws {
        let claudeA = profile("Claude A", .anthropic, lastUsed: 1)
        let claudeB = profile("Claude B", .anthropic, lastUsed: 9)
        let codex = profile("Codex", .codex, lastUsed: 5)
        try seed([claudeA, claudeB, codex], active: codex.id)

        let (manager, store, data) = makeManager()
        manager.loadProfiles()

        XCTAssertEqual(manager.profiles.count, 3)
        XCTAssertEqual(manager.primaryProvider, .codex, "primary follows the old active profile")
        XCTAssertEqual(manager.activeProfile?.id, codex.id)
        XCTAssertEqual(manager.activeProfile(for: .anthropic)?.id, claudeB.id, "most recently used")
        XCTAssertEqual(store.loadActiveProfileId(), codex.id)
        XCTAssertTrue(data.loadProviderProfilesMigrationCompleted())
        XCTAssertEqual(Set(manager.shownProviders), [.anthropic, .codex])
        // Only each shown provider's active profile stays selected for display
        XCTAssertEqual(manager.profiles.filter(\.isSelectedForDisplay).map(\.id).sorted { $0.uuidString < $1.uuidString },
                       [claudeB.id, codex.id].sorted { $0.uuidString < $1.uuidString })
    }

    func testLoadingTwiceChangesNothing() throws {
        try seed([profile("A", .anthropic), profile("B", .codex)], active: nil)
        let (first, _, _) = makeManager()
        first.loadProfiles()
        let ids = first.activeProfileIds
        let (second, _, _) = makeManager()
        second.loadProfiles()
        XCTAssertEqual(second.activeProfileIds, ids)
    }

    // MARK: - Activation is per provider

    func testActivatingCodexDoesNotChangeClaude() async throws {
        let claude = profile("Claude", .anthropic)
        let codexA = profile("Codex A", .codex, lastUsed: 5)
        let codexB = profile("Codex B", .codex, lastUsed: 1)
        try seed([claude, codexA, codexB], active: claude.id)
        let (manager, store, _) = makeManager()
        manager.loadProfiles()

        let ok = await manager.activateProfile(codexB.id, setsPrimary: false)
        XCTAssertTrue(ok)
        XCTAssertEqual(manager.activeProfile(for: .codex)?.id, codexB.id)
        XCTAssertEqual(manager.activeProfile(for: .anthropic)?.id, claude.id)
        XCTAssertEqual(manager.primaryProvider, .anthropic)
        XCTAssertEqual(manager.activeProfile?.id, claude.id, "the primary provider's profile is still shown")
        XCTAssertEqual(store.loadActiveProfileId(), claude.id, "legacy id stays the primary's active profile")
    }

    func testSetsPrimaryMovesTheShownProfile() async throws {
        let claude = profile("Claude", .anthropic)
        let codex = profile("Codex", .codex)
        try seed([claude, codex], active: claude.id)
        let (manager, store, data) = makeManager()
        manager.loadProfiles()

        await manager.activateProfile(codex.id, setsPrimary: true)
        XCTAssertEqual(manager.primaryProvider, .codex)
        XCTAssertEqual(manager.activeProfile?.id, codex.id)
        XCTAssertEqual(data.loadPrimaryProvider(), .codex)
        XCTAssertEqual(store.loadActiveProfileId(), codex.id)
    }

    // MARK: - Delete

    func testDeletingActiveProfileFallsBackWithinProvider() async throws {
        let claude = profile("Claude", .anthropic)
        let codexA = profile("Codex A", .codex, lastUsed: 5)
        let codexB = profile("Codex B", .codex, lastUsed: 1)
        try seed([claude, codexA, codexB], active: claude.id)
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertEqual(manager.activeProfile(for: .codex)?.id, codexA.id)

        try manager.deleteProfile(codexA.id)
        // The replacement activation runs in a Task
        for _ in 0..<50 where manager.activeProfileIds[.codex] != codexB.id {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(manager.activeProfileIds[.codex], codexB.id)
        XCTAssertEqual(manager.activeProfile(for: .anthropic)?.id, claude.id)
    }

    func testDeletingProvidersLastProfileRemovesItsMenuBarItem() throws {
        let claude = profile("Claude", .anthropic)
        let codex = profile("Codex", .codex)
        try seed([claude, codex], active: claude.id)
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertTrue(manager.shownProviders.contains(.codex))

        try manager.deleteProfile(codex.id)
        XCTAssertFalse(manager.shownProviders.contains(.codex))
        XCTAssertNil(manager.activeProfileIds[.codex])
    }

    // MARK: - Create

    func testFirstProfileOfAProviderBecomesActiveAndShown() throws {
        try seed([profile("Claude", .anthropic)], active: nil)
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertFalse(manager.shownProviders.contains(.codex))

        let codex = try XCTUnwrap(manager.createProfile(name: "Codex", provider: .codex))
        XCTAssertEqual(manager.activeProfileIds[.codex], codex.id)
        XCTAssertTrue(manager.shownProviders.contains(.codex))
        XCTAssertEqual(manager.primaryProvider, .anthropic, "creating never changes the primary provider")
    }

    // MARK: - Icon config belongs to the provider

    func testIconConfigIsMirroredIntoEveryProfileOfTheProvider() throws {
        let a = profile("A", .anthropic)
        let b = profile("B", .anthropic)
        let codex = profile("Codex", .codex)
        try seed([a, b, codex], active: a.id)
        let (manager, _, data) = makeManager()
        manager.loadProfiles()

        var config = MenuBarIconConfiguration.default
        config.showRemainingPercentage.toggle()
        manager.updateIconConfig(config, for: a.id)

        XCTAssertEqual(data.loadIconConfig(for: .anthropic), config)
        XCTAssertEqual(manager.profiles.first { $0.id == b.id }?.iconConfig, config)
        XCTAssertNotEqual(manager.profiles.first { $0.id == codex.id }?.iconConfig, config)
    }

    // MARK: - Load safety

    func testUndecodableEntriesSurviveAndNoDataIsLost() throws {
        let good = profile("Good", .anthropic)
        var array = try JSONSerialization.jsonObject(with: JSONEncoder().encode([good])) as! [Any]
        array.append(["id": UUID().uuidString, "name": "Bad", "refreshInterval": "fast"])
        defaults.set(try JSONSerialization.data(withJSONObject: array), forKey: "profiles_v3")

        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertEqual(manager.profiles.map(\.name), ["Good"])

        // Any save keeps the bad entry in storage
        manager.updateProfile(manager.profiles[0])
        let stored = try JSONSerialization.jsonObject(with: defaults.data(forKey: "profiles_v3")!) as! [[String: Any]]
        XCTAssertEqual(stored.count, 2)
        XCTAssertTrue(stored.contains { $0["name"] as? String == "Bad" })
    }

    func testAllEntriesUndecodableStillKeepsThem() throws {
        let bad: [[String: Any]] = [["id": UUID().uuidString, "name": "Bad", "refreshInterval": "fast"]]
        defaults.set(try JSONSerialization.data(withJSONObject: bad), forKey: "profiles_v3")

        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertEqual(manager.profiles.count, 1, "a default profile so the app works")
        let stored = try JSONSerialization.jsonObject(with: defaults.data(forKey: "profiles_v3")!) as! [[String: Any]]
        XCTAssertTrue(stored.contains { $0["name"] as? String == "Bad" }, "the unreadable entry is not overwritten")
    }

    func testUnreadableDataIsSetAsideNotOverwritten() throws {
        defaults.set(Data("garbage".utf8), forKey: "profiles_v3")
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertEqual(manager.profiles.count, 1)
        let aside = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("profiles_v3_unreadable_") }
        XCTAssertEqual(aside.count, 1)
        XCTAssertEqual(defaults.data(forKey: aside[0]), Data("garbage".utf8))
    }

    func testFirstLaunchCreatesDefaultProfile() {
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertEqual(manager.profiles.count, 1)
        XCTAssertNotNil(manager.activeProfile)
    }

    // MARK: - Shown providers

    func testShownProvidersKeepAtLeastOne() async throws {
        try seed([profile("Claude", .anthropic), profile("Codex", .codex)], active: nil)
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        manager.setShownProviders([])
        XCTAssertEqual(manager.shownProviders, [manager.primaryProvider])
    }

    func testSelectedProfilesInMultiModeAreProviderActives() throws {
        let claudeA = profile("Claude A", .anthropic, lastUsed: 9)
        let claudeB = profile("Claude B", .anthropic, lastUsed: 1)
        let codex = profile("Codex", .codex)
        try seed([claudeA, claudeB, codex], active: claudeA.id)
        defaults.set("multi", forKey: "profileDisplayMode")
        // The user chose one item per provider (a setup with two Claude profiles
        // shown would otherwise keep every-profile display on upgrade).
        defaults.set(false, forKey: "multiDisplayEveryProfile")
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertEqual(manager.displayMode, .multi)
        XCTAssertEqual(Set(manager.getSelectedProfiles().map(\.id)), [claudeA.id, codex.id])
    }

    // MARK: - Review fixes

    func testChangingProviderCarriesPerProviderState() throws {
        let first = profile("First", .anthropic)
        try seed([first], active: first.id)
        let (manager, _, _) = makeManager()
        manager.loadProfiles()

        manager.changeProvider(of: first.id, to: .codex)
        XCTAssertNil(manager.activeProfileIds[.anthropic])
        XCTAssertEqual(manager.activeProfileIds[.codex], first.id)
        XCTAssertEqual(manager.primaryProvider, .codex)
        XCTAssertEqual(manager.shownProviders, [.codex])
        XCTAssertEqual(manager.activeProfile?.id, first.id)
        XCTAssertTrue(manager.profiles[0].isSelectedForDisplay)
        XCTAssertNil(manager.activeProfile(for: .anthropic), "a stale id never resolves to another provider's profile")
    }

    func testLegacyIdChangedByOlderBuildIsAdopted() throws {
        let a = profile("A", .anthropic, lastUsed: 9)
        let b = profile("B", .anthropic, lastUsed: 1)
        try seed([a, b], active: a.id)
        let (first, _, _) = makeManager()
        first.loadProfiles()
        XCTAssertEqual(first.activeProfileIds[.anthropic], a.id)

        // An older build switches globally to B, then this build runs again
        defaults.set(b.id.uuidString, forKey: "activeProfileId")
        let (second, _, _) = makeManager()
        second.loadProfiles()
        XCTAssertEqual(second.activeProfileIds[.anthropic], b.id)
        XCTAssertEqual(second.activeProfile?.id, b.id)
    }

    func testNewSecondProfileIsNotSelectedForDisplay() throws {
        try seed([profile("Claude", .anthropic)], active: nil)
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        let second = try XCTUnwrap(manager.createProfile(name: "Claude 2", provider: .anthropic))
        XCTAssertEqual(manager.profiles.first { $0.id == second.id }?.isSelectedForDisplay, false)
    }

    func testDeletingLastProfileOfOnlyShownProviderShowsTheNextOne() throws {
        let claude = profile("Claude", .anthropic)
        let codex = profile("Codex", .codex)
        try seed([claude, codex], active: codex.id)
        defaults.set(["codex"], forKey: "shownProviders")
        defaults.set(true, forKey: "shownProvidersMigrationCompleted_v1")
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertFalse(manager.profiles.first { $0.id == claude.id }!.isSelectedForDisplay)

        try manager.deleteProfile(codex.id)
        XCTAssertEqual(manager.shownProviders, [.anthropic])
        XCTAssertTrue(manager.profiles.first { $0.id == claude.id }!.isSelectedForDisplay)
        XCTAssertEqual(manager.activeProfile?.id, claude.id)
    }

    func testDeletingActiveProfileNeverLeavesItResolved() throws {
        let a = profile("A", .anthropic, lastUsed: 9)
        let b = profile("B", .anthropic, lastUsed: 1)
        try seed([a, b], active: a.id)
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        try manager.deleteProfile(a.id)
        // Synchronously, before the replacement activation runs
        XCTAssertEqual(manager.activeProfile?.id, b.id)
        XCTAssertTrue(manager.profiles.first { $0.id == b.id }!.isSelectedForDisplay)
    }

    // MARK: - Every-profile display (side-by-side profiles of one provider)

    private func waitForMain() {
        let done = expectation(description: "main queue")
        DispatchQueue.main.async { done.fulfill() }
        wait(for: [done], timeout: 2)
    }

    func testMultiModeUpgradeWithTwoClaudeProfilesKeepsBothShown() throws {
        let claudeA = profile("Claude A", .anthropic, lastUsed: 1)
        let claudeB = profile("Claude B", .anthropic, lastUsed: 9)
        let codex = profile("Codex", .codex, lastUsed: 5, selected: false)
        try seed([claudeA, claudeB, codex], active: claudeA.id)
        defaults.set("multi", forKey: "profileDisplayMode")

        let (manager, store, data) = makeManager()
        manager.loadProfiles()

        XCTAssertEqual(data.loadMultiDisplayEveryProfile(), true, "decided once, on first launch")
        XCTAssertTrue(manager.showsEveryProfile)
        XCTAssertEqual(manager.profiles.count, 3, "no profile lost")
        XCTAssertEqual(Set(manager.getSelectedProfiles().map(\.id)), [claudeA.id, claudeB.id], "both Claude profiles keep their item")
        XCTAssertEqual(Set(store.loadProfiles().filter(\.isSelectedForDisplay).map(\.id)), [claudeA.id, claudeB.id], "flags not rewritten on disk")
        XCTAssertNotNil(store.loadActiveProfileId(), "legacy active id still written")
    }

    func testMultiModeUpgradeWithOneProfilePerProviderUsesPerProviderDisplay() throws {
        try seed([profile("Claude", .anthropic), profile("Codex", .codex)], active: nil)
        defaults.set("multi", forKey: "profileDisplayMode")
        let (manager, _, data) = makeManager()
        manager.loadProfiles()
        XCTAssertEqual(data.loadMultiDisplayEveryProfile(), false)
        XCTAssertFalse(manager.showsEveryProfile)
    }

    func testEveryProfileModeTogglesSingleProfilesAndKeepsOne() throws {
        let claudeA = profile("Claude A", .anthropic, lastUsed: 1)
        let claudeB = profile("Claude B", .anthropic, lastUsed: 9)
        try seed([claudeA, claudeB], active: claudeA.id)
        defaults.set("multi", forKey: "profileDisplayMode")
        let (manager, _, _) = makeManager()
        manager.loadProfiles()

        manager.toggleProfileSelection(claudeA.id)
        waitForMain()
        XCTAssertEqual(manager.getSelectedProfiles().map(\.id), [claudeB.id])
        manager.toggleProfileSelection(claudeB.id)
        waitForMain()
        XCTAssertEqual(manager.getSelectedProfiles().map(\.id), [claudeB.id], "the last item can't be removed")
    }

    func testTurningEveryProfileOffFallsBackToActiveProfilePerProvider() throws {
        let claudeA = profile("Claude A", .anthropic, lastUsed: 1)
        let claudeB = profile("Claude B", .anthropic, lastUsed: 9)
        try seed([claudeA, claudeB], active: claudeB.id)
        defaults.set("multi", forKey: "profileDisplayMode")
        let (manager, _, data) = makeManager()
        manager.loadProfiles()
        XCTAssertTrue(manager.showsEveryProfile)

        manager.setShowsEveryProfile(false)
        waitForMain()
        XCTAssertEqual(data.loadMultiDisplayEveryProfile(), false)
        XCTAssertEqual(manager.getSelectedProfiles().map(\.id), [manager.activeProfile(for: .anthropic)!.id])
    }

    // MARK: - Review fixes: changeProvider and delete

    func testWizardMovingTheActiveProfileKeepsItShownAndRefillsTheOldProvider() throws {
        let a1 = profile("A1", .anthropic, lastUsed: 9)
        let a2 = profile("A2", .anthropic, lastUsed: 1)
        try seed([a1, a2], active: a1.id)
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertEqual(manager.activeProfile?.id, a1.id)

        manager.changeProvider(of: a1.id, to: .codex)

        XCTAssertEqual(manager.activeProfile?.id, a1.id, "the profile being set up stays the one shown")
        XCTAssertEqual(manager.primaryProvider, .codex)
        XCTAssertEqual(manager.activeProfile(for: .codex)?.id, a1.id)
        XCTAssertEqual(manager.activeProfile(for: .anthropic)?.id, a2.id, "the old provider keeps an active profile")
    }

    func testWizardMovingTheShownProfileToAProviderWithAnActiveProfileStillShowsIt() throws {
        let c1 = profile("C1", .codex, lastUsed: 9)
        let a1 = profile("A1", .anthropic, lastUsed: 1)
        try seed([c1, a1], active: c1.id)
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertEqual(manager.activeProfile?.id, c1.id)

        manager.changeProvider(of: c1.id, to: .anthropic)
        XCTAssertEqual(manager.activeProfile?.id, c1.id)
        XCTAssertEqual(manager.activeProfile(for: .anthropic)?.id, c1.id)
    }

    /// A provider with `profileSwitching == .none` keeps one profile: changeProvider
    /// (the setup wizard's path) refuses to convert a second profile into it.
    func testChangeProviderNeverMakesASecondProfileOfAOneProfileProvider() throws {
        XCTAssertFalse(Provider.qwencloud.descriptor.capabilities.profileSwitching.allowsMultipleProfiles)
        let qwen = profile("Qwen", .qwencloud, lastUsed: 1)
        let claude = profile("Claude", .anthropic, lastUsed: 9)
        try seed([qwen, claude], active: claude.id)
        let (manager, store, _) = makeManager()
        manager.loadProfiles()

        XCTAssertEqual(manager.soleProfile(of: .qwencloud, otherThan: claude.id)?.id, qwen.id)
        XCTAssertNil(manager.soleProfile(of: .qwencloud, otherThan: qwen.id), "the profile itself is no conflict")
        XCTAssertNil(manager.soleProfile(of: .codex, otherThan: claude.id), "multi-profile providers never conflict")

        XCTAssertFalse(manager.changeProvider(of: claude.id, to: .qwencloud))
        XCTAssertEqual(manager.profiles(for: .qwencloud).map(\.id), [qwen.id])
        XCTAssertEqual(manager.profiles.first { $0.id == claude.id }?.provider, .anthropic)
        XCTAssertEqual(manager.activeProfileIds[.qwencloud], qwen.id)
        XCTAssertEqual(store.loadProfiles().filter { $0.provider == .qwencloud }.count, 1)

        // Once the only one is gone, the conversion goes through.
        XCTAssertTrue(manager.changeProvider(of: qwen.id, to: .codex))
        XCTAssertTrue(manager.changeProvider(of: claude.id, to: .qwencloud))
        XCTAssertEqual(manager.profiles(for: .qwencloud).map(\.id), [claude.id])
    }

    func testDeletingASelectedProfileInEveryProfileModeKeepsOneSelected() throws {
        let claudeA = profile("Claude A", .anthropic, lastUsed: 1)
        let claudeB = profile("Claude B", .anthropic, lastUsed: 9)
        try seed([claudeA, claudeB], active: claudeA.id)
        defaults.set("multi", forKey: "profileDisplayMode")
        let (manager, _, _) = makeManager()
        manager.loadProfiles()
        XCTAssertTrue(manager.showsEveryProfile)
        try manager.deleteProfile(claudeB.id)
        XCTAssertEqual(manager.profiles.filter(\.isSelectedForDisplay).map(\.id), [claudeA.id])
    }
}
