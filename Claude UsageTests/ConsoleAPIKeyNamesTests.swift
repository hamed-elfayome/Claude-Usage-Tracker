import XCTest
@testable import Claude_Usage

/// Key names for the popover's API Cost card.
@MainActor
final class ConsoleAPIKeyNamesTests: XCTestCase {
    private let service = ClaudeAPIService()

    override func setUp() async throws {
        URLProtocol.registerClass(ConsoleStubURLProtocol.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(ConsoleStubURLProtocol.self)
    }

    // MARK: - From the Console's responses to the card

    func testCardShowsTheNameOfEachListedKey() async throws {
        ConsoleStubURLProtocol.keyList = (200, #"{"data": [{"id": "apikey_01A", "name": "first-key"}], "next_page": null}"#)

        let usage = try await service.fetchAPIUsageData(organizationId: "org-1", apiSessionKey: "stub")

        XCTAssertEqual(usage.sortedCostSources.map(\.keyName), ["first-key", "apikey_01B"])
        XCTAssertEqual(usage.sortedCostSources.map(\.totalCents), [10, 5])
    }

    func testFailedKeyListKeepsTheCostsAndThrows() async throws {
        ConsoleStubURLProtocol.keyList = (404, "{}")

        let usage = try await service.fetchAPIUsageData(organizationId: "org-1", apiSessionKey: "stub")

        XCTAssertEqual(usage.sortedCostSources.map(\.keyName), ["apikey_01A", "apikey_01B"])
        XCTAssertEqual(usage.sortedCostSources.map(\.totalCents), [10, 5])

        // The caller logs what this throws; a 404 read as "no keys" went unnoticed.
        do {
            _ = try await service.fetchAPIKeys(organizationId: "org-1", apiSessionKey: "stub")
            XCTFail("a 404 must not look like an organization without keys")
        } catch {}
    }

    // MARK: - Address

    func testKeyListURLAsksTheConsoleForTheNewestKeysWithoutAStatusFilter() throws {
        let url = try service.apiKeysURL(organizationId: "org-1")

        XCTAssertEqual(
            url.absoluteString,
            "https://console.anthropic.com/api/console/organizations/org-1/api_keys?limit=1000&order=desc"
        )
    }

    // MARK: - Parsing

    func testParsesAPagedKeyList() throws {
        let json = #"""
        {
          "data": [
            {"id": "apikey_01A", "name": "first-key", "status": "active",
             "principal": {"type": "user_actor", "user_id": "user_01"}},
            {"id": "apikey_01B", "name": "old-key", "status": "archived", "principal": null}
          ],
          "next_page": null
        }
        """#

        XCTAssertEqual(
            try ClaudeAPIService.parseAPIKeyNames(from: Data(json.utf8)),
            ["apikey_01A": "first-key", "apikey_01B": "old-key"]
        )
    }

    func testParsesABareArray() throws {
        let json = #"[{"id": "apikey_01A", "name": "first-key"}]"#

        XCTAssertEqual(
            try ClaudeAPIService.parseAPIKeyNames(from: Data(json.utf8)),
            ["apikey_01A": "first-key"]
        )
    }

    func testOneUnusableEntryDoesNotLoseTheOtherNames() throws {
        let json = #"""
        {"data": [
          {"id": "apikey_01A", "name": null},
          {"id": "apikey_01B", "name": ""},
          {"name": "no-id"},
          {"id": "apikey_01C", "name": "kept"},
          {"id": "apikey_01C", "name": "kept"}
        ]}
        """#

        XCTAssertEqual(
            try ClaudeAPIService.parseAPIKeyNames(from: Data(json.utf8)),
            ["apikey_01C": "kept"]
        )
    }

    func testAnEmptyListIsNotAnError() throws {
        XCTAssertEqual(try ClaudeAPIService.parseAPIKeyNames(from: Data(#"{"data": []}"#.utf8)), [:])
    }

    func testUnknownResponsesThrowInsteadOfReportingNoKeys() {
        for json in [#"{"keys": []}"#, #"[{"key_id": "apikey_01A", "label": "first-key"}]"#] {
            XCTAssertThrowsError(try ClaudeAPIService.parseAPIKeyNames(from: Data(json.utf8)), json)
        }
    }
}

/// Stands in for the Console, for the made-up organization `org-1` only: the
/// tests run inside the app and share `URLSession.shared` with it.
private final class ConsoleStubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var keyList = (status: 200, body: "[]")

    override static func canInit(with request: URLRequest) -> Bool {
        request.url?.path.contains("/organizations/org-1/") == true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let (status, body) = Self.response(for: url.path)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func response(for path: String) -> (status: Int, body: String) {
        switch path {
        case "/api/console/organizations/org-1/api_keys":
            return keyList
        case "/api/organizations/org-1/current_spend":
            return (200, #"{"amount": 15, "resets_at": "2027-01-01T00:00:00Z"}"#)
        case "/api/organizations/org-1/prepaid/credits":
            return (200, #"{"amount": 100, "currency": "USD"}"#)
        case "/api/organizations/org-1/workspaces/default/usage_cost":
            return (200, #"""
            {"costs": {"2026-12-01": [
              {"key_id": "apikey_01A", "model_name": "Claude Opus 5.5 Usage", "total": 10},
              {"key_id": "apikey_01B", "model_name": "Claude Opus 5.5 Usage", "total": 5}
            ]}}
            """#)
        default:
            return (404, "{}")
        }
    }
}
