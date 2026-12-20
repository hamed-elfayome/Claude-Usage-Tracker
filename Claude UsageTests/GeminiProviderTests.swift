//
//  GeminiProviderTests.swift
//  Claude UsageTests
//

import XCTest
@testable import Claude_Usage

final class GeminiProviderTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("gemini-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    // MARK: - Credentials

    private func idToken(email: String) -> String {
        let payload = try! JSONSerialization.data(withJSONObject: ["email": email])
        let b64 = payload.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJSUzI1NiJ9.\(b64).sig"
    }

    func testCredentialsParseExpiryInMillisecondsAndEmail() throws {
        let json = #"{"access_token":"ya29.abc","refresh_token":"1//r","expiry_date":1893456000000,"id_token":"\#(idToken(email: "dev@example.com"))"}"#
        let creds = try XCTUnwrap(GeminiOAuthCredentials.parse(Data(json.utf8)))
        XCTAssertEqual(creds.accessToken, "ya29.abc")
        XCTAssertEqual(creds.refreshToken, "1//r")
        XCTAssertEqual(creds.expiryDate, Date(timeIntervalSince1970: 1_893_456_000))
        XCTAssertEqual(creds.email, "dev@example.com")
        XCTAssertFalse(creds.isExpired(now: Date(timeIntervalSince1970: 1_893_000_000)))
        XCTAssertTrue(creds.isExpired(now: Date(timeIntervalSince1970: 1_893_455_990)), "within a minute counts as expired")
    }

    func testCredentialsWithoutAccessTokenAreRejected() {
        XCTAssertNil(GeminiOAuthCredentials.parse(Data(#"{"refresh_token":"x"}"#.utf8)))
        XCTAssertNil(GeminiOAuthCredentials.parse(Data("not json".utf8)))
    }

    // MARK: - OAuth client from the installed CLI

    func testClientIsReadFromTheInstalledPackage() throws {
        let pkg = tempDir.appendingPathComponent("lib/node_modules/@google/gemini-cli")
        let core = pkg.appendingPathComponent("node_modules/@google/gemini-cli-core/dist/src/code_assist")
        try FileManager.default.createDirectory(at: core, withIntermediateDirectories: true)
        try #"{"name":"@google/gemini-cli","version":"0.40.0"}"#.write(to: pkg.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        // An unrelated dependency that must not be scanned.
        let other = pkg.appendingPathComponent("node_modules/left-pad")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try "const OAUTH_CLIENT_ID = 'evil';".write(to: other.appendingPathComponent("index.js"), atomically: true, encoding: .utf8)
        let js = """
        const OAUTH_CLIENT_ID = '123456789-abcdef.apps.googleusercontent.com';
        // installed-app secret
        const OAUTH_CLIENT_SECRET = 'GOCSPX-testSecret_1';
        """
        try js.write(to: core.appendingPathComponent("oauth2.js"), atomically: true, encoding: .utf8)

        let client = try XCTUnwrap(GeminiCLILocator.searchPackage(at: pkg))
        XCTAssertEqual(client.clientID, "123456789-abcdef.apps.googleusercontent.com")
        XCTAssertEqual(client.clientSecret, "GOCSPX-testSecret_1")
    }

    func testUnrelatedDependenciesAreSkippedEvenUnderAGlobalNodeModules() throws {
        // The root itself sits under a global node_modules, as npm installs it.
        let pkg = tempDir.appendingPathComponent("lib/node_modules/@google/gemini-cli")
        try FileManager.default.createDirectory(at: pkg, withIntermediateDirectories: true)
        try #"{"name":"@google/gemini-cli"}"#.write(to: pkg.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        let other = pkg.appendingPathComponent("node_modules/some-dep")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try "const OAUTH_CLIENT_ID = '1-x.apps.googleusercontent.com'; const OAUTH_CLIENT_SECRET = 'GOCSPX-x';"
            .write(to: other.appendingPathComponent("oauth.js"), atomically: true, encoding: .utf8)
        XCTAssertNil(GeminiCLILocator.searchPackage(at: pkg), "constants in an unrelated dependency must not be used")
    }

    func testEnvironmentOverridesTheClient() {
        let client = GeminiCLILocator.oauthClient(environment: ["GEMINI_OAUTH_CLIENT_ID": "id", "GEMINI_OAUTH_CLIENT_SECRET": "secret"])
        XCTAssertEqual(client, GeminiOAuthClient(clientID: "id", clientSecret: "secret"))
    }

    // MARK: - Parsing

    func testBucketsUseRemainingFractionEvenWithoutRemainingAmount() throws {
        let json = #"""
        {"buckets":[
          {"modelId":"gemini-2.5-pro","tokenType":"REQUESTS","remainingFraction":0.25,"remainingAmount":"25","resetTime":"2026-12-20T08:00:00Z"},
          {"modelId":"gemini-2.5-flash","tokenType":"REQUESTS","remainingFraction":1,"resetTime":"2026-12-20T08:00:00.000Z"},
          {"modelId":"broken","remainingFraction":"x"}
        ]}
        """#
        let buckets = try XCTUnwrap(GeminiQuotaParser.buckets(from: Data(json.utf8)))
        XCTAssertEqual(buckets.map(\.modelID), ["gemini-2.5-pro", "gemini-2.5-flash"])
        XCTAssertEqual(buckets[1].remainingFraction, 1)
        XCTAssertNotNil(buckets[0].resetTime)
        XCTAssertNotNil(buckets[1].resetTime)
    }

    func testEligibility() {
        let ok = #"{"currentTier":{"id":"standard-tier","name":"Gemini Code Assist Standard"},"cloudaicompanionProject":"proj-1"}"#
        XCTAssertEqual(GeminiQuotaParser.eligibility(from: Data(ok.utf8)), .eligible(project: "proj-1", tierName: "Gemini Code Assist Standard"))
        let gone = #"{"ineligibleTiers":[{"reasonCode":"UNSUPPORTED_CLIENT","reasonMessage":"..."}]}"#
        XCTAssertEqual(GeminiQuotaParser.eligibility(from: Data(gone.utf8)), .unsupportedAccount)
    }

    // MARK: - Mapping

    func testMapperListsEveryModelAndPutsTheMostUsedInTheMenuBarSlot() {
        let reset = Date(timeIntervalSince1970: 2_000_000_000)
        let reading = GeminiQuotaReading(buckets: [
            GeminiQuotaBucket(modelID: "gemini-2.5-flash", remainingFraction: 0.9, resetTime: reset, tokenType: "REQUESTS"),
            GeminiQuotaBucket(modelID: "gemini-2.5-pro", remainingFraction: 0.4, resetTime: reset, tokenType: "REQUESTS"),
            GeminiQuotaBucket(modelID: "gemini-2.5-pro", remainingFraction: 0.6, resetTime: reset, tokenType: "TOKENS"),
        ], tierName: "Standard", email: nil)
        let usage = GeminiUsageMapper.usage(from: reading)
        XCTAssertEqual(usage.quotas.map(\.id), ["gemini-2.5-pro", "gemini-2.5-flash"])
        XCTAssertEqual(usage.quotas.map(\.titleKey), ["Gemini 2.5 Pro", "Gemini 2.5 Flash"])
        XCTAssertEqual(usage.quotas[0].usedPercentage, 60, accuracy: 0.001, "tightest bucket of a model wins")
        XCTAssertTrue(usage.quotas.allSatisfy { $0.window == .daily })
        XCTAssertTrue(usage.hasSessionLimit)
        XCTAssertEqual(usage.sessionPercentage, 60, accuracy: 0.001)
        XCTAssertNil(usage.knownSessionResetTime, "a daily window must not drive the 5-hour pace marker")
        XCTAssertFalse(usage.hasWeeklyLimit)
        XCTAssertEqual(usage.planType, "Standard")
    }

    func testMapperWithoutBucketsReportsNoLimits() {
        let usage = GeminiUsageMapper.usage(from: GeminiQuotaReading(buckets: [], tierName: nil, email: nil))
        XCTAssertFalse(usage.hasSessionLimit)
        XCTAssertFalse(usage.hasWeeklyLimit)
        XCTAssertTrue(usage.quotas.isEmpty)
    }

    // MARK: - Client flow

    private func writeCredentials(_ json: String) throws -> URL {
        let url = tempDir.appendingPathComponent("oauth_creds.json")
        try json.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func response(_ status: Int, _ body: String, for request: URLRequest) -> (Data, URLResponse) {
        (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    func testExpiredTokenIsRefreshedInMemoryThenQuotaIsRead() async throws {
        let refreshToken = "1//refresh-\(UUID().uuidString)"
        let credsURL = try writeCredentials(#"{"access_token":"old","refresh_token":"\#(refreshToken)","expiry_date":1000}"#)
        let original = try Data(contentsOf: credsURL)
        let log = RequestLog()
        var client = GeminiQuotaClient(credentialsURL: credsURL)
        client.oauthClient = { GeminiOAuthClient(clientID: "cid", clientSecret: "sec") }
        client.send = { request in
            log.append(request)
            let url = request.url!.absoluteString
            if url.hasSuffix("/token") {
                return (Data(#"{"access_token":"fresh","expires_in":3600}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fresh")
            if url.hasSuffix(":loadCodeAssist") {
                return (Data(#"{"currentTier":{"name":"Standard"},"cloudaicompanionProject":"p1"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
            XCTAssertEqual(body?["project"] as? String, "p1")
            return (Data(#"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.5}]}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let reading = try await client.fetch()
        XCTAssertEqual(reading.buckets.count, 1)
        XCTAssertEqual(reading.tierName, "Standard")
        XCTAssertEqual(log.paths, ["/token", "/v1internal:loadCodeAssist", "/v1internal:retrieveUserQuota"])
        XCTAssertEqual(try Data(contentsOf: credsURL), original, "the CLI's login file is never rewritten")
    }

    func testRetiredConsumerAccountIsReportedAsUnsupported() async throws {
        let credsURL = try writeCredentials(#"{"access_token":"t","expiry_date":9999999999999}"#)
        var client = GeminiQuotaClient(credentialsURL: credsURL)
        client.send = { request in
            (Data(#"{"ineligibleTiers":[{"reasonCode":"UNSUPPORTED_CLIENT"}]}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        do {
            _ = try await client.fetch()
            XCTFail("expected unsupportedAccount")
        } catch let error as GeminiError {
            XCTAssertEqual(error, .unsupportedAccount)
        }
    }

    func testMissingLoginIsNotSignedIn() async {
        let client = GeminiQuotaClient(credentialsURL: tempDir.appendingPathComponent("none.json"))
        do {
            _ = try await client.fetch()
            XCTFail("expected notSignedIn")
        } catch let error as GeminiError {
            XCTAssertEqual(error, .notSignedIn)
        } catch {
            XCTFail("\(error)")
        }
    }

    func testExpiredTokenWithoutAClientAsksForAFreshLogin() async throws {
        let credsURL = try writeCredentials(#"{"access_token":"old","refresh_token":"1//other-\#(UUID().uuidString)","expiry_date":1000}"#)
        var client = GeminiQuotaClient(credentialsURL: credsURL)
        client.oauthClient = { nil }
        client.send = { _ in XCTFail("no request without a usable token"); throw URLError(.badURL) }
        do {
            _ = try await client.fetch()
            XCTFail("expected loginExpired")
        } catch let error as GeminiError {
            XCTAssertEqual(error, .loginExpired)
        }
    }
}

private final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [URLRequest] = []
    func append(_ request: URLRequest) { lock.lock(); requests.append(request); lock.unlock() }
    var paths: [String] {
        lock.lock(); defer { lock.unlock() }
        return requests.map { $0.url!.path }
    }
}
