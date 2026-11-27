import XCTest
@testable import Claude_Usage

/// Provider → profiles, part 1: per-provider active profile, the migration
/// that seeds it, the profileSwitching capability, and load-safety (one bad
/// profile must never wipe the others).
@MainActor
final class ProviderProfilesTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "ProviderProfilesTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    /// Stores are retained for the whole run: deallocating a main-actor-isolated
    /// class from a test crashes in the Swift runtime (isolated deinit
    /// back-deploy bug), unrelated to the code under test.
    private static var retained: [AnyObject] = []

    private func makeProfileStore() -> ProfileStore {
        let store = ProfileStore(defaults: defaults)
        Self.retained.append(store)
        return store
    }

    private func makeDataStore() -> SharedDataStore {
        let store = SharedDataStore(defaults: defaults)
        Self.retained.append(store)
        return store
    }

    private func profile(_ name: String, _ provider: Provider, lastUsed: TimeInterval = 0, created: TimeInterval = 0) -> Profile {
        Profile(name: name, provider: provider,
                createdAt: Date(timeIntervalSince1970: created),
                lastUsedAt: Date(timeIntervalSince1970: lastUsed))
    }

    private func encoded(_ profiles: [Profile]) throws -> Data {
        try JSONEncoder().encode(profiles)
    }

    // MARK: - Capability

    func testProfileSwitchingPerProvider() {
        XCTAssertEqual(Provider.anthropic.descriptor.capabilities.profileSwitching, .cliSwap)
        XCTAssertEqual(Provider.codex.descriptor.capabilities.profileSwitching, .trackingOnly)
        XCTAssertTrue(ProfileSwitching.cliSwap.swapsCLI)
        XCTAssertFalse(ProfileSwitching.trackingOnly.swapsCLI)
        XCTAssertTrue(ProfileSwitching.trackingOnly.allowsMultipleProfiles)
        XCTAssertFalse(ProfileSwitching.none.allowsMultipleProfiles)
    }

    // MARK: - Lossy decoding

    func testOneMalformedProfileDoesNotDropTheOthers() throws {
        let good = try encoded([profile("A", .anthropic), profile("B", .codex)])
        var array = try JSONSerialization.jsonObject(with: good) as! [Any]
        array.insert(["id": UUID().uuidString, "name": "Bad", "refreshInterval": "fast"], at: 1)
        let data = try JSONSerialization.data(withJSONObject: array)

        let result = try ProfileStore.decodeLossy(data)
        XCTAssertEqual(result.profiles.map(\.name), ["A", "B"])
        XCTAssertEqual(result.failed.count, 1)
        XCTAssertEqual(result.failed.first?.index, 1)
    }

    func testSpliceKeepsUndecodableEntryAtItsIndex() throws {
        let raw = Data(#"{"name":"Bad","refreshInterval":"fast"}"#.utf8)
        let spliced = try ProfileStore.splice([(index: 1, raw: raw)], into: try encoded([profile("A", .anthropic), profile("B", .codex)]))
        let array = try JSONSerialization.jsonObject(with: spliced) as! [[String: Any]]
        XCTAssertEqual(array.count, 3)
        XCTAssertEqual(array[1]["name"] as? String, "Bad")
        XCTAssertEqual(array[1]["refreshInterval"] as? String, "fast")
        XCTAssertEqual(array[2]["name"] as? String, "B")
    }

    func testNonArrayDataThrows() {
        XCTAssertThrowsError(try ProfileStore.decodeLossy(Data(#"{"not":"an array"}"#.utf8)))
        XCTAssertThrowsError(try ProfileStore.decodeLossy(Data("garbage".utf8)))
    }

    func testLoadResultFlagsStoredButUnreadableData() {
        let store = makeProfileStore()
        XCTAssertFalse(store.loadProfilesResult().hadStoredData)

        defaults.set(Data("garbage".utf8), forKey: "profiles_v3")
        let result = store.loadProfilesResult()
        XCTAssertTrue(result.hadStoredData)
        XCTAssertTrue(result.unreadable)
        XCTAssertTrue(result.profiles.isEmpty)
    }

    func testQuarantineMovesUnreadableDataAside() {
        let store = makeProfileStore()
        defaults.set(Data("garbage".utf8), forKey: "profiles_v3")
        store.quarantineUnreadableProfiles()
        XCTAssertNil(defaults.data(forKey: "profiles_v3"))
        let aside = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("profiles_v3_unreadable_") }
        XCTAssertEqual(aside.count, 1)
        XCTAssertEqual(defaults.data(forKey: aside[0]), Data("garbage".utf8))
    }

    // MARK: - Upgrade backup

    func testBackupStripsSecretsEvenFromUndecodableEntries() throws {
        let json = #"[{"id":"11111111-2222-3333-4444-555555555555","name":"A","claudeSessionKey":"sk-secret","cliCredentialsJSON":"{}"},{"name":"Bad","codexCredentialsJSON":"x","apiSessionKey":"y","refreshInterval":"fast"}]"#
        defaults.set(Data(json.utf8), forKey: "profiles_v3")
        let store = makeProfileStore()
        store.backupRawProfilesIfNeeded(appVersion: "9.9.9")

        let backup = try XCTUnwrap(defaults.data(forKey: "profiles_v3_backup_9.9.9"))
        let text = String(decoding: backup, as: UTF8.self)
        for secret in ["sk-secret", "claudeSessionKey", "cliCredentialsJSON", "codexCredentialsJSON", "apiSessionKey"] {
            XCTAssertFalse(text.contains(secret), "backup must not contain \(secret)")
        }
        XCTAssertTrue(text.contains("Bad"))
    }

    func testBackupRunsOncePerVersionAndKeepsTwo() {
        defaults.set(try! encoded([profile("A", .anthropic)]), forKey: "profiles_v3")
        let store = makeProfileStore()
        store.backupRawProfilesIfNeeded(appVersion: "1.0")
        let first = defaults.data(forKey: "profiles_v3_backup_1.0")
        defaults.set(try! encoded([profile("Changed", .anthropic)]), forKey: "profiles_v3")
        store.backupRawProfilesIfNeeded(appVersion: "1.0")
        XCTAssertEqual(defaults.data(forKey: "profiles_v3_backup_1.0"), first, "same version must not back up again")

        store.backupRawProfilesIfNeeded(appVersion: "2.0")
        store.backupRawProfilesIfNeeded(appVersion: "3.0")
        let backups = defaults.dictionaryRepresentation().keys
            .filter { $0.hasPrefix("profiles_v3_backup_") && !$0.hasSuffix(".date") }
        XCTAssertEqual(backups.count, 2)
    }

    func testNonArrayDataIsNotBackedUp() {
        defaults.set(Data("sk-raw-secret".utf8), forKey: "profiles_v3")
        makeProfileStore().backupRawProfilesIfNeeded(appVersion: "1.0")
        XCTAssertNil(defaults.data(forKey: "profiles_v3_backup_1.0"))
    }

    // MARK: - Active map codec

    func testActiveProfileIdsCodecTolerance() {
        let id = UUID()
        let data = try! JSONEncoder().encode(["anthropic": id.uuidString, "futureProvider": UUID().uuidString, "codex": "not-a-uuid"])
        XCTAssertEqual(ProfileStore.decodeActiveProfileIds(data), [.anthropic: id])
        XCTAssertEqual(ProfileStore.decodeActiveProfileIds(Data("[1,2]".utf8)), [:])

        let store = makeProfileStore()
        XCTAssertEqual(store.loadActiveProfileIds(), [:], "missing key loads as empty")
    }

    func testSavingActiveIdsPreservesUnknownProviders() throws {
        let future = UUID().uuidString
        defaults.set(try JSONEncoder().encode(["futureProvider": future]), forKey: "activeProfileIdByProvider")
        let store = makeProfileStore()
        let id = UUID()
        store.saveActiveProfileIds([.codex: id])
        let raw = try JSONDecoder().decode([String: String].self, from: defaults.data(forKey: "activeProfileIdByProvider")!)
        XCTAssertEqual(raw["futureProvider"], future)
        XCTAssertEqual(raw["codex"], id.uuidString)
    }

    // MARK: - SharedDataStore provider settings

    func testPrimaryProviderAndIconConfigCodecs() {
        let store = makeDataStore()
        XCTAssertNil(store.loadStoredPrimaryProvider())
        XCTAssertEqual(store.loadPrimaryProvider(), .anthropic)
        defaults.set("futureProvider", forKey: "primaryProvider")
        XCTAssertEqual(store.loadPrimaryProvider(), .anthropic, "unknown value falls back")
        store.savePrimaryProvider(.codex)
        XCTAssertEqual(store.loadPrimaryProvider(), .codex)

        XCTAssertEqual(store.loadProviderIconConfigs().count, 0)
        defaults.set(Data("garbage".utf8), forKey: "providerIconConfigs")
        XCTAssertEqual(store.loadProviderIconConfigs().count, 0, "malformed data is ignored")
        defaults.removeObject(forKey: "providerIconConfigs")

        var config = MenuBarIconConfiguration.default
        config.showRemainingPercentage.toggle()
        store.saveIconConfig(config, for: .codex)
        XCTAssertEqual(store.loadIconConfig(for: .codex), config)
        XCTAssertNil(store.loadIconConfig(for: .anthropic))
    }

    // MARK: - Migration

    func testMigrationPlanMixedProviders() {
        let claudeOld = profile("Claude old", .anthropic, lastUsed: 10)
        let claudeActive = profile("Claude active", .anthropic, lastUsed: 5)
        let codexRecent = profile("Codex recent", .codex, lastUsed: 50)
        let codexOld = profile("Codex old", .codex, lastUsed: 1)
        let plan = ProviderProfilesMigration.plan(
            profiles: [claudeOld, claudeActive, codexOld, codexRecent],
            legacyActiveProfileId: claudeActive.id,
            existingActiveIds: [:], existingPrimary: nil, existingIconConfigs: [:])

        XCTAssertEqual(plan.activeProfileIds[.anthropic], claudeActive.id, "legacy active wins for its provider")
        XCTAssertEqual(plan.activeProfileIds[.codex], codexRecent.id, "other providers get their latest lastUsedAt")
        XCTAssertEqual(plan.primaryProvider, .anthropic)
        XCTAssertEqual(plan.iconConfigs.count, 2)
    }

    func testMigrationPrimaryFollowsLegacyActiveProvider() {
        let claude = profile("Claude", .anthropic)
        let codex = profile("Codex", .codex)
        let plan = ProviderProfilesMigration.plan(
            profiles: [claude, codex], legacyActiveProfileId: codex.id,
            existingActiveIds: [:], existingPrimary: nil, existingIconConfigs: [:])
        XCTAssertEqual(plan.primaryProvider, .codex)
    }

    func testMigrationKeepsExistingValues() {
        let a = profile("A", .anthropic, lastUsed: 1)
        let b = profile("B", .anthropic, lastUsed: 99)
        var icon = MenuBarIconConfiguration.default
        icon.showTimeMarker.toggle()
        let plan = ProviderProfilesMigration.plan(
            profiles: [a, b], legacyActiveProfileId: b.id,
            existingActiveIds: [.anthropic: a.id], existingPrimary: .codex,
            existingIconConfigs: [.anthropic: icon])
        XCTAssertEqual(plan.activeProfileIds[.anthropic], a.id)
        XCTAssertEqual(plan.primaryProvider, .codex)
        XCTAssertEqual(plan.iconConfigs[.anthropic], icon)
    }

    func testMigrationDropsStaleOrMismatchedExistingIds() {
        let a = profile("A", .anthropic)
        let plan = ProviderProfilesMigration.plan(
            profiles: [a], legacyActiveProfileId: nil,
            existingActiveIds: [.anthropic: UUID(), .codex: a.id],
            existingPrimary: nil, existingIconConfigs: [:])
        XCTAssertEqual(plan.activeProfileIds, [.anthropic: a.id])
    }

    func testPerformIfNeededIsIdempotentAndSetsFlag() {
        let profileStore = makeProfileStore()
        let dataStore = makeDataStore()
        let claude = profile("Claude", .anthropic)
        let codex = profile("Codex", .codex)
        profileStore.saveActiveProfileId(codex.id)

        XCTAssertTrue(ProviderProfilesMigration.performIfNeeded(profiles: [claude, codex], profileStore: profileStore, dataStore: dataStore))
        XCTAssertTrue(dataStore.loadProviderProfilesMigrationCompleted())
        XCTAssertEqual(profileStore.loadActiveProfileIds(), [.anthropic: claude.id, .codex: codex.id])
        XCTAssertEqual(dataStore.loadPrimaryProvider(), .codex)

        // A second run changes nothing, even if the inputs changed meanwhile.
        dataStore.savePrimaryProvider(.anthropic)
        XCTAssertTrue(ProviderProfilesMigration.performIfNeeded(profiles: [claude, codex], profileStore: profileStore, dataStore: dataStore))
        XCTAssertEqual(dataStore.loadPrimaryProvider(), .anthropic)
    }

    func testPerformIfNeededDoesNothingWithoutProfiles() {
        let dataStore = makeDataStore()
        XCTAssertFalse(ProviderProfilesMigration.performIfNeeded(profiles: [], profileStore: makeProfileStore(), dataStore: dataStore))
        XCTAssertFalse(dataStore.loadProviderProfilesMigrationCompleted())
    }

    func testMostRecentlyUsedTieBreaks() {
        let a = profile("A", .anthropic, lastUsed: 5, created: 1)
        let b = profile("B", .anthropic, lastUsed: 5, created: 2)
        XCTAssertEqual(ProviderProfilesMigration.mostRecentlyUsed([a, b])?.name, "B")
        let c = profile("C", .anthropic, lastUsed: 5, created: 2)
        XCTAssertEqual(ProviderProfilesMigration.mostRecentlyUsed([b, c])?.name, "B", "full tie: earlier in the list")
    }

    // MARK: - Auto-switch stays inside the provider

    @MainActor
    func testNextAvailableProfileNeverCrossesProviders() {
        let claudeA = profile("Claude A", .anthropic)
        let codex = profile("Codex", .codex)
        let claudeB = profile("Claude B", .anthropic)
        let next = MenuBarManager.nextAvailableProfile(after: claudeA, in: [claudeA, codex, claudeB])
        // claudeB has no credentials, so nothing qualifies; codex must never be picked.
        XCTAssertNotEqual(next?.id, codex.id)

        var claudeWithCreds = claudeB
        claudeWithCreds.claudeSessionKey = "sk-ant-test"
        claudeWithCreds.organizationId = "org"
        XCTAssertEqual(MenuBarManager.nextAvailableProfile(after: claudeA, in: [claudeA, codex, claudeWithCreds])?.id, claudeWithCreds.id)
        XCTAssertNil(MenuBarManager.nextAvailableProfile(after: codex, in: [claudeA, codex, claudeWithCreds]), "a lone provider profile has nowhere to go")
    }

    // MARK: - Codex shared auth.json follows the Codex active profile

    func testCodexSharedFileUsesCodexActiveProfile() {
        let codexA = profile("Codex A", .codex)
        let codexB = profile("Codex B", .codex)
        let claude = profile("Claude", .anthropic)
        let all = [claude, codexA, codexB]
        XCTAssertTrue(CodexUsageProvider.mayUseSharedAuthFile(codexA, activeProfileId: codexA.id, profiles: all))
        XCTAssertFalse(CodexUsageProvider.mayUseSharedAuthFile(codexB, activeProfileId: codexA.id, profiles: all))
    }

    // MARK: - Part 2: shown providers

    func testSeedShownProvidersFromSelectedProfiles() {
        var claudeA = profile("Claude A", .anthropic); claudeA.isSelectedForDisplay = true
        var claudeB = profile("Claude B", .anthropic); claudeB.isSelectedForDisplay = true
        var codex = profile("Codex", .codex); codex.isSelectedForDisplay = false
        XCTAssertEqual(ProviderProfilesMigration.seedShownProviders(profiles: [claudeA, claudeB, codex], primary: .codex), [.anthropic])

        codex.isSelectedForDisplay = true
        XCTAssertEqual(ProviderProfilesMigration.seedShownProviders(profiles: [codex, claudeA], primary: .codex), [.anthropic, .codex])

        claudeA.isSelectedForDisplay = false; claudeB.isSelectedForDisplay = false; codex.isSelectedForDisplay = false
        XCTAssertEqual(ProviderProfilesMigration.seedShownProviders(profiles: [claudeA, codex], primary: .codex), [.codex], "nothing selected: primary only")
    }

    func testShownProvidersCodec() {
        let store = makeDataStore()
        XCTAssertNil(store.loadStoredShownProviders())
        defaults.set(["codex", "futureProvider", "codex", "anthropic"], forKey: "shownProviders")
        XCTAssertEqual(store.loadStoredShownProviders(), [.codex, .anthropic], "unknown values and duplicates are dropped")
        defaults.set("not an array", forKey: "shownProviders")
        XCTAssertNil(store.loadStoredShownProviders())
    }

    func testOtherProviderSummary() {
        var usage = ClaudeUsage.empty
        usage.sessionPercentage = 20
        usage.weeklyPercentage = 9
        let summary = OtherProvidersStack.summary(of: usage)
        XCTAssertTrue(summary.contains("9%"))
    }
}
