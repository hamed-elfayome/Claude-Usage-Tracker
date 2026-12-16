import XCTest
@testable import Claude_Usage

final class AntigravityProviderTests: XCTestCase {

    // MARK: - Usage Envelope Parsing

    func testParseRealisticUsagePayload() throws {
        let stdout = #"""
        {"conversation_id":"","status":"SUCCESS","response":"...","duration_seconds":0,"num_turns":0,"usage":{"input_tokens":0,"output_tokens":0,"total_tokens":0},"command":{"name":"usage","data":{"description":"Quota description","groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.575055718421936,"reset_time":"2026-12-20T11:46:52Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.9832321405410767,"reset_time":"2026-12-16T19:26:20Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.84},{"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1}]}]}}}
        """#

        let reading = try AntigravityUsageParser.parseStdout(stdout)
        XCTAssertEqual(reading.buckets.count, 4)

        // Sorted 5h before weekly within each group
        XCTAssertEqual(reading.buckets[0].id, "gemini-5h")
        XCTAssertEqual(reading.buckets[0].groupName, "Gemini")
        XCTAssertEqual(reading.buckets[0].windowKind, .session)
        XCTAssertEqual(reading.buckets[0].usedPercentage, 2)
        XCTAssertNotNil(reading.buckets[0].resetTime)

        XCTAssertEqual(reading.buckets[1].id, "gemini-weekly")
        XCTAssertEqual(reading.buckets[1].groupName, "Gemini")
        XCTAssertEqual(reading.buckets[1].windowKind, .weekly)
        XCTAssertEqual(reading.buckets[1].usedPercentage, 42)
        XCTAssertNotNil(reading.buckets[1].resetTime)

        XCTAssertEqual(reading.buckets[2].id, "3p-5h")
        XCTAssertEqual(reading.buckets[2].groupName, "Claude/GPT")
        XCTAssertEqual(reading.buckets[2].usedPercentage, 0)
        XCTAssertNil(reading.buckets[2].resetTime)

        XCTAssertEqual(reading.buckets[3].id, "3p-weekly")
        XCTAssertEqual(reading.buckets[3].groupName, "Claude/GPT")
        XCTAssertEqual(reading.buckets[3].usedPercentage, 16)

        // Top-level summary takes the most constrained bucket per window
        let usage = reading.toClaudeUsage()
        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertTrue(usage.hasWeeklyLimit)
        XCTAssertEqual(usage.sessionPercentage, 2)
        XCTAssertEqual(usage.weeklyPercentage, 42)
        XCTAssertEqual(usage.sessionTokensUsed, 0)
        XCTAssertEqual(usage.weeklyTokensUsed, 0)
        XCTAssertEqual(usage.usageBuckets?.count, 4)
    }

    func testParseToleratesLogNoiseAroundJSON() throws {
        let stdout = """
        [debug] checking keychain...
        Warning: something non-json
        {"conversation_id":"","status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.5,"reset_time":"2026-12-16T19:26:20.123Z"}]}]}}}
        [debug] done
        """

        let reading = try AntigravityUsageParser.parseStdout(stdout)
        XCTAssertEqual(reading.buckets.count, 1)
        XCTAssertEqual(reading.buckets[0].usedPercentage, 50)
        XCTAssertNotNil(reading.buckets[0].resetTime)
    }

    func testDisabledBucketsAreSkipped() throws {
        let stdout = """
        {"status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"disabled-1","window":"5h","remaining_fraction":0,"disabled":true},{"id":"active-1","window":"5h","remaining_fraction":0.75}]}]}}}
        """

        let reading = try AntigravityUsageParser.parseStdout(stdout)
        XCTAssertEqual(reading.buckets.map(\.id), ["active-1"])
        XCTAssertEqual(reading.buckets[0].usedPercentage, 25)
    }

    func testEmptyOrZeroEpochResetTimeBecomesNil() throws {
        let stdout = """
        {"status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"b1","window":"5h","remaining_fraction":1,"reset_time":""},{"id":"b2","window":"weekly","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}]}]}}}
        """

        let reading = try AntigravityUsageParser.parseStdout(stdout)
        XCTAssertEqual(reading.buckets.count, 2)
        XCTAssertNil(reading.buckets[0].resetTime)
        XCTAssertNil(reading.buckets[1].resetTime)
    }

    func testErrorEnvelopeThrows() {
        let stdout = """
        {"status":"ERROR","error":"Please sign in to Antigravity"}
        """

        XCTAssertThrowsError(try AntigravityUsageParser.parseStdout(stdout)) { error in
            let appError = error as? AppError
            XCTAssertEqual(appError?.code, .providerAuthExpired)
            XCTAssertEqual(appError?.technicalDetails, "Please sign in to Antigravity")
        }
    }

    func testModelTurnEvidenceThrows() {
        let withTurns = """
        {"conversation_id":"","status":"SUCCESS","num_turns":1,"command":{"name":"usage","data":{"groups":[]}}}
        """
        XCTAssertThrowsError(try AntigravityUsageParser.parseStdout(withTurns))

        let withConversation = """
        {"conversation_id":"conv-123","status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[]}}}
        """
        XCTAssertThrowsError(try AntigravityUsageParser.parseStdout(withConversation))
    }

    // MARK: - Version Parsing & Args

    func testVersionParsingAndArgSelection() throws {
        let modern = try XCTUnwrap(AntigravityCLIVersion.parse("1.5.32\n"))
        XCTAssertEqual(try AntigravityCLIVersion.argsForVersion(modern), ["usage", "--output-format", "json"])

        let boundary = try XCTUnwrap(AntigravityCLIVersion.parse("agy 1.5.22"))
        XCTAssertEqual(try AntigravityCLIVersion.argsForVersion(boundary), ["usage", "--output-format", "json"])

        let legacy = try XCTUnwrap(AntigravityCLIVersion.parse("1.2.11"))
        XCTAssertEqual(
            try AntigravityCLIVersion.argsForVersion(legacy),
            ["-p", "/usage", "--output-format", "json", "--print-timeout", "20s"]
        )

        let tooOld = try XCTUnwrap(AntigravityCLIVersion.parse("1.0.9"))
        XCTAssertThrowsError(try AntigravityCLIVersion.argsForVersion(tooOld))
    }

    // MARK: - Codable Round-Trip & Backward Compatibility

    func testClaudeUsageBucketsRoundTripAndLegacyDecode() throws {
        var usage = ClaudeUsage.empty
        usage.usageBuckets = [
            UsageBucket(
                id: "gemini-5h",
                groupName: "Gemini",
                windowLabel: "5h",
                windowKind: .session,
                usedPercentage: 12,
                resetTime: Date(timeIntervalSince1970: 1_800_000_000)
            )
        ]

        let encoded = try JSONEncoder().encode(usage)
        let decoded = try JSONDecoder().decode(ClaudeUsage.self, from: encoded)
        XCTAssertEqual(decoded.usageBuckets?.count, 1)
        XCTAssertEqual(decoded.usageBuckets?.first?.id, "gemini-5h")

        // Simulate legacy JSON without usageBuckets
        var dict = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        dict.removeValue(forKey: "usageBuckets")
        let legacyData = try JSONSerialization.data(withJSONObject: dict)
        let legacyDecoded = try JSONDecoder().decode(ClaudeUsage.self, from: legacyData)
        XCTAssertNil(legacyDecoded.usageBuckets)
    }

    func testAntigravityProviderRoundTripsOnProfile() throws {
        let original = Profile(name: "Antigravity", provider: .antigravity, showAntigravityThirdPartyModels: false)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Profile.self, from: data)
        XCTAssertEqual(decoded.provider, .antigravity)
        XCTAssertFalse(decoded.showAntigravityThirdPartyModels)

        // Legacy profile JSON without showAntigravityThirdPartyModels defaults to true
        var dict = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        dict.removeValue(forKey: "showAntigravityThirdPartyModels")
        let legacyData = try JSONSerialization.data(withJSONObject: dict)
        let legacyDecoded = try JSONDecoder().decode(Profile.self, from: legacyData)
        XCTAssertTrue(legacyDecoded.showAntigravityThirdPartyModels)
    }

    func testToClaudeUsageExcludesThirdPartyWhenDisabled() throws {
        let reading = AntigravityUsageReading(
            buckets: [
                UsageBucket(id: "gemini-5h", groupName: "Gemini", windowLabel: "5h", windowKind: .session, usedPercentage: 10, resetTime: nil),
                UsageBucket(id: "gemini-weekly", groupName: "Gemini", windowLabel: "Weekly", windowKind: .weekly, usedPercentage: 20, resetTime: nil),
                UsageBucket(id: "3p-5h", groupName: "Claude/GPT", windowLabel: "5h", windowKind: .session, usedPercentage: 85, resetTime: nil),
                UsageBucket(id: "3p-weekly", groupName: "Claude/GPT", windowLabel: "Weekly", windowKind: .weekly, usedPercentage: 90, resetTime: nil)
            ],
            description: nil
        )

        let filtered = reading.toClaudeUsage(includeThirdParty: false)
        XCTAssertEqual(filtered.usageBuckets?.map(\.id), ["gemini-5h", "gemini-weekly"])
        XCTAssertEqual(filtered.sessionPercentage, 10)
        XCTAssertEqual(filtered.weeklyPercentage, 20)
    }
}
