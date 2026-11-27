//
//  ProfileStore.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-01-07.
//

import Foundation

/// Manages storage and retrieval of profiles and profile-related data
class ProfileStore {
    static let shared = ProfileStore()

    private let defaults: UserDefaults
    private let keychainService = KeychainService.shared

    private enum Keys {
        static let profiles = "profiles_v3"
        static let activeProfileId = "activeProfileId"
        static let activeProfileIdByProvider = "activeProfileIdByProvider"
        static let profilesBackupPrefix = "profiles_v3_backup_"
        static let displayMode = "profileDisplayMode"
        static let multiProfileConfig = "multiProfileDisplayConfig"
    }

    /// One-time flag so the expected no-keychain-store situation on ad-hoc dev
    /// builds is logged once, not on every save cycle.
    private static var loggedNoKeychainStoreOnce = false

    /// Raw JSON of stored profile entries that failed to decode on the last
    /// load, keyed by their index in the stored array. Saves splice them back
    /// in so an entry this build can't read is never dropped from storage.
    private var undecodableEntries: [(index: Int, raw: Data)] = []

    /// `defaults` is injectable for tests; the app uses `.standard`.
    init(defaults: UserDefaults = .standard) {
        // Use standard UserDefaults (app container)
        self.defaults = defaults
        LoggingService.shared.log("ProfileStore: Using standard app container storage")
    }

    // MARK: - Profile Management

    func saveProfiles(_ profiles: [Profile]) {
        // Persist credential fields to the Keychain FIRST; the plist encoding below
        // excludes them (#267 / GHSA-mfxh-xpwm-23c7 — the plist is cleartext on disk).
        var allSecretsInKeychain = true
        for profile in profiles {
            allSecretsInKeychain = persistSecrets(of: profile) && allSecretsInKeychain
        }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted // For debugging
            if !allSecretsInKeychain {
                // Zero-data-loss fallback: if any Keychain write failed, keep the
                // credentials in the plist for this save so nothing is lost; the
                // migration retries on the next save.
                encoder.userInfo[Profile.includeSecretsKey] = true
                if keychainService.profileSecretStorageKnownUnavailable {
                    // Expected on ad-hoc dev builds — not an error, and saves run
                    // on every refresh, so say it once instead of every cycle.
                    if !Self.loggedNoKeychainStoreOnce {
                        Self.loggedNoKeychainStoreOnce = true
                        LoggingService.shared.log("ProfileStore: no reachable keychain store in this build — credentials remain in plist (expected for ad-hoc dev builds)")
                    }
                } else {
                    LoggingService.shared.logError("ProfileStore: Keychain write failed — keeping credentials in plist for this save (will retry)")
                }
            }
            var data = try encoder.encode(profiles)
            if !undecodableEntries.isEmpty {
                // Some stored entries could not be decoded by this build: keep
                // their raw JSON in place instead of silently dropping them.
                data = try Self.splice(undecodableEntries, into: data)
                LoggingService.shared.log("ProfileStore: kept \(undecodableEntries.count) undecodable profile entr(y/ies) intact on save")
            }
            defaults.set(data, forKey: Keys.profiles)

            // Verify save
            if let savedData = defaults.data(forKey: Keys.profiles) {
                LoggingService.shared.log("ProfileStore: Saved \(profiles.count) profiles (\(savedData.count) bytes)")
            } else {
                LoggingService.shared.logError("ProfileStore: Failed to verify save!")
            }
        } catch {
            LoggingService.shared.logStorageError("saveProfiles", error: error)
        }
    }

    /// Outcome of reading `profiles_v3`.
    struct LoadResult {
        var profiles: [Profile]
        /// Entries present in storage that this build could not decode.
        var failedCount: Int
        /// Whether `profiles_v3` held any data at all. `false` means a true
        /// first launch; `true` with no profiles means unreadable data that
        /// must not be overwritten by a fresh default profile.
        var hadStoredData: Bool
        /// The stored data is not even a JSON array (nothing can be spliced back).
        var unreadable: Bool = false
    }

    func loadProfiles() -> [Profile] {
        loadProfilesResult().profiles
    }

    func loadProfilesResult() -> LoadResult {
        guard let data = defaults.data(forKey: Keys.profiles) else {
            LoggingService.shared.log("ProfileStore: No profiles found in storage")
            undecodableEntries = []
            return LoadResult(profiles: [], failedCount: 0, hadStoredData: false)
        }

        do {
            // Decode each entry on its own: one malformed profile must not
            // drop every other profile (previously any error returned []).
            let lossy = try Self.decodeLossy(data)
            undecodableEntries = lossy.failed
            if !lossy.failed.isEmpty {
                LoggingService.shared.logError("ProfileStore: \(lossy.failed.count) stored profile entr(y/ies) could not be decoded (indices \(lossy.failed.map { $0.index })); keeping them in storage untouched")
            }
            var profiles = lossy.profiles

            // Hydrate credential fields from the Keychain. A value still present in
            // the plist wins (it is either pre-migration, or was written by an older
            // app version more recently than our Keychain copy) and gets migrated on
            // the save below.
            var plistHadSecrets = false
            for i in profiles.indices {
                let id = profiles[i].id
                if profiles[i].claudeSessionKey != nil {
                    plistHadSecrets = true
                } else {
                    profiles[i].claudeSessionKey = keychainService.loadProfileSecret(profileId: id, field: .claudeSessionKey)
                }
                if profiles[i].apiSessionKey != nil {
                    plistHadSecrets = true
                } else {
                    profiles[i].apiSessionKey = keychainService.loadProfileSecret(profileId: id, field: .apiSessionKey)
                }
                if profiles[i].cliCredentialsJSON != nil {
                    plistHadSecrets = true
                } else {
                    profiles[i].cliCredentialsJSON = keychainService.loadProfileSecret(profileId: id, field: .cliCredentialsJSON)
                }
                if profiles[i].codexCredentialsJSON != nil {
                    plistHadSecrets = true
                } else {
                    profiles[i].codexCredentialsJSON = keychainService.loadProfileSecret(profileId: id, field: .codexCredentialsJSON)
                }
            }

            if plistHadSecrets {
                LoggingService.shared.log("ProfileStore: migrating plaintext credentials from plist to Keychain (#267)")
                saveProfiles(profiles)  // writes Keychain + scrubbed plist (or keeps plist on failure)
            }

            LoggingService.shared.log("ProfileStore: Loaded \(profiles.count) profiles from storage")
            return LoadResult(profiles: profiles, failedCount: lossy.failed.count, hadStoredData: true)
        } catch {
            // Not even a JSON array. Nothing can be spliced back, so saves
            // must not run over it: callers see hadStoredData with no profiles.
            LoggingService.shared.logStorageError("loadProfiles", error: error)
            LoggingService.shared.logError("ProfileStore: Stored profiles are unreadable; leaving them untouched")
            undecodableEntries = []
            return LoadResult(profiles: [], failedCount: 1, hadStoredData: true, unreadable: true)
        }
    }

    // MARK: - Lossy decoding helpers (static for tests)

    /// Splits the stored array into decodable profiles and the raw JSON of
    /// entries that failed. Throws only when the data is not a JSON array.
    static func decodeLossy(_ data: Data) throws -> (profiles: [Profile], failed: [(index: Int, raw: Data)]) {
        guard let array = try JSONSerialization.jsonObject(with: data) as? [Any] else {
            throw CocoaError(.coderReadCorrupt)
        }
        var profiles: [Profile] = []
        var failed: [(index: Int, raw: Data)] = []
        let decoder = JSONDecoder()
        for (index, element) in array.enumerated() {
            guard JSONSerialization.isValidJSONObject(element),
                  let raw = try? JSONSerialization.data(withJSONObject: element) else {
                // A scalar entry can't be a profile; keep it verbatim.
                if let raw = try? JSONSerialization.data(withJSONObject: [element]) {
                    failed.append((index, raw.dropFirst().dropLast()))
                }
                continue
            }
            do {
                profiles.append(try decoder.decode(Profile.self, from: raw))
            } catch {
                LoggingService.shared.logError("ProfileStore: profile entry \(index) failed to decode: \(type(of: error))")
                failed.append((index, raw))
            }
        }
        return (profiles, failed)
    }

    /// Re-inserts raw entries at their original indices (clamped) into an
    /// encoded `[Profile]` array.
    static func splice(_ entries: [(index: Int, raw: Data)], into encoded: Data) throws -> Data {
        guard var array = try JSONSerialization.jsonObject(with: encoded) as? [Any] else {
            return encoded
        }
        for entry in entries.sorted(by: { $0.index < $1.index }) {
            let wrapped = Data("[".utf8) + entry.raw + Data("]".utf8)
            guard let value = (try? JSONSerialization.jsonObject(with: wrapped, options: [.fragmentsAllowed]) as? [Any])?.first else { continue }
            array.insert(value, at: min(entry.index, array.count))
        }
        return try JSONSerialization.data(withJSONObject: array, options: [.prettyPrinted])
    }

    /// Moves stored profile data that is not even a JSON array out of the way
    /// (to `profiles_v3_unreadable_<timestamp>`) so the app can start with a
    /// fresh default profile without overwriting it. Nothing is deleted.
    func quarantineUnreadableProfiles() {
        guard let data = defaults.data(forKey: Keys.profiles) else { return }
        let key = "profiles_v3_unreadable_\(Int(Date().timeIntervalSince1970))"
        defaults.set(data, forKey: key)
        guard defaults.data(forKey: key) == data else {
            LoggingService.shared.logError("ProfileStore: could not set unreadable profiles aside; leaving them in place")
            return
        }
        defaults.removeObject(forKey: Keys.profiles)
        LoggingService.shared.logError("ProfileStore: unreadable profiles moved to \(key)")
    }

    // MARK: - Upgrade backup

    /// The four credential fields that must never be copied into a backup.
    static let secretFieldKeys = ["claudeSessionKey", "apiSessionKey", "cliCredentialsJSON", "codexCredentialsJSON"]

    /// Returns `data` (a JSON array of profile objects) with every secret
    /// field removed from every object, or nil if it is not such an array.
    static func strippedOfSecrets(_ data: Data) -> Data? {
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return nil }
        let stripped: [Any] = array.map { element in
            guard var object = element as? [String: Any] else { return element }
            for key in secretFieldKeys { object.removeValue(forKey: key) }
            return object
        }
        return try? JSONSerialization.data(withJSONObject: stripped, options: [.prettyPrinted])
    }

    /// Once per app version, before anything saves, copies `profiles_v3` with
    /// all secrets removed to `profiles_v3_backup_<version>`, keeping the newest
    /// `keep` backups. Data that is not a JSON array is not backed up (it may
    /// hold secrets that cannot be stripped).
    func backupRawProfilesIfNeeded(appVersion: String, keep: Int = 2) {
        let key = Keys.profilesBackupPrefix + appVersion
        guard defaults.object(forKey: key) == nil,
              let data = defaults.data(forKey: Keys.profiles) else { return }
        guard let stripped = Self.strippedOfSecrets(data) else {
            LoggingService.shared.logError("ProfileStore: profiles are not a JSON array; skipping upgrade backup")
            return
        }
        defaults.set(stripped, forKey: key)
        defaults.set(Date(), forKey: key + ".date")

        let backups = defaults.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(Keys.profilesBackupPrefix) && !$0.hasSuffix(".date") }
            .sorted { (defaults.object(forKey: $0 + ".date") as? Date ?? .distantPast)
                    > (defaults.object(forKey: $1 + ".date") as? Date ?? .distantPast) }
        for old in backups.dropFirst(keep) {
            defaults.removeObject(forKey: old)
            defaults.removeObject(forKey: old + ".date")
        }
        LoggingService.shared.log("ProfileStore: backed up profiles for \(appVersion) (secrets removed), \(min(backups.count, keep)) backup(s) kept")
    }

    /// Writes a profile's credential fields to the Keychain (nil deletes the item so a
    /// signed-out credential can't be resurrected). Returns false if any write failed.
    /// Every non-nil write is READ BACK and byte-compared before we trust it — the
    /// plist copy is only ever scrubbed for values proven to be retrievable.
    private func persistSecrets(of profile: Profile) -> Bool {
        var ok = true
        ok = persistSecret(profile.claudeSessionKey, profile.id, .claudeSessionKey) && ok
        ok = persistSecret(profile.apiSessionKey, profile.id, .apiSessionKey) && ok
        ok = persistSecret(profile.cliCredentialsJSON, profile.id, .cliCredentialsJSON) && ok
        ok = persistSecret(profile.codexCredentialsJSON, profile.id, .codexCredentialsJSON) && ok
        return ok
    }

    private func persistSecret(_ value: String?, _ profileId: UUID, _ field: KeychainService.ProfileSecretField) -> Bool {
        guard keychainService.saveProfileSecret(value, profileId: profileId, field: field) else {
            return false
        }
        guard let value = value else { return true }  // deletions need no read-back
        return keychainService.verifyProfileSecret(value, profileId: profileId, field: field)
    }

    /// Removes a deleted profile's Keychain items.
    func deleteProfileSecrets(_ profileId: UUID) {
        keychainService.deleteAllProfileSecrets(profileId: profileId)
    }

    func saveActiveProfileId(_ id: UUID) {
        defaults.set(id.uuidString, forKey: Keys.activeProfileId)
    }

    func loadActiveProfileId() -> UUID? {
        guard let uuidString = defaults.string(forKey: Keys.activeProfileId) else {
            return nil
        }
        return UUID(uuidString: uuidString)
    }

    // MARK: - Per-provider active profile

    /// Active profile per provider. Unknown providers and malformed UUIDs are
    /// skipped, so data from a newer build (or garbage) never breaks loading.
    func loadActiveProfileIds() -> [Provider: UUID] {
        guard let data = defaults.data(forKey: Keys.activeProfileIdByProvider) else { return [:] }
        return Self.decodeActiveProfileIds(data)
    }

    static func decodeActiveProfileIds(_ data: Data) -> [Provider: UUID] {
        guard let raw = try? JSONDecoder().decode([String: String].self, from: data) else {
            LoggingService.shared.logWarning("ProfileStore: activeProfileIdByProvider is malformed; ignoring")
            return [:]
        }
        var result: [Provider: UUID] = [:]
        for (key, value) in raw {
            guard let provider = Provider(rawValue: key), let id = UUID(uuidString: value) else { continue }
            result[provider] = id
        }
        return result
    }

    func saveActiveProfileIds(_ ids: [Provider: UUID]) {
        // Preserve entries for providers this build doesn't know (newer build).
        var raw = (defaults.data(forKey: Keys.activeProfileIdByProvider))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        for provider in Provider.allCases { raw.removeValue(forKey: provider.rawValue) }
        for (provider, id) in ids { raw[provider.rawValue] = id.uuidString }
        if let data = try? JSONEncoder().encode(raw) {
            defaults.set(data, forKey: Keys.activeProfileIdByProvider)
        }
    }

    func saveDisplayMode(_ mode: ProfileDisplayMode) {
        defaults.set(mode.rawValue, forKey: Keys.displayMode)
    }

    func loadDisplayMode() -> ProfileDisplayMode {
        guard let rawValue = defaults.string(forKey: Keys.displayMode),
              let mode = ProfileDisplayMode(rawValue: rawValue) else {
            return .single
        }
        return mode
    }

    // MARK: - Multi-Profile Display Config

    func saveMultiProfileConfig(_ config: MultiProfileDisplayConfig) {
        do {
            let data = try JSONEncoder().encode(config)
            defaults.set(data, forKey: Keys.multiProfileConfig)
        } catch {
            LoggingService.shared.logStorageError("saveMultiProfileConfig", error: error)
        }
    }

    func loadMultiProfileConfig() -> MultiProfileDisplayConfig {
        guard let data = defaults.data(forKey: Keys.multiProfileConfig) else {
            return .default
        }
        do {
            return try JSONDecoder().decode(MultiProfileDisplayConfig.self, from: data)
        } catch {
            LoggingService.shared.logStorageError("loadMultiProfileConfig", error: error)
            return .default
        }
    }

    // MARK: - Credential Helpers

    func saveProfileCredentials(_ profileId: UUID, credentials: ProfileCredentials) throws {
        var profiles = loadProfiles()
        guard let index = profiles.firstIndex(where: { $0.id == profileId }) else {
            throw NSError(domain: "ProfileStore", code: 404, userInfo: [NSLocalizedDescriptionKey: "Profile not found"])
        }

        // Update credentials directly in profile
        profiles[index].claudeSessionKey = credentials.claudeSessionKey
        profiles[index].organizationId = credentials.organizationId
        profiles[index].apiSessionKey = credentials.apiSessionKey
        profiles[index].apiOrganizationId = credentials.apiOrganizationId
        profiles[index].cliCredentialsJSON = credentials.cliCredentialsJSON

        saveProfiles(profiles)
    }

    func loadProfileCredentials(_ profileId: UUID) throws -> ProfileCredentials {
        let profiles = loadProfiles()
        guard let profile = profiles.first(where: { $0.id == profileId }) else {
            throw NSError(domain: "ProfileStore", code: 404, userInfo: [NSLocalizedDescriptionKey: "Profile not found"])
        }

        return ProfileCredentials(
            claudeSessionKey: profile.claudeSessionKey,
            organizationId: profile.organizationId,
            apiSessionKey: profile.apiSessionKey,
            apiOrganizationId: profile.apiOrganizationId,
            cliCredentialsJSON: profile.cliCredentialsJSON
        )
    }
}
