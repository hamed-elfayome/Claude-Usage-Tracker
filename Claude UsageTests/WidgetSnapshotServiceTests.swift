import XCTest
@testable import Claude_Usage

final class WidgetSnapshotServiceTests: XCTestCase {

    /// Fixed reference clock so heartbeat/throttle behavior is deterministic.
    private var currentDate = Date(timeIntervalSince1970: 1_700_000_000)
    private var writtenSnapshots: [WidgetSnapshot] = []

    /// Incremented from the deferred-reload utility queue while the test
    /// thread reads it, so all access goes through a lock.
    private let reloadCountLock = NSLock()
    private var _reloadCount = 0
    private var reloadCount: Int {
        reloadCountLock.lock()
        defer { reloadCountLock.unlock() }
        return _reloadCount
    }

    private func incrementReloadCount() {
        reloadCountLock.lock()
        defer { reloadCountLock.unlock() }
        _reloadCount += 1
    }

    private func makeService(
        heartbeatInterval: TimeInterval = 300,
        reloadInterval: TimeInterval = 60
    ) -> WidgetSnapshotService {
        WidgetSnapshotService(
            now: { self.currentDate },
            writeSnapshot: { self.writtenSnapshots.append($0) },
            requestReload: { self.incrementReloadCount() },
            heartbeatInterval: heartbeatInterval,
            reloadInterval: reloadInterval
        )
    }

    private func makeEntry(
        id: UUID = UUID(),
        name: String = "Test",
        sessionPercentage: Double = 42,
        weeklyPercentage: Double = 61
    ) -> WidgetSnapshot.ProfileEntry {
        WidgetSnapshot.ProfileEntry(
            id: id,
            name: name,
            isActive: true,
            isDisplayed: true,
            sessionPercentage: sessionPercentage,
            sessionResetTime: Date(timeIntervalSince1970: 1_700_010_000),
            weeklyPercentage: weeklyPercentage,
            weeklyResetTime: Date(timeIntervalSince1970: 1_700_080_000),
            lastUpdated: currentDate
        )
    }

    // MARK: - Change detection

    func testFirstPublishWritesAndReloads() {
        let service = makeService()
        service.publish(entries: [makeEntry()])

        XCTAssertEqual(writtenSnapshots.count, 1)
        XCTAssertEqual(reloadCount, 1)
    }

    func testSubPercentJitterDoesNotRewrite() {
        let service = makeService()
        let id = UUID()
        service.publish(entries: [makeEntry(id: id, sessionPercentage: 42.2)])
        currentDate += 30
        service.publish(entries: [makeEntry(id: id, sessionPercentage: 42.8)])

        XCTAssertEqual(writtenSnapshots.count, 1)
        XCTAssertEqual(reloadCount, 1)
    }

    func testWholePercentChangeRewrites() {
        let service = makeService()
        let id = UUID()
        service.publish(entries: [makeEntry(id: id, sessionPercentage: 42)])
        currentDate += 90
        service.publish(entries: [makeEntry(id: id, sessionPercentage: 43)])

        XCTAssertEqual(writtenSnapshots.count, 2)
        XCTAssertEqual(reloadCount, 2)
    }

    // MARK: - Heartbeat

    func testHeartbeatRewritesWithoutReload() {
        let service = makeService(heartbeatInterval: 300)
        service.publish(entries: [makeEntry()])
        let entry = writtenSnapshots[0].profiles[0]

        currentDate += 301
        service.publish(entries: [entry])

        XCTAssertEqual(writtenSnapshots.count, 2, "heartbeat must rewrite the snapshot")
        XCTAssertEqual(reloadCount, 1, "an unchanged heartbeat write must not spend a reload")
        XCTAssertEqual(writtenSnapshots[1].generatedAt, currentDate)
    }

    func testUnchangedBeforeHeartbeatDoesNotRewrite() {
        let service = makeService(heartbeatInterval: 300)
        service.publish(entries: [makeEntry()])
        let entry = writtenSnapshots[0].profiles[0]

        currentDate += 120
        service.publish(entries: [entry])

        XCTAssertEqual(writtenSnapshots.count, 1)
    }

    // MARK: - Reload throttling

    func testEmptyEntriesClearSnapshot() {
        let service = makeService(reloadInterval: 0)
        service.publish(entries: [makeEntry()])
        service.publish(entries: [])

        XCTAssertEqual(writtenSnapshots.count, 2)
        XCTAssertTrue(writtenSnapshots[1].profiles.isEmpty)
        XCTAssertEqual(reloadCount, 2)
    }

    func testThrottledReloadIsDeferredNotDropped() {
        // Real (non-mocked) delay: the deferred reload is scheduled with
        // DispatchQueue.asyncAfter, so use a short real interval.
        let service = makeService(reloadInterval: 0.2)
        let id = UUID()
        service.publish(entries: [makeEntry(id: id, sessionPercentage: 10)])
        XCTAssertEqual(reloadCount, 1)

        // Meaningful change inside the throttle window: snapshot written,
        // reload deferred instead of dropped.
        service.publish(entries: [makeEntry(id: id, sessionPercentage: 50)])
        XCTAssertEqual(writtenSnapshots.count, 2)
        XCTAssertEqual(reloadCount, 1)

        let deadline = Date().addingTimeInterval(2)
        while reloadCount < 2 && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(reloadCount, 2, "throttled reload must fire once the window reopens")
    }

    // MARK: - Profile name sanitization

    func testEmailShapedNameKeepsOnlyLocalPart() {
        XCTAssertEqual(WidgetSnapshotService.sanitizedProfileName("user@example.com"), "user")
    }

    func testPlainNameIsUnchanged() {
        XCTAssertEqual(WidgetSnapshotService.sanitizedProfileName("Work laptop"), "Work laptop")
    }

    func testAtWithoutDomainDotIsNotTreatedAsEmail() {
        XCTAssertEqual(WidgetSnapshotService.sanitizedProfileName("team@lab"), "team@lab")
    }

    func testLeadingAtIsNotTreatedAsEmail() {
        XCTAssertEqual(WidgetSnapshotService.sanitizedProfileName("@handle.dev"), "@handle.dev")
    }

    func testControlCharactersAreStrippedAndLengthCapped() {
        let raw = "bad\u{0000}name\n" + String(repeating: "x", count: 100)
        let sanitized = WidgetSnapshotService.sanitizedProfileName(raw)
        XCTAssertFalse(sanitized.contains("\u{0000}"))
        XCTAssertFalse(sanitized.contains("\n"))
        XCTAssertEqual(sanitized.count, 64)
        XCTAssertTrue(sanitized.hasPrefix("badname"))
    }

    // MARK: - Profile mapping and plans without a 5-hour window

    private func makeProfile(id: UUID = UUID(), hasSessionLimit: Bool, sessionReset: Date, weekly: Double = 17) -> Profile {
        var usage = ClaudeUsage.empty
        usage.hasSessionLimit = hasSessionLimit
        usage.sessionPercentage = 99
        usage.sessionResetTime = sessionReset
        usage.weeklyPercentage = weekly
        usage.weeklyResetTime = Date(timeIntervalSince1970: 1_700_080_000)
        return Profile(id: id, name: "Ultra", claudeUsage: usage)
    }

    func testProfileWithoutSessionLimitIsPublishedAsSuch() {
        let service = makeService()
        let profile = makeProfile(hasSessionLimit: false, sessionReset: currentDate.addingTimeInterval(5 * 3600))
        service.publish(profiles: [profile], activeProfileId: profile.id)

        let entry = writtenSnapshots.last?.profiles.first
        XCTAssertEqual(entry?.hasSessionLimit, false)
        XCTAssertEqual(entry?.weeklyPercentage, 17)
        XCTAssertEqual(entry?.isActive, true)
    }

    func testLongWindowLengthKindAndUnknownResetArePublished() {
        let service = makeService()
        var weekly = makeProfile(hasSessionLimit: true, sessionReset: currentDate.addingTimeInterval(3600))
        weekly.provider = .anthropic
        var monthly = makeProfile(hasSessionLimit: false, sessionReset: currentDate.addingTimeInterval(5 * 3600))
        monthly.provider = .qwencloud
        monthly.claudeUsage?.weeklyWindowLength = 31 * 86400
        monthly.claudeUsage?.weeklyResetKnown = false
        service.publish(profiles: [weekly, monthly], activeProfileId: weekly.id)

        let entries = writtenSnapshots.last?.profiles ?? []
        XCTAssertEqual(entries.map(\.longWindow), ["weekly", "monthly"])
        XCTAssertEqual(entries.map(\.weeklyWindowDuration), [TimeInterval(7 * 86400), TimeInterval(31 * 86400)])
        XCTAssertEqual(entries.map(\.weeklyResetKnown), [true, false])
        XCTAssertNil(entries.last?.knownWeeklyResetTime)
    }

    func testPlaceholderSessionResetTimeDoesNotRewriteEveryRefresh() {
        let service = makeService()
        let id = UUID()
        let profile = makeProfile(id: id, hasSessionLimit: false, sessionReset: currentDate.addingTimeInterval(5 * 3600))
        service.publish(profiles: [profile], activeProfileId: id)

        // The placeholder reset time moves with the clock on each 30 s refresh.
        for _ in 0..<5 {
            currentDate = currentDate.addingTimeInterval(30)
            let next = makeProfile(id: id, hasSessionLimit: false, sessionReset: currentDate.addingTimeInterval(5 * 3600))
            service.publish(profiles: [next], activeProfileId: id)
        }

        XCTAssertEqual(writtenSnapshots.count, 1)
        XCTAssertEqual(reloadCount, 1)
    }

    func testResetTimeDriftWithinToleranceIsNotAChange() {
        let service = makeService()
        let id = UUID()
        let profile = makeProfile(id: id, hasSessionLimit: true, sessionReset: currentDate.addingTimeInterval(3600))
        service.publish(profiles: [profile], activeProfileId: id)

        let drifted = makeProfile(id: id, hasSessionLimit: true, sessionReset: currentDate.addingTimeInterval(3600 + 45))
        service.publish(profiles: [drifted], activeProfileId: id)
        XCTAssertEqual(writtenSnapshots.count, 1)

        let reset = makeProfile(id: id, hasSessionLimit: true, sessionReset: currentDate.addingTimeInterval(6 * 3600))
        service.publish(profiles: [reset], activeProfileId: id)
        XCTAssertEqual(writtenSnapshots.count, 2, "a real reset still publishes")
    }

    func testProfilesNotOnDisplayArePublishedForThePickerButMarkedAsSuch() {
        let service = makeService()
        let active = makeProfile(hasSessionLimit: true, sessionReset: currentDate.addingTimeInterval(3600))
        var usage = ClaudeUsage.empty
        usage.weeklyPercentage = 5
        let hidden = Profile(name: "Hidden", claudeUsage: usage, isSelectedForDisplay: false)
        let neverFetched = Profile(name: "Empty")

        service.publish(profiles: [active, hidden, neverFetched], activeProfileId: active.id)

        let published = writtenSnapshots.last?.profiles ?? []
        XCTAssertEqual(published.map(\.name), ["Ultra", "Hidden"], "a profile with no reading has nothing to show")
        XCTAssertEqual(published.first(where: { $0.name == "Hidden" })?.isDisplayed, false)
    }

    func testProviderFieldsArePublished() {
        let service = makeService()
        var usage = ClaudeUsage.empty
        usage.weeklyPercentage = 10
        let claudeA = Profile(name: "Claude A", provider: .anthropic, claudeUsage: usage)
        let claudeB = Profile(name: "Claude B", provider: .anthropic, claudeUsage: usage)
        let codex = Profile(name: "Codex", provider: .codex, claudeUsage: usage)

        service.publish(profiles: [claudeA, claudeB, codex], activeProfileId: claudeA.id,
                        activeProfileIds: [.anthropic: claudeA.id, .codex: codex.id])

        let published = writtenSnapshots.last?.profiles ?? []
        XCTAssertEqual(published.map(\.provider), ["anthropic", "anthropic", "codex"])
        XCTAssertEqual(published.map(\.isActiveForProvider), [true, false, true])
        XCTAssertEqual(published.map(\.isActive), [true, false, false], "isActive stays the primary provider's active profile")
        XCTAssertEqual(published.last?.providerName, Provider.codex.descriptor.displayName)
    }

    func testShownProvidersMarkEveryProfileOfThatProviderAsDisplayed() {
        let service = makeService()
        var usage = ClaudeUsage.empty
        usage.weeklyPercentage = 10
        let claudeA = Profile(name: "Claude A", provider: .anthropic, claudeUsage: usage, isSelectedForDisplay: true)
        let claudeB = Profile(name: "Claude B", provider: .anthropic, claudeUsage: usage, isSelectedForDisplay: false)
        let codex = Profile(name: "Codex", provider: .codex, claudeUsage: usage, isSelectedForDisplay: true)

        service.publish(profiles: [claudeA, claudeB, codex], activeProfileId: claudeA.id,
                        activeProfileIds: [.anthropic: claudeA.id, .codex: codex.id],
                        shownProviders: [.anthropic])

        let published = writtenSnapshots.last?.profiles ?? []
        XCTAssertEqual(published.map(\.isDisplayed), [true, true, false],
                       "the overview lists every profile of a shown provider, none of a hidden one")
    }
}
