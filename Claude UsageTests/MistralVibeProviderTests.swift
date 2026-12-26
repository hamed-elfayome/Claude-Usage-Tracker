import XCTest
@testable import Claude_Usage

final class MistralVibeProviderTests: XCTestCase {
    private static let now = ISO8601DateFormatter().date(from: "2026-12-26T14:00:00Z")!

    private func decodeBudget(_ json: String) throws -> MistralVibeBudgetResponse {
        try JSONDecoder().decode(MistralVibeBudgetResponse.self, from: Data(json.utf8))
    }

    private func decodeSubscription(_ json: String) throws -> MistralVibeSubscriptionResponse {
        try JSONDecoder().decode(MistralVibeSubscriptionResponse.self, from: Data(json.utf8))
    }

    // MARK: - Budget Mapping

    func testFreePlanMonthOnlyMapsToPrimarySlot() throws {
        let budgetJSON = """
        {
          "vibe_budget": {
            "usage_percentage": 0.5737661,
            "initial_budget": 8.5,
            "included": true,
            "currency": "EUR",
            "reset_at": "2027-01-01T00:00:00Z",
            "payg_enabled": false,
            "windows": [
              {
                "name": "month",
                "counts_for": "customer",
                "amount": 8.5,
                "used": 0.0487701185,
                "usage_percentage": 0.5737661,
                "included": true,
                "resets_at": "2027-01-01T00:00:00Z"
              }
            ]
          },
          "api_budget": {
            "usage_percentage": 0.0,
            "included": false
          }
        }
        """
        let subJSON = """
        {"plan_name":"FREE","payg_enabled":false,"vibe_payg_enabled":false,"enterprise":false}
        """

        let reading = MistralVibeReading(
            budget: try decodeBudget(budgetJSON),
            subscription: try decodeSubscription(subJSON)
        )
        let usage = MistralVibeAPIService.mapToUsage(reading, now: Self.now)

        XCTAssertEqual(usage.planType, "Free")
        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertFalse(usage.hasWeeklyLimit)
        XCTAssertEqual(usage.sessionPercentage, 0.5737661, accuracy: 0.0001)
        XCTAssertFalse(usage.sessionResetKnown)
        XCTAssertEqual(usage.sessionTokensUsed, 0)
        XCTAssertEqual(usage.sessionLimit, 0)
        XCTAssertEqual(usage.weeklyTokensUsed, 0)
        XCTAssertEqual(usage.weeklyLimit, 0)

        XCTAssertEqual(usage.quotas.count, 1)
        XCTAssertEqual(usage.quotas[0].id, "vibe-month")
        XCTAssertEqual(usage.quotas[0].window, .monthly)
        XCTAssertEqual(usage.quotas[0].usedPercentage, 0.5737661, accuracy: 0.0001)
        XCTAssertEqual(
            usage.quotas[0].resetTime,
            ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z")
        )
    }

    func testPaidPlanPrefersWeekInMenuBarAndListsWeekThenMonth() throws {
        let budgetJSON = """
        {
          "vibe_budget": {
            "usage_percentage": 42.5,
            "included": true,
            "reset_at": "2027-01-01T00:00:00Z",
            "windows": [
              {
                "name": "month",
                "usage_percentage": 42.5,
                "resets_at": "2027-01-01T00:00:00Z"
              },
              {
                "name": "week",
                "usage_percentage": 18.25,
                "resets_at": "2026-12-28T00:00:00Z"
              }
            ]
          }
        }
        """
        let subJSON = """
        {"plan_name":"INDIVIDUAL","vibe_payg_enabled":true}
        """

        let reading = MistralVibeReading(
            budget: try decodeBudget(budgetJSON),
            subscription: try decodeSubscription(subJSON)
        )
        let usage = MistralVibeAPIService.mapToUsage(reading, now: Self.now)

        XCTAssertEqual(usage.planType, "Pro")
        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertTrue(usage.hasWeeklyLimit)
        XCTAssertEqual(usage.sessionPercentage, 18.25, accuracy: 0.0001)
        XCTAssertEqual(usage.weeklyPercentage, 42.5, accuracy: 0.0001)
        XCTAssertEqual(usage.quotas.map(\.window), [.weekly, .monthly])
        XCTAssertEqual(usage.quotas[0].usedPercentage, 18.25, accuracy: 0.0001)
        XCTAssertEqual(usage.quotas[1].usedPercentage, 42.5, accuracy: 0.0001)
    }

    func testNoAllowanceHidesBothLimitsAndQuotas() throws {
        let budgetJSON = """
        {
          "vibe_budget": {
            "usage_percentage": 0.0,
            "included": false,
            "initial_budget": 0.0,
            "windows": []
          }
        }
        """
        let reading = MistralVibeReading(budget: try decodeBudget(budgetJSON), subscription: nil)
        let usage = MistralVibeAPIService.mapToUsage(reading, now: Self.now)

        XCTAssertFalse(usage.hasSessionLimit)
        XCTAssertFalse(usage.hasWeeklyLimit)
        XCTAssertTrue(usage.quotas.isEmpty)
        XCTAssertNil(usage.planType)
    }

    func testLegacyAllowanceFallsBackToInitialBudget() throws {
        let budgetJSON = """
        {
          "vibe_budget": {
            "usage_percentage": 12.0,
            "initial_budget": 10.0,
            "reset_at": "2027-01-01T00:00:00Z"
          }
        }
        """
        let decoded = try decodeBudget(budgetJSON)
        XCTAssertEqual(decoded.vibeBudget?.hasAllowance, true)

        let usage = MistralVibeAPIService.mapToUsage(
            MistralVibeReading(budget: decoded, subscription: nil),
            now: Self.now
        )
        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertEqual(usage.sessionPercentage, 12.0, accuracy: 0.0001)
    }

    func testTolerantDecodingSkipsMalformedWindowAndPreservesUnknownPlan() throws {
        let budgetJSON = """
        {
          "vibe_budget": {
            "usage_percentage": 5.0,
            "included": true,
            "future_field": { "nested": true },
            "windows": [
              { "name": "broken", "usage_percentage": "not-a-number" },
              { "name": "week", "usage_percentage": 22.0, "resets_at": "2026-12-28T00:00:00Z" }
            ]
          }
        }
        """
        let subJSON = """
        {"plan_name":"ENTERPRISE_PLUS","unknown_flag":123}
        """
        let reading = MistralVibeReading(
            budget: try decodeBudget(budgetJSON),
            subscription: try decodeSubscription(subJSON)
        )
        let usage = MistralVibeAPIService.mapToUsage(reading, now: Self.now)

        XCTAssertEqual(usage.planType, "ENTERPRISE_PLUS")
        XCTAssertEqual(usage.sessionPercentage, 22.0, accuracy: 0.0001)
        XCTAssertEqual(usage.quotas.count, 2)
        XCTAssertEqual(usage.quotas.map(\.window), [.weekly, .monthly])
    }

    // MARK: - Auth & Config Parsing

    func testParseDotEnvAPIKeyVariants() {
        XCTAssertEqual(
            MistralVibeAuthService.parseDotEnvAPIKey(from: "MISTRAL_API_KEY=sk-plain\n"),
            "sk-plain"
        )
        XCTAssertEqual(
            MistralVibeAuthService.parseDotEnvAPIKey(from: "export MISTRAL_API_KEY=\"sk-double\" # comment\n"),
            "sk-double"
        )
        XCTAssertEqual(
            MistralVibeAuthService.parseDotEnvAPIKey(from: "MISTRAL_API_KEY='sk-single'\n"),
            "sk-single"
        )
        XCTAssertEqual(
            MistralVibeAuthService.parseDotEnvAPIKey(from: "OTHER=1\n# MISTRAL_API_KEY=ignored\nMISTRAL_API_KEY=real # tail"),
            "real"
        )
        XCTAssertNil(MistralVibeAuthService.parseDotEnvAPIKey(from: "MISTRAL_API_KEY=\n"))
        XCTAssertNil(MistralVibeAuthService.parseDotEnvAPIKey(from: "# MISTRAL_API_KEY=commented"))
    }

    func testParseOIDCTokensRawAndWrapped() throws {
        let raw = Data("""
        {
          "id_token": "tok-raw",
          "tenant": { "organization_id": "org-1", "workspace_id": "ws-1" }
        }
        """.utf8)
        let rawCreds = try XCTUnwrap(MistralVibeAuthService.parseOIDCTokensJSON(raw, source: .oidcFile))
        XCTAssertEqual(rawCreds.token, "tok-raw")
        XCTAssertTrue(rawCreds.isOIDC)
        XCTAssertEqual(rawCreds.authorizationHeaders["Authorization"], "Bearer tok-raw")
        XCTAssertEqual(rawCreds.authorizationHeaders["x-external-organization-id"], "org-1")
        XCTAssertEqual(rawCreds.authorizationHeaders["x-external-workspace-id"], "ws-1")

        let wrapped = Data("""
        {
          "cli-oidc:v1:tokens:fallback": {
            "id_token": "tok-wrap",
            "tenant": { "organization_id": "org-2" }
          }
        }
        """.utf8)
        let wrappedCreds = try XCTUnwrap(MistralVibeAuthService.parseOIDCTokensJSON(wrapped, source: .oidcFile))
        XCTAssertEqual(wrappedCreds.token, "tok-wrap")
        XCTAssertEqual(wrappedCreds.authorizationHeaders["x-external-organization-id"], "org-2")
        XCTAssertNil(wrappedCreds.authorizationHeaders["x-external-workspace-id"])
    }

    func testParseMistralAPIBaseFromConfigTOML() {
        let toml = """
        [[providers]]
        name = "other"
        api_base = "https://other.example.com"

        [[providers]]
        name = "mistral"
        backend = "mistral"
        api_base = "https://api.eu.mistral.ai"
        """
        XCTAssertEqual(
            MistralVibeAuthService.parseMistralAPIBase(from: toml),
            "https://api.eu.mistral.ai/v1"
        )
        XCTAssertEqual(
            MistralVibeAPIService.shared.apiBaseURL(configContents: "").absoluteString,
            "https://api.mistral.ai/v1"
        )
    }

    func testSharedCredentialRuleMatchesCodex() {
        let first = Profile(name: "Vibe 1", provider: .mistralVibe)
        let second = Profile(name: "Vibe 2", provider: .mistralVibe)
        let manual = Profile(name: "Vibe Manual", provider: .mistralVibe, mistralVibeAPIKey: "sk-manual")

        // Single profile sharing CLI credentials is allowed even when inactive
        XCTAssertTrue(MistralVibeUsageProvider.mayUseSharedCLICredentials(first, activeProfileId: nil, profiles: [first, manual]))
        // Two sharing profiles: active is allowed, inactive is blocked
        XCTAssertTrue(MistralVibeUsageProvider.mayUseSharedCLICredentials(first, activeProfileId: first.id, profiles: [first, second]))
        XCTAssertFalse(MistralVibeUsageProvider.mayUseSharedCLICredentials(second, activeProfileId: first.id, profiles: [first, second]))
    }
}
