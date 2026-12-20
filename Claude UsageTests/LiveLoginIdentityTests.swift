//
//  LiveLoginIdentityTests.swift
//  Claude UsageTests
//

import XCTest
@testable import Claude_Usage

/// #362/#363: the live Claude Code login is only borrowed by a profile when it is not
/// provably another account's.
final class LiveLoginIdentityConflictTests: XCTestCase {
    func testDifferentKnownIdentitiesConflict() {
        XCTAssertTrue(ClaudeCodeSyncService.identitiesConflict(system: "uuid-a", stored: "uuid-b"))
    }

    func testSameIdentityDoesNotConflict() {
        XCTAssertFalse(ClaudeCodeSyncService.identitiesConflict(system: "uuid-a", stored: "uuid-a"))
    }

    func testUnknownIdentityOnEitherSideDoesNotConflict() {
        XCTAssertFalse(ClaudeCodeSyncService.identitiesConflict(system: nil, stored: "uuid-b"))
        XCTAssertFalse(ClaudeCodeSyncService.identitiesConflict(system: "uuid-a", stored: nil))
        XCTAssertFalse(ClaudeCodeSyncService.identitiesConflict(system: nil, stored: nil))
    }
}
