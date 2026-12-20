import XCTest
@testable import Claude_Usage

/// Runs the statusline script that gets installed, against a throwaway HOME,
/// to check the Fable weekly segment (#323) and the settings.json check (#191).
final class StatuslineFableSegmentTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("statusline-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    private func runScript(showFable: String?, cache: [String], input: String = "{}", extraConfig: [String] = []) throws -> String {
        let claudeDir = home.appendingPathComponent(".claude")
        var config = ["SHOW_USAGE=1", "SHOW_USAGE_LABEL=1", "COLOR_MODE=monochrome"]
        if let showFable { config.append("SHOW_FABLE=\(showFable)") }
        config += extraConfig
        try config.joined(separator: "\n").write(to: claudeDir.appendingPathComponent("statusline-config.txt"), atomically: true, encoding: .utf8)
        try cache.joined(separator: "\n").write(to: claudeDir.appendingPathComponent(".statusline-usage-cache"), atomically: true, encoding: .utf8)
        let script = claudeDir.appendingPathComponent("statusline-command.sh")
        try StatuslineService.shared.bashScript.write(to: script, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = Pipe()
        try process.run()
        stdin.fileHandleForWriting.write(Data(input.utf8))
        stdin.fileHandleForWriting.closeFile()
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: output, as: UTF8.self)
    }

    private func freshCache(_ extra: [String] = []) -> [String] {
        ["UTILIZATION=12", "RESETS_AT=2030-01-01T00:00:00Z", "TIMESTAMP=\(Int(Date().timeIntervalSince1970))"] + extra
    }

    func testFableSegmentIsShownWhenEnabledAndReported() throws {
        let output = try runScript(showFable: "1", cache: freshCache(["FABLE_UTILIZATION=24"]))
        XCTAssertTrue(output.contains("Fable: 24%"), output)
        XCTAssertTrue(output.contains("12%"), output)
    }

    func testFableSegmentIsHiddenWhenSwitchedOff() throws {
        XCTAssertFalse(try runScript(showFable: "0", cache: freshCache(["FABLE_UTILIZATION=24"])).contains("Fable"))
    }

    func testConfigWrittenBeforeTheOptionExistedKeepsItHidden() throws {
        XCTAssertFalse(try runScript(showFable: nil, cache: freshCache(["FABLE_UTILIZATION=24"])).contains("Fable"))
    }

    func testFableSegmentIsHiddenWhenTheAccountReportsNoFableLimit() throws {
        XCTAssertFalse(try runScript(showFable: "1", cache: freshCache()).contains("Fable"))
    }

    func testFableSegmentIsHiddenWhenTheCacheIsStale() throws {
        let stale = ["UTILIZATION=12", "RESETS_AT=2030-01-01T00:00:00Z",
                     "TIMESTAMP=\(Int(Date().timeIntervalSince1970) - 3600)", "FABLE_UTILIZATION=24"]
        XCTAssertFalse(try runScript(showFable: "1", cache: stale).contains("Fable"))
    }

    // MARK: - Old cache (#322)

    private func cache(ageSeconds: Int) -> [String] {
        ["UTILIZATION=12", "RESETS_AT=2030-01-01T00:00:00Z",
         "TIMESTAMP=\(Int(Date().timeIntervalSince1970) - ageSeconds)",
         "WEEKLY_UTILIZATION=40", "WEEKLY_RESETS_AT=2030-01-03T00:00:00Z"]
    }

    private let rateLimitsInput = #"""
    {"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1893456000},"seven_day":{"used_percentage":41.2,"resets_at":1893888000}}}
    """#

    func testOldCacheFallsBackToTheRateLimitsClaudeCodeReports() throws {
        let output = try runScript(showFable: nil, cache: cache(ageSeconds: 900), input: rateLimitsInput,
                                   extraConfig: ["SHOW_WEEKLY=1", "SHOW_WEEKLY_LABEL=1"])
        XCTAssertTrue(output.contains("Usage: 24%"), output)
        XCTAssertTrue(output.contains("Weekly: 41%"), output)
        XCTAssertFalse(output.contains("stale"), output)
    }

    func testFreshCacheWinsOverStdin() throws {
        let output = try runScript(showFable: nil, cache: cache(ageSeconds: 10), input: rateLimitsInput)
        XCTAssertTrue(output.contains("Usage: 12%"), output)
    }

    func testOldCacheWithNothingElseIsShownWithItsAge() throws {
        let output = try runScript(showFable: nil, cache: cache(ageSeconds: 13 * 60))
        XCTAssertTrue(output.contains("Usage: 12%"), output)
        XCTAssertTrue(output.contains("(stale 13m)"), output)
    }

    func testVeryOldCacheIsNotShown() throws {
        let output = try runScript(showFable: nil, cache: cache(ageSeconds: 7 * 3600))
        XCTAssertFalse(output.contains("12%"), output)
    }

    // MARK: - settings.json check (#191)

    func testOnlyOurStatuslineCommandCountsAsEnabled() {
        XCTAssertTrue(StatuslineService.statusLineUsesOurScript(
            ["statusLine": ["type": "command", "command": "bash /Users/me/.claude/statusline-command.sh"]]))
        XCTAssertFalse(StatuslineService.statusLineUsesOurScript(
            ["statusLine": ["type": "command", "command": "~/.config/my-statusline.sh"]]))
        XCTAssertFalse(StatuslineService.statusLineUsesOurScript([:]))
    }

    // MARK: - Reasoning effort (#376)

    private func modelOutput(showEffort: String?, input: String) throws -> String {
        var extra = ["SHOW_MODEL=1"]
        if let showEffort { extra.append("SHOW_EFFORT=\(showEffort)") }
        return try runScript(showFable: "0", cache: freshCache(), input: input, extraConfig: extra)
    }

    func testEffortFollowsTheModelWhenEnabled() throws {
        let compact = #"{"model":{"display_name":"Opus 5.5"},"effort":{"level":"high"}}"#
        XCTAssertTrue(try modelOutput(showEffort: "1", input: compact).contains("Opus 5.5 · high"))
        let spaced = "{\"model\":{\"display_name\":\"Opus 5.5\"},\n  \"effort\": { \"level\": \"xhigh\" }\n}"
        XCTAssertTrue(try modelOutput(showEffort: "1", input: spaced).contains("Opus 5.5 · xhigh"))
    }

    func testEffortIsHiddenWhenOffOrAbsent() throws {
        let withEffort = #"{"model":{"display_name":"Opus 5.5"},"effort":{"level":"high"}}"#
        XCTAssertFalse(try modelOutput(showEffort: "0", input: withEffort).contains("high"))
        XCTAssertFalse(try modelOutput(showEffort: nil, input: withEffort).contains("high"))
        let without = #"{"model":{"display_name":"Haiku 5.5"}}"#
        let output = try modelOutput(showEffort: "1", input: without)
        XCTAssertTrue(output.contains("Haiku 5.5"), output)
        XCTAssertFalse(output.contains("·"), output)
    }

    func testEffortOnlyPassesLowercaseLetters() throws {
        let hostile = #"{"model":{"display_name":"Opus 5.5"},"effort":{"level":"high\u001b[31m"}}"#
        XCTAssertFalse(try modelOutput(showEffort: "1", input: hostile).contains("·"))
    }

    // MARK: - Unknown reset from the app (#391)

    func testEmptyCachedResetFallsBackToStdinReset() throws {
        // Cache written by the app when claude.ai reported no reset: RESETS_AT is empty.
        let cache = ["UTILIZATION=40", "RESETS_AT=", "TIMESTAMP=\(Int(Date().timeIntervalSince1970))"]
        // On a whole minute, so rounding in the script and truncation in DateFormatter agree.
        let reset = (Int(Date().timeIntervalSince1970) / 60 + 125) * 60
        let input = "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":40,\"resets_at\":\(reset)}}}"
        let output = try runScript(showFable: "0", cache: cache, input: input, extraConfig: ["SHOW_RESET_TIME=1", "USE_24_HOUR_TIME=1"])
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"
        let expected = f.string(from: Date(timeIntervalSince1970: TimeInterval(reset)))
        XCTAssertTrue(output.contains(expected), "expected \(expected) tz=\(TimeZone.current.identifier) in: \(output)")
    }
}
