import XCTest
@testable import Claude_Usage

final class MuseProviderTests: XCTestCase {

    // MARK: - Version Parsing

    func testVersionParsingAndMinimumSupport() {
        let v150 = MuseCLIVersion.parse("1.5.0-R11039.1")
        XCTAssertNotNil(v150)
        XCTAssertEqual(v150?.formatted, "1.5.0")
        XCTAssertTrue(v150?.supportsUsageCommand == true)

        let v1413 = MuseCLIVersion.parse("Muse Code 1.4.13 (1.4.13-R1234.1)")
        XCTAssertEqual(v1413?.formatted, "1.4.13")
        XCTAssertTrue(v1413?.supportsUsageCommand == true)

        let v1412 = MuseCLIVersion.parse("1.4.12-R1000.1")
        XCTAssertEqual(v1412?.formatted, "1.4.12")
        XCTAssertFalse(v1412?.supportsUsageCommand == true)

        XCTAssertNil(MuseCLIVersion.parse("not a version"))
    }

    // MARK: - Help Subcommand Guard

    func testHelpListsUsageCommand() {
        let modernHelp = """
        muse — interactive terminal coding agent

        Commands:
          login            Log in to a provider
          usage            Show your subscription allowance
          init             Scaffold agent config in this workspace

        Options:
          -h, --help       Print help
        """
        XCTAssertTrue(MuseUsageParser.helpListsUsageCommand(modernHelp))

        let ansiHelp = "\u{001B}[1mCommands:\u{001B}[0m\n  \u{001B}[32musage\u{001B}[0m  Show allowance\n\nOptions:\n"
        XCTAssertTrue(MuseUsageParser.helpListsUsageCommand(ansiHelp))

        let oldHelp = """
        Commands:
          login            Log in to a provider
          init             Scaffold agent config in this workspace

        Options:
          usage            Not a subcommand
        """
        XCTAssertFalse(MuseUsageParser.helpListsUsageCommand(oldHelp))
    }

    // MARK: - JSON Parsing & Mapping

    func testParseValidLivePayloadAndZeroTokenMapping() throws {
        let payload = """
        {"allowance":{"asOfMs":1797449479215,"source":"mint","tier":"Muse Code Everyday Usage","weekly":{"resetsAtMs":1797811200000,"usedPercent":1},"window":{"resetsAtMs":1797466771000,"usedPercent":4}},"hint":null,"reason":null,"schemaVersion":1}
        """

        let reading = try MuseUsageParser.parseStdout(payload)
        XCTAssertEqual(reading.tier, "Muse Code Everyday Usage")
        XCTAssertEqual(reading.window?.usedPercent, 4)
        XCTAssertEqual(reading.weekly?.usedPercent, 1)

        let usage = reading.toClaudeUsage(now: Date(timeIntervalSince1970: 1_797_449_479))
        XCTAssertEqual(usage.sessionTokensUsed, 0)
        XCTAssertEqual(usage.sessionLimit, 0)
        XCTAssertEqual(usage.weeklyTokensUsed, 0)
        XCTAssertEqual(usage.weeklyLimit, 0)
        XCTAssertEqual(usage.sessionPercentage, 4)
        XCTAssertEqual(usage.weeklyPercentage, 1)
        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertTrue(usage.hasWeeklyLimit)
        XCTAssertEqual(usage.planType, "Muse Code Everyday Usage")
        XCTAssertEqual(usage.sessionResetTime.timeIntervalSince1970, 1_797_466_771, accuracy: 0.001)
        XCTAssertEqual(usage.weeklyResetTime.timeIntervalSince1970, 1_797_811_200, accuracy: 0.001)
    }

    func testClampsOverQuotaPercentTo100() throws {
        let payload = """
        {"allowance":{"tier":"High","window":{"usedPercent":135,"resetsAtMs":1797466771000},"weekly":null},"reason":null,"schemaVersion":1}
        """

        let reading = try MuseUsageParser.parseStdout(payload)
        XCTAssertEqual(reading.window?.usedPercent, 100)
        XCTAssertNil(reading.weekly)

        let usage = reading.toClaudeUsage()
        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertFalse(usage.hasWeeklyLimit)
        XCTAssertEqual(usage.sessionPercentage, 100)
    }

    func testErrorCasesForMissingAllowanceAndMalformedJSON() {
        let apiKeyPayload = #"{"allowance":null,"reason":"api_key","schemaVersion":1}"#
        XCTAssertThrowsError(try MuseUsageParser.parseStdout(apiKeyPayload)) { error in
            let appError = error as? AppError
            XCTAssertEqual(appError?.code, .providerCredentialsNotFound)
        }

        let noAllowancePayload = #"{"allowance":null,"reason":"no_allowance","schemaVersion":1}"#
        XCTAssertThrowsError(try MuseUsageParser.parseStdout(noAllowancePayload)) { error in
            let appError = error as? AppError
            XCTAssertEqual(appError?.code, .providerCredentialsNotFound)
        }

        let wrongSchema = #"{"allowance":{},"schemaVersion":2}"#
        XCTAssertThrowsError(try MuseUsageParser.parseStdout(wrongSchema)) { error in
            let appError = error as? AppError
            XCTAssertEqual(appError?.code, .apiInvalidResponse)
        }

        XCTAssertThrowsError(try MuseUsageParser.parseStdout("not json"))
    }
}
