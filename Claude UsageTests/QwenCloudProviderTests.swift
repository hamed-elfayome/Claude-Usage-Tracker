import XCTest
@testable import Claude_Usage

/// QwenCloud provider: gateway envelope and tolerant DTO decoding (fixtures
/// from the live spike of 2026-12-07), usage mapping, the PKCE / ACS3 crypto,
/// the sign-in callback checks, and the token chain (refresh-token rotation,
/// caching, NotLogined retry) against a fake transport.
final class QwenCloudProviderTests: XCTestCase {

    // MARK: - Fixtures (payloads from the research note "Spike results")

    private let liveUsage = """
    {"per1MonthPercentage": 0.014315590481502499,
     "per1MonthUsedCredits": 1145.2472385202,
     "per1MonthTotalCredits": 80000.0,
     "per1MonthResetTime": 1799424000000}
    """

    private let legacyUsage = """
    {"per5HourPercentage": 0.25, "per5HourResetTime": 1799424000000,
     "per1WeekPercentage": 0.5, "per1WeekResetTime": 1799900000000}
    """

    /// Live shape and values, except `startTime`: the research note records the
    /// purchase day (Dec 7, UTC+8) but not the field's value, so it is synthetic.
    private let liveSubscription = """
    {"instanceCode": "sfm_tokenplansolo_public_intl-sg-xyz", "specCode": "standard", "remainingDays": 31,
     "startTime": 1796572800000, "endTime": 1799424000000, "autoRenewFlag": false, "status": "VALID"}
    """

    private let liveQuotaConfig = """
    {"lite": {"five_hour": 700, "monthly": 20000}, "essential": {"five_hour": 1800, "monthly": 45000},
     "standard": {"five_hour": 3000, "monthly": 80000}, "pro": {"five_hour": 12000, "monthly": 200000},
     "addon_quota": {"extrabundle": 20000}}
    """

    private let notLoginedEnvelope = """
    {"code":"200","data":{"success":false,"httpStatus":200,"errorCode":"BailianGateway.Login.NotLogined",
     "errorMsg":"BailianGateway.Login.NotLogined"},"successResponse":true}
    """

    private func envelope(_ payload: String) -> String {
        """
        {"code":"200","data":{"success":true,"DataV2":{"data":{"success":true,"data":\(payload)}}},"successResponse":true}
        """
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private let reset = Date(timeIntervalSince1970: 1_799_424_000)  // 2027-01-08T16:00Z = Jan 9 00:00 UTC+8

    // MARK: - Usage decoding

    func testDecodesLiveMonthlyPayload() throws {
        let usage = try decode(QwenCloudUsageResponse.self, liveUsage)
        XCTAssertEqual(usage.windows.count, 1)
        let monthly = try XCTUnwrap(usage.window(count: 1, unit: .month))
        XCTAssertEqual(monthly.usedFraction ?? -1, 0.014315590481502499, accuracy: 1e-12)
        XCTAssertEqual(monthly.usedCredits ?? -1, 1145.2472385202, accuracy: 1e-9)
        XCTAssertEqual(monthly.totalCredits, 80000)
        XCTAssertEqual(monthly.resetTime, reset)
    }

    func testDecodesLegacyFiveHourAndWeeklyWindows() throws {
        let usage = try decode(QwenCloudUsageResponse.self, legacyUsage)
        XCTAssertEqual(usage.windows.map(\.unit), [.hour, .week], "sorted shortest first")
        XCTAssertEqual(usage.window(count: 5, unit: .hour)?.usedFraction, 0.25)
        XCTAssertEqual(usage.window(count: 1, unit: .week)?.usedFraction, 0.5)
    }

    func testMalformedAndUnknownFieldsNeverFailTheResponse() throws {
        let json = """
        {"per1MonthPercentage": "0.5", "per1MonthResetTime": "not a date", "per1MonthUsedCredits": {"x": 1},
         "per1YearPercentage": 0.9, "perMonthPercentage": 0.9, "per0DayPercentage": 0.9,
         "somethingNew": [1, 2], "hasQuotaData": true}
        """
        let usage = try decode(QwenCloudUsageResponse.self, json)
        XCTAssertEqual(usage.windows.count, 1, "unknown units and malformed keys are skipped")
        let monthly = try XCTUnwrap(usage.window(count: 1, unit: .month))
        XCTAssertEqual(monthly.usedFraction, 0.5, "numeric strings are accepted")
        XCTAssertNil(monthly.resetTime)
        XCTAssertNil(monthly.usedCredits)
        XCTAssertEqual(usage.hasQuotaData, true)
    }

    func testEpochZeroResetIsMissing() throws {
        let usage = try decode(QwenCloudUsageResponse.self, #"{"per1MonthPercentage": 0.1, "per1MonthResetTime": 0}"#)
        XCTAssertNil(usage.window(count: 1, unit: .month)?.resetTime)
    }

    func testEmptyPayloadDecodesToNoWindows() throws {
        XCTAssertTrue(try decode(QwenCloudUsageResponse.self, "{}").windows.isEmpty)
    }

    func testDecodesSubscriptionQuotaConfigAndAddons() throws {
        let sub = try decode(QwenCloudSubscription.self, liveSubscription)
        XCTAssertEqual(sub.specCode, "standard")
        XCTAssertEqual(sub.status, "VALID")
        XCTAssertEqual(sub.remainingDays, 31)
        XCTAssertEqual(sub.endTime, reset)
        XCTAssertEqual(sub.autoRenew, false)

        let config = try decode(QwenCloudQuotaConfig.self, liveQuotaConfig)
        XCTAssertEqual(config.limit(specCode: "Standard", window: "monthly"), 80000)
        XCTAssertEqual(config.limit(specCode: "pro", window: "five_hour"), 12000)
        XCTAssertNil(config.limit(specCode: "ultra", window: "monthly"), "unknown tier passes as nil")

        let addons = try decode(QwenCloudAddonList.self, """
        {"total": 3, "pageSize": 10, "pageNum": 1, "items": [
          {"addonTier": "extrabundle", "remainingCredits": 1500, "totalCredits": 20000, "status": "VALID"},
          "garbage",
          {"remainingCredits": "250.5"}]}
        """)
        XCTAssertEqual(addons.items.count, 2, "one bad item does not drop the others")
        XCTAssertEqual(addons.total, 3)
        XCTAssertEqual(addons.pageSize, 10)
        XCTAssertEqual(addons.pageNum, 1)
        XCTAssertEqual(try decode(QwenCloudAddonList.self, #"{"total":0,"pageSize":10,"pageNum":1,"items":[]}"#).items, [])
    }

    func testMalformedSubscriptionFieldsDegradeToNil() throws {
        let sub = try decode(QwenCloudSubscription.self, #"{"specCode": 7, "status": "SOMETHING_NEW", "remainingDays": "x"}"#)
        XCTAssertNil(sub.specCode)
        XCTAssertEqual(sub.status, "SOMETHING_NEW", "unknown states pass through")
        XCTAssertNil(sub.remainingDays)
    }

    // MARK: - Gateway envelope

    func testEnvelopeExtractsPayload() throws {
        guard case .payload(let data) = QwenCloudAPIService.parseEnvelope(Data(envelope(liveUsage).utf8)) else {
            return XCTFail("expected a payload")
        }
        XCTAssertEqual(try JSONDecoder().decode(QwenCloudUsageResponse.self, from: data).windows.count, 1)
    }

    func testEnvelopeRecognizesNotLogined() {
        XCTAssertEqual(QwenCloudAPIService.parseEnvelope(Data(notLoginedEnvelope.utf8)), .notLoggedIn)
        let nested = #"{"data":{"DataV2":{"data":{"success":false,"code":"ConsoleNeedLogin"}}}}"#
        XCTAssertEqual(QwenCloudAPIService.parseEnvelope(Data(nested.utf8)), .notLoggedIn)
    }

    func testEnvelopeFailures() {
        let failed = #"{"data":{"success":false,"errorCode":"Throttling"}}"#
        guard case .failure = QwenCloudAPIService.parseEnvelope(Data(failed.utf8)) else { return XCTFail() }
        guard case .failure = QwenCloudAPIService.parseEnvelope(Data(#"{"data":{"DataV2":{}}}"#.utf8)) else { return XCTFail() }
        guard case .failure = QwenCloudAPIService.parseEnvelope(Data("<html>".utf8)) else { return XCTFail() }
    }

    func testGatewayRequestShape() throws {
        let request = QwenCloudAPIService.request(api: .usage, cliToken: "cli-token")
        let url = try XCTUnwrap(request.url?.absoluteString)
        XCTAssertTrue(url.hasPrefix("https://bailian-singapore-cs.alibabacloud.com/cli/api.json?"))
        XCTAssertTrue(url.contains("action=IntlBroadScopeAspnGateway"))
        XCTAssertTrue(url.contains("api=zeldaHttp.apikeyMgr.%2Ftokenplan%2Fpersonal%2Fapi%2Fv2%2Fusage"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer cli-token")

        let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        let form = Dictionary(uniqueKeysWithValues: body.split(separator: "&").map { pair -> (String, String) in
            let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
            return (kv[0], kv[1].removingPercentEncoding ?? "")
        })
        XCTAssertEqual(form["region"], "ap-southeast-1")
        let params = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(form["params"]).utf8)) as? [String: Any])
        XCTAssertEqual(params["Api"] as? String, QwenCloudAPI.usage.rawValue)
        XCTAssertEqual(params["V"] as? String, "1.0")
        let cornerstone = (params["Data"] as? [String: Any])?["cornerstoneParam"] as? [String: Any]
        XCTAssertEqual(cornerstone?["consoleSite"] as? String, "BAILIAN_ALIYUN")
        XCTAssertEqual(cornerstone?["switchUserType"] as? Int, 3)
    }

    // MARK: - Mapping

    private func snapshot(usage: String? = nil, subscription: String? = nil, quotaConfig: String? = nil,
                          addons: QwenCloudAddonList? = nil) throws -> QwenCloudSnapshot {
        QwenCloudSnapshot(
            usage: try decode(QwenCloudUsageResponse.self, usage ?? liveUsage),
            subscription: try subscription.map { try decode(QwenCloudSubscription.self, $0) },
            quotaConfig: try quotaConfig.map { try decode(QwenCloudQuotaConfig.self, $0) },
            addons: addons
        )
    }

    func testMonthlyWindowMapsToTheLongSlotWithoutSession() throws {
        let now = Date(timeIntervalSince1970: 1_796_700_000)
        let usage = QwenCloudUsageMapper.mapToUsage(try snapshot(subscription: liveSubscription), now: now)
        XCTAssertFalse(usage.hasSessionLimit)
        XCTAssertTrue(usage.hasWeeklyLimit)
        XCTAssertEqual(usage.weeklyPercentage, 1.4315590481502499, accuracy: 1e-9)
        XCTAssertEqual(usage.weeklyResetTime, reset)
        XCTAssertTrue(usage.weeklyResetKnown)
        XCTAssertEqual(usage.sessionResetTime, reset, "no session window: its reset stays put")
        XCTAssertFalse(usage.sessionResetKnown, "no session window: no session reset to show or log")
        XCTAssertEqual(usage.planType, "Standard")
        XCTAssertNil(usage.creditsBalance, "no Credit Packs: no credits row")
        XCTAssertEqual(usage.sessionTokensUsed, 0)
        XCTAssertEqual(usage.sessionLimit, 0)
        XCTAssertEqual(usage.weeklyTokensUsed, 0)
        XCTAssertEqual(usage.weeklyLimit, 0)
    }

    func testMonthLengthFollowsTheSubscriptionOrTheCalendar() throws {
        // First month: subscription 2026-12-07 → reset 2027-01-08T16:00Z (32 days).
        let sub = try decode(QwenCloudSubscription.self, liveSubscription)
        XCTAssertEqual(QwenCloudUsageMapper.monthLength(endingAt: reset, subscription: sub), 1_799_424_000 - 1_796_572_800)
        // Later months: one calendar month in UTC+8 (Dec 9 → Jan 9 = 31 days).
        XCTAssertEqual(QwenCloudUsageMapper.monthLength(endingAt: reset, subscription: nil), 31 * 24 * 3600)
        // A subscription spanning many months is not this month.
        let long = QwenCloudSubscription(startTime: reset.addingTimeInterval(-200 * 86400), endTime: reset)
        XCTAssertEqual(QwenCloudUsageMapper.monthLength(endingAt: reset, subscription: long), 31 * 24 * 3600)
    }

    func testMappedUsageCarriesTheCreditAllowance() throws {
        let usage = QwenCloudUsageMapper.mapToUsage(try snapshot())
        XCTAssertEqual(usage.weeklyCreditsUsed ?? -1, 1145.2472385202, accuracy: 1e-9)
        XCTAssertEqual(usage.weeklyCreditsLimit, 80000)

        // Total from quota-config when the payload has only the fraction.
        let viaConfig = QwenCloudUsageMapper.mapToUsage(try snapshot(
            usage: #"{"per1MonthPercentage": 0.25}"#, subscription: #"{"specCode": "lite"}"#, quotaConfig: liveQuotaConfig))
        XCTAssertEqual(viaConfig.weeklyCreditsUsed, 5000)
        XCTAssertEqual(viaConfig.weeklyCreditsLimit, 20000)

        // No total anywhere: no credits line.
        let unknown = QwenCloudUsageMapper.mapToUsage(try snapshot(usage: #"{"per1MonthPercentage": 0.25}"#))
        XCTAssertNil(unknown.weeklyCreditsUsed)
        XCTAssertNil(unknown.weeklyCreditsLimit)
    }

    func testMappedUsageCarriesTheMonthLength() throws {
        let usage = QwenCloudUsageMapper.mapToUsage(try snapshot(), now: Date(timeIntervalSince1970: 1_796_700_000))
        XCTAssertEqual(usage.weeklyPeriodDuration, 31 * 24 * 3600)
    }

    func testFractionIsClamped() throws {
        for (fraction, expected) in [(0.0, 0.0), (1.0, 100.0), (1.7, 100.0), (-0.2, 0.0)] {
            let usage = QwenCloudUsageMapper.mapToUsage(try snapshot(usage: #"{"per1MonthPercentage": \#(fraction)}"#))
            XCTAssertEqual(usage.weeklyPercentage, expected, "fraction \(fraction)")
        }
    }

    func testCreditsFallBackWhenTheFractionIsMissing() throws {
        // Absolute fields first.
        let absolute = QwenCloudUsageMapper.mapToUsage(try snapshot(
            usage: #"{"per1MonthUsedCredits": 20000, "per1MonthTotalCredits": 80000}"#))
        XCTAssertEqual(absolute.weeklyPercentage, 25)

        // No total in the payload: quota-config for the subscription's tier.
        let viaConfig = try snapshot(usage: #"{"per1MonthUsedCredits": 4500}"#,
                                     subscription: #"{"specCode": "essential"}"#, quotaConfig: liveQuotaConfig)
        XCTAssertEqual(QwenCloudUsageMapper.mapToUsage(viaConfig).weeklyPercentage, 10)
        let credits = QwenCloudUsageMapper.credits(try XCTUnwrap(viaConfig.usage.window(count: 1, unit: .month)),
                                                   specCode: "essential", quotaConfig: viaConfig.quotaConfig)
        XCTAssertEqual(credits.total, 45000)

        // Nothing to divide by: 0, not a crash or a made-up figure.
        XCTAssertEqual(QwenCloudUsageMapper.mapToUsage(try snapshot(usage: #"{"per1MonthUsedCredits": 4500}"#)).weeklyPercentage, 0)
    }

    func testAbsoluteTotalIsPreferredOverQuotaConfig() throws {
        let window = try XCTUnwrap(try decode(QwenCloudUsageResponse.self, liveUsage).window(count: 1, unit: .month))
        let config = try decode(QwenCloudQuotaConfig.self, #"{"standard": {"monthly": 1}}"#)
        XCTAssertEqual(QwenCloudUsageMapper.credits(window, specCode: "standard", quotaConfig: config).total, 80000)
    }

    func testCreditPacksSumRemainingCredits() {
        let addons = QwenCloudAddonList(items: [
            QwenCloudAddon(remainingCredits: 1500, status: "VALID"),
            QwenCloudAddon(remainingCredits: 250.5),
            QwenCloudAddon(remainingCredits: 9999, status: "EXPIRED"),
            QwenCloudAddon(remainingCredits: nil),
        ])
        XCTAssertEqual(QwenCloudUsageMapper.creditPackBalance(addons), 1750.5)
        XCTAssertNil(QwenCloudUsageMapper.creditPackBalance(QwenCloudAddonList(items: [])))
        XCTAssertNil(QwenCloudUsageMapper.creditPackBalance(nil), "failed side call: no row")
    }

    func testMissingResetKeepsThePreviousFutureReset() throws {
        let now = Date(timeIntervalSince1970: 1_796_700_000)
        var previous = ClaudeUsage.empty
        previous.weeklyResetTime = reset
        let noReset = try snapshot(usage: #"{"per1MonthPercentage": 0.2}"#)
        let kept = QwenCloudUsageMapper.mapToUsage(noReset, previous: previous, now: now)
        XCTAssertEqual(kept.weeklyResetTime, reset)
        XCTAssertTrue(kept.weeklyResetKnown)

        // A previous reset that was itself a placeholder is not carried over as real.
        previous.weeklyResetKnown = false
        XCTAssertFalse(QwenCloudUsageMapper.mapToUsage(noReset, previous: previous, now: now).weeklyResetKnown)

        // Without a usable previous reset: an unknown placeholder, never shown or paced (#391).
        previous.weeklyResetKnown = true
        previous.weeklyResetTime = now.addingTimeInterval(-60)
        let unknown = QwenCloudUsageMapper.mapToUsage(noReset, previous: previous, now: now)
        XCTAssertFalse(unknown.weeklyResetKnown)
        XCTAssertNil(unknown.knownWeeklyResetTime)
        XCTAssertEqual(unknown.weeklyResetTime, now.addingTimeInterval(30 * 86400), "stable inputs → stable placeholder")
    }

    func testLegacyWindowsWithoutResetsAreUnknown() throws {
        let usage = QwenCloudUsageMapper.mapToUsage(
            try snapshot(usage: #"{"per5HourPercentage": 0.25, "per1WeekPercentage": 0.5}"#))
        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertFalse(usage.sessionResetKnown)
        XCTAssertFalse(usage.weeklyResetKnown)
    }

    func testLegacyWindowsMapToSessionAndWeekly() throws {
        let usage = QwenCloudUsageMapper.mapToUsage(try snapshot(usage: legacyUsage))
        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertTrue(usage.hasWeeklyLimit)
        XCTAssertEqual(usage.sessionPercentage, 25)
        XCTAssertEqual(usage.weeklyPercentage, 50)
        XCTAssertNil(usage.weeklyWindowLength, "a real week keeps the default length")
    }

    func testNoWindowsReportsNoLimits() throws {
        let usage = QwenCloudUsageMapper.mapToUsage(try snapshot(usage: "{}"))
        XCTAssertFalse(usage.hasSessionLimit)
        XCTAssertFalse(usage.hasWeeklyLimit)
    }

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

    // MARK: - Token chain (fake transport)

    @MainActor
    func testFirstChainRotatesAndPersistsTheRefreshToken() async throws {
        let env = ChainEnvironment()
        let token = try await env.auth.cliAccessToken(profileId: env.profileId)
        XCTAssertEqual(token, "cli-1")
        XCTAssertEqual(env.transport.count(.token), 1)
        XCTAssertEqual(env.transport.lastRefreshTokenSent, "rt-0")
        XCTAssertEqual(QwenCloudStoredCredentials.parse(env.store.json)?.refreshToken, "rt-1", "rotated token written back")
        XCTAssertNotNil(QwenCloudStoredCredentials.parse(env.store.json)?.lastRefreshAt)

        // Cached: no more requests.
        _ = try await env.auth.cliAccessToken(profileId: env.profileId)
        XCTAssertEqual(env.transport.requests.count, 3)
    }

    @MainActor
    func testForcedChainUsesTheNewestRefreshTokenEvenIfTheStoreIsStale() async throws {
        let env = ChainEnvironment()
        _ = try await env.auth.cliAccessToken(profileId: env.profileId)
        env.store.json = #"{"refreshToken":"rt-0"}"#  // a stale snapshot written back by someone else
        let token = try await env.auth.cliAccessToken(profileId: env.profileId, forceRefresh: true)
        XCTAssertEqual(env.transport.lastRefreshTokenSent, "rt-1", "never resend a rotated-away token")
        XCTAssertEqual(token, "cli-2")
        XCTAssertEqual(QwenCloudStoredCredentials.parse(env.store.json)?.refreshToken, "rt-2")
    }

    @MainActor
    func testConcurrentCallersShareOneChain() async throws {
        let env = ChainEnvironment()
        async let a = env.auth.cliAccessToken(profileId: env.profileId)
        async let b = env.auth.cliAccessToken(profileId: env.profileId)
        let (ta, tb) = try await (a, b)
        XCTAssertEqual(ta, tb)
        XCTAssertEqual(env.transport.count(.token), 1, "two refreshes would reuse a rotating token")
    }

    @MainActor
    func testFreshSignInSkipsTheRefreshUntilTheAccessTokenExpires() async throws {
        let env = ChainEnvironment(stored: nil)
        let tokens = QwenCloudOAuthTokens(accessToken: "at-signin", refreshToken: "rt-signin",
                                          accessTokenExpiry: env.clock.now.addingTimeInterval(3599), scope: nil)
        try env.auth.completeSignIn(tokens, profileId: env.profileId)
        XCTAssertEqual(QwenCloudStoredCredentials.parse(env.store.json)?.refreshToken, "rt-signin")

        _ = try await env.auth.cliAccessToken(profileId: env.profileId)
        XCTAssertEqual(env.transport.count(.token), 0, "the sign-in's access token is still fresh")
        XCTAssertEqual(env.transport.lastBearer(.exchange), "at-signin")

        // An hour later the cached cli token still serves (it has no expiry) ...
        env.clock.now = env.clock.now.addingTimeInterval(2 * 3600)
        _ = try await env.auth.cliAccessToken(profileId: env.profileId)
        XCTAssertEqual(env.transport.count(.token), 0)
        // ... until it is dropped; then the expired access token is refreshed first.
        env.auth.invalidateCLIToken(profileId: env.profileId)
        _ = try await env.auth.cliAccessToken(profileId: env.profileId)
        XCTAssertEqual(env.transport.count(.token), 1)
        XCTAssertEqual(env.transport.lastRefreshTokenSent, "rt-signin")
    }

    @MainActor
    func testRejectedRefreshIsAuthExpired() async {
        let env = ChainEnvironment()
        env.transport.tokenStatus = 400
        do {
            _ = try await env.auth.cliAccessToken(profileId: env.profileId)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .providerAuthExpired)
            XCTAssertEqual(QwenCloudStoredCredentials.parse(env.store.json)?.refreshToken, "rt-0", "sign-in kept for a retry")
        }
    }

    @MainActor
    func testServerErrorOnRefreshIsRecoverable() async {
        let env = ChainEnvironment()
        env.transport.tokenStatus = 503
        do {
            _ = try await env.auth.cliAccessToken(profileId: env.profileId)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .providerAuthRefreshFailed)
        }
    }

    @MainActor
    func testNoSignInIsCredentialsNotFound() async {
        let env = ChainEnvironment(stored: nil)
        do {
            _ = try await env.auth.cliAccessToken(profileId: env.profileId)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .providerCredentialsNotFound)
            XCTAssertTrue(env.transport.requests.isEmpty)
        }
    }

    @MainActor
    func testSignOutDeletesAndRevokes() async throws {
        let env = ChainEnvironment()
        _ = try await env.auth.cliAccessToken(profileId: env.profileId)
        await env.auth.signOut(profileId: env.profileId)?.value
        XCTAssertNil(env.store.json, "nil deletes the Keychain item")
        XCTAssertEqual(env.transport.count(.revoke), 1)
        XCTAssertNil(env.auth.cachedState(profileId: env.profileId))
    }

    @MainActor
    func testRevokeSendsWhatTheCLISends() async throws {
        let env = ChainEnvironment()
        await env.auth.signOut(profileId: env.profileId)?.value
        let revoke = try XCTUnwrap(env.transport.requests.last)
        XCTAssertEqual(String(decoding: try XCTUnwrap(revoke.httpBody), as: UTF8.self),
                       "client_id=4102369295402391842&token=rt-0")
    }

    @MainActor
    func testRejectedAccessTokenIsRefreshedBeforeGivingUp() async throws {
        let env = ChainEnvironment(stored: nil)
        try env.auth.completeSignIn(QwenCloudOAuthTokens(accessToken: "at-revoked", refreshToken: "rt-0",
                                                         accessTokenExpiry: env.clock.now.addingTimeInterval(3000), scope: nil),
                                    profileId: env.profileId)
        env.transport.exchangeFailures = 1
        let token = try await env.auth.cliAccessToken(profileId: env.profileId)
        XCTAssertEqual(token, "cli-1")
        XCTAssertEqual(env.transport.count(.token), 1, "one refresh after the exchange refused the cached access token")
        XCTAssertEqual(env.transport.lastBearer(.exchange), "at-1")
    }

    @MainActor
    func testRefusedSTSKeysAreNotReused() async throws {
        let env = ChainEnvironment()
        env.transport.cliTokenStatus = 403
        do {
            _ = try await env.auth.cliAccessToken(profileId: env.profileId)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .providerAuthRefreshFailed)
        }
        XCTAssertNil(env.auth.cachedState(profileId: env.profileId)?.sts)
        env.transport.cliTokenStatus = 200
        _ = try await env.auth.cliAccessToken(profileId: env.profileId)
        XCTAssertEqual(env.transport.count(.exchange), 2, "fresh STS keys for the next attempt")
        XCTAssertEqual(env.transport.count(.token), 1, "the access token was still good")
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

    @MainActor
    func testSignInFlowEndToEnd() async throws {
        let transport = FakeTransport(clock: FakeClock())
        var opened: URLComponents?
        let flow = QwenCloudSignInFlow(transport: transport, openURL: { url in
            // Play the browser: follow the redirect the sign-in page would send.
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            opened = components
            let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            let callback = URL(string: "\(items["redirect_uri"]!)?code=the-code&state=\(items["state"]!)")!
            Task.detached { _ = try? await URLSession.shared.data(from: callback) }
            return true
        }, timeout: 10)

        let tokens = try await flow.run()
        XCTAssertEqual(tokens.refreshToken, "rt-1")

        let query = Dictionary(uniqueKeysWithValues: (try XCTUnwrap(opened).queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let exchange = try XCTUnwrap(transport.requests.last)
        let form = Dictionary(uniqueKeysWithValues: String(decoding: try XCTUnwrap(exchange.httpBody), as: UTF8.self)
            .split(separator: "&").map { pair -> (String, String) in
                let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                return (kv[0], kv[1].removingPercentEncoding ?? "")
            })
        XCTAssertEqual(form["grant_type"], "authorization_code")
        XCTAssertEqual(form["code"], "the-code")
        XCTAssertEqual(form["redirect_uri"], query["redirect_uri"], "redirect_uri must match byte for byte")
        XCTAssertEqual(QwenCloudPKCE.challenge(for: try XCTUnwrap(form["code_verifier"])), query["code_challenge"])
    }

    @MainActor
    func testSignInFlowRejectsAForgedState() async {
        let transport = FakeTransport(clock: FakeClock())
        let flow = QwenCloudSignInFlow(transport: transport, openURL: { url in
            let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            let callback = URL(string: "\(items["redirect_uri"]!)?code=the-code&state=forged")!
            Task.detached { _ = try? await URLSession.shared.data(from: callback) }
            return true
        }, timeout: 10)
        do {
            _ = try await flow.run()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .providerSignInFailed)
            XCTAssertTrue(transport.requests.isEmpty, "no code exchange after a state mismatch")
        }
    }

    @MainActor
    func testGenerateCLITokenIsSigned() async throws {
        let env = ChainEnvironment()
        _ = try await env.auth.cliAccessToken(profileId: env.profileId)
        let request = try XCTUnwrap(env.transport.requests.first { $0.url?.host == QwenCloudEndpoints.modelStudioHost })
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-acs-action"), "GenerateCLIAccessToken")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-acs-security-token"), "sts-token")
        XCTAssertTrue(request.value(forHTTPHeaderField: "authorization")?.hasPrefix("ACS3-HMAC-SHA256 Credential=STS.id,") ?? false)
    }

    // MARK: - Provider: NotLogined retry and side calls

    @MainActor
    func testNotLoginedRefreshesOnceAndRetries() async throws {
        let env = ChainEnvironment()
        env.transport.notLoginedTokens = ["cli-1"]
        let snapshot = try await env.provider.fetchSnapshot(for: env.profile)
        XCTAssertEqual(snapshot.usage.window(count: 1, unit: .month)?.totalCredits, 80000)
        XCTAssertEqual(env.transport.count(.token), 2, "one forced chain after NotLogined")
        XCTAssertEqual(env.transport.lastGatewayBearer, "cli-2")
    }

    @MainActor
    func testPersistentNotLoginedIsAuthExpired() async {
        let env = ChainEnvironment()
        env.transport.notLoginedTokens = ["cli-1", "cli-2", "cli-3"]
        do {
            _ = try await env.provider.fetchSnapshot(for: env.profile)
            XCTFail("expected an error")
        } catch {
            let appError = error as? AppError
            XCTAssertEqual(appError?.code, .providerAuthExpired)
            XCTAssertEqual(appError?.recoverySuggestion, "error.qwencloud_auth_expired.suggestion".localized)
            XCTAssertEqual(env.transport.count(.token), 2, "retried exactly once")
        }
    }

    @MainActor
    func testSideCallFailuresLeaveFieldsNil() async throws {
        let env = ChainEnvironment()
        env.transport.failingAPIs = [.subscription: 500, .quotaConfig: -1]  // -1: NotLogined for that call only
        let snapshot = try await env.provider.fetchSnapshot(for: env.profile)
        XCTAssertNil(snapshot.subscription)
        XCTAssertNil(snapshot.quotaConfig)
        XCTAssertNotNil(snapshot.addons)
        XCTAssertEqual(env.transport.count(.token), 1, "a side call never triggers a refresh")

        let usage = try await env.provider.fetchUsage(for: env.profile)
        XCTAssertNil(usage.planType)
        XCTAssertEqual(usage.weeklyPercentage, 1.4315590481502499, accuracy: 1e-9)
    }

    @MainActor
    func testFullSnapshotMapsPlanAndCredits() async throws {
        let env = ChainEnvironment()
        env.transport.addonPayload = #"{"total":1,"pageSize":10,"pageNum":1,"items":[{"remainingCredits":1200,"totalCredits":20000,"status":"VALID"}]}"#
        let usage = try await env.provider.fetchUsage(for: env.profile)
        XCTAssertEqual(usage.planType, "Standard")
        XCTAssertEqual(usage.creditsBalance, 1200)
        XCTAssertFalse(usage.hasSessionLimit)
    }

    @MainActor
    func testUsageCallFailureIsAnError() async {
        let env = ChainEnvironment()
        env.transport.failingAPIs = [.usage: 500]
        do {
            _ = try await env.provider.fetchSnapshot(for: env.profile)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .apiServerError)
        }
    }

    @MainActor
    func testSettingsSummaryLines() throws {
        let lines = QwenCloudAccountView.summaryLines(try snapshot(subscription: liveSubscription))
        XCTAssertEqual(lines.count, 3, "plan, monthly usage with credits, reset")
        XCTAssertTrue(lines[0].contains("Standard"))
        XCTAssertTrue(lines[1].contains("1.4"))
    }

    // MARK: - Error mapping and edge cases

    @MainActor
    func testAddonListPaginationMetadata() throws {
        let page = try decode(QwenCloudAddonList.self, """
        {"total": "150", "pageSize": 100, "pageNum": 1, "items": [{"remainingCredits": 10}, {"remainingCredits": 5}]}
        """)
        XCTAssertEqual(page.total, 150, "numeric strings are accepted")
        XCTAssertTrue(page.isTruncated, "150 packs reported, 2 read")

        let complete = try decode(QwenCloudAddonList.self, #"{"total":2,"items":[{"remainingCredits":1},{"remainingCredits":2}]}"#)
        XCTAssertFalse(complete.isTruncated)

        let noTotal = try decode(QwenCloudAddonList.self, #"{"total":"lots","pageSize":null,"items":[{"remainingCredits":1}]}"#)
        XCTAssertNil(noTotal.total, "a malformed total degrades to nil")
        XCTAssertNil(noTotal.pageSize)
        XCTAssertFalse(noTotal.isTruncated, "unknown total is never reported as truncated")
        XCTAssertEqual(noTotal.items.count, 1)
    }

    @MainActor
    func testAddonListRequestAsksForOneLargePage() throws {
        func data(_ api: QwenCloudAPI) throws -> [String: Any] {
            let request = QwenCloudAPIService.request(api: api, cliToken: "t", data: api.requestData)
            let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
            let params = try XCTUnwrap(body.split(separator: "&").first { $0.hasPrefix("params=") })
            let json = try XCTUnwrap(String(params.dropFirst("params=".count)).removingPercentEncoding)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            return try XCTUnwrap(object["Data"] as? [String: Any])
        }
        let addon = try data(.addonList)
        XCTAssertEqual(addon["pageNum"] as? Int, 1)
        XCTAssertEqual(addon["pageSize"] as? Int, QwenCloudAPI.addonPageSize)
        XCTAssertNotNil(addon["cornerstoneParam"])
        let usage = try data(.usage)
        XCTAssertNil(usage["pageSize"], "only addon/list is paginated")
    }

    @MainActor
    func testTruncatedAddonListStillReportsTheBalanceRead() async throws {
        let env = ChainEnvironment()
        env.transport.addonPayload = #"{"total":150,"pageSize":100,"pageNum":1,"items":[{"remainingCredits":1200}]}"#
        let snapshot = try await env.provider.fetchSnapshot(for: env.profile)
        XCTAssertEqual(snapshot.addons?.isTruncated, true)
        XCTAssertEqual(QwenCloudUsageMapper.creditPackBalance(snapshot.addons), 1200)
    }

    @MainActor
    func testSignOutDeletesLocallyBeforeTheRevokeRuns() async throws {
        let env = ChainEnvironment()
        let revoke = env.auth.signOut(profileId: env.profileId)
        XCTAssertNil(env.store.json, "deleted before any network call")
        XCTAssertEqual(env.transport.count(.revoke), 0, "the revoke has not run yet")
        await revoke?.value
        XCTAssertEqual(env.transport.count(.revoke), 1)

        XCTAssertNil(env.auth.signOut(profileId: env.profileId), "nothing left to revoke")
    }

    @MainActor
    func testSignInIsDetectedOnlyWhenTheStoredJSONParses() {
        func profile(_ json: String?) -> Profile {
            Profile(name: "Qwen", provider: .qwencloud, qwencloudCredentialsJSON: json)
        }
        // `.shared`: a provider deallocated in a synchronous test trips a
        // Swift runtime abort in the isolated-deinit back-deploy shim.
        let provider = QwenCloudUsageProvider.shared
        for json in [nil, "", "not json", #"{"refreshToken":""}"#, #"{"signedInAt":"2026-12-07T00:00:00Z"}"#] {
            let p = profile(json)
            XCTAssertFalse(p.hasQwenCloudSignIn, "\(json ?? "nil")")
            XCTAssertFalse(p.hasUsageCredentials, "\(json ?? "nil")")
            XCTAssertFalse(p.hasAnyCredentials, "\(json ?? "nil")")
            XCTAssertFalse(provider.hasCredentials(for: p), "\(json ?? "nil")")
        }
        let valid = profile(#"{"refreshToken":"rt-0"}"#)
        XCTAssertTrue(valid.hasQwenCloudSignIn)
        XCTAssertTrue(valid.hasUsageCredentials)
        XCTAssertTrue(valid.hasAnyCredentials)
        XCTAssertTrue(provider.hasCredentials(for: valid))
    }

    @MainActor
    func testGateway429IsRateLimited() async {
        let env = ChainEnvironment()
        env.transport.failingAPIs = [.usage: 429]
        do {
            _ = try await env.provider.fetchSnapshot(for: env.profile)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .apiRateLimited)
        }
    }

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
    func testGatewayTransportFailuresAreNetworkErrors() async {
        let api = QwenCloudAPIService(transport: ThrowingTransport(error: URLError(.notConnectedToInternet)))
        do {
            _ = try await api.call(.usage, cliToken: "t")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, .networkUnavailable)
        }

        let cancelled = QwenCloudAPIService(transport: ThrowingTransport(error: URLError(.cancelled)))
        do {
            _ = try await cancelled.call(.usage, cliToken: "t")
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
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

@MainActor
private final class FakeCredentialStore: QwenCloudCredentialStore {
    var json: String?
    init(json: String?) { self.json = json }
    func loadCredentialsJSON(profileId: UUID) -> String? { json }
    func saveCredentialsJSON(_ json: String?, profileId: UUID) -> Bool {
        self.json = json
        return true
    }
}

private final class FakeClock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_796_644_800)
}

/// Answers the auth chain and gateway like the live service did in the spike.
private final class FakeTransport: QwenCloudHTTPTransport, @unchecked Sendable {
    enum Step { case token, exchange, cliToken, revoke, gateway }

    private let lock = NSLock()
    private(set) var requests: [URLRequest] = []
    private var refreshCount = 0
    private var cliCount = 0

    var tokenStatus = 200
    /// Exchange calls still to answer 401.
    var exchangeFailures = 0
    var cliTokenStatus = 200
    /// Gateway tokens answered with NotLogined.
    var notLoginedTokens: Set<String> = []
    /// Per-API failures: an HTTP status, or -1 for a NotLogined envelope.
    var failingAPIs: [QwenCloudAPI: Int] = [:]
    var addonPayload = #"{"total":0,"pageSize":10,"pageNum":1,"items":[]}"#
    let clock: FakeClock

    init(clock: FakeClock) { self.clock = clock }

    func send(_ request: URLRequest, logBody: Bool) async throws -> (data: Data, statusCode: Int) {
        lock.lock(); defer { lock.unlock() }
        requests.append(request)
        switch step(of: request) {
        case .token:
            guard tokenStatus == 200 else { return (Data(#"{"error":"invalid_grant"}"#.utf8), tokenStatus) }
            refreshCount += 1
            return (Data(#"{"access_token":"at-\#(refreshCount)","refresh_token":"rt-\#(refreshCount)","expires_in":3599,"scope":"openid /internal/bailian/cli"}"#.utf8), 200)
        case .exchange:
            if exchangeFailures > 0 {
                exchangeFailures -= 1
                return (Data(#"{"error":"invalid_token"}"#.utf8), 401)
            }
            let expiry = QwenCloudACS3Signer.acsDate(clock.now.addingTimeInterval(3600))
            return (Data(#"{"AccessKeyId":"STS.id","AccessKeySecret":"sts-secret","SecurityToken":"sts-token","Expiration":"\#(expiry)"}"#.utf8), 200)
        case .cliToken:
            guard cliTokenStatus == 200 else { return (Data(#"{"Code":"Forbidden"}"#.utf8), cliTokenStatus) }
            cliCount += 1
            return (Data(#"{"cliAccessToken":"cli-\#(cliCount)"}"#.utf8), 200)
        case .revoke:
            return (Data(), 200)
        case .gateway:
            let api = QwenCloudAPI.allCases.first { request.url?.absoluteString.contains(QwenCloudFormEncoding.encode($0.rawValue)) ?? false }!
            let bearer = String((request.value(forHTTPHeaderField: "Authorization") ?? "").dropFirst("Bearer ".count))
            if notLoginedTokens.contains(bearer) || failingAPIs[api] == -1 {
                return (Data(#"{"code":"200","data":{"success":false,"errorCode":"BailianGateway.Login.NotLogined"}}"#.utf8), 200)
            }
            if let status = failingAPIs[api] { return (Data(), status) }
            let payload: String
            switch api {
            case .usage: payload = #"{"per1MonthPercentage":0.014315590481502499,"per1MonthUsedCredits":1145.2472385202,"per1MonthTotalCredits":80000.0,"per1MonthResetTime":1799424000000}"#
            case .subscription: payload = #"{"specCode":"standard","status":"VALID","remainingDays":31,"endTime":1799424000000}"#
            case .quotaConfig: payload = #"{"standard":{"five_hour":3000,"monthly":80000}}"#
            case .addonList: payload = addonPayload
            }
            return (Data(#"{"code":"200","data":{"success":true,"DataV2":{"data":{"success":true,"data":\#(payload)}}}}"#.utf8), 200)
        }
    }

    private func step(of request: URLRequest) -> Step {
        let url = request.url!.absoluteString
        if url.hasPrefix(QwenCloudEndpoints.token.absoluteString) { return .token }
        if url.hasPrefix(QwenCloudEndpoints.exchange.absoluteString) { return .exchange }
        if url.hasPrefix(QwenCloudEndpoints.revoke.absoluteString) { return .revoke }
        if request.url?.host == QwenCloudEndpoints.modelStudioHost { return .cliToken }
        return .gateway
    }

    func count(_ step: Step) -> Int {
        lock.lock(); defer { lock.unlock() }
        return requests.filter { self.step(of: $0) == step }.count
    }

    var lastRefreshTokenSent: String? {
        lock.lock(); defer { lock.unlock() }
        guard let request = requests.last(where: { step(of: $0) == .token }), let body = request.httpBody else { return nil }
        return String(decoding: body, as: UTF8.self).split(separator: "&")
            .first { $0.hasPrefix("refresh_token=") }
            .map { String($0.dropFirst("refresh_token=".count)) }
    }

    func lastBearer(_ step: Step) -> String? {
        lock.lock(); defer { lock.unlock() }
        return requests.last { self.step(of: $0) == step }?.value(forHTTPHeaderField: "Authorization")
            .map { String($0.dropFirst("Bearer ".count)) }
    }

    var lastGatewayBearer: String? { lastBearer(.gateway) }
}

@MainActor
private struct ChainEnvironment {
    let profileId = UUID()
    let clock = FakeClock()
    let transport: FakeTransport
    let store: FakeCredentialStore
    let auth: QwenCloudAuthService
    let provider: QwenCloudUsageProvider

    var profile: Profile {
        Profile(id: profileId, name: "Qwen", provider: .qwencloud, qwencloudCredentialsJSON: store.json)
    }

    init(stored: String? = #"{"refreshToken":"rt-0"}"#) {
        let clock = self.clock
        transport = FakeTransport(clock: clock)
        store = FakeCredentialStore(json: stored)
        auth = QwenCloudAuthService(transport: transport, store: store, now: { clock.now }, nonce: { "nonce" })
        provider = QwenCloudUsageProvider(auth: auth, api: QwenCloudAPIService(transport: transport))
    }
}

/// Fails every request with one error, as a dead network does.
private struct ThrowingTransport: QwenCloudHTTPTransport {
    let error: Error
    func send(_ request: URLRequest, logBody: Bool) async throws -> (data: Data, statusCode: Int) {
        throw error
    }
}
