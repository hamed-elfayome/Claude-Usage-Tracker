//
//  QwenCloudAuthService.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//
//  The QwenCloud credential chain, replicating the official bailian CLI
//  (github.com/modelstudioai/cli, packages/core/src/auth/):
//
//    refresh token ──/v1/token──▶ OAuth access token (~1 h)
//                  ──/v1/exchange──▶ STS credentials (~1 h)
//                  ──GenerateCLIAccessToken (ACS3-signed)──▶ cliAccessToken
//
//  The cliAccessToken is the gateway's Bearer token; it reports no expiry, so
//  it is cached until the gateway answers `NotLogined`. The refresh token
//  ROTATES on every refresh (verified live): each new one is persisted to the
//  profile's Keychain field before the chain returns, and the newest one is
//  kept in memory so a stale profile snapshot can never resend a used token.
//

import Foundation

/// What the profile stores (`Profile.qwencloudCredentialsJSON`): the
/// refresh token plus non-secret metadata. Decoded tolerantly.
struct QwenCloudStoredCredentials: Codable, Equatable {
    var refreshToken: String
    var signedInAt: Date?
    var lastRefreshAt: Date?

    init(refreshToken: String, signedInAt: Date? = nil, lastRefreshAt: Date? = nil) {
        self.refreshToken = refreshToken
        self.signedInAt = signedInAt
        self.lastRefreshAt = lastRefreshAt
    }

    private enum CodingKeys: String, CodingKey {
        case refreshToken, signedInAt, lastRefreshAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        refreshToken = try c.decode(String.self, forKey: .refreshToken)
        signedInAt = (try? c.decodeIfPresent(Date.self, forKey: .signedInAt)) ?? nil
        lastRefreshAt = (try? c.decodeIfPresent(Date.self, forKey: .lastRefreshAt)) ?? nil
    }

    /// Nil for missing, malformed, or empty-token JSON.
    static func parse(_ json: String?) -> QwenCloudStoredCredentials? {
        guard let json, let credentials = try? decoder.decode(Self.self, from: Data(json.utf8)),
              !credentials.refreshToken.isEmpty else { return nil }
        return credentials
    }

    func serialized() -> String? {
        guard let data = try? Self.encoder.encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

extension Profile {
    /// Whether the profile holds a usable QwenCloud sign-in: the stored JSON
    /// parses and carries a refresh token. The one test for "connected".
    var hasQwenCloudSignIn: Bool {
        QwenCloudStoredCredentials.parse(qwencloudCredentialsJSON) != nil
    }
}

/// Where the stored credentials live. The app writes the profile (and so
/// the Keychain); tests use an in-memory fake.
@MainActor
protocol QwenCloudCredentialStore {
    func loadCredentialsJSON(profileId: UUID) -> String?
    /// Persists (nil deletes). Returns false if the profile no longer exists.
    @discardableResult
    func saveCredentialsJSON(_ json: String?, profileId: UUID) -> Bool
}

/// Reads and writes the CURRENT profile by id (never a snapshot taken
/// before a network call, which would clobber edits made meanwhile).
@MainActor
struct QwenCloudProfileCredentialStore: QwenCloudCredentialStore {
    func loadCredentialsJSON(profileId: UUID) -> String? {
        ProfileManager.shared.profiles.first { $0.id == profileId }?.qwencloudCredentialsJSON
    }

    func saveCredentialsJSON(_ json: String?, profileId: UUID) -> Bool {
        guard var profile = ProfileManager.shared.profiles.first(where: { $0.id == profileId }) else { return false }
        profile.qwencloudCredentialsJSON = json
        ProfileManager.shared.updateProfile(profile)  // ProfileStore writes the Keychain, then verifies
        return true
    }
}

@MainActor
final class QwenCloudAuthService {
    static let shared = QwenCloudAuthService()

    /// Cached tiers of one profile's chain.
    struct TokenState {
        var refreshToken: String
        var accessToken: String?
        var accessTokenExpiry: Date?
        var sts: QwenCloudSTSCredentials?
        var cliAccessToken: String?
    }

    /// Refresh this long before a cached token's expiry.
    static let expiryMargin: TimeInterval = 60

    private let transport: QwenCloudHTTPTransport
    private let store: QwenCloudCredentialStore
    private let now: () -> Date
    private let nonce: () -> String

    private var states: [UUID: TokenState] = [:]
    private var inFlight: [UUID: Task<String, Error>] = [:]

    init(
        transport: QwenCloudHTTPTransport = QwenCloudURLSessionTransport(),
        store: QwenCloudCredentialStore? = nil,
        now: @escaping () -> Date = { Date() },
        nonce: @escaping () -> String = { UUID().uuidString }
    ) {
        self.transport = transport
        self.store = store ?? QwenCloudProfileCredentialStore()
        self.now = now
        self.nonce = nonce
    }

    // MARK: - Sign-in / sign-out

    /// Stores a fresh sign-in on the profile and seeds the cache with its
    /// access token, so the first fetch needs no refresh.
    func completeSignIn(_ tokens: QwenCloudOAuthTokens, profileId: UUID) throws {
        let stored = QwenCloudStoredCredentials(refreshToken: tokens.refreshToken, signedInAt: now(), lastRefreshAt: now())
        guard let json = stored.serialized() else {
            throw QwenCloudErrors.signInFailed("Could not serialize the sign-in")
        }
        inFlight[profileId]?.cancel()
        inFlight[profileId] = nil
        states[profileId] = TokenState(
            refreshToken: tokens.refreshToken,
            accessToken: tokens.accessToken,
            accessTokenExpiry: tokens.accessTokenExpiry
        )
        guard store.saveCredentialsJSON(json, profileId: profileId) else {
            states[profileId] = nil
            throw QwenCloudErrors.signInFailed("Profile \(profileId) no longer exists")
        }
    }

    /// Deletes the stored sign-in at once, then revokes the refresh token in
    /// the background (best effort: offline, it is left to expire). Callers
    /// can post `.credentialsChanged` as soon as this returns; the returned
    /// task (nil when there was nothing to revoke) is only for waiting on the
    /// revoke, never required.
    @discardableResult
    func signOut(profileId: UUID) -> Task<Void, Never>? {
        let refreshToken = states[profileId]?.refreshToken
            ?? QwenCloudStoredCredentials.parse(store.loadCredentialsJSON(profileId: profileId))?.refreshToken
        inFlight[profileId]?.cancel()
        inFlight[profileId] = nil
        states[profileId] = nil
        store.saveCredentialsJSON(nil, profileId: profileId)

        guard let refreshToken else { return nil }
        let request = QwenCloudFormEncoding.formRequest(url: QwenCloudEndpoints.revoke, pairs: [
            ("client_id", QwenCloudEndpoints.clientID),
            ("token", refreshToken),
        ])
        let transport = self.transport
        return Task { @MainActor in
            if let (_, status) = try? await transport.send(request, logBody: false) {
                LoggingService.shared.log("QwenCloud: signed out (revoke returned \(status))")
            } else {
                LoggingService.shared.log("QwenCloud: signed out (revoke request failed; token left to expire)")
            }
        }
    }

    /// Drops the cached cliAccessToken (after the gateway said `NotLogined`).
    func invalidateCLIToken(profileId: UUID) {
        states[profileId]?.cliAccessToken = nil
    }

    // MARK: - Chain

    /// A gateway Bearer token for the profile. Concurrent callers share one
    /// in-flight chain: two refreshes with the same rotating refresh token
    /// would have the second rejected (and may revoke the family).
    ///
    /// - Parameter forceRefresh: discard every cached tier and run the whole
    ///   chain from the refresh token (after `NotLogined`).
    func cliAccessToken(profileId: UUID, forceRefresh: Bool = false) async throws -> String {
        if let task = inFlight[profileId] {
            return try await task.value
        }
        if !forceRefresh, let token = states[profileId]?.cliAccessToken {
            return token
        }
        let task = Task { @MainActor in
            try await self.runChain(profileId: profileId, forceRefresh: forceRefresh)
        }
        inFlight[profileId] = task
        defer { if inFlight[profileId] == task { inFlight[profileId] = nil } }
        return try await task.value
    }

    private func runChain(profileId: UUID, forceRefresh: Bool) async throws -> String {
        var state = try currentState(profileId: profileId)
        if forceRefresh {
            state.accessToken = nil
            state.accessTokenExpiry = nil
            state.sts = nil
            state.cliAccessToken = nil
        }

        var refreshed = false
        if !isFresh(state.accessToken, expiry: state.accessTokenExpiry) {
            state = try await refresh(state, profileId: profileId)
            refreshed = true
        }
        if !isFresh(state.sts?.securityToken, expiry: state.sts?.expiration) {
            do {
                state.sts = try await exchange(accessToken: state.accessToken ?? "")
            } catch let error as AppError where error.code == .providerAuthExpired && !refreshed {
                // A cached access token the server no longer accepts: refresh
                // once before asking the user to sign in again.
                state = try await refresh(state, profileId: profileId)
                state.sts = try await exchange(accessToken: state.accessToken ?? "")
            }
            states[profileId] = state
        }
        let token: String
        do {
            token = try await generateCLIToken(sts: state.sts!)
        } catch {
            // Refused STS keys must not be reused by the next attempt.
            states[profileId]?.sts = nil
            throw error
        }
        state.cliAccessToken = token
        states[profileId] = state
        return token
    }

    /// The in-memory state, else one built from the profile's stored sign-in.
    private func currentState(profileId: UUID) throws -> TokenState {
        if let state = states[profileId] { return state }
        guard let stored = QwenCloudStoredCredentials.parse(store.loadCredentialsJSON(profileId: profileId)) else {
            throw QwenCloudErrors.notSignedIn()
        }
        let state = TokenState(refreshToken: stored.refreshToken)
        states[profileId] = state
        return state
    }

    private func isFresh(_ value: String?, expiry: Date?) -> Bool {
        guard let value, !value.isEmpty else { return false }
        guard let expiry else { return true }
        return expiry.timeIntervalSince(now()) > Self.expiryMargin
    }

    // MARK: Step 1: refresh (rotates the refresh token)

    private func refresh(_ state: TokenState, profileId: UUID) async throws -> TokenState {
        let request = QwenCloudFormEncoding.formRequest(url: QwenCloudEndpoints.token, pairs: [
            ("grant_type", "refresh_token"),
            ("client_id", QwenCloudEndpoints.clientID),
            ("refresh_token", state.refreshToken),
        ])
        let (data, status) = try await send(request, step: "token refresh")
        guard status == 200, let tokens = QwenCloudOAuthTokens.parse(data, now: now(), fallbackRefreshToken: state.refreshToken) else {
            throw Self.refreshFailure(status: status, data: data)
        }

        var updated = state
        updated.refreshToken = tokens.refreshToken
        updated.accessToken = tokens.accessToken
        updated.accessTokenExpiry = tokens.accessTokenExpiry
        updated.sts = nil
        updated.cliAccessToken = nil
        // Memory first: even if the Keychain write below fails, this process
        // keeps using the new token instead of the one the server just retired.
        states[profileId] = updated

        if tokens.refreshToken != state.refreshToken {
            persistRotated(tokens.refreshToken, profileId: profileId)
        }
        return updated
    }

    private func persistRotated(_ refreshToken: String, profileId: UUID) {
        var stored = QwenCloudStoredCredentials.parse(store.loadCredentialsJSON(profileId: profileId))
            ?? QwenCloudStoredCredentials(refreshToken: refreshToken)
        stored.refreshToken = refreshToken
        stored.lastRefreshAt = now()
        guard let json = stored.serialized(), store.saveCredentialsJSON(json, profileId: profileId) else {
            LoggingService.shared.logError("QwenCloud: could not persist the rotated refresh token; keeping it in memory")
            return
        }
        LoggingService.shared.log("QwenCloud: refresh token rotated and persisted (length \(refreshToken.count))")
    }

    nonisolated static func refreshFailure(status: Int, data: Data) -> AppError {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let errorCode = (json?["error"] as? String) ?? (json?["code"] as? String)
        // An OAuth error code is safe to log; the rest of the body is not read.
        let details = "Token refresh returned \(status)\(errorCode.map { " (\($0))" } ?? "")"
        if [400, 401, 403].contains(status) {
            return QwenCloudErrors.authExpired(details)
        }
        return QwenCloudErrors.authRefreshFailed(details)
    }

    // MARK: Step 2: STS exchange

    private func exchange(accessToken: String) async throws -> QwenCloudSTSCredentials {
        var request = URLRequest(url: QwenCloudEndpoints.exchange, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, status) = try await send(request, step: "STS exchange")
        if status == 401 || status == 403 {
            throw QwenCloudErrors.authExpired("STS exchange returned \(status)")
        }
        guard status == 200, let sts = Self.parseSTS(data) else {
            throw QwenCloudErrors.authRefreshFailed("STS exchange returned \(status) (\(data.count) bytes)")
        }
        return sts
    }

    /// `{AccessKeyId, AccessKeySecret, SecurityToken, Expiration}` at the top
    /// level or under `data` / `Credentials`, PascalCase or camelCase.
    nonisolated static func parseSTS(_ data: Data) -> QwenCloudSTSCredentials? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let candidates: [[String: Any]] = [json]
            + ["data", "Data", "Credentials", "credentials"].compactMap { json[$0] as? [String: Any] }
        for dict in candidates {
            guard let id = string(dict, "AccessKeyId", "accessKeyId"),
                  let secret = string(dict, "AccessKeySecret", "accessKeySecret"),
                  let token = string(dict, "SecurityToken", "securityToken") else { continue }
            let expiration = string(dict, "Expiration", "expiration").flatMap(parseISODate)
            return QwenCloudSTSCredentials(accessKeyId: id, accessKeySecret: secret, securityToken: token, expiration: expiration)
        }
        return nil
    }

    // MARK: Step 3: GenerateCLIAccessToken

    private func generateCLIToken(sts: QwenCloudSTSCredentials) async throws -> String {
        let headers = QwenCloudACS3Signer.signedHeaders(
            host: QwenCloudEndpoints.modelStudioHost,
            path: QwenCloudEndpoints.cliTokenPath,
            action: QwenCloudEndpoints.cliTokenAction,
            version: QwenCloudEndpoints.cliTokenVersion,
            credentials: sts,
            date: now(),
            nonce: nonce()
        )
        var request = URLRequest(
            url: URL(string: "https://\(QwenCloudEndpoints.modelStudioHost)\(QwenCloudEndpoints.cliTokenPath)")!,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 30
        )
        request.httpMethod = "POST"
        request.httpBody = Data()
        for (name, value) in headers where name != "host" {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let (data, status) = try await send(request, step: "GenerateCLIAccessToken")
        guard status == 200, let token = Self.parseCLIToken(data) else {
            throw QwenCloudErrors.authRefreshFailed("GenerateCLIAccessToken returned \(status) (\(data.count) bytes)")
        }
        return token
    }

    nonisolated static func parseCLIToken(_ data: Data) -> String? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let candidates: [[String: Any]] = [json] + ["data", "Data"].compactMap { json[$0] as? [String: Any] }
        for dict in candidates {
            if let token = string(dict, "cliAccessToken", "CliAccessToken")?.trimmingCharacters(in: .whitespacesAndNewlines),
               !token.isEmpty { return token }
        }
        return nil
    }

    // MARK: - Helpers

    /// Sends one chain step. A chain cancelled meanwhile (sign-out, new
    /// sign-in) stops here, so it can never write its tokens back.
    private func send(_ request: URLRequest, step: String) async throws -> (data: Data, statusCode: Int) {
        let result: (data: Data, statusCode: Int)
        do {
            result = try await transport.send(request, logBody: false)
        } catch {
            try Task.checkCancellation()
            throw QwenCloudErrors.authRefreshFailed("\(step) request failed: \(error.localizedDescription)")
        }
        try Task.checkCancellation()
        return result
    }

    private nonisolated static func string(_ dict: [String: Any], _ keys: String...) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty { return value }
        }
        return nil
    }

    private nonisolated static func parseISODate(_ value: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: value) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value)
    }

    // MARK: - Test hooks

    func cachedState(profileId: UUID) -> TokenState? { states[profileId] }
}
