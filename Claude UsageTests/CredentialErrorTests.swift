import XCTest
@testable import Claude_Usage

/// Which errors raise the popover's credentials banner and offer "Open Settings".
final class CredentialErrorTests: XCTestCase {
    func testProviderAuthFailuresCountAsCredentialErrors() {
        XCTAssertTrue(ErrorCode.apiUnauthorized.isCredentialError)
        XCTAssertTrue(ErrorCode.sessionKeyExpired.isCredentialError)
        XCTAssertTrue(ErrorCode.providerAuthExpired.isCredentialError)
        XCTAssertTrue(ErrorCode.providerCredentialsNotFound.isCredentialError)
    }

    func testTransientFailuresAreNotCredentialErrors() {
        XCTAssertFalse(ErrorCode.apiRateLimited.isCredentialError)
        XCTAssertFalse(ErrorCode.networkUnavailable.isCredentialError)
        XCTAssertFalse(ErrorCode.providerAuthRefreshFailed.isCredentialError)
        XCTAssertFalse(ErrorCode.unknown.isCredentialError)
    }

    func testProviderAuthAlertsOfferOpenSettings() {
        XCTAssertTrue(ErrorCategory.providerAuth.offersOpenSettings)
        XCTAssertTrue(ErrorCategory.sessionKey.offersOpenSettings)
        XCTAssertTrue(ErrorCategory.api.offersOpenSettings)
        XCTAssertFalse(ErrorCategory.network.offersOpenSettings)
        XCTAssertFalse(ErrorCategory.unknown.offersOpenSettings)
    }
}
