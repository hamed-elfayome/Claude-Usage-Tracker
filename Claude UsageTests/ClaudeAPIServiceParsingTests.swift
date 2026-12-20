import XCTest
@testable import Claude_Usage

final class ClaudeAPIServiceParsingTests: XCTestCase {
    private let service = ClaudeAPIService()

    // MARK: - parseUsageResponse

    func testUltraResponseWithNullFiveHourHasNoSessionLimit() throws {
        // Trimmed Ultra response from issue #356: five_hour is null and
        // limits[] only carries weekly entries.
        let json = #"""
        {
          "five_hour": null,
          "seven_day": {
            "utilization": 47.0,
            "resets_at": "2026-11-03T17:00:00.036205+00:00"
          },
          "seven_day_opus": null,
          "seven_day_sonnet": null,
          "seven_day_omelette": null,
          "limits": [
            {
              "kind": "weekly_all",
              "group": "weekly",
              "percent": 47,
              "severity": "normal",
              "resets_at": "2026-11-03T17:00:00.036205+00:00",
              "scope": null,
              "is_active": true
            },
            {
              "kind": "weekly_scoped",
              "group": "weekly",
              "percent": 2,
              "severity": "normal",
              "resets_at": "2026-11-03T17:00:00.036349+00:00",
              "scope": { "model": { "id": null, "display_name": "Fable" }, "surface": null },
              "is_active": false
            }
          ]
        }
        """#

        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertFalse(usage.hasSessionLimit)
        XCTAssertEqual(usage.weeklyPercentage, 47)
        // 2026-11-03T17:00:00Z
        XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 1_793_725_200, accuracy: 1)
        XCTAssertNil(usage.opusWeeklyResetTime)
    }

    func testFreePlanResponseWithEverythingNullReportsNoLimits() throws {
        // Free-plan response from issue #312: every window is null and limits[] is empty.
        let json = #"""
        {"five_hour":null,"seven_day":null,"seven_day_opus":null,"seven_day_sonnet":null,
         "seven_day_omelette":null,"extra_usage":null,"limits":[],"spend":null}
        """#
        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertFalse(usage.hasSessionLimit)
        XCTAssertFalse(usage.hasWeeklyLimit)
    }

    func testEnterpriseMemberSpendLimitIsParsed() throws {
        // Enterprise seat with no usage windows but an org-set monthly spend
        // limit; the spend object as claude.ai returns it.
        let json = #"""
        {"five_hour":null,"seven_day":null,"limits":[],
         "spend":{"used":{"amount_minor":11359,"currency":"usd","exponent":2},
                  "limit":{"amount_minor":50000,"currency":"USD","exponent":2},
                  "percent":23,"severity":"normal","enabled":true,
                  "cap":{"money":null,"credits":{"amount_minor":50000,"exponent":2}}}}
        """#
        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertFalse(usage.hasWeeklyLimit)
        XCTAssertEqual(usage.personalSpendLimit, 50_000)
        XCTAssertEqual(usage.personalSpendUsed, 11_359)
        XCTAssertEqual(usage.personalSpendCurrency, "USD")
        XCTAssertEqual(usage.effectiveMonthlySpendLimit(targetCents: nil), 50_000)
        // A target the user set takes priority over the organization's limit.
        XCTAssertEqual(usage.effectiveMonthlySpendLimit(targetCents: 100_000), 100_000)

        let percentage = try XCTUnwrap(usage.reportedMonthlySpendPercentage(targetCents: nil))
        XCTAssertEqual(percentage, 22.718, accuracy: 0.001)
    }

    func testReportedMonthlySpendPercentageNeedsAnOrganizationLimit() {
        var usage = ClaudeUsage.empty
        usage.hasSessionLimit = false
        usage.hasWeeklyLimit = false
        usage.personalSpendUsed = 11_359
        // A user's own target alone isn't a reported limit.
        XCTAssertNil(usage.reportedMonthlySpendPercentage(targetCents: 50_000))

        usage.personalSpendLimit = 50_000
        XCTAssertNotNil(usage.reportedMonthlySpendPercentage(targetCents: nil))

        // Plans that report a weekly limit keep the weekly reading.
        usage.hasWeeklyLimit = true
        XCTAssertNil(usage.reportedMonthlySpendPercentage(targetCents: nil))
    }

    func testUsageSpendDoesNotOverrideSpendReportedWithTheLimit() {
        var usage = ClaudeUsage.empty
        usage.personalSpendLimit = 20_000
        usage.personalSpendUsed = 112
        usage.personalSpendCurrency = "USD"
        usage.applyPersonalSpendFallback((usedMinorUnits: 0, currency: "EUR"))
        XCTAssertEqual(usage.personalSpendUsed, 112)
        XCTAssertEqual(usage.personalSpendCurrency, "USD")
    }

    func testMonthlySpendPercentageStaysWithinThreeDigits() {
        var usage = ClaudeUsage.empty
        usage.hasSessionLimit = false
        usage.hasWeeklyLimit = false
        usage.personalSpendLimit = 50_000
        usage.personalSpendUsed = 60_000
        XCTAssertEqual(usage.reportedMonthlySpendPercentage(targetCents: 5_000), 999)
        XCTAssertEqual(usage.reportedMonthlySpendPercentage(targetCents: nil) ?? 0, 120, accuracy: 0.001)
    }

    func testUsageSpendFillsSpendWhenUsageReportsALimitWithoutUsed() {
        var usage = ClaudeUsage.empty
        usage.personalSpendLimit = 20_000
        usage.applyPersonalSpendFallback((usedMinorUnits: 112, currency: "USD"))
        XCTAssertEqual(usage.personalSpendUsed, 112)
    }

    func testUsageSpendFillsSpendWhenUsageReportsNone() {
        var usage = ClaudeUsage.empty
        usage.applyPersonalSpendFallback((usedMinorUnits: 345, currency: "USD"))
        XCTAssertEqual(usage.personalSpendUsed, 345)
        XCTAssertEqual(usage.personalSpendCurrency, "USD")
    }

    func testCurrentMonthWindowSpansTheCalendarMonth() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: 10, hour: 12)))
        let window = try XCTUnwrap(ClaudeUsage.currentMonthWindow(now: now, calendar: calendar))
        XCTAssertEqual(window.resetTime, calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
        XCTAssertEqual(window.duration, 28 * 24 * 3600)
    }

    func testSpendWithoutLimitLeavesPersonalSpendUnset() throws {
        // Personal plans report spend with a null limit; no Monthly Spend row.
        let json = #"""
        {"five_hour":null,"seven_day":{"utilization":27,"resets_at":"2026-11-29T15:00:00.552176+00:00"},
         "spend":{"used":{"amount_minor":0,"currency":"USD","exponent":2},"limit":null,"enabled":false}}
        """#
        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertNil(usage.personalSpendLimit)
        XCTAssertNil(usage.personalSpendUsed)
    }

    func testUltraResponseStillHasAWeeklyLimit() throws {
        let json = #"""
        {"five_hour":null,"seven_day":{"utilization":47.0,"resets_at":"2026-11-03T17:00:00.036205+00:00"},"limits":[]}
        """#
        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertFalse(usage.hasSessionLimit)
        XCTAssertTrue(usage.hasWeeklyLimit)
    }

    func testUsageSavedBeforeTheWeeklyFlagExistedKeepsItsWeeklyRow() throws {
        var usage = ClaudeUsage.empty
        usage.hasWeeklyLimit = false
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(usage)) as? [String: Any])
        object.removeValue(forKey: "hasWeeklyLimit")
        let decoded = try JSONDecoder().decode(ClaudeUsage.self, from: JSONSerialization.data(withJSONObject: object))

        XCTAssertTrue(decoded.hasWeeklyLimit)
    }

    func testResponseWithFiveHourKeepsSessionValues() throws {
        let json = #"""
        {
          "five_hour": { "utilization": 32, "resets_at": "2026-11-02T15:00:00.000000+00:00" },
          "seven_day": { "utilization": 12.5, "resets_at": "2026-11-03T17:00:00.000000+00:00" },
          "limits": [
            { "kind": "session", "group": "session", "percent": 32,
              "resets_at": "2026-11-02T15:00:00.000000+00:00", "scope": null },
            { "kind": "weekly_all", "group": "weekly", "percent": 12,
              "resets_at": "2026-11-03T17:00:00.000000+00:00", "scope": null }
          ]
        }
        """#

        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertEqual(usage.sessionPercentage, 32)
        // 2026-11-02T15:00:00Z
        XCTAssertEqual(usage.sessionResetTime.timeIntervalSince1970, 1_793_631_600, accuracy: 1)
        XCTAssertEqual(usage.weeklyPercentage, 12.5)
    }

    func testNullFiveHourWithNonWeeklyLimitStillHasSessionLimit() throws {
        // Guards against an API that nulls five_hour for every plan and
        // reports the session window in limits[] instead.
        let json = #"""
        {
          "five_hour": null,
          "seven_day": { "utilization": 20, "resets_at": "2026-11-03T17:00:00.000000+00:00" },
          "limits": [
            { "kind": "session", "group": "session", "percent": 40,
              "resets_at": "2026-11-02T15:00:00.000000+00:00", "scope": null },
            { "kind": "weekly_all", "group": "weekly", "percent": 20,
              "resets_at": "2026-11-03T17:00:00.000000+00:00", "scope": null }
          ]
        }
        """#

        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertTrue(usage.hasSessionLimit)
    }

    func testMissingResetsAreMarkedUnknownNotInvented() throws {
        // #391 follow-up: a null or unreadable resets_at must not turn into a
        // made-up "now + 5h" / "next Monday" that the UI shows as real.
        let json = #"""
        {
          "five_hour": { "utilization": 0, "resets_at": null },
          "seven_day": { "utilization": 12, "resets_at": "not a date" }
        }
        """#
        let usage = try service.parseUsageResponse(Data(json.utf8))
        XCTAssertFalse(usage.sessionResetKnown)
        XCTAssertFalse(usage.weeklyResetKnown)
        XCTAssertNil(usage.knownSessionResetTime)
        XCTAssertNil(usage.knownWeeklyResetTime)
    }

    func testReportedResetsAreKnown() throws {
        let json = #"{"five_hour":{"utilization":3,"resets_at":"2026-11-02T15:00:00+00:00"},"seven_day":{"utilization":1,"resets_at":"2026-11-03T17:00:00.123+00:00"}}"#
        let usage = try service.parseUsageResponse(Data(json.utf8))
        XCTAssertNotNil(usage.knownSessionResetTime)
        XCTAssertNotNil(usage.knownWeeklyResetTime)
    }

    func testUsageSavedBeforeResetFlagsExistedCountsAsKnown() throws {
        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ClaudeUsage.empty)) as! [String: Any]
        legacy.removeValue(forKey: "sessionResetKnown")
        legacy.removeValue(forKey: "weeklyResetKnown")
        let decoded = try JSONDecoder().decode(ClaudeUsage.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertTrue(decoded.sessionResetKnown)
        XCTAssertTrue(decoded.weeklyResetKnown)
    }

    func testResetFlagsSurviveEncodeDecode() throws {
        var usage = ClaudeUsage.empty
        usage.sessionResetKnown = false
        let decoded = try JSONDecoder().decode(ClaudeUsage.self, from: JSONEncoder().encode(usage))
        XCTAssertFalse(decoded.sessionResetKnown)
        XCTAssertTrue(decoded.weeklyResetKnown)
    }

    func testResetTimesWithoutFractionalSecondsAreParsed() throws {
        // Issue #391: claude.ai started sending resets_at without fractional
        // seconds, and the parser fell back to now + 5h and next Monday 12:59.
        let json = #"""
        {
          "five_hour": { "utilization": 32, "resets_at": "2026-11-02T15:00:00+00:00" },
          "seven_day": { "utilization": 12.5, "resets_at": "2026-11-03T17:00:00+00:00" },
          "limits": [
            { "kind": "weekly_scoped", "group": "weekly", "percent": 73,
              "resets_at": "2026-11-03T17:00:00+00:00",
              "scope": { "model": { "id": null, "display_name": "Fable" } } }
          ]
        }
        """#

        let usage = try service.parseUsageResponse(Data(json.utf8))

        // 2026-11-02T15:00:00Z
        XCTAssertEqual(usage.sessionResetTime.timeIntervalSince1970, 1_793_631_600, accuracy: 1)
        // 2026-11-03T17:00:00Z
        XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 1_793_725_200, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(usage.fableWeeklyResetTime).timeIntervalSince1970, 1_793_725_200, accuracy: 1)
    }

    // MARK: - parseUsageFromRateLimitHeaders

    func testHeadersWithoutFiveHourWindowHaveNoSessionLimit() throws {
        let response = try makeResponse(headers: [
            "anthropic-ratelimit-unified-7d-utilization": "0.47",
            "anthropic-ratelimit-unified-7d-reset": "1793725200"
        ])

        let usage = service.parseUsageFromRateLimitHeaders(response)

        XCTAssertFalse(usage.hasSessionLimit)
        XCTAssertEqual(usage.weeklyPercentage, 47, accuracy: 0.001)
        XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 1_793_725_200)
    }

    func testHeadersWithFiveHourWindowKeepSessionValues() throws {
        let sessionReset = Date().addingTimeInterval(2 * 3600).timeIntervalSince1970.rounded()
        let response = try makeResponse(headers: [
            "anthropic-ratelimit-unified-5h-utilization": "0.32",
            "anthropic-ratelimit-unified-5h-reset": String(Int(sessionReset)),
            "anthropic-ratelimit-unified-7d-utilization": "0.12",
            "anthropic-ratelimit-unified-7d-reset": "1793725200"
        ])

        let usage = service.parseUsageFromRateLimitHeaders(response)

        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertEqual(usage.sessionPercentage, 32, accuracy: 0.001)
        XCTAssertEqual(usage.sessionResetTime.timeIntervalSince1970, sessionReset)
        XCTAssertEqual(usage.weeklyPercentage, 12, accuracy: 0.001)
    }

    func testInvalidHeaderWeeklyUtilizationWithholdsWeeklyQuota() throws {
        for utilization in ["nan", "inf", "-inf", "1e999", "1e15", "-1e15"] {
            let response = try makeResponse(headers: [
                "anthropic-ratelimit-unified-7d-utilization": utilization,
                "anthropic-ratelimit-unified-7d-reset": "1793725200"
            ])

            let usage = service.parseUsageFromRateLimitHeaders(response)

            XCTAssertFalse(usage.hasWeeklyLimit, utilization)
            XCTAssertEqual(usage.weeklyTokensUsed, 0, utilization)
        }
    }

    func testHeaderTokenConversionTruncatesAndPreserves125AndNegativeUtilization() throws {
        let cases = [
            ("0.12345678", 12.345678, 123_456),
            ("1.25", 125.0, 1_250_000),
            ("-0.01", -1.0, -10_000)
        ]

        for (utilization, expectedPercentage, expectedTokens) in cases {
            let response = try makeResponse(headers: [
                "anthropic-ratelimit-unified-7d-utilization": utilization
            ])

            let usage = service.parseUsageFromRateLimitHeaders(response)

            XCTAssertTrue(usage.hasWeeklyLimit, utilization)
            XCTAssertEqual(usage.weeklyPercentage, expectedPercentage, accuracy: 0.000001)
            XCTAssertEqual(usage.weeklyTokensUsed, expectedTokens)
        }
    }

    // MARK: - Helpers

    private func makeResponse(headers: [String: String]) throws -> HTTPURLResponse {
        try XCTUnwrap(HTTPURLResponse(
            url: URL(string: "https://api.anthropic.com/v1/messages")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: headers
        ))
    }

    func testLegacyOpusResetTimeIsPreserved() throws {
        let json = #"""
        {
          "five_hour": null,
          "seven_day": { "utilization": 25, "resets_at": "2099-01-02T00:00:00.000Z" },
          "seven_day_opus": { "utilization": 10, "resets_at": "2099-01-04T00:00:00.000Z" }
        }
        """#

        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertEqual(usage.opusWeeklyPercentage, 10)
        XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 4_070_995_200)
        XCTAssertEqual(usage.opusWeeklyResetTime?.timeIntervalSince1970, 4_071_168_000)
    }

    func testScopedOpusModelIDOverridesLegacyPercentageAndResetTime() throws {
        let json = #"""
        {
          "five_hour": null,
          "seven_day": { "utilization": 25, "resets_at": "2099-01-01T00:00:00.000Z" },
          "seven_day_opus": { "utilization": 10, "resets_at": "2099-01-02T00:00:00.000Z" },
          "limits": [
            {
              "kind": "weekly_all", "group": "weekly", "percent": 25,
              "resets_at": "2099-01-01T00:00:00.000Z", "scope": null
            },
            {
              "kind": "weekly_scoped", "group": "weekly", "percent": 73,
              "resets_at": "2099-01-04T01:00:00+01:00",
              "scope": { "model": { "id": "claude-opus-4-5-20251101", "display_name": null } }
            }
          ]
        }
        """#

        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertEqual(usage.opusWeeklyPercentage, 73)
        XCTAssertEqual(usage.opusWeeklyResetTime?.timeIntervalSince1970, 4_071_168_000)
    }

    func testScopedOpusDisplayNameUsesItsOwnResetTime() throws {
        let json = #"""
        {
          "five_hour": null,
          "seven_day": { "utilization": 25, "resets_at": "2099-01-01T00:00:00.000Z" },
          "limits": [
            {
              "kind": "weekly_all", "group": "weekly", "percent": 25,
              "resets_at": "2099-01-01T00:00:00.000Z", "scope": null
            },
            {
              "kind": "weekly_scoped", "group": "weekly", "percent": 73,
              "resets_at": "2099-01-03T00:00:00.000Z",
              "scope": { "model": { "id": null, "display_name": "Opus" } }
            }
          ]
        }
        """#

        let usage = try service.parseUsageResponse(Data(json.utf8))

        XCTAssertEqual(usage.opusWeeklyPercentage, 73)
        XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 4_070_908_800)
        XCTAssertEqual(usage.opusWeeklyResetTime?.timeIntervalSince1970, 4_071_081_600)
    }

    func testMissingOrMalformedLegacyOpusResetDoesNotUseAllModelsReset() throws {
        let opusObjects = [
            #"{"utilization": 10}"#,
            #"{"utilization": 10, "resets_at": "not-a-date"}"#
        ]

        for opusObject in opusObjects {
            let json = """
            {
              "five_hour": null,
              "seven_day": { "utilization": 25, "resets_at": "2099-01-01T00:00:00.000Z" },
              "seven_day_opus": \(opusObject),
              "limits": [
                {
                  "kind": "weekly_all", "group": "weekly", "percent": 25,
                  "resets_at": "2099-01-01T00:00:00.000Z", "scope": null
                }
              ]
            }
            """

            let usage = try service.parseUsageResponse(Data(json.utf8))

            XCTAssertNil(usage.opusWeeklyResetTime)
        }
    }

    func testMissingOrMalformedScopedOpusResetClearsLegacyReset() throws {
        let resetFields = ["", "\"resets_at\": \"not-a-date\","]

        for resetField in resetFields {
            let json = """
            {
              "five_hour": null,
              "seven_day": { "utilization": 25, "resets_at": "2099-01-01T00:00:00.000Z" },
              "seven_day_opus": { "utilization": 10, "resets_at": "2099-01-02T00:00:00.000Z" },
              "limits": [
                {
                  "kind": "weekly_all", "group": "weekly", "percent": 25,
                  "resets_at": "2099-01-01T00:00:00.000Z", "scope": null
                },
                {
                  "kind": "weekly_scoped", "group": "weekly", "percent": 73,
                  \(resetField)
                  "scope": { "model": { "id": null, "display_name": "Opus" } }
                }
              ]
            }
            """

            let usage = try service.parseUsageResponse(Data(json.utf8))

            XCTAssertEqual(usage.opusWeeklyPercentage, 73)
            XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 4_070_908_800)
            XCTAssertNil(usage.opusWeeklyResetTime)
        }
    }

    func testMissingOrMalformedScopedSonnetResetClearsOnlySonnetReset() throws {
        let resetFields = ["", "\"resets_at\": \"not-a-date\","]

        for resetField in resetFields {
            let json = """
            {
              "five_hour": null,
              "seven_day": { "utilization": 25, "resets_at": "2099-01-01T00:00:00Z" },
              "seven_day_opus": { "utilization": 10, "resets_at": "2099-01-04T00:00:00Z" },
              "seven_day_sonnet": { "utilization": 20, "resets_at": "2099-01-02T00:00:00Z" },
              "limits": [
                {
                  "kind": "weekly_scoped", "group": "weekly", "percent": 60,
                  \(resetField)
                  "scope": { "model": { "id": null, "display_name": "Sonnet" } }
                }
              ]
            }
            """

            let usage = try service.parseUsageResponse(Data(json.utf8))

            XCTAssertEqual(usage.sonnetWeeklyPercentage, 60)
            XCTAssertNil(usage.sonnetWeeklyResetTime)
            XCTAssertEqual(usage.opusWeeklyPercentage, 10)
            XCTAssertEqual(usage.opusWeeklyResetTime?.timeIntervalSince1970, 4_071_168_000)
            XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 4_070_908_800)
        }
    }

    func testResetTimesAcceptISO8601WithAndWithoutFractions() throws {
        let timestamps = [
            ("2099-01-01T00:00:00Z", 4_070_908_800.0),
            ("2099-01-01T00:00:00.123Z", 4_070_908_800.123),
            ("2099-01-01T01:00:00+01:00", 4_070_908_800.0),
            ("2099-01-01T01:00:00.123+01:00", 4_070_908_800.123)
        ]

        for (timestamp, expected) in timestamps {
            let json = """
            {
              "five_hour": { "utilization": 12, "resets_at": "\(timestamp)" },
              "seven_day": { "utilization": 25, "resets_at": "\(timestamp)" },
              "seven_day_opus": { "utilization": 10, "resets_at": "\(timestamp)" },
              "seven_day_sonnet": { "utilization": 20, "resets_at": "\(timestamp)" }
            }
            """

            let usage = try service.parseUsageResponse(Data(json.utf8))

            XCTAssertEqual(usage.sessionResetTime.timeIntervalSince1970, expected, accuracy: 0.001)
            XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, expected, accuracy: 0.001)
            XCTAssertEqual(usage.opusWeeklyResetTime?.timeIntervalSince1970 ?? .nan, expected, accuracy: 0.001)
            XCTAssertEqual(usage.sonnetWeeklyResetTime?.timeIntervalSince1970 ?? .nan, expected, accuracy: 0.001)
        }
    }

    func testNonFiniteAndOutOfRangeOverallWeeklyUtilizationThrows() throws {
        for utilization in ["nan", "inf", "-inf", "1e999", "1e15", "-1e15"] {
            let json = """
            {
              "five_hour": null,
              "seven_day": { "utilization": "\(utilization)" }
            }
            """

            XCTAssertThrowsError(try service.parseUsageResponse(Data(json.utf8)), utilization) { error in
                let appError = error as? AppError
                XCTAssertEqual(appError?.code, .apiParsingFailed)
                XCTAssertEqual(appError?.isRecoverable, true)
            }
        }
    }

    func testNonFiniteAndOutOfRangeModelUtilizationThrowsForLegacyAndScopedEntries() throws {
        let modelFields = ["seven_day_opus", "seven_day_sonnet", "seven_day_omelette", "seven_day_fable", "scoped_opus"]

        for modelField in modelFields {
            for utilization in ["nan", "inf", "-inf", "1e999", "1e15", "-1e15"] {
                let modelJSON = modelField == "scoped_opus"
                    ? """
                      "limits": [{
                        "kind": "weekly_scoped", "group": "weekly", "percent": "\(utilization)",
                        "scope": { "model": { "id": null, "display_name": "Opus" } }
                      }]
                      """
                    : "\"\(modelField)\": { \"utilization\": \"\(utilization)\" }"
                let json = """
                {
                  "five_hour": null,
                  "seven_day": { "utilization": 25 },
                  \(modelJSON)
                }
                """

                XCTAssertThrowsError(try service.parseUsageResponse(Data(json.utf8)), "\(modelField): \(utilization)") { error in
                    let appError = error as? AppError
                    XCTAssertEqual(appError?.code, .apiParsingFailed)
                    XCTAssertEqual(appError?.isRecoverable, true)
                }
            }
        }
    }

    func testTokenConversionTruncatesAndPreserves125AndNegativeUtilization() throws {
        let cases = [
            ("12.345678", 12.345678, 123_456),
            ("125", 125.0, 1_250_000),
            ("-1", -1.0, -10_000)
        ]

        for (utilization, expectedPercentage, expectedTokens) in cases {
            let json = """
            {
              "five_hour": null,
              "seven_day": { "utilization": "\(utilization)" },
              "seven_day_opus": { "utilization": "\(utilization)" },
              "seven_day_sonnet": { "utilization": "\(utilization)" }
            }
            """

            let usage = try service.parseUsageResponse(Data(json.utf8))

            XCTAssertEqual(usage.weeklyPercentage, expectedPercentage, accuracy: 0.000001)
            XCTAssertEqual(usage.weeklyTokensUsed, expectedTokens)
            XCTAssertEqual(usage.opusWeeklyPercentage, expectedPercentage, accuracy: 0.000001)
            XCTAssertEqual(usage.opusWeeklyTokensUsed, expectedTokens)
            XCTAssertEqual(usage.sonnetWeeklyTokensUsed, expectedTokens)
        }
    }
}
