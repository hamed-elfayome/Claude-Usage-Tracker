//
//  MistralVibeAuthService.swift
//  Claude Usage
//
//  Discovers credentials used by the Mistral Vibe CLI (`MISTRAL_API_KEY`,
//  `$VIBE_HOME/.env`, `$VIBE_HOME/oidc_tokens.json`, and optional macOS
//  Keychain fallbacks) without ever modifying CLI files.
//

import Foundation
import Security

enum MistralVibeCredentialSource: Equatable {
    case manualAPIKey
    case environment
    case dotenvFile
    case oidcFile
    case keychainAPIKey
    case keychainOIDC
}

struct MistralVibeCredentials: Equatable {
    var token: String
    var isOIDC: Bool
    var organizationId: String?
    var workspaceId: String?
    var source: MistralVibeCredentialSource

    var authorizationHeaders: [String: String] {
        var headers = ["Authorization": "Bearer \(token)"]
        if isOIDC {
            if let organizationId, !organizationId.isEmpty {
                headers["x-external-organization-id"] = organizationId
            }
            if let workspaceId, !workspaceId.isEmpty {
                headers["x-external-workspace-id"] = workspaceId
            }
        }
        return headers
    }
}

final class MistralVibeAuthService {
    static let shared = MistralVibeAuthService()

    private static let apiKeyEnvName = "MISTRAL_API_KEY"
    private static let apiKeyKeychainServices = ["ai.mistral.vibe", "vibe"]
    private static let oidcKeychainService = "ai.mistral.vibe.oidc"
    private static let oidcEntryKeys = ["cli-oidc:v1:tokens", "cli-oidc:v1:tokens:fallback"]

    private init() {}

    // MARK: - Locations

    /// `$VIBE_HOME` when set and non-empty, otherwise `~/.vibe`.
    func vibeHomeURL(env: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let vibeHome = env["VIBE_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let vibeHome, !vibeHome.isEmpty {
            return URL(fileURLWithPath: (vibeHome as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".vibe")
    }

    func dotEnvURL(env: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        vibeHomeURL(env: env).appendingPathComponent(".env")
    }

    func oidcTokensURL(env: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        vibeHomeURL(env: env).appendingPathComponent("oidc_tokens.json")
    }

    func configURL(env: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        vibeHomeURL(env: env).appendingPathComponent("config.toml")
    }

    // MARK: - Discovery

    /// Prompt-free check safe for UI rendering (never queries macOS Keychain).
    func hasCLICredentials(env: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        detectCLICredentials(env: env, includeKeychain: false) != nil
    }

    func detectCLICredentials(
        env: [String: String] = ProcessInfo.processInfo.environment,
        includeKeychain: Bool = false
    ) -> MistralVibeCredentials? {
        if let envKey = env[Self.apiKeyEnvName]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envKey.isEmpty {
            return MistralVibeCredentials(
                token: envKey,
                isOIDC: false,
                organizationId: nil,
                workspaceId: nil,
                source: .environment
            )
        }

        if let contents = try? String(contentsOf: dotEnvURL(env: env), encoding: .utf8),
           let key = Self.parseDotEnvAPIKey(from: contents) {
            return MistralVibeCredentials(
                token: key,
                isOIDC: false,
                organizationId: nil,
                workspaceId: nil,
                source: .dotenvFile
            )
        }

        if let data = try? Data(contentsOf: oidcTokensURL(env: env)),
           let oidc = Self.parseOIDCTokensJSON(data, source: .oidcFile) {
            return oidc
        }

        if includeKeychain {
            for service in Self.apiKeyKeychainServices {
                if let key = Self.readGenericPassword(service: service, account: Self.apiKeyEnvName)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !key.isEmpty {
                    return MistralVibeCredentials(
                        token: key,
                        isOIDC: false,
                        organizationId: nil,
                        workspaceId: nil,
                        source: .keychainAPIKey
                    )
                }
            }

            if let raw = Self.readGenericPassword(service: Self.oidcKeychainService, account: "cli-oidc:v1:tokens"),
               let oidc = Self.parseOIDCTokensJSON(Data(raw.utf8), source: .keychainOIDC) {
                return oidc
            }
        }

        return nil
    }

    func loadCredentials(
        for profile: Profile,
        env: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> MistralVibeCredentials {
        if let manualKey = profile.mistralVibeAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           !manualKey.isEmpty {
            return MistralVibeCredentials(
                token: manualKey,
                isOIDC: false,
                organizationId: nil,
                workspaceId: nil,
                source: .manualAPIKey
            )
        }

        if let detected = detectCLICredentials(env: env, includeKeychain: true) {
            return detected
        }

        throw AppError(
            code: .providerCredentialsNotFound,
            message: "error.mistral_vibe_credentials_not_found".localized,
            technicalDetails: "No Mistral Vibe API key or OIDC credentials found in env, ~/.vibe, or Keychain",
            isRecoverable: true,
            recoverySuggestion: "error.mistral_vibe_credentials_not_found.suggestion".localized
        )
    }

    // MARK: - Parsers (pure, testable)

    /// Extracts `MISTRAL_API_KEY` from a `.env` file, supporting optional `export `,
    /// single/double quotes, and inline `#` comments outside quotes.
    static func parseDotEnvAPIKey(from contents: String) -> String? {
        for rawLine in contents.split(whereSeparator: \.isNewline) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") {
                line = line.dropFirst("export ".count).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let eqIndex = line.firstIndex(of: "=") else { continue }
            let key = line[..<eqIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            guard key == apiKeyEnvName else { continue }

            let rawValue = String(line[line.index(after: eqIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = unquoteDotEnvValue(rawValue), !parsed.isEmpty else { continue }
            return parsed
        }
        return nil
    }

    private static func unquoteDotEnvValue(_ value: String) -> String? {
        guard !value.isEmpty else { return nil }
        if value.first == "\"" || value.first == "'" {
            let quote = value.first!
            if let closing = value.dropFirst().firstIndex(of: quote) {
                let inner = String(value[value.index(after: value.startIndex)..<closing])
                return inner.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return value.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let withoutComment = value.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return withoutComment.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parses either a raw OIDC bundle object or a FileTokenStore wrapper dictionary
    /// keyed by `"cli-oidc:v1:tokens"` (or `":fallback"`), where each entry may be
    /// either a nested dictionary or a JSON-encoded string.
    static func parseOIDCTokensJSON(_ data: Data, source: MistralVibeCredentialSource) -> MistralVibeCredentials? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }

        if let direct = credentials(fromOIDCObject: root, source: source) {
            return direct
        }

        for entryKey in oidcEntryKeys {
            guard let entry = root[entryKey] else { continue }
            if let dict = entry as? [String: Any],
               let creds = credentials(fromOIDCObject: dict, source: source) {
                return creds
            }
            if let string = entry as? String,
               let nested = (try? JSONSerialization.jsonObject(with: Data(string.utf8))) as? [String: Any],
               let creds = credentials(fromOIDCObject: nested, source: source) {
                return creds
            }
        }
        return nil
    }

    private static func credentials(
        fromOIDCObject object: [String: Any],
        source: MistralVibeCredentialSource
    ) -> MistralVibeCredentials? {
        guard let idToken = (object["id_token"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !idToken.isEmpty else {
            return nil
        }
        let tenant = object["tenant"] as? [String: Any]
        let orgId = (tenant?["organization_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let workspaceId = (tenant?["workspace_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return MistralVibeCredentials(
            token: idToken,
            isOIDC: true,
            organizationId: (orgId?.isEmpty == false) ? orgId : nil,
            workspaceId: (workspaceId?.isEmpty == false) ? workspaceId : nil,
            source: source
        )
    }

    /// Scans `[[providers]]` sections in `config.toml` for the Mistral provider's `api_base`.
    /// Returns a normalized `https://` URL ending with `/v1` when missing.
    static func parseMistralAPIBase(from configTOML: String) -> String? {
        var inProvidersBlock = false
        var isMistralBlock = false
        var blockAPIBase: String?

        func finalizeBlock() -> String? {
            guard inProvidersBlock, isMistralBlock, let base = blockAPIBase else { return nil }
            return normalizeAPIBase(base)
        }

        for rawLine in configTOML.split(whereSeparator: \.isNewline) {
            let stripped = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let line = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("[") {
                if let resolved = finalizeBlock() { return resolved }
                inProvidersBlock = (line == "[[providers]]")
                isMistralBlock = false
                blockAPIBase = nil
                continue
            }

            guard inProvidersBlock, let eqIndex = line.firstIndex(of: "=") else { continue }
            let key = line[..<eqIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            let rawVal = String(line[line.index(after: eqIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = unquoteDotEnvValue(rawVal) ?? ""

            switch key {
            case "name":
                if value.lowercased() == "mistral" { isMistralBlock = true }
            case "backend":
                if value.lowercased() == "mistral" { isMistralBlock = true }
            case "api_base":
                blockAPIBase = value
            default:
                break
            }
        }

        return finalizeBlock()
    }

    private static func normalizeAPIBase(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard trimmed.lowercased().hasPrefix("https://"),
              let url = URL(string: trimmed),
              url.host != nil else {
            return nil
        }
        if url.path.isEmpty || url.path == "/" {
            return trimmed + "/v1"
        }
        return trimmed
    }

    // MARK: - Keychain helper (read-only, never writes)

    private static func readGenericPassword(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
