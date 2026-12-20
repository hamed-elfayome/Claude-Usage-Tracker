import XCTest
@testable import Claude_Usage

private final class StatusBarUITestTarget: NSObject {
    @objc func performAction() {}
}

@MainActor
final class StatusBarUIManagerTests: XCTestCase {
    /// Deallocating a main-actor StatusBarUIManager in the test host aborts in the
    /// Swift runtime's isolated-deinit back-deploy shim; keep them for the run.
    private static var retained: [StatusBarUIManager] = []

    func testOnlyLimitingUsesStableDefaultLogoWithoutRenderableAssessment() throws {
        let target = StatusBarUITestTarget()
        let config = configuration(metrics: [MetricIconConfig(metricType: .limiting, isEnabled: true)])
        let manager = makeManager(config: config, target: target)
        defer {
            manager.cleanup()
            withExtendedLifetime(target) {}
        }

        let fallbackButton = try XCTUnwrap(manager.button(for: .session))
        XCTAssertNil(manager.button(for: .limiting))

        for actualUsage in [nil, noCandidatesUsage(), resetPendingUsage()] {
            manager.reconcileVisibleStatusItems(config: config, actualUsage: actualUsage)
            XCTAssertTrue(manager.button(for: .session) === fallbackButton)
            XCTAssertNil(manager.button(for: .limiting))
        }
    }

    func testOnlyLimitingTransitionsBetweenLogoAndStableMetricItem() throws {
        let target = StatusBarUITestTarget()
        let config = configuration(metrics: [MetricIconConfig(metricType: .limiting, isEnabled: true)])
        let manager = makeManager(config: config, target: target)
        defer {
            manager.cleanup()
            withExtendedLifetime(target) {}
        }

        XCTAssertNotNil(manager.button(for: .session))
        manager.reconcileVisibleStatusItems(config: config, actualUsage: exhaustedSessionUsage())

        let limitingButton = try XCTUnwrap(manager.button(for: .limiting))
        XCTAssertNil(manager.button(for: .session))

        manager.reconcileVisibleStatusItems(config: config, actualUsage: exhaustedWeeklyUsage())
        manager.updateConfiguration(
            target: target,
            action: #selector(StatusBarUITestTarget.performAction),
            config: config
        )
        manager.reconcileVisibleStatusItems(config: config, actualUsage: exhaustedSessionUsage())
        XCTAssertTrue(manager.button(for: .limiting) === limitingButton)
        XCTAssertNil(manager.button(for: .session))

        manager.reconcileVisibleStatusItems(config: config, actualUsage: resetPendingUsage())
        XCTAssertNil(manager.button(for: .limiting))
        XCTAssertNotNil(manager.button(for: .session))

        manager.reconcileVisibleStatusItems(config: config, actualUsage: exhaustedWeeklyUsage())
        let restoredLimitingButton = try XCTUnwrap(manager.button(for: .limiting))
        XCTAssertNil(manager.button(for: .session))

        manager.reconcileVisibleStatusItems(config: config, actualUsage: exhaustedSessionUsage())
        XCTAssertTrue(manager.button(for: .limiting) === restoredLimitingButton)
        XCTAssertNil(manager.button(for: .session))
    }

    func testLimitingPlusWeekNeverUsesPlaceholderOrRecreatesWeekItem() throws {
        let target = StatusBarUITestTarget()
        let config = configuration(metrics: [
            MetricIconConfig(metricType: .week, isEnabled: true),
            MetricIconConfig(metricType: .limiting, isEnabled: true)
        ])
        let manager = makeManager(config: config, target: target)
        defer {
            manager.cleanup()
            withExtendedLifetime(target) {}
        }

        let weekButton = try XCTUnwrap(manager.button(for: .week))
        manager.reconcileVisibleStatusItems(config: config, actualUsage: nil)
        XCTAssertTrue(manager.button(for: .week) === weekButton)
        XCTAssertNil(manager.button(for: .session))
        XCTAssertNil(manager.button(for: .limiting))

        manager.reconcileVisibleStatusItems(config: config, actualUsage: exhaustedWeeklyUsage())
        XCTAssertTrue(manager.button(for: .week) === weekButton)
        XCTAssertNotNil(manager.button(for: .limiting))
        XCTAssertNil(manager.button(for: .session))

        let weekOnlyConfig = configuration(metrics: [MetricIconConfig(metricType: .week, isEnabled: true)])
        manager.reconcileVisibleStatusItems(config: weekOnlyConfig, actualUsage: exhaustedWeeklyUsage())
        XCTAssertTrue(manager.button(for: .week) === weekButton)
        XCTAssertNil(manager.button(for: .limiting))
        XCTAssertNil(manager.button(for: .session))
    }

    private func makeManager(config: MenuBarIconConfiguration, target: StatusBarUITestTarget) -> StatusBarUIManager {
        let manager = StatusBarUIManager()
        Self.retained.append(manager)
        manager.setup(
            target: target,
            action: #selector(StatusBarUITestTarget.performAction),
            config: config
        )
        return manager
    }

    private func configuration(metrics: [MetricIconConfig]) -> MenuBarIconConfiguration {
        MenuBarIconConfiguration(metrics: metrics)
    }

    private func noCandidatesUsage() -> ClaudeUsage {
        var usage = ClaudeUsage.empty
        usage.hasSessionLimit = false
        usage.hasWeeklyLimit = false
        return usage
    }

    private func resetPendingUsage() -> ClaudeUsage {
        var usage = exhaustedSessionUsage()
        usage.sessionResetTime = Date().addingTimeInterval(-60)
        return usage
    }

    private func exhaustedSessionUsage() -> ClaudeUsage {
        var usage = ClaudeUsage.empty
        usage.hasSessionLimit = true
        usage.hasWeeklyLimit = false
        usage.sessionPercentage = 100
        usage.sessionResetTime = Date().addingTimeInterval(3600)
        return usage
    }

    private func exhaustedWeeklyUsage() -> ClaudeUsage {
        var usage = ClaudeUsage.empty
        usage.hasSessionLimit = false
        usage.hasWeeklyLimit = true
        usage.weeklyPercentage = 100
        usage.weeklyResetTime = Date().addingTimeInterval(86400)
        return usage
    }
}
