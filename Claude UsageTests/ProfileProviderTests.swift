import XCTest
@testable import Claude_Usage

/// Multi-provider data model: the `provider` field must decode tolerantly so
/// pre-provider profiles (and profiles written by future app versions with
/// unknown providers) never fail to load — a decode throw here wipes the
/// whole profile list (see PR #271 for the ClaudeUsage precedent).
final class ProfileProviderTests: XCTestCase {

    // MARK: - Helpers

    private func decodeProfile(_ json: String) throws -> Profile {
        try JSONDecoder().decode(Profile.self, from: Data(json.utf8))
    }

    /// Minimal legacy profile JSON as an older app version would have written it
    /// (every field other than id/name decodes with a default).
    private func legacyProfileJSON(extraFields: String = "") -> String {
        """
        {
            "id": "11111111-2222-3333-4444-555555555555",
            "name": "Legacy"\(extraFields.isEmpty ? "" : ",")
            \(extraFields)
        }
        """
    }

    // MARK: - Decode tolerance

    func testLegacyProfileWithoutProviderDecodesAsAnthropic() throws {
        let profile = try decodeProfile(legacyProfileJSON())
        XCTAssertEqual(profile.provider, .anthropic)
    }

    func testUnknownProviderRawValueDegradesToAnthropic() throws {
        let profile = try decodeProfile(legacyProfileJSON(extraFields: "\"provider\": \"some-future-provider\""))
        XCTAssertEqual(profile.provider, .anthropic, "unknown provider must degrade, not throw")
    }

    func testNonStringProviderValueDegradesToAnthropic() throws {
        let profile = try decodeProfile(legacyProfileJSON(extraFields: "\"provider\": 42"))
        XCTAssertEqual(profile.provider, .anthropic, "malformed provider must degrade, not throw")
    }

    func testCodexProviderRoundTrips() throws {
        let original = Profile(name: "Codex", provider: .codex)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Profile.self, from: data)
        XCTAssertEqual(decoded.provider, .codex)
    }

    // MARK: - Secret exclusion

    func testCodexCredentialsExcludedFromPlistEncoding() throws {
        let profile = Profile(name: "Codex", provider: .codex, codexCredentialsJSON: "{\"tokens\":{\"access_token\":\"CODEX-SECRET\"}}")
        let data = try JSONEncoder().encode(profile)
        let json = String(data: data, encoding: .utf8)!
        XCTAssertFalse(json.contains("CODEX-SECRET"), "codex credentials must not be serialized into the plist")
    }

    func testCodexCredentialsIncludedWithSecretsUserInfo() throws {
        let profile = Profile(name: "Codex", provider: .codex, codexCredentialsJSON: "{\"tokens\":{\"access_token\":\"CODEX-SECRET\"}}")
        let encoder = JSONEncoder()
        encoder.userInfo[Profile.includeSecretsKey] = true
        let data = try encoder.encode(profile)
        let json = String(data: data, encoding: .utf8)!
        XCTAssertTrue(json.contains("CODEX-SECRET"), "fallback path must preserve codex credentials")
    }

    // MARK: - QwenCloud

    func testQwenCloudDescriptorCapabilities() {
        let descriptor = Provider.qwencloud.descriptor
        XCTAssertEqual(Provider(rawValue: "qwencloud"), .qwencloud, "raw value is persisted: never rename it")
        XCTAssertEqual(descriptor.displayName, "QwenCloud")
        XCTAssertNil(descriptor.statusPageURL, "no Statuspage feed: the status row is hidden")
        XCTAssertEqual(descriptor.credentialSections, [.qwencloudAccount])
        XCTAssertEqual(descriptor.secondaryWindowLabelKey, "usage.window.monthly")
        XCTAssertEqual(descriptor.setupHintKey, "setup.choose_provider.qwencloud_hint")
        let c = descriptor.capabilities
        XCTAssertTrue(c.credits, "Credit Packs report a remaining balance")
        XCTAssertFalse(c.tokenCounts || c.perModelBreakdown || c.consoleBilling || c.cliAccountSync
                       || c.autoStartSession || c.overageChecks || c.personalSpend)
        XCTAssertEqual(c.profileSwitching, .none, "v1 tracks one signed-in account")
        XCTAssertTrue(ProviderRegistry.service(for: .qwencloud) is QwenCloudUsageProvider)
        XCTAssertTrue(SettingsSection.qwencloudAccount.isCredential)
    }

    func testExistingProvidersKeepTheWeeklyLabel() {
        for provider in [Provider.anthropic, .codex, .antigravity, .muse, .gemini] {
            XCTAssertEqual(provider.descriptor.secondaryWindowLabelKey, "usage.window.weekly")
            XCTAssertEqual(provider.descriptor.longWindow, .weekly)
            XCTAssertTrue(provider.descriptor.capabilities.sessionWindow)
        }
    }

    func testGrokHasOnlyAWeeklyWindow() {
        let descriptor = Provider.grok.descriptor
        XCTAssertEqual(descriptor.longWindow, .weekly)
        XCTAssertFalse(descriptor.capabilities.sessionWindow, "SuperGrok has no short window")
    }

    func testQwenCloudHasOnlyAMonthlyWindow() {
        let descriptor = Provider.qwencloud.descriptor
        XCTAssertEqual(descriptor.longWindow, .monthly)
        XCTAssertFalse(descriptor.capabilities.sessionWindow, "no 5-hour window: Settings hide session options")
    }

    func testClaudeCodePagesBelongToAnthropic() {
        XCTAssertEqual(Provider.anthropic.descriptor.toolSections, [.claudeCode, .notchHUD])
        XCTAssertEqual(SettingsSection.claudeCode.toolOwners, [.anthropic])
        XCTAssertEqual(SettingsSection.notchHUD.toolOwners, [.anthropic])
        XCTAssertTrue(SettingsSection.keepAwake.toolOwners.isEmpty, "manual keep-awake works for everyone")
        for provider in [Provider.codex, .qwencloud] {
            XCTAssertTrue(provider.descriptor.toolSections.isEmpty)
        }
    }

    @MainActor
    func testQwenCloudCredentialsRequireASignIn() {
        XCTAssertFalse(Profile(name: "Q", provider: .qwencloud).hasUsageCredentials)
        let signedIn = Profile(name: "Q", provider: .qwencloud, qwencloudCredentialsJSON: #"{"refreshToken":"rt"}"#)
        XCTAssertTrue(signedIn.hasUsageCredentials)
        XCTAssertTrue(signedIn.hasAnyCredentials)
        XCTAssertTrue(QwenCloudUsageProvider.shared.hasCredentials(for: signedIn))
    }

    func testQwenCloudCredentialsExcludedFromPlistEncoding() throws {
        let profile = Profile(name: "Q", provider: .qwencloud, qwencloudCredentialsJSON: #"{"refreshToken":"QWEN-SECRET"}"#)
        let json = String(data: try JSONEncoder().encode(profile), encoding: .utf8)!
        XCTAssertFalse(json.contains("QWEN-SECRET"))
        XCTAssertFalse(json.contains("qwencloudCredentialsJSON"))
    }

    func testQwenCloudCredentialsRoundTripWithSecretsUserInfo() throws {
        let original = Profile(name: "Q", provider: .qwencloud, qwencloudCredentialsJSON: #"{"refreshToken":"QWEN-SECRET"}"#)
        let encoder = JSONEncoder()
        encoder.userInfo[Profile.includeSecretsKey] = true
        let decoded = try JSONDecoder().decode(Profile.self, from: try encoder.encode(original))
        XCTAssertEqual(decoded.provider, .qwencloud)
        XCTAssertEqual(decoded.qwencloudCredentialsJSON, original.qwencloudCredentialsJSON)
    }

    func testQwenCloudCredentialsMissingOrMalformedDecodeToNil() throws {
        XCTAssertNil(try decodeProfile(legacyProfileJSON(extraFields: "\"provider\": \"qwencloud\"")).qwencloudCredentialsJSON)
        let malformed = try decodeProfile(legacyProfileJSON(extraFields: "\"provider\": \"qwencloud\", \"qwencloudCredentialsJSON\": 42"))
        XCTAssertEqual(malformed.provider, .qwencloud, "a malformed credential must not fail the profile")
        XCTAssertNil(malformed.qwencloudCredentialsJSON)
    }

    func testQwenCloudSecretFieldIsKeychainBackedAndStripped() {
        XCTAssertEqual(KeychainService.ProfileSecretField.qwencloudCredentialsJSON.rawValue, "qwencloud-credentials")
        XCTAssertTrue(ProfileStore.secretFieldKeys.contains("qwencloudCredentialsJSON"))
    }

    func testCreditAllowanceDecodesTolerantly() throws {
        var usage = ClaudeUsage.empty
        XCTAssertNil(usage.weeklyCreditsUsed)
        usage.weeklyCreditsUsed = 1145
        usage.weeklyCreditsLimit = 80000
        let decoded = try JSONDecoder().decode(ClaudeUsage.self, from: try JSONEncoder().encode(usage))
        XCTAssertEqual(decoded.weeklyCreditsUsed, 1145)
        XCTAssertEqual(decoded.weeklyCreditsLimit, 80000)

        var dict = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(usage)) as! [String: Any]
        dict["weeklyCreditsLimit"] = "lots"
        let malformed = try JSONDecoder().decode(ClaudeUsage.self, from: try JSONSerialization.data(withJSONObject: dict))
        XCTAssertNil(malformed.weeklyCreditsLimit, "a bad cache value degrades, never fails the profile")
        XCTAssertEqual(malformed.weeklyCreditsUsed, 1145)
    }

    // MARK: - Settings: profile pages

    func testProfilePagesAreCredentialAndProfileSettings() {
        XCTAssertTrue(SettingsSection.appearance.isProfilePage)
        XCTAssertTrue(SettingsSection.qwencloudAccount.isProfilePage)
        XCTAssertFalse(SettingsSection.appSettings.isProfilePage)
        XCTAssertFalse(SettingsSection.language.isProfilePage)
    }

    func testLastProfilePageMapsToTheClickedProvider() {
        XCTAssertEqual(SettingsSection.history.profilePage(for: .qwencloud), .history, "profile settings exist for every provider")
        XCTAssertEqual(SettingsSection.claudeAI.profilePage(for: .qwencloud), .qwencloudAccount,
                       "another provider's credential page becomes this provider's first")
        XCTAssertEqual(SettingsSection.cliAccount.profilePage(for: .anthropic), .cliAccount)
        XCTAssertEqual(SettingsSection.appSettings.profilePage(for: .codex), .appearance)
    }

    func testLockedAppearanceLandsOnTheAccountPage() {
        XCTAssertEqual(SettingsSection.appearance.landingPage(for: .qwencloud, appearanceLocked: true), .qwencloudAccount)
        XCTAssertEqual(SettingsSection.appSettings.landingPage(for: .anthropic, appearanceLocked: true),
                       Provider.anthropic.descriptor.credentialSections.first)
        XCTAssertEqual(SettingsSection.appearance.landingPage(for: .qwencloud, appearanceLocked: false), .appearance)
        XCTAssertEqual(SettingsSection.history.landingPage(for: .codex, appearanceLocked: true), .history,
                       "only Appearance is locked")
    }

    func testWeeklyWindowLengthDecodesTolerantly() throws {
        var usage = ClaudeUsage.empty
        XCTAssertEqual(usage.weeklyPeriodDuration, Constants.weeklyWindow, "nil means the usual week")
        usage.weeklyWindowLength = 31 * 24 * 3600
        let decoded = try JSONDecoder().decode(ClaudeUsage.self, from: try JSONEncoder().encode(usage))
        XCTAssertEqual(decoded.weeklyPeriodDuration, 31 * 24 * 3600)

        var dict = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(usage)) as! [String: Any]
        dict["weeklyWindowLength"] = "a month"
        let malformed = try JSONDecoder().decode(ClaudeUsage.self, from: try JSONSerialization.data(withJSONObject: dict))
        XCTAssertNil(malformed.weeklyWindowLength)
        XCTAssertEqual(malformed.weeklyPeriodDuration, Constants.weeklyWindow)
    }

    // MARK: - ClaudeUsage new optional fields

    func testClaudeUsageLegacyJSONDecodesWithNilPlanAndCredits() throws {
        let data = try JSONEncoder().encode(ClaudeUsage.empty)
        // Strip the new keys to simulate data written by an older app version.
        var dict = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        dict.removeValue(forKey: "planType")
        dict.removeValue(forKey: "creditsBalance")
        dict.removeValue(forKey: "creditsUnlimited")
        let legacyData = try JSONSerialization.data(withJSONObject: dict)

        let decoded = try JSONDecoder().decode(ClaudeUsage.self, from: legacyData)
        XCTAssertNil(decoded.planType)
        XCTAssertNil(decoded.creditsBalance)
        XCTAssertNil(decoded.creditsUnlimited)
    }

    func testClaudeUsagePlanAndCreditsRoundTrip() throws {
        var usage = ClaudeUsage.empty
        usage.planType = "plus"
        usage.creditsBalance = 12.5
        usage.creditsUnlimited = false

        let data = try JSONEncoder().encode(usage)
        let decoded = try JSONDecoder().decode(ClaudeUsage.self, from: data)
        XCTAssertEqual(decoded.planType, "plus")
        XCTAssertEqual(decoded.creditsBalance, 12.5)
        XCTAssertEqual(decoded.creditsUnlimited, false)
    }

    // MARK: - UsageSnapshot provider tag

    func testLegacyUsageSnapshotDecodesWithNilProvider() throws {
        let json = """
        {
            "id": "11111111-2222-3333-4444-555555555555",
            "timestamp": 700000000,
            "resetType": "sessionReset",
            "sessionTokensUsed": 1000,
            "sessionPercentage": 50,
            "triggeringResetTime": 700000000
        }
        """
        let snapshot = try JSONDecoder().decode(UsageSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(snapshot.provider)
    }

    func testCodexSnapshotSuppressesTokenCounts() {
        var usage = ClaudeUsage.empty
        usage.sessionTokensUsed = 4242
        usage.sessionPercentage = 42

        let snapshot = UsageSnapshot.fromSessionReset(usage, resetTime: Date(), provider: .codex)
        XCTAssertEqual(snapshot.provider, "codex")
        XCTAssertNil(snapshot.sessionTokensUsed, "percentage-only providers must not record misleading token counts")
        XCTAssertEqual(snapshot.sessionPercentage, 42)
    }

    func testAnthropicSnapshotKeepsTokenCounts() {
        var usage = ClaudeUsage.empty
        usage.sessionTokensUsed = 4242
        usage.sessionPercentage = 42

        let snapshot = UsageSnapshot.fromSessionReset(usage, resetTime: Date(), provider: .anthropic)
        XCTAssertEqual(snapshot.provider, "anthropic")
        XCTAssertEqual(snapshot.sessionTokensUsed, 4242)
    }

    // MARK: - Registry descriptors

    func testEveryProviderHasADescriptor() {
        for provider in Provider.allCases {
            let descriptor = provider.descriptor
            XCTAssertEqual(descriptor.id, provider)
            XCTAssertFalse(descriptor.displayName.isEmpty)
        }
    }

    func testCapabilityExpectations() {
        XCTAssertTrue(Provider.anthropic.descriptor.capabilities.tokenCounts)
        XCTAssertTrue(Provider.anthropic.descriptor.capabilities.cliAccountSync)
        XCTAssertFalse(Provider.codex.descriptor.capabilities.tokenCounts)
        XCTAssertFalse(Provider.codex.descriptor.capabilities.cliAccountSync)
        XCTAssertFalse(Provider.codex.descriptor.capabilities.autoStartSession)
        XCTAssertTrue(Provider.codex.descriptor.capabilities.credits)
        XCTAssertFalse(Provider.muse.descriptor.capabilities.tokenCounts)
        XCTAssertFalse(Provider.muse.descriptor.capabilities.cliAccountSync)
        XCTAssertFalse(Provider.muse.descriptor.capabilities.credits)
    }
}
