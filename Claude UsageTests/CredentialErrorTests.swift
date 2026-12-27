import XCTest
@testable import Claude_Usage

/// Which error alerts offer "Open Settings".
final class CredentialErrorTests: XCTestCase {
    func testSettingsErrorsOfferOpenSettings() {
        XCTAssertTrue(ErrorCategory.sessionKey.offersOpenSettings)
        XCTAssertTrue(ErrorCategory.api.offersOpenSettings)
        XCTAssertFalse(ErrorCategory.network.offersOpenSettings)
        XCTAssertFalse(ErrorCategory.unknown.offersOpenSettings)
    }
}
