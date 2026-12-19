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

    // MARK: - Working Time Schedule

    func testWorkingTimeScheduleIsOffAndUsesDefaultHoursByDefault() {
        let expected = WorkingTimeSchedule()
        XCTAssertEqual(MenuBarIconConfiguration.default.workingTimeSchedule, expected)
        XCTAssertEqual(MultiProfileDisplayConfig.default.workingTimeSchedule, expected)
        XCTAssertNil(MenuBarIconConfiguration.default.workingTimeSchedule.active)
        XCTAssertNil(MultiProfileDisplayConfig.default.workingTimeSchedule.active)
    }

    func testWorkingTimeScheduleSurvivesEncodeDecode() throws {
        let schedule = WorkingTimeSchedule(
            isEnabled: true,
            workingDays: [2, 4, 6],
            startMinute: 540,
            endMinute: 1020
        )
        var config = MenuBarIconConfiguration.default
        config.workingTimeSchedule = schedule
        var multiProfileConfig = MultiProfileDisplayConfig.default
        multiProfileConfig.workingTimeSchedule = schedule

        XCTAssertEqual(try JSONDecoder().decode(
            MenuBarIconConfiguration.self,
            from: JSONEncoder().encode(config)
        ), config)
        XCTAssertEqual(try JSONDecoder().decode(
            MultiProfileDisplayConfig.self,
            from: JSONEncoder().encode(multiProfileConfig)
        ), multiProfileConfig)
    }

    func testDecodesSettingsSavedBeforeWorkingTimeScheduleExisted() throws {
        var original = MenuBarIconConfiguration.default
        original.excludeWeekendsFromWeeklyPace = true
        original.colorMode = .singleColor
        let legacyConfig = try removingKey(
            "workingTimeSchedule",
            from: JSONEncoder().encode(original)
        )
        let decodedConfig = try JSONDecoder().decode(MenuBarIconConfiguration.self, from: legacyConfig)
        XCTAssertEqual(decodedConfig.workingTimeSchedule, WorkingTimeSchedule())
        XCTAssertTrue(decodedConfig.excludeWeekendsFromWeeklyPace)
        XCTAssertEqual(decodedConfig.colorMode, .singleColor)
        XCTAssertEqual(decodedConfig.metrics, original.metrics)

        var originalMultiProfile = MultiProfileDisplayConfig.default
        originalMultiProfile.excludeWeekendsFromWeeklyPace = true
        originalMultiProfile.showActiveProfileIndicator = true
        let legacyMultiProfile = try removingKey(
            "workingTimeSchedule",
            from: JSONEncoder().encode(originalMultiProfile)
        )
        let decodedMultiProfile = try JSONDecoder().decode(
            MultiProfileDisplayConfig.self,
            from: legacyMultiProfile
        )
        XCTAssertEqual(decodedMultiProfile.workingTimeSchedule, WorkingTimeSchedule())
        XCTAssertTrue(decodedMultiProfile.excludeWeekendsFromWeeklyPace)
        XCTAssertTrue(decodedMultiProfile.showActiveProfileIndicator)
    }

    func testDecodesLegacySettingsWithoutScheduleOrLimitingMetric() throws {
        var original = MenuBarIconConfiguration.default
        original.excludeWeekendsFromWeeklyPace = true
        if let sessionIndex = original.metrics.firstIndex(where: { $0.metricType == .session }) {
            original.metrics[sessionIndex].iconStyle = .percentageOnly
        }
        if let weekIndex = original.metrics.firstIndex(where: { $0.metricType == .week }) {
            original.metrics[weekIndex].isEnabled = true
            original.metrics[weekIndex].weekDisplayMode = .tokens
        }

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        XCTAssertNotNil(object.removeValue(forKey: "workingTimeSchedule"))
        var legacyMetrics = try XCTUnwrap(object["metrics"] as? [[String: Any]])
        legacyMetrics.removeAll { $0["metricType"] as? String == MenuBarMetricType.limiting.rawValue }
        object["metrics"] = legacyMetrics
        let legacyConfig = try JSONSerialization.data(withJSONObject: object)

        let legacyObject = try XCTUnwrap(JSONSerialization.jsonObject(with: legacyConfig) as? [String: Any])
        XCTAssertNil(legacyObject["workingTimeSchedule"])
        XCTAssertFalse(try XCTUnwrap(legacyObject["metrics"] as? [[String: Any]]).contains {
            $0["metricType"] as? String == MenuBarMetricType.limiting.rawValue
        })

        let decoded = try JSONDecoder().decode(MenuBarIconConfiguration.self, from: legacyConfig)
        let expectedExistingMetrics = original.metrics.filter { $0.metricType != .limiting }
        XCTAssertEqual(decoded.metrics, expectedExistingMetrics + [.limitingDefault])
        XCTAssertEqual(decoded.metrics.filter { $0.metricType == .limiting }.count, 1)
        XCTAssertEqual(decoded.config(for: .limiting), .limitingDefault)
        XCTAssertFalse(try XCTUnwrap(decoded.config(for: .limiting)).isEnabled)
        XCTAssertEqual(decoded.config(for: .session)?.iconStyle, .percentageOnly)
        XCTAssertEqual(decoded.config(for: .week)?.weekDisplayMode, .tokens)
        XCTAssertTrue(decoded.excludeWeekendsFromWeeklyPace)
        XCTAssertEqual(decoded.workingTimeSchedule, WorkingTimeSchedule())
        XCTAssertFalse(decoded.workingTimeSchedule.isEnabled)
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
