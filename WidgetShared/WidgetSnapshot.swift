import Darwin
import Foundation

/// Lightweight usage snapshot shared with the WidgetKit extension.
///
/// The main app writes this file after every successful usage refresh and the
/// widget extension reads it from its sandbox (granted read-only access to the
/// snapshot directory). No App Groups are used — see the contribution
/// guidelines: App Group entitlements trigger Keychain prompts for Developer
/// ID distribution, so data is shared through a plain JSON file instead,
/// following the same pattern as the statusline usage cache.
struct WidgetSnapshot: Codable {
    struct ProfileEntry: Codable, Identifiable {
        let id: UUID
        let name: String
        let isActive: Bool
        /// Whether the profile is selected for menu bar display. The active
        /// profile is always included in the snapshot even when deselected
        /// (the small widget needs it); the overview widget shows only
        /// displayed profiles.
        let isDisplayed: Bool
        let sessionPercentage: Double
        let sessionResetTime: Date
        /// False on plans without a 5-hour window (Claude Ultra, Codex Pro). The
        /// session fields then hold placeholders, and the widget shows weekly
        /// usage in their place.
        var hasSessionLimit: Bool = true
        let weeklyPercentage: Double
        let weeklyResetTime: Date
        /// When this profile's usage was last fetched. Can lag behind
        /// `generatedAt`: the single-profile refresh path only updates the
        /// active profile, so per-profile staleness must use this value.
        let lastUpdated: Date
        /// Provider raw value (`Provider.rawValue`). Optional and additive, so
        /// the schema stays at v2: older widgets ignore it, and entries
        /// written by older apps decode with nil (treated as the primary provider).
        var provider: String? = nil
        /// Provider display name, for grouping labels in the widget.
        var providerName: String? = nil
        /// Whether this is its provider's active profile. `isActive` stays the
        /// primary provider's active profile (what older widgets follow).
        var isActiveForProvider: Bool? = nil
        /// Length of the long ("weekly") window in seconds when it isn't 7 days
        /// (QwenCloud's subscription month). Additive like the provider fields:
        /// nil (older apps) means 7 days.
        var weeklyWindowLength: TimeInterval? = nil
        /// What the long window is (`LongWindow.rawValue`: "weekly", "monthly"),
        /// for the meter's label and segments. nil means weekly.
        var longWindow: String? = nil
        /// False when the provider didn't report the long window's reset, so
        /// `weeklyResetTime` is only a placeholder. nil (older apps) means known.
        var weeklyResetKnown: Bool? = nil
    }

    /// Bump when the on-disk format changes so an old widget build can
    /// detect a snapshot written by a newer app (and vice versa).
    /// `load` rejects snapshots whose version doesn't match.
    /// 2: added `hasSessionLimit`.
    static let currentSchemaVersion = 2

    var schemaVersion: Int = WidgetSnapshot.currentSchemaVersion
    let generatedAt: Date
    let profiles: [ProfileEntry]

    // MARK: - Location

    /// Directory holding the snapshot:
    /// `~/Library/Application Support/Claude Usage/widget/`
    ///
    /// Resolved against the *real* user home (via `getpwuid`) rather than
    /// `NSHomeDirectory()`, because inside the sandboxed widget extension the
    /// latter points at the container, not the path covered by the read-only
    /// exception entitlement.
    static var snapshotDirectory: URL {
        let home: String
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            home = String(cString: dir)
        } else {
            home = NSHomeDirectory()
        }
        return URL(fileURLWithPath: home)
            .appendingPathComponent("Library/Application Support/Claude Usage/widget", isDirectory: true)
    }

    static var snapshotURL: URL {
        snapshotDirectory.appendingPathComponent("snapshot.json")
    }

    // MARK: - Coding

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    func write(to url: URL = Self.snapshotURL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try Self.encoder.encode(self)
        try data.write(to: url, options: .atomic)
    }

    static func load(from url: URL = snapshotURL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? decoder.decode(WidgetSnapshot.self, from: data),
              snapshot.schemaVersion == currentSchemaVersion else { return nil }
        return snapshot
    }
}

// MARK: - Tolerant decoding of the additive provider fields

extension WidgetSnapshot.ProfileEntry {
    private enum CodingKeys: String, CodingKey {
        case id, name, isActive, isDisplayed, sessionPercentage, sessionResetTime
        case hasSessionLimit, weeklyPercentage, weeklyResetTime, lastUpdated
        case provider, providerName, isActiveForProvider
        case weeklyWindowLength, longWindow, weeklyResetKnown
    }

    /// The v2 fields decode as before. The provider fields are optional and a
    /// malformed value is dropped instead of failing the whole snapshot.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        isActive = try c.decode(Bool.self, forKey: .isActive)
        isDisplayed = try c.decode(Bool.self, forKey: .isDisplayed)
        sessionPercentage = try c.decode(Double.self, forKey: .sessionPercentage)
        sessionResetTime = try c.decode(Date.self, forKey: .sessionResetTime)
        hasSessionLimit = try c.decodeIfPresent(Bool.self, forKey: .hasSessionLimit) ?? true
        weeklyPercentage = try c.decode(Double.self, forKey: .weeklyPercentage)
        weeklyResetTime = try c.decode(Date.self, forKey: .weeklyResetTime)
        lastUpdated = try c.decode(Date.self, forKey: .lastUpdated)
        provider = (try? c.decodeIfPresent(String.self, forKey: .provider)) ?? nil
        providerName = (try? c.decodeIfPresent(String.self, forKey: .providerName)) ?? nil
        isActiveForProvider = (try? c.decodeIfPresent(Bool.self, forKey: .isActiveForProvider)) ?? nil
        weeklyWindowLength = (try? c.decodeIfPresent(TimeInterval.self, forKey: .weeklyWindowLength)) ?? nil
        longWindow = (try? c.decodeIfPresent(String.self, forKey: .longWindow)) ?? nil
        weeklyResetKnown = (try? c.decodeIfPresent(Bool.self, forKey: .weeklyResetKnown)) ?? nil
    }
}

// MARK: - Long window (shared so it can be unit tested)

extension WidgetSnapshot.ProfileEntry {
    /// `longWindow` value of a subscription-month window.
    static let monthlyLongWindow = "monthly"

    /// Whether the long window is a month rather than a week.
    var hasMonthlyWindow: Bool { longWindow == Self.monthlyLongWindow }

    /// The long window's length: the reported one, else 30 days for a month,
    /// else 7 days.
    var weeklyWindowDuration: TimeInterval {
        if let weeklyWindowLength, weeklyWindowLength > 0 { return weeklyWindowLength }
        return hasMonthlyWindow ? 30 * 86400 : 7 * 86400
    }

    /// The long window's reset, or nil when the provider didn't report one.
    var knownWeeklyResetTime: Date? { weeklyResetKnown == false ? nil : weeklyResetTime }
}

// MARK: - Focus resolution (shared so it can be unit tested)

extension WidgetSnapshot {
    /// The profile a single-profile widget shows: the picked profile, else the
    /// picked provider's active profile, else the active one (primary
    /// provider), else the first displayed one, else the first.
    static func focusProfile(in profiles: [WidgetSnapshot.ProfileEntry], profileID: UUID?, providerID: String?) -> WidgetSnapshot.ProfileEntry? {
        // A picked profile that has since been deleted falls back to the active one.
        if let profileID, let picked = profiles.first(where: { $0.id == profileID }) {
            return picked
        }
        if let providerID,
           let providerActive = profiles.first(where: { $0.provider == providerID && $0.isActiveForProvider == true })
            ?? profiles.first(where: { $0.provider == providerID }) {
            // The active one, else any profile of the picked provider: never
            // fall over to another provider while the picked one has entries.
            return providerActive
        }
        return profiles.first(where: \.isActive)
            ?? profiles.first(where: \.isDisplayed)
            ?? profiles.first
    }
}
