//
//  ProviderReviewFixesTests.swift
//  Claude UsageTests
//
//  Regression tests for issues found reviewing the provider code.
//

import XCTest
@testable import Claude_Usage

final class ProviderReviewFixesTests: XCTestCase {

    // Muse: a window without a reset gets a placeholder that is not "known" (#391).
    func testMuseWindowWithoutResetIsUnknown() {
        let reading = MuseUsageReading(
            tier: "Pro",
            window: MuseUsageWindow(usedPercent: 20, resetsAt: nil),
            weekly: MuseUsageWindow(usedPercent: 5, resetsAt: Date(timeIntervalSinceNow: 3600))
        )
        let usage = reading.toClaudeUsage()
        XCTAssertNil(usage.knownSessionResetTime)
        XCTAssertNotNil(usage.knownWeeklyResetTime)
    }

    // Muse: an absurd schemaVersion is rejected, never a crash.
    func testMuseHugeSchemaVersionDoesNotCrash() {
        XCTAssertThrowsError(try MuseUsageParser.parseStdout(#"{"schemaVersion": 1e300, "allowance": {}}"#))
    }

    // Antigravity: a placeholder reset is unknown; a carried-over one keeps its status.
    func testAntigravityResetKnownOnlyForRealOrCarriedResets() {
        let now = Date()
        let future = now.addingTimeInterval(3600)
        XCTAssertFalse(AntigravityUsageMapper.resetIsKnown(nil, previousKnown: false, previous: nil, now: now))
        XCTAssertTrue(AntigravityUsageMapper.resetIsKnown(nil, previousKnown: true, previous: future, now: now))
        XCTAssertFalse(AntigravityUsageMapper.resetIsKnown(nil, previousKnown: false, previous: future, now: now))
        XCTAssertFalse(AntigravityUsageMapper.resetIsKnown(nil, previousKnown: true, previous: now.addingTimeInterval(-60), now: now))
    }

    // Pace offset counts only working time when a schedule is on.
    func testPaceOffsetUsesPacedTimeNotCalendarTime() throws {
        let week: TimeInterval = 7 * 24 * 3600
        let reset = Date().addingTimeInterval(3 * 24 * 3600)
        let calendarTimeline = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(resetTime: reset, duration: week))
        let weekdayTimeline = try XCTUnwrap(UsageStatusCalculator.pacingTimeline(resetTime: reset, duration: week, excludingWeekends: true))
        XCTAssertEqual(calendarTimeline.totalPacedSeconds, week, accuracy: 1)
        XCTAssertLessThan(weekdayTimeline.totalPacedSeconds, week, "weekend time is not paced")
    }
}
