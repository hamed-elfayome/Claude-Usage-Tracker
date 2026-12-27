//
//  ProfileStore+Codec.swift
//  Claude Usage
//
//  Pure JSON helpers behind ProfileStore's tolerant loading: lossy decoding
//  of the stored profile array, splicing undecodable entries back on save,
//  stripping secrets for the upgrade backup and decoding the per-provider
//  active profile ids. Static so tests can call them without UserDefaults.
//

import Foundation

extension ProfileStore {
    // MARK: - Lossy decoding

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

    // MARK: - Upgrade backup

    /// The credential fields that must never be copied into a backup.
    static let secretFieldKeys = ["claudeSessionKey", "apiSessionKey", "cliCredentialsJSON", "codexCredentialsJSON", "qwencloudCredentialsJSON"]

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

    // MARK: - Per-provider active profile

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
}
