//
//  GeminiQuotaClient.swift
//  Claude Usage
//
//  Reads the Gemini CLI quota with the CLI's own Google login, the way the
//  CLI's `/stats` does: `loadCodeAssist` (project and tier), then
//  `retrieveUserQuota` (per-model buckets). Neither call runs a model, so
//  reading the quota never spends it.
//

import Foundation

nonisolated struct GeminiQuotaBucket: Equatable {
    let modelID: String
    /// 0...1, how much of the model's quota is left.
    let remainingFraction: Double
    let resetTime: Date?
    let tokenType: String?
}

nonisolated struct GeminiQuotaReading: Equatable {
    let buckets: [GeminiQuotaBucket]
    let tierName: String?
    let email: String?
}

nonisolated enum GeminiQuotaParser {
    /// `retrieveUserQuota` → buckets. `remainingAmount` is ignored on purpose: the
    /// API omits it at 100% left, while `remainingFraction` is always sent.
    static func buckets(from data: Data) -> [GeminiQuotaBucket]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let raw = object["buckets"] as? [[String: Any]] ?? []
        return raw.compactMap { bucket -> GeminiQuotaBucket? in
            guard let model = bucket["modelId"] as? String, !model.isEmpty,
                  let fraction = (bucket["remainingFraction"] as? NSNumber)?.doubleValue, fraction.isFinite else { return nil }
            let reset = (bucket["resetTime"] as? String).flatMap { Date.fromISO8601($0) }
            return GeminiQuotaBucket(
                modelID: model,
                remainingFraction: min(max(fraction, 0), 1),
                resetTime: reset,
                tokenType: bucket["tokenType"] as? String
            )
        }
    }

    enum Eligibility: Equatable {
        case eligible(project: String?, tierName: String?)
        /// Google no longer serves this account through the Gemini CLI
        /// (individual / AI Pro / Ultra since June 2026).
        case unsupportedAccount
    }

    /// `loadCodeAssist` → project and plan, or the reason the account can't use it.
    static func eligibility(from data: Data) -> Eligibility? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let project: String? = {
            if let id = object["cloudaicompanionProject"] as? String { return id }
            if let nested = object["cloudaicompanionProject"] as? [String: Any] { return nested["id"] as? String }
            return nil
        }()
        let tier = ((object["paidTier"] as? [String: Any])?["name"] as? String)
            ?? ((object["currentTier"] as? [String: Any])?["name"] as? String)
        if object["currentTier"] == nil,
           let ineligible = object["ineligibleTiers"] as? [[String: Any]],
           ineligible.contains(where: { ($0["reasonCode"] as? String) == "UNSUPPORTED_CLIENT" }) {
            return .unsupportedAccount
        }
        return .eligible(project: project, tierName: tier)
    }
}

/// Network client. `send` is injectable for tests; `@concurrent` because a
/// plain stored async closure crashes on macOS 13/14 (#388).
nonisolated struct GeminiQuotaClient {
    static let endpoint = URL(string: "https://cloudcode-pa.googleapis.com/v1internal")!
    static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!

    var credentialsURL: URL = GeminiOAuthCredentials.defaultFileURL()
    var oauthClient: @Sendable () -> GeminiOAuthClient? = { GeminiCLILocator.oauthClient() }
    /// One ephemeral session for the app's lifetime (sessions that are never
    /// invalidated leak, and each new one repeats the TLS handshake).
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    var send: @concurrent @Sendable (URLRequest) async throws -> (Data, URLResponse) = { request in
        try await GeminiQuotaClient.session.data(for: request)
    }
    var now: @Sendable () -> Date = { Date() }

    /// `@concurrent`: file reads and the one-time package scan must never run on
    /// the main actor the provider lives on.
    @concurrent
    func fetch() async throws -> GeminiQuotaReading {
        guard let credentials = GeminiOAuthCredentials.load(from: credentialsURL) else {
            throw GeminiError.notSignedIn
        }
        let token = try await accessToken(for: credentials)

        let eligibilityData = try await post("loadCodeAssist", token: token, body: [
            "metadata": ["ideType": "GEMINI_CLI", "pluginType": "GEMINI", "platform": "PLATFORM_UNSPECIFIED"]
        ])
        guard let eligibility = GeminiQuotaParser.eligibility(from: eligibilityData) else {
            throw GeminiError.unexpectedResponse
        }
        guard case let .eligible(project, tierName) = eligibility else { throw GeminiError.unsupportedAccount }

        var body: [String: Any] = [:]
        if let project { body["project"] = project }
        let quotaData = try await post("retrieveUserQuota", token: token, body: body)
        guard let buckets = GeminiQuotaParser.buckets(from: quotaData) else { throw GeminiError.unexpectedResponse }
        return GeminiQuotaReading(buckets: buckets, tierName: tierName, email: credentials.email)
    }

    /// The saved token while it is valid; otherwise a fresh one from the CLI's
    /// refresh token, kept in memory only (the CLI's file is never rewritten).
    private func accessToken(for credentials: GeminiOAuthCredentials) async throws -> String {
        if !credentials.isExpired(now: now()) { return credentials.accessToken }
        if let cached = GeminiTokenCache.shared.token(for: credentials.refreshToken, now: now()) { return cached }
        guard let refreshToken = credentials.refreshToken, let client = oauthClient() else {
            throw GeminiError.loginExpired
        }
        var request = URLRequest(url: Self.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let form = ["client_id": client.clientID, "client_secret": client.clientSecret,
                    "refresh_token": refreshToken, "grant_type": "refresh_token"]
        request.httpBody = form.map { "\($0.key)=\(Self.formEncode($0.value))" }.joined(separator: "&").data(using: .utf8)
        let (data, response) = try await send(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = object["access_token"] as? String, !token.isEmpty else {
            throw GeminiError.loginExpired
        }
        let lifetime = (object["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        GeminiTokenCache.shared.store(token, for: refreshToken, expires: now().addingTimeInterval(lifetime))
        return token
    }

    private func post(_ method: String, token: String, body: [String: Any]) async throws -> Data {
        var request = URLRequest(url: URL(string: Self.endpoint.absoluteString + ":" + method)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await send(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200: return data
        case 401: throw GeminiError.loginExpired
        case 403:
            let text = String(decoding: data, as: UTF8.self)
            throw text.contains("SUBSCRIPTION_REQUIRED") || text.contains("UNSUPPORTED_CLIENT")
                ? GeminiError.unsupportedAccount : GeminiError.http(status)
        default: throw GeminiError.http(status)
        }
    }

    private static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

/// Refreshed access tokens, in memory, keyed by the refresh token they came from.
nonisolated final class GeminiTokenCache: @unchecked Sendable {
    static let shared = GeminiTokenCache()
    private let lock = NSLock()
    private var entries: [String: (token: String, expires: Date)] = [:]

    func token(for refreshToken: String?, now: Date) -> String? {
        guard let refreshToken else { return nil }
        lock.lock(); defer { lock.unlock() }
        guard let entry = entries[refreshToken], entry.expires.timeIntervalSince(now) > 60 else { return nil }
        return entry.token
    }

    func store(_ token: String, for refreshToken: String, expires: Date) {
        lock.lock(); entries[refreshToken] = (token, expires); lock.unlock()
    }
}

nonisolated enum GeminiError: Error, Equatable {
    case notSignedIn
    case loginExpired
    case unsupportedAccount
    case unexpectedResponse
    case http(Int)

    var appError: AppError {
        switch self {
        case .notSignedIn:
            return AppError(code: .providerCredentialsNotFound, message: "error.gemini_not_signed_in".localized,
                            isRecoverable: true, recoverySuggestion: "error.gemini_not_signed_in.suggestion".localized)
        case .loginExpired:
            return AppError(code: .providerAuthExpired, message: "error.gemini_login_expired".localized,
                            isRecoverable: true, recoverySuggestion: "error.gemini_login_expired.suggestion".localized)
        case .unsupportedAccount:
            return AppError(code: .providerAuthExpired, message: "error.gemini_unsupported_account".localized,
                            isRecoverable: true, recoverySuggestion: "error.gemini_unsupported_account.suggestion".localized)
        case .unexpectedResponse:
            return AppError(code: .apiParsingFailed, message: "error.gemini_unexpected_response".localized, isRecoverable: true)
        case .http(let status):
            return AppError(code: status >= 500 ? .apiServerError : .apiGenericError,
                            message: "error.gemini_unexpected_response".localized,
                            technicalDetails: "Gemini quota request failed with HTTP \(status)", isRecoverable: true)
        }
    }
}
