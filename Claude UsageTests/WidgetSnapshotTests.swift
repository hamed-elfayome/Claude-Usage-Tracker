import XCTest
@testable import Claude_Usage

final class WidgetSnapshotTests: XCTestCase {

    private func makeEntry(
        name: String = "Test",
        isActive: Bool = true,
        isDisplayed: Bool = true,
        sessionPercentage: Double = 42,
        weeklyPercentage: Double = 61
    ) -> WidgetSnapshot.ProfileEntry {
        WidgetSnapshot.ProfileEntry(
            id: UUID(),
            name: name,
            isActive: isActive,
            isDisplayed: isDisplayed,
            sessionPercentage: sessionPercentage,
            sessionResetTime: Date().addingTimeInterval(3600),
            weeklyPercentage: weeklyPercentage,
            weeklyResetTime: Date().addingTimeInterval(86400),
            lastUpdated: Date()
        )
    }

    // MARK: - Codable round trip

    func testSnapshotRoundTrip() throws {
        let snapshot = WidgetSnapshot(generatedAt: Date(), profiles: [makeEntry()])

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(WidgetSnapshot.self, from: data)

        XCTAssertEqual(decoded.schemaVersion, WidgetSnapshot.currentSchemaVersion)
        XCTAssertEqual(decoded.profiles.count, 1)
        XCTAssertEqual(decoded.profiles[0].name, "Test")
        XCTAssertEqual(decoded.profiles[0].sessionPercentage, 42, accuracy: 0.01)
        // ISO8601 has second precision; anything closer is fine
        XCTAssertEqual(
            decoded.profiles[0].sessionResetTime.timeIntervalSince1970,
            snapshot.profiles[0].sessionResetTime.timeIntervalSince1970,
            accuracy: 1.0
        )
    }

    // MARK: - Snapshot location

    func testSnapshotURLIsOutsideAnyContainer() {
        // The widget reads via a home-relative-path exception entitlement, so
        // the path must resolve against the real user home, never a sandbox
        // container translocation.
        let path = WidgetSnapshot.snapshotURL.path
        XCTAssertFalse(path.contains("/Containers/"))
        XCTAssertTrue(path.hasSuffix("Library/Application Support/Claude Usage/widget/snapshot.json"))
    }

    // MARK: - Schema version

    func testLoadRejectsUnknownSchemaVersion() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetSnapshotTests-\(UUID().uuidString)")
            .appendingPathComponent("snapshot.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        var snapshot = WidgetSnapshot(generatedAt: Date(), profiles: [makeEntry()])
        snapshot.schemaVersion = WidgetSnapshot.currentSchemaVersion + 1
        try snapshot.write(to: url)

        XCTAssertNil(WidgetSnapshot.load(from: url))
    }

    // MARK: - Write and load

    func testWriteAndLoad() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetSnapshotTests-\(UUID().uuidString)")
            .appendingPathComponent("snapshot.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let snapshot = WidgetSnapshot(generatedAt: Date(), profiles: [makeEntry(name: "RoundTrip")])
        try snapshot.write(to: url)

        let loaded = WidgetSnapshot.load(from: url)
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.profiles.first?.name, "RoundTrip")
    }

    // MARK: - Provider fields (additive, schema stays v2)

    private func decode(_ json: String) throws -> WidgetSnapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(WidgetSnapshot.self, from: Data(json.utf8))
    }

    private func snapshotJSON(extra: String) -> String {
        """
        {"schemaVersion":2,"generatedAt":"2026-11-27T10:00:00Z","profiles":[{"id":"11111111-2222-3333-4444-555555555555","name":"A","isActive":true,"isDisplayed":true,"sessionPercentage":1,"sessionResetTime":"2026-11-27T12:00:00Z","hasSessionLimit":true,"weeklyPercentage":2,"weeklyResetTime":"2026-11-30T12:00:00Z","lastUpdated":"2026-11-27T10:00:00Z"\(extra)}]}
        """
    }

    func testSnapshotWithoutProviderFieldsDecodes() throws {
        let snapshot = try decode(snapshotJSON(extra: ""))
        XCTAssertNil(snapshot.profiles[0].provider)
        XCTAssertNil(snapshot.profiles[0].isActiveForProvider)
    }

    func testMalformedProviderFieldsAreDropped() throws {
        let snapshot = try decode(snapshotJSON(extra: #","provider":5,"isActiveForProvider":"yes","providerName":"Codex""#))
        XCTAssertNil(snapshot.profiles[0].provider)
        XCTAssertNil(snapshot.profiles[0].isActiveForProvider)
        XCTAssertEqual(snapshot.profiles[0].providerName, "Codex")
    }

    // MARK: - Long window fields (additive, schema stays v2)

    func testSnapshotWithoutLongWindowFieldsMeansAWeekWithAKnownReset() throws {
        let entry = try decode(snapshotJSON(extra: "")).profiles[0]
        XCTAssertNil(entry.weeklyWindowLength)
        XCTAssertFalse(entry.hasMonthlyWindow)
        XCTAssertEqual(entry.weeklyWindowDuration, 7 * 86400)
        XCTAssertEqual(entry.knownWeeklyResetTime, entry.weeklyResetTime)
    }

    func testMonthlyWindowFieldsDecodeAndMalformedOnesAreDropped() throws {
        let month = try decode(snapshotJSON(extra: #","weeklyWindowLength":2678400,"longWindow":"monthly","weeklyResetKnown":false"#)).profiles[0]
        XCTAssertTrue(month.hasMonthlyWindow)
        XCTAssertEqual(month.weeklyWindowDuration, 31 * 86400)
        XCTAssertNil(month.knownWeeklyResetTime, "an unreported reset is not shown")

        let malformed = try decode(snapshotJSON(extra: #","weeklyWindowLength":"long","longWindow":3,"weeklyResetKnown":"no""#)).profiles[0]
        XCTAssertNil(malformed.weeklyWindowLength)
        XCTAssertNil(malformed.longWindow)
        XCTAssertNil(malformed.weeklyResetKnown)
        XCTAssertEqual(malformed.weeklyWindowDuration, 7 * 86400)

        var monthWithoutLength = makeEntry()
        monthWithoutLength.longWindow = WidgetSnapshot.ProfileEntry.monthlyLongWindow
        XCTAssertEqual(monthWithoutLength.weeklyWindowDuration, 30 * 86400)
    }

    func testProviderFieldsRoundTripAndOldDecoderShapeStillReads() throws {
        var entry = makeEntry()
        entry.provider = "codex"
        entry.isActiveForProvider = true
        entry.weeklyWindowLength = 31 * 86400
        entry.longWindow = "monthly"
        entry.weeklyResetKnown = false
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(WidgetSnapshot(generatedAt: Date(), profiles: [entry]))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(WidgetSnapshot.self, from: data).profiles[0]
        XCTAssertEqual(decoded.provider, "codex")
        XCTAssertEqual(decoded.weeklyWindowLength, 31 * 86400)
        XCTAssertEqual(decoded.longWindow, "monthly")
        XCTAssertEqual(decoded.weeklyResetKnown, false)

        // A v3.4 widget decodes with the synthesized v2 shape and ignores new keys.
        struct OldEntry: Decodable { let id: UUID; let name: String; let isActive: Bool; let isDisplayed: Bool
            let sessionPercentage: Double; let sessionResetTime: Date; let hasSessionLimit: Bool
            let weeklyPercentage: Double; let weeklyResetTime: Date; let lastUpdated: Date }
        struct OldSnapshot: Decodable { let schemaVersion: Int; let generatedAt: Date; let profiles: [OldEntry] }
        let old = try decoder.decode(OldSnapshot.self, from: data)
        XCTAssertEqual(old.schemaVersion, 2)
        XCTAssertEqual(old.profiles.count, 1)
    }

    func testFocusResolution() {
        var claude = makeEntry(name: "Claude", isActive: true)
        claude.provider = "anthropic"; claude.isActiveForProvider = true
        var codexOld = makeEntry(name: "Codex old", isActive: false)
        codexOld.provider = "codex"; codexOld.isActiveForProvider = false
        var codexActive = makeEntry(name: "Codex active", isActive: false)
        codexActive.provider = "codex"; codexActive.isActiveForProvider = true
        let all = [claude, codexOld, codexActive]

        XCTAssertEqual(WidgetSnapshot.focusProfile(in: all, profileID: codexOld.id, providerID: "anthropic")?.name, "Codex old", "a picked profile wins")
        XCTAssertEqual(WidgetSnapshot.focusProfile(in: all, profileID: nil, providerID: "codex")?.name, "Codex active")
        XCTAssertEqual(WidgetSnapshot.focusProfile(in: all, profileID: nil, providerID: nil)?.name, "Claude", "no pick: the app's active profile")
        XCTAssertEqual(WidgetSnapshot.focusProfile(in: all, profileID: UUID(), providerID: "future")?.name, "Claude", "stale picks fall back")

        // The picked provider's active profile has no entry: stay on that provider
        XCTAssertEqual(WidgetSnapshot.focusProfile(in: [claude, codexOld], profileID: nil, providerID: "codex")?.name, "Codex old")
    }
}
