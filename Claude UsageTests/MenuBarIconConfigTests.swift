import XCTest
@testable import Claude_Usage

@MainActor
final class MenuBarIconConfigTests: XCTestCase {

    // MARK: - Show Session in Multi-Profile Display (#373)

    func testShowSessionIsOnByDefaultAndSurvivesEncodeDecode() throws {
        XCTAssertTrue(MultiProfileDisplayConfig.default.showSession)
        var config = MultiProfileDisplayConfig.default
        config.showSession = false
        let decoded = try JSONDecoder().decode(MultiProfileDisplayConfig.self, from: JSONEncoder().encode(config))
        XCTAssertFalse(decoded.showSession)
    }

    func testDecodesMultiProfileSettingsSavedBeforeShowSessionExisted() throws {
        let legacy = try removingKey("showSession", from: JSONEncoder().encode(MultiProfileDisplayConfig.default))
        XCTAssertTrue(try JSONDecoder().decode(MultiProfileDisplayConfig.self, from: legacy).showSession)
    }

    // MARK: - Number inside the ring (#184)

    func testRingValueIsOffForSettingsSavedBeforeItExisted() throws {
        // The default leaves the key out entirely, exactly like settings from older versions.
        let legacy = try JSONEncoder().encode(MetricIconConfig.sessionDefault)
        XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("showValueInRing"))
        let decoded = try JSONDecoder().decode(MetricIconConfig.self, from: legacy)
        XCTAssertNotEqual(decoded.showValueInRing, true)

        var on = MetricIconConfig.sessionDefault
        on.showValueInRing = true
        XCTAssertEqual(try JSONDecoder().decode(MetricIconConfig.self, from: JSONEncoder().encode(on)).showValueInRing, true)
    }

    // MARK: - Exclude Weekends from Weekly Pace

    func testExcludeWeekendsIsOffByDefault() {
        XCTAssertFalse(MenuBarIconConfiguration.default.excludeWeekendsFromWeeklyPace)
        XCTAssertFalse(MultiProfileDisplayConfig.default.excludeWeekendsFromWeeklyPace)
    }

    func testExcludeWeekendsSurvivesEncodeDecode() throws {
        var config = MenuBarIconConfiguration.default
        config.excludeWeekendsFromWeeklyPace = true
        let decodedConfig = try JSONDecoder().decode(
            MenuBarIconConfiguration.self,
            from: JSONEncoder().encode(config)
        )
        XCTAssertTrue(decodedConfig.excludeWeekendsFromWeeklyPace)

        var multiProfileConfig = MultiProfileDisplayConfig.default
        multiProfileConfig.excludeWeekendsFromWeeklyPace = true
        let decodedMultiProfileConfig = try JSONDecoder().decode(
            MultiProfileDisplayConfig.self,
            from: JSONEncoder().encode(multiProfileConfig)
        )
        XCTAssertTrue(decodedMultiProfileConfig.excludeWeekendsFromWeeklyPace)
    }

    func testDecodesSettingsSavedBeforeExcludeWeekendsExisted() throws {
        // Settings persisted by earlier versions have no excludeWeekendsFromWeeklyPace key.
        // They must still decode (with the option off) rather than fail and reset the configuration.
        let legacyConfig = try removingKey(
            "excludeWeekendsFromWeeklyPace",
            from: JSONEncoder().encode(MenuBarIconConfiguration.default)
        )
        let decodedConfig = try JSONDecoder().decode(MenuBarIconConfiguration.self, from: legacyConfig)
        XCTAssertFalse(decodedConfig.excludeWeekendsFromWeeklyPace)

        let legacyMultiProfileConfig = try removingKey(
            "excludeWeekendsFromWeeklyPace",
            from: JSONEncoder().encode(MultiProfileDisplayConfig.default)
        )
        let decodedMultiProfileConfig = try JSONDecoder().decode(
            MultiProfileDisplayConfig.self,
            from: legacyMultiProfileConfig
        )
        XCTAssertFalse(decodedMultiProfileConfig.excludeWeekendsFromWeeklyPace)
    }

    // MARK: - Helpers

    /// Re-encodes JSON without `key`, asserting the key was present to begin with
    private func removingKey(_ key: String, from data: Data) throws -> Data {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(object.removeValue(forKey: key), "\(key) should be encoded")
        return try JSONSerialization.data(withJSONObject: object)
    }
}

/// The Fable weekly menu bar metric (#318).
final class FableMetricConfigTests: XCTestCase {
    func testFableMetricIsOffByDefault() {
        let fable = MenuBarIconConfiguration.default.config(for: .fable)
        XCTAssertNotNil(fable)
        XCTAssertEqual(fable?.isEnabled, false)
    }

    func testConfigurationSavedBeforeFableExistedGainsItSwitchedOff() throws {
        var legacy = MenuBarIconConfiguration.default
        legacy.metrics.removeAll { $0.metricType == .fable }
        if let sessionIndex = legacy.metrics.firstIndex(where: { $0.metricType == .session }) {
            legacy.metrics[sessionIndex].iconStyle = .percentageOnly
        }
        let decoded = try JSONDecoder().decode(MenuBarIconConfiguration.self, from: JSONEncoder().encode(legacy))

        XCTAssertEqual(decoded.config(for: .fable)?.isEnabled, false)
        XCTAssertEqual(decoded.config(for: .session)?.iconStyle, .percentageOnly)
        XCTAssertEqual(decoded.metrics.filter { $0.metricType == .fable }.count, 1)
    }
}
