import Foundation
import XCTest
@testable import Claude_Usage

@MainActor
final class AutoStartSessionParsingTests: XCTestCase {
    func test_usageParsingPreservesModelMetricsAndResetTimes() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let service = AutoStartSessionService(
            session: session, profiles: { [] }, saveUsage: { _, _ in },
            notify: { _, _, _ in XCTFail("Parsing must not notify") },
            logError: { XCTFail($0) }
        )
        let data = Data("""
        {
          "five_hour": {"utilization": 12.5, "resets_at": "2099-01-01T00:00:00.000Z"},
          "seven_day": {"utilization": 25, "resets_at": "2099-01-02T00:00:00.000Z"},
          "seven_day_opus": {"utilization": 10, "resets_at": "2099-01-04T00:00:00.000Z"},
          "seven_day_sonnet": {"utilization": 20, "resets_at": "2099-01-03T00:00:00.000Z"}
        }
        """.utf8)

        let (usage, hasOpenWindow) = try service.parseUsageResponse(data)

        XCTAssertTrue(hasOpenWindow)
        XCTAssertEqual(usage.sessionLimit, 0)
        XCTAssertEqual(usage.sessionPercentage, 12.5)
        XCTAssertEqual(usage.sessionResetTime.timeIntervalSince1970, 4_070_908_800)
        XCTAssertEqual(usage.weeklyLimit, 1_000_000)
        XCTAssertEqual(usage.weeklyPercentage, 25)
        XCTAssertEqual(usage.weeklyTokensUsed, 250_000)
        XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 4_070_995_200)
        XCTAssertEqual(usage.opusWeeklyPercentage, 10)
        XCTAssertEqual(usage.opusWeeklyTokensUsed, 100_000)
        XCTAssertEqual(usage.opusWeeklyResetTime?.timeIntervalSince1970, 4_071_168_000)
        XCTAssertEqual(usage.sonnetWeeklyPercentage, 20)
        XCTAssertEqual(usage.sonnetWeeklyTokensUsed, 200_000)
        XCTAssertEqual(usage.sonnetWeeklyResetTime?.timeIntervalSince1970, 4_071_081_600)
        XCTAssertNil(usage.costUsed)
        XCTAssertNil(usage.costLimit)
    }

    func test_usageParsingWithoutValidOpusResetDoesNotReuseWeeklyReset() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let service = AutoStartSessionService(
            session: session, profiles: { [] }, saveUsage: { _, _ in },
            notify: { _, _, _ in XCTFail("Parsing must not notify") },
            logError: { XCTFail($0) }
        )
        let opusObjects = [
            #"{"utilization": 10}"#,
            #"{"utilization": 10, "resets_at": "not-a-date"}"#
        ]

        for opusObject in opusObjects {
            let data = Data("""
            {
              "five_hour": {"utilization": 12.5, "resets_at": "2099-01-01T00:00:00.000Z"},
              "seven_day": {"utilization": 25, "resets_at": "2099-01-02T00:00:00.000Z"},
              "seven_day_opus": \(opusObject),
              "seven_day_sonnet": {"utilization": 20}
            }
            """.utf8)

            let (usage, _) = try service.parseUsageResponse(data)

            XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 4_070_995_200)
            XCTAssertNil(usage.opusWeeklyResetTime)
        }
    }

    func test_usageParsingAcceptsResetTimesWithAndWithoutFractions() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let service = AutoStartSessionService(
            session: session, profiles: { [] }, saveUsage: { _, _ in },
            notify: { _, _, _ in XCTFail("Parsing must not notify") },
            logError: { XCTFail($0) }
        )
        let timestamps = [
            ("2099-01-01T00:00:00Z", 4_070_908_800.0),
            ("2099-01-01T00:00:00.123Z", 4_070_908_800.123),
            ("2099-01-01T01:00:00+01:00", 4_070_908_800.0),
            ("2099-01-01T01:00:00.123+01:00", 4_070_908_800.123)
        ]

        for (timestamp, expected) in timestamps {
            let data = Data("""
            {
              "five_hour": {"utilization": 12, "resets_at": "\(timestamp)"},
              "seven_day": {"utilization": 25, "resets_at": "\(timestamp)"},
              "seven_day_opus": {"utilization": 10, "resets_at": "\(timestamp)"},
              "seven_day_sonnet": {"utilization": 20, "resets_at": "\(timestamp)"}
            }
            """.utf8)

            let (usage, hasOpenWindow) = try service.parseUsageResponse(data)

            XCTAssertTrue(hasOpenWindow)
            XCTAssertEqual(usage.sessionResetTime.timeIntervalSince1970, expected, accuracy: 0.001)
            XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, expected, accuracy: 0.001)
            XCTAssertEqual(usage.opusWeeklyResetTime?.timeIntervalSince1970 ?? .nan, expected, accuracy: 0.001)
            XCTAssertEqual(usage.sonnetWeeklyResetTime?.timeIntervalSince1970 ?? .nan, expected, accuracy: 0.001)
        }
    }

    func test_usageParsingRejectsNonFiniteOutOfRangeAndNegativeWeeklyUtilization() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let service = AutoStartSessionService(
            session: session, profiles: { [] }, saveUsage: { _, _ in },
            notify: { _, _, _ in XCTFail("Parsing must not notify") },
            logError: { XCTFail($0) }
        )

        for utilization in ["nan", "inf", "-inf", "1e999", "1e15", "-1e15", "-1"] {
            let data = Data("""
            {
              "five_hour": {"utilization": 12},
              "seven_day": {"utilization": "\(utilization)"}
            }
            """.utf8)

            XCTAssertThrowsError(try service.parseUsageResponse(data), utilization) { error in
                let appError = error as? AppError
                XCTAssertEqual(appError?.code, .apiParsingFailed)
                XCTAssertEqual(appError?.isRecoverable, true)
            }
        }
    }

    func test_usageParsingRejectsNonFiniteAndOutOfRangeOpusAndSonnetUtilization() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let service = AutoStartSessionService(
            session: session, profiles: { [] }, saveUsage: { _, _ in },
            notify: { _, _, _ in XCTFail("Parsing must not notify") },
            logError: { XCTFail($0) }
        )

        for modelField in ["seven_day_opus", "seven_day_sonnet"] {
            for utilization in ["nan", "inf", "-inf", "1e999", "1e15", "-1e15"] {
                let data = Data("""
                {
                  "five_hour": {"utilization": 12},
                  "seven_day": {"utilization": 25},
                  "\(modelField)": {"utilization": "\(utilization)"}
                }
                """.utf8)

                XCTAssertThrowsError(try service.parseUsageResponse(data), "\(modelField): \(utilization)") { error in
                    let appError = error as? AppError
                    XCTAssertEqual(appError?.code, .apiParsingFailed)
                    XCTAssertEqual(appError?.isRecoverable, true)
                }
            }
        }
    }

    func test_usageParsingTruncatesAndAllowsOver100Utilization() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let service = AutoStartSessionService(
            session: session, profiles: { [] }, saveUsage: { _, _ in },
            notify: { _, _, _ in XCTFail("Parsing must not notify") },
            logError: { XCTFail($0) }
        )
        let cases = [
            ("12.345678", 12.345678, 123_456),
            ("125", 125.0, 1_250_000)
        ]

        for (utilization, expectedPercentage, expectedTokens) in cases {
            let data = Data("""
            {
              "five_hour": {"utilization": 12},
              "seven_day": {"utilization": "\(utilization)"},
              "seven_day_opus": {"utilization": "\(utilization)"},
              "seven_day_sonnet": {"utilization": "\(utilization)"}
            }
            """.utf8)

            let (usage, _) = try service.parseUsageResponse(data)

            XCTAssertEqual(usage.weeklyPercentage, expectedPercentage, accuracy: 0.000001)
            XCTAssertEqual(usage.weeklyTokensUsed, expectedTokens)
            XCTAssertEqual(usage.opusWeeklyPercentage, expectedPercentage, accuracy: 0.000001)
            XCTAssertEqual(usage.opusWeeklyTokensUsed, expectedTokens)
            XCTAssertEqual(usage.sonnetWeeklyTokensUsed, expectedTokens)
        }
    }

    func test_usageParsingPreservesNegativeModelUtilizationForExistingValidation() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let service = AutoStartSessionService(
            session: session, profiles: { [] }, saveUsage: { _, _ in },
            notify: { _, _, _ in XCTFail("Parsing must not notify") },
            logError: { XCTFail($0) }
        )
        let data = Data("""
        {
          "five_hour": {"utilization": 12},
          "seven_day": {"utilization": 25},
          "seven_day_opus": {"utilization": "-1"},
          "seven_day_sonnet": {"utilization": "-2.5"}
        }
        """.utf8)

        let (usage, _) = try service.parseUsageResponse(data)

        XCTAssertEqual(usage.opusWeeklyPercentage, -1)
        XCTAssertEqual(usage.opusWeeklyTokensUsed, -10_000)
        XCTAssertEqual(usage.sonnetWeeklyPercentage, -2.5)
        XCTAssertEqual(usage.sonnetWeeklyTokensUsed, -25_000)
    }
}
