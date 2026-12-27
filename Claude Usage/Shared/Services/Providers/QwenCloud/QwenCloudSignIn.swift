//
//  QwenCloudSignIn.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//
//  One browser round-trip, the official bailian CLI's flow (RFC 8252):
//  PKCE + a one-shot loopback listener on 127.0.0.1 → the default browser
//  opens Alibaba Cloud's sign-in page → the redirect carries `code` back to
//  the listener → `/v1/token` exchanges it for access + refresh tokens.
//

import Foundation
import Network
import AppKit

/// Tokens from `/v1/token` (authorization-code or refresh grant).
struct QwenCloudOAuthTokens: Equatable {
    let accessToken: String
    let refreshToken: String
    /// Absolute expiry of `accessToken` (`expires_in`, ~1 h).
    let accessTokenExpiry: Date?
    let scope: String?

    /// Parses a `/v1/token` response body. Nil without an access token.
    /// `fallbackRefreshToken` keeps the old refresh token if a response ever
    /// omits it (the server rotates it on every refresh today).
    static func parse(_ data: Data, now: Date, fallbackRefreshToken: String? = nil) -> QwenCloudOAuthTokens? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let access = json["access_token"] as? String, !access.isEmpty else { return nil }
        let refresh = (json["refresh_token"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackRefreshToken
        guard let refresh else { return nil }
        let expiresIn = (json["expires_in"] as? Double) ?? (json["expires_in"] as? String).flatMap(Double.init)
        return QwenCloudOAuthTokens(
            accessToken: access,
            refreshToken: refresh,
            accessTokenExpiry: expiresIn.map { now.addingTimeInterval($0) },
            scope: json["scope"] as? String
        )
    }

    /// Whether the granted scope covers every requested scope, as the CLI
    /// checks it (an absent scope is taken as granted).
    var coversRequiredScope: Bool {
        guard let scope else { return true }
        let granted = Set(scope.split(whereSeparator: \.isWhitespace))
        return QwenCloudEndpoints.scope.split(separator: " ").allSatisfy { granted.contains($0) }
    }
}

@MainActor
final class QwenCloudSignInFlow {
    private let transport: QwenCloudHTTPTransport
    private let openURL: (URL) -> Bool
    private let timeout: TimeInterval
    private let now: () -> Date

    init(
        transport: QwenCloudHTTPTransport = QwenCloudURLSessionTransport(),
        openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
        timeout: TimeInterval = 120,
        now: @escaping () -> Date = { Date() }
    ) {
        self.transport = transport
        self.openURL = openURL
        self.timeout = timeout
        self.now = now
    }

    /// Runs the whole sign-in. Cancel the calling task to abort it (the
    /// listener stops and `.providerSignInCancelled` is thrown).
    func run() async throws -> QwenCloudOAuthTokens {
        let pkce = QwenCloudPKCE.generate()
        let listener = QwenCloudLoopbackListener(expectedState: pkce.state)
        defer { listener.stop() }

        let port = try await listener.start()
        let redirectURI = Self.redirectURI(port: port)
        let authURL = Self.authorizationURL(redirectURI: redirectURI, pkce: pkce)
        guard openURL(authURL) else {
            throw QwenCloudErrors.signInFailed("Could not open the browser")
        }
        LoggingService.shared.log("QwenCloud: sign-in page opened, waiting for the callback on port \(port)")

        let callback = try await listener.waitForCallback(timeout: timeout)
        let code = try Self.validateCallback(callback, expectedState: pkce.state)
        return try await exchange(code: code, redirectURI: redirectURI, verifier: pkce.verifier)
    }

    // MARK: - Steps (static where pure, for tests)

    nonisolated static func redirectURI(port: UInt16) -> String {
        "http://127.0.0.1:\(port)\(QwenCloudEndpoints.callbackPath)"
    }

    nonisolated static func authorizationURL(redirectURI: String, pkce: QwenCloudPKCE) -> URL {
        let query = QwenCloudFormEncoding.encode([
            ("response_type", "code"),
            ("client_id", QwenCloudEndpoints.clientID),
            ("scope", QwenCloudEndpoints.scope),
            ("redirect_uri", redirectURI),
            ("state", pkce.state),
            ("code_challenge", pkce.challenge),
            ("code_challenge_method", "S256"),
        ])
        return URL(string: QwenCloudEndpoints.authorize.absoluteString + "?" + query)!
    }

    /// The authorization code from the callback query, after checking
    /// `state` (CSRF) and any `error` the sign-in page returned.
    nonisolated static func validateCallback(_ params: [String: String], expectedState: String) throws -> String {
        if let error = params["error"], !error.isEmpty {
            if error == "access_denied" {
                throw QwenCloudErrors.signInCancelled()
            }
            throw QwenCloudErrors.signInFailed("Sign-in page returned error '\(error)'")
        }
        guard params["state"] == expectedState else {
            throw QwenCloudErrors.signInFailed("Callback state did not match", messageKey: "error.qwencloud_state_mismatch")
        }
        guard let code = params["code"], !code.isEmpty else {
            throw QwenCloudErrors.signInFailed("Callback carried no authorization code")
        }
        return code
    }

    private func exchange(code: String, redirectURI: String, verifier: String) async throws -> QwenCloudOAuthTokens {
        let request = QwenCloudFormEncoding.formRequest(url: QwenCloudEndpoints.token, pairs: [
            ("grant_type", "authorization_code"),
            ("client_id", QwenCloudEndpoints.clientID),
            ("code", code),
            ("redirect_uri", redirectURI),
            ("code_verifier", verifier),
        ])
        let data: Data
        let status: Int
        do {
            (data, status) = try await transport.send(request, logBody: false)
        } catch {
            // A cancelled exchange is a cancelled sign-in, as `run()` documents.
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw QwenCloudErrors.signInCancelled()
            }
            throw QwenCloudErrors.transport(error)
        }
        guard status == 200, let tokens = QwenCloudOAuthTokens.parse(data, now: now()) else {
            throw QwenCloudErrors.signInFailed("Token exchange returned \(status) (\(data.count) bytes)")
        }
        guard tokens.coversRequiredScope else {
            throw QwenCloudErrors.signInFailed("Granted scope does not cover '\(QwenCloudEndpoints.scope)'")
        }
        LoggingService.shared.log("QwenCloud: signed in (refresh token length \(tokens.refreshToken.count))")
        return tokens
    }
}

// MARK: - Loopback listener

/// A one-shot HTTP listener on 127.0.0.1 with an OS-assigned port. It
/// answers the first `/oauth/callback` request, hands its query to
/// `waitForCallback`, and ignores every other path (browsers also ask for
/// `/favicon.ico`). The browser sees the "signed in" page only for a callback
/// that passes `QwenCloudSignInFlow.validateCallback`, an error page otherwise.
final class QwenCloudLoopbackListener: @unchecked Sendable {
    /// The `state` sent to the sign-in page; checked before answering.
    private let expectedState: String
    private let queue = DispatchQueue(label: "com.claudeusagetracker.qwencloud.oauth-listener")
    private var listener: NWListener?
    private var result: Result<[String: String], Error>?
    private var waiter: CheckedContinuation<[String: String], Error>?
    private var timeoutItem: DispatchWorkItem?

    init(expectedState: String) {
        self.expectedState = expectedState
    }

    /// Starts listening; returns the port once the listener is ready.
    func start() async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            throw QwenCloudErrors.signInFailed("Could not create the loopback listener: \(error.localizedDescription)")
        }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt16, Error>) in
            var resumed = false
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard !resumed else { return }
                    resumed = true
                    if let port = listener.port?.rawValue {
                        continuation.resume(returning: port)
                    } else {
                        continuation.resume(throwing: QwenCloudErrors.signInFailed("Loopback listener has no port"))
                    }
                case .failed(let error):
                    if !resumed {
                        resumed = true
                        continuation.resume(throwing: QwenCloudErrors.signInFailed("Loopback listener failed: \(error.localizedDescription)"))
                    } else {
                        self?.finish(.failure(QwenCloudErrors.signInFailed("Loopback listener failed: \(error.localizedDescription)")))
                    }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    /// Waits for the callback query. Throws `.providerSignInTimedOut` after
    /// `timeout` seconds and `.providerSignInCancelled` if the task is cancelled.
    func waitForCallback(timeout: TimeInterval) async throws -> [String: String] {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[String: String], Error>) in
                queue.async {
                    if let result = self.result {
                        continuation.resume(with: result)
                        return
                    }
                    self.waiter = continuation
                    let item = DispatchWorkItem { [weak self] in
                        self?.finish(.failure(QwenCloudErrors.signInTimedOut()))
                    }
                    self.timeoutItem = item
                    self.queue.asyncAfter(deadline: .now() + timeout, execute: item)
                }
            }
        } onCancel: {
            self.queue.async { self.finish(.failure(QwenCloudErrors.signInCancelled())) }
        }
    }

    func stop() {
        queue.async {
            self.timeoutItem?.cancel()
            self.listener?.cancel()
            self.listener = nil
        }
    }

    // MARK: - Queue-confined

    private func finish(_ result: Result<[String: String], Error>) {
        guard self.result == nil else { return }
        self.result = result
        timeoutItem?.cancel()
        if let waiter {
            self.waiter = nil
            waiter.resume(with: result)
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8))
            if headerEnd == nil, !isComplete, error == nil, buffer.count < 64 * 1024 {
                self.receive(on: connection, buffer: buffer)
                return
            }
            let requestLine = String(decoding: buffer.prefix { $0 != 0x0D && $0 != 0x0A }, as: UTF8.self)
            if let params = Self.callbackParameters(requestLine: requestLine) {
                let response = Self.callbackResponse(params, expectedState: self.expectedState)
                self.respond(on: connection, status: response.status, body: response.body)
                self.finish(.success(params))
            } else {
                self.respond(on: connection, status: "404 Not Found", body: "")
            }
        }
    }

    private func respond(on connection: NWConnection, status: String, body: String) {
        let bodyData = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + bodyData, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    /// The query parameters of a `GET /oauth/callback?…` request line, or
    /// nil for any other request.
    static func callbackParameters(requestLine: String) -> [String: String]? {
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let components = URLComponents(string: "http://127.0.0.1" + parts[1]),
              components.path == QwenCloudEndpoints.callbackPath else { return nil }
        var params: [String: String] = [:]
        for item in components.queryItems ?? [] {
            params[item.name] = item.value ?? ""
        }
        return params
    }

    /// What the browser is shown for a callback: the "signed in" page only
    /// when `state` matches and no `error` came back; otherwise an error page
    /// naming the failure (the app reports it too).
    static func callbackResponse(_ params: [String: String], expectedState: String) -> (status: String, body: String) {
        do {
            _ = try QwenCloudSignInFlow.validateCallback(params, expectedState: expectedState)
            return ("200 OK", page(title: "qwencloud.signin_page.title".localized))
        } catch {
            let title = (error as? AppError)?.message ?? "error.qwencloud_signin_failed".localized
            return ("400 Bad Request", page(title: title))
        }
    }

    private static func page(title rawTitle: String) -> String {
        let title = htmlEscaped(rawTitle)
        let body = htmlEscaped("qwencloud.signin_page.body".localized)
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8"><title>\(title)</title></head>
        <body style="font-family:-apple-system,sans-serif;text-align:center;padding-top:80px">
        <h2>\(title)</h2><p>\(body)</p></body></html>
        """
    }

    /// Page text as HTML text: titles are localized messages, never callback input,
    /// but a translation may still contain `<` or `&`.
    static func htmlEscaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

// MARK: - Errors

enum QwenCloudErrors {
    static func signInFailed(_ details: String, messageKey: String = "error.qwencloud_signin_failed") -> AppError {
        AppError(
            code: .providerSignInFailed,
            message: messageKey.localized,
            technicalDetails: details,
            isRecoverable: true,
            recoverySuggestion: "error.qwencloud_signin_failed.suggestion".localized
        )
    }

    static func signInTimedOut() -> AppError {
        AppError(
            code: .providerSignInTimedOut,
            message: "error.qwencloud_signin_timeout".localized,
            technicalDetails: "No sign-in callback before the timeout",
            isRecoverable: true,
            recoverySuggestion: "error.qwencloud_signin_failed.suggestion".localized
        )
    }

    static func signInCancelled() -> AppError {
        AppError(
            code: .providerSignInCancelled,
            message: "error.qwencloud_signin_cancelled".localized,
            technicalDetails: "Sign-in cancelled",
            isRecoverable: true
        )
    }

    static func notSignedIn() -> AppError {
        AppError(
            code: .providerCredentialsNotFound,
            message: "error.qwencloud_not_signed_in".localized,
            technicalDetails: "No QwenCloud sign-in stored for this profile",
            isRecoverable: true,
            recoverySuggestion: "error.qwencloud_auth_expired.suggestion".localized
        )
    }

    static func authExpired(_ details: String) -> AppError {
        AppError(
            code: .providerAuthExpired,
            message: "error.qwencloud_auth_expired".localized,
            technicalDetails: details,
            isRecoverable: true,
            recoverySuggestion: "error.qwencloud_auth_expired.suggestion".localized
        )
    }

    /// A transport failure as the app's network `AppError` codes. Cancellation
    /// stays a `CancellationError`; an `AppError` passes through.
    static func transport(_ error: Error) -> Error {
        if error is AppError || error is CancellationError { return error }
        guard let urlError = error as? URLError else {
            return AppError(
                code: .networkGenericError,
                message: error.localizedDescription,
                technicalDetails: "\(type(of: error)): \(error)",
                underlyingError: error,
                isRecoverable: true,
                recoverySuggestion: "error.network_unavailable.suggestion".localized
            )
        }
        let code: ErrorCode
        var message = urlError.localizedDescription
        switch urlError.code {
        case .cancelled:
            return CancellationError()
        case .timedOut:
            code = .networkTimeout
            message = "error.network_timeout".localized
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            code = .networkUnavailable
            message = "error.network_unavailable".localized
        case .networkConnectionLost:
            code = .networkConnectionLost
        case .cannotFindHost, .dnsLookupFailed:
            code = .networkDNSFailed
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot,
             .clientCertificateRejected, .clientCertificateRequired:
            code = .networkSSLFailed
        default:
            code = .networkGenericError
        }
        return AppError(
            code: code,
            message: message,
            technicalDetails: "URLError \(urlError.code.rawValue): \(urlError.localizedDescription)",
            underlyingError: urlError,
            isRecoverable: true,
            recoverySuggestion: "error.network_unavailable.suggestion".localized
        )
    }

    static func authRefreshFailed(_ details: String) -> AppError {
        AppError(
            code: .providerAuthRefreshFailed,
            message: "error.qwencloud_auth_refresh_failed".localized,
            technicalDetails: details,
            isRecoverable: true,
            recoverySuggestion: "error.qwencloud_auth_refresh_failed.suggestion".localized
        )
    }
}
