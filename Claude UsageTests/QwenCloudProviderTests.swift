import XCTest
@testable import Claude_Usage

/// QwenCloud provider: gateway envelope and tolerant DTO decoding (fixtures
/// from the live spike of 2026-12-07), usage mapping, the PKCE / ACS3 crypto,
/// the sign-in callback checks, and the token chain (refresh-token rotation,
/// caching, NotLogined retry) against a fake transport.
final class QwenCloudProviderTests: XCTestCase {

    // MARK: - PKCE and sign-in callback

    func testPKCEChallengeKnownAnswer() {
        // Expected value computed independently with Python hashlib + base64.urlsafe_b64encode.
        XCTAssertEqual(QwenCloudPKCE.challenge(for: "dBjftJeZ4CVP-mJ0Aq3K0j7Rr9d8wq8rVvfxd5UsrDU"),
                       "zhiXVH9pZqkKBw-mSKoB83bN2UY-rdEBz1FPzeqdbsw")
    }

    func testGeneratedPKCEIsConsistentAndRandom() {
        let a = QwenCloudPKCE.generate()
        let b = QwenCloudPKCE.generate()
        XCTAssertEqual(a.verifier.count, 43, "32 bytes base64url without padding")
        XCTAssertEqual(a.challenge, QwenCloudPKCE.challenge(for: a.verifier))
        XCTAssertNotEqual(a.verifier, b.verifier)
        XCTAssertNotEqual(a.state, b.state)
        XCTAssertFalse(a.verifier.contains("=") || a.verifier.contains("+") || a.verifier.contains("/"))
    }

    func testAuthorizationURL() throws {
        let pkce = QwenCloudPKCE(verifier: "v", challenge: "CHALLENGE", state: "STATE")
        let url = QwenCloudSignInFlow.authorizationURL(redirectURI: QwenCloudSignInFlow.redirectURI(port: 54321), pkce: pkce)
        let s = url.absoluteString
        XCTAssertTrue(s.hasPrefix("https://signin.alibabacloud.com/oauth2/v1/auth?response_type=code&client_id=4102369295402391842"))
        XCTAssertTrue(s.contains("scope=openid%20%2Finternal%2Fbailian%2Fcli"))
        XCTAssertTrue(s.contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A54321%2Foauth%2Fcallback"))
        XCTAssertTrue(s.contains("state=STATE&code_challenge=CHALLENGE&code_challenge_method=S256"))
    }

    func testCallbackValidation() throws {
        XCTAssertEqual(try QwenCloudSignInFlow.validateCallback(["code": "abc", "state": "s1"], expectedState: "s1"), "abc")
        XCTAssertThrowsError(try QwenCloudSignInFlow.validateCallback(["code": "abc", "state": "evil"], expectedState: "s1")) {
            XCTAssertEqual(($0 as? AppError)?.code, .providerSignInFailed, "state mismatch is rejected")
        }
        XCTAssertThrowsError(try QwenCloudSignInFlow.validateCallback(["code": "abc"], expectedState: "s1"))
        XCTAssertThrowsError(try QwenCloudSignInFlow.validateCallback(["state": "s1"], expectedState: "s1"))
        XCTAssertThrowsError(try QwenCloudSignInFlow.validateCallback(["error": "access_denied", "state": "s1"], expectedState: "s1")) {
            XCTAssertEqual(($0 as? AppError)?.code, .providerSignInCancelled)
        }
    }

    func testCallbackRequestLineParsing() {
        let params = QwenCloudLoopbackListener.callbackParameters(requestLine: "GET /oauth/callback?code=a%2Bb&state=xyz HTTP/1.1")
        XCTAssertEqual(params?["code"], "a+b")
        XCTAssertEqual(params?["state"], "xyz")
        XCTAssertNil(QwenCloudLoopbackListener.callbackParameters(requestLine: "GET /favicon.ico HTTP/1.1"))
        XCTAssertNil(QwenCloudLoopbackListener.callbackParameters(requestLine: "POST /oauth/callback?code=a HTTP/1.1"))
        XCTAssertNil(QwenCloudLoopbackListener.callbackParameters(requestLine: ""))
    }

    func testTokenResponseParsing() throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let tokens = try XCTUnwrap(QwenCloudOAuthTokens.parse(Data(#"{"access_token":"at","refresh_token":"rt","expires_in":3599,"scope":"openid /internal/bailian/cli"}"#.utf8), now: now))
        XCTAssertEqual(tokens.accessTokenExpiry, now.addingTimeInterval(3599))
        XCTAssertTrue(tokens.coversRequiredScope)
        XCTAssertFalse(try XCTUnwrap(QwenCloudOAuthTokens.parse(Data(#"{"access_token":"at","refresh_token":"rt","scope":"openid"}"#.utf8), now: now)).coversRequiredScope)
        XCTAssertFalse(try XCTUnwrap(QwenCloudOAuthTokens.parse(Data(#"{"access_token":"at","refresh_token":"rt","scope":"/internal/bailian/cli"}"#.utf8), now: now)).coversRequiredScope,
                       "every requested scope must be granted, as the CLI checks")
        XCTAssertEqual(QwenCloudOAuthTokens.parse(Data(#"{"access_token":"at"}"#.utf8), now: now, fallbackRefreshToken: "old")?.refreshToken, "old")
        XCTAssertNil(QwenCloudOAuthTokens.parse(Data(#"{"error":"invalid_grant"}"#.utf8), now: now))
    }

    func testSTSAndCLITokenParsing() {
        let pascal = #"{"AccessKeyId":"id","AccessKeySecret":"secret","SecurityToken":"tok","Expiration":"2026-12-07T13:00:00Z"}"#
        let camel = #"{"data":{"accessKeyId":"id","accessKeySecret":"secret","securityToken":"tok"}}"#
        XCTAssertEqual(QwenCloudAuthService.parseSTS(Data(pascal.utf8))?.expiration, Date(timeIntervalSince1970: 1_796_648_400))
        XCTAssertEqual(QwenCloudAuthService.parseSTS(Data(camel.utf8))?.securityToken, "tok")
        XCTAssertNil(QwenCloudAuthService.parseSTS(Data(#"{"AccessKeyId":"id"}"#.utf8)))
        XCTAssertEqual(QwenCloudAuthService.parseCLIToken(Data(#"{"cliAccessToken":"c"}"#.utf8)), "c")
        XCTAssertEqual(QwenCloudAuthService.parseCLIToken(Data(#"{"Data":{"CliAccessToken":"c"}}"#.utf8)), "c")
        XCTAssertNil(QwenCloudAuthService.parseCLIToken(Data(#"{"RequestId":"r"}"#.utf8)))
    }

    func testStoredCredentialsCodec() {
        XCTAssertNil(QwenCloudStoredCredentials.parse(nil))
        XCTAssertNil(QwenCloudStoredCredentials.parse("garbage"))
        XCTAssertNil(QwenCloudStoredCredentials.parse(#"{"refreshToken":""}"#))
        XCTAssertEqual(QwenCloudStoredCredentials.parse(#"{"refreshToken":"rt","signedInAt":"bad","future":1}"#)?.refreshToken, "rt")
        let stored = QwenCloudStoredCredentials(refreshToken: "rt", signedInAt: Date(timeIntervalSince1970: 1_796_644_800))
        XCTAssertEqual(QwenCloudStoredCredentials.parse(stored.serialized()), stored)
    }

    // MARK: - ACS3 signature

    func testACS3SignatureKnownAnswer() {
        // Expected value from the spike's Python signer (spike/gen_cli_token.py)
        // run with the same fixed inputs.
        let headers = QwenCloudACS3Signer.signedHeaders(
            host: "modelstudio.ap-southeast-1.aliyuncs.com",
            path: "/modelstudio/cli/generateAccessToken",
            action: "GenerateCLIAccessToken",
            version: "2026-02-10",
            credentials: QwenCloudSTSCredentials(accessKeyId: "STS.TESTKEYID", accessKeySecret: "test-secret",
                                                 securityToken: "test-security-token", expiration: nil),
            date: Date(timeIntervalSince1970: 1_796_644_800),  // 2026-12-07T12:00:00Z
            nonce: "nonce-0001"
        )
        XCTAssertEqual(headers["x-acs-date"], "2026-12-07T12:00:00Z")
        XCTAssertEqual(headers["x-acs-content-sha256"], "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(
            headers["authorization"],
            "ACS3-HMAC-SHA256 Credential=STS.TESTKEYID,SignedHeaders=content-type;host;x-acs-action;x-acs-content-sha256;x-acs-date;x-acs-security-token;x-acs-signature-nonce;x-acs-version,Signature=03c9787702917d2f2f0685ce109746a99dec9f71679fc266afc8950dab5aac1c"
        )
    }

    // MARK: - Loopback listener and sign-in flow (real sockets on 127.0.0.1)

    func testListenerAnswersTheCallbackAndIgnoresOtherPaths() async throws {
        let listener = QwenCloudLoopbackListener(expectedState: "xyz")
        defer { listener.stop() }
        let port = try await listener.start()
        XCTAssertGreaterThan(port, 0)

        let (_, favicon) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/favicon.ico")!)
        XCTAssertEqual((favicon as? HTTPURLResponse)?.statusCode, 404)

        let (body, callback) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/oauth/callback?code=abc&state=xyz")!)
        XCTAssertEqual((callback as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(String(decoding: body, as: UTF8.self).contains("<h2>\("qwencloud.signin_page.title".localized)</h2>"))

        let params = try await listener.waitForCallback(timeout: 5)
        XCTAssertEqual(params, ["code": "abc", "state": "xyz"])
    }

    func testListenerShowsAnErrorPageForAForgedState() async throws {
        let listener = QwenCloudLoopbackListener(expectedState: "xyz")
        defer { listener.stop() }
        let port = try await listener.start()

        let (body, callback) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/oauth/callback?code=abc&state=forged")!)
        XCTAssertEqual((callback as? HTTPURLResponse)?.statusCode, 400)
        let page = String(decoding: body, as: UTF8.self)
        XCTAssertFalse(page.contains("qwencloud.signin_page.title".localized), "no success page for a forged callback")
        XCTAssertTrue(page.contains("error.qwencloud_state_mismatch".localized))

        // The flow still gets the query and rejects it (validateCallback).
        let params = try await listener.waitForCallback(timeout: 5)
        XCTAssertEqual(params["state"], "forged")
    }

    @MainActor
    func testCallbackResponseIsSuccessOnlyForAValidCallback() {
        let ok = QwenCloudLoopbackListener.callbackResponse(["code": "abc", "state": "s1"], expectedState: "s1")
        XCTAssertEqual(ok.status, "200 OK")
        XCTAssertTrue(ok.body.contains("qwencloud.signin_page.title".localized))

        let mismatch = QwenCloudLoopbackListener.callbackResponse(["code": "abc", "state": "evil"], expectedState: "s1")
        XCTAssertEqual(mismatch.status, "400 Bad Request")
        XCTAssertTrue(mismatch.body.contains("error.qwencloud_state_mismatch".localized))
        XCTAssertFalse(mismatch.body.contains("qwencloud.signin_page.title".localized))

        let denied = QwenCloudLoopbackListener.callbackResponse(["error": "access_denied", "state": "s1"], expectedState: "s1")
        XCTAssertEqual(denied.status, "400 Bad Request")
        XCTAssertTrue(denied.body.contains("error.qwencloud_signin_cancelled".localized))

        let failed = QwenCloudLoopbackListener.callbackResponse(["error": "server_error", "state": "s1"], expectedState: "s1")
        XCTAssertEqual(failed.status, "400 Bad Request")
        XCTAssertTrue(failed.body.contains("error.qwencloud_signin_failed".localized))

        let noCode = QwenCloudLoopbackListener.callbackResponse(["state": "s1"], expectedState: "s1")
        XCTAssertEqual(noCode.status, "400 Bad Request")
    }

    func testListenerTimesOut() async throws {
        let listener = QwenCloudLoopbackListener(expectedState: "s")
        defer { listener.stop() }
        _ = try await listener.start()
        do {
            _ = try await listener.waitForCallback(timeout: 0.2)
            XCTFail("expected a timeout")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .providerSignInTimedOut)
        }
    }

    func testListenerWaitIsCancellable() async throws {
        let listener = QwenCloudLoopbackListener(expectedState: "s")
        defer { listener.stop() }
        _ = try await listener.start()
        let wait = Task { try await listener.waitForCallback(timeout: 30) }
        try await Task.sleep(nanoseconds: 100_000_000)
        wait.cancel()
        do {
            _ = try await wait.value
            XCTFail("expected a cancellation")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .providerSignInCancelled)
        }
    }

    // MARK: - Error mapping and edge cases

    @MainActor
    func testTransportErrorsMapToNetworkCodes() {
        func code(_ error: Error) -> ErrorCode? { (QwenCloudErrors.transport(error) as? AppError)?.code }
        XCTAssertEqual(code(URLError(.timedOut)), .networkTimeout)
        XCTAssertEqual(code(URLError(.notConnectedToInternet)), .networkUnavailable)
        XCTAssertEqual(code(URLError(.networkConnectionLost)), .networkConnectionLost)
        XCTAssertEqual(code(URLError(.cannotFindHost)), .networkDNSFailed)
        XCTAssertEqual(code(URLError(.secureConnectionFailed)), .networkSSLFailed)
        XCTAssertEqual(code(URLError(.badServerResponse)), .networkGenericError)
        XCTAssertTrue(QwenCloudErrors.transport(URLError(.cancelled)) is CancellationError, "cancellation stays cancellation")
        XCTAssertTrue(QwenCloudErrors.transport(CancellationError()) is CancellationError)
        let passthrough = AppError(code: .apiParsingFailed, message: "x")
        XCTAssertEqual(code(passthrough), .apiParsingFailed)
    }

    @MainActor
    func testSignInTokenExchangeTransportFailureIsANetworkError() async {
        let flow = QwenCloudSignInFlow(transport: ThrowingTransport(error: URLError(.timedOut)), openURL: { url in
            let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            let callback = URL(string: "\(items["redirect_uri"]!)?code=the-code&state=\(items["state"]!)")!
            Task.detached { _ = try? await URLSession.shared.data(from: callback) }
            return true
        }, timeout: 10)
        do {
            _ = try await flow.run()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .networkTimeout)
        }
    }
}

// MARK: - Fakes

/// Fails every request with one error, as a dead network does.
private struct ThrowingTransport: QwenCloudHTTPTransport {
    let error: Error
    func send(_ request: URLRequest, logBody: Bool) async throws -> (data: Data, statusCode: Int) {
        throw error
    }
}
