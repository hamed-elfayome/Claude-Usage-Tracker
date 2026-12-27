//
//  QwenCloudAPIService.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//
//  Calls the bailian CLI's console gateway with the cliAccessToken
//  (github.com/modelstudioai/cli packages/core/src/console/gateway.ts):
//
//    POST /cli/api.json?action=IntlBroadScopeAspnGateway&product=sfm_bailian&api=<api>
//    Authorization: Bearer <cliAccessToken>
//    params={"Api":<api>,"V":"1.0","Data":{…,"cornerstoneParam":{…}}}&region=ap-southeast-1
//
//  The payload sits at `.data.DataV2.data.data`. An expired session is
//  HTTP 200 with `data.success=false` and `errorCode` …`NotLogined`.
//

import Foundation

enum QwenCloudAPI: String, CaseIterable {
    case usage = "zeldaHttp.apikeyMgr./tokenplan/personal/api/v2/usage"
    case subscription = "zeldaHttp.apikeyMgr./tokenplan/personal/api/v2/subscription"
    case quotaConfig = "zeldaHttp.apikeyMgr./tokenplan/personal/api/v2/quota-config"
    case addonList = "zeldaHttp.apikeyMgr./tokenplan/personal/api/v2/addon/list"

    /// Extra `Data` fields the call sends. `addon/list` is paginated
    /// (`{total, pageSize, pageNum, items[]}`): ask for one page large enough
    /// for every Credit Pack an account plausibly holds.
    var requestData: [String: Any] {
        switch self {
        case .addonList: return ["pageNum": 1, "pageSize": Self.addonPageSize]
        case .usage, .subscription, .quotaConfig: return [:]
        }
    }

    static let addonPageSize = 100
}

/// The gateway's verdict on one response.
enum QwenCloudGatewayResult: Equatable {
    case payload(Data)
    /// The cliAccessToken is no longer accepted.
    case notLoggedIn
    case failure(String)
}

/// Thrown by `QwenCloudAPIService.call` when the session expired; the
/// provider answers it with one forced token chain and a retry.
struct QwenCloudNotLoggedIn: Error {}

final class QwenCloudAPIService {
    static let shared = QwenCloudAPIService()

    private let transport: QwenCloudHTTPTransport

    init(transport: QwenCloudHTTPTransport = QwenCloudURLSessionTransport()) {
        self.transport = transport
    }

    /// One gateway call; returns the payload JSON.
    /// - Throws: `QwenCloudNotLoggedIn` for an expired session,
    ///   `CancellationError` if the request was cancelled, `AppError` otherwise
    ///   (network failures as the `network…` codes).
    func call(_ api: QwenCloudAPI, cliToken: String) async throws -> Data {
        let data: Data
        let status: Int
        do {
            (data, status) = try await transport.send(Self.request(api: api, cliToken: cliToken, data: api.requestData), logBody: true)
        } catch {
            throw QwenCloudErrors.transport(error)
        }
        if status == 401 || status == 403 {
            throw QwenCloudNotLoggedIn()
        }
        if status == 429 {
            throw AppError(
                code: .apiRateLimited,
                message: "error.api_rate_limited".localized,
                technicalDetails: "Gateway \(api.rawValue) returned 429",
                isRecoverable: true,
                recoverySuggestion: "error.api_rate_limited.suggestion".localized
            )
        }
        guard (200...299).contains(status) else {
            throw AppError(
                code: .apiServerError,
                message: "error.qwencloud_server_error".localized,
                technicalDetails: "Gateway \(api.rawValue) returned \(status)",
                isRecoverable: true
            )
        }
        switch Self.parseEnvelope(data) {
        case .payload(let payload):
            return payload
        case .notLoggedIn:
            throw QwenCloudNotLoggedIn()
        case .failure(let reason):
            throw AppError(
                code: .apiInvalidResponse,
                message: "error.qwencloud_invalid_response".localized,
                technicalDetails: "Gateway \(api.rawValue): \(reason)",
                isRecoverable: true
            )
        }
    }

    // MARK: - Request

    static let cornerstoneParam: [String: Any] = [
        "protocol": "V2",
        "console": "ONE_CONSOLE",
        "productCode": "p_efm",
        "switchUserType": 3,
        "consoleSite": "BAILIAN_ALIYUN",
    ]

    static func request(api: QwenCloudAPI, cliToken: String, data: [String: Any] = [:]) -> URLRequest {
        var payloadData = data
        payloadData["cornerstoneParam"] = cornerstoneParam
        let params: [String: Any] = ["Api": api.rawValue, "V": "1.0", "Data": payloadData]
        let paramsJSON = (try? JSONSerialization.data(withJSONObject: params, options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"

        let query = QwenCloudFormEncoding.encode([
            ("action", QwenCloudEndpoints.gatewayAction),
            ("product", QwenCloudEndpoints.gatewayProduct),
            ("api", api.rawValue),
        ])
        let url = URL(string: QwenCloudEndpoints.gateway.absoluteString + "?" + query)!
        var request = QwenCloudFormEncoding.formRequest(
            url: url,
            pairs: [("params", paramsJSON), ("region", QwenCloudEndpoints.region)],
            bearer: cliToken
        )
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        return request
    }

    // MARK: - Envelope

    static func parseEnvelope(_ data: Data) -> QwenCloudGatewayResult {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure("response is not a JSON object (\(data.count) bytes)")
        }
        let outer = root["data"] as? [String: Any]
        let dataV2 = outer?["DataV2"] as? [String: Any]
        let inner = dataV2?["data"] as? [String: Any]

        // NotLogined may be reported at any level of the envelope.
        let codes = [root, outer, dataV2, inner].compactMap { $0 }.flatMap { level in
            ["errorCode", "code", "errorMsg", "message"].compactMap { level[$0] as? String }
        }
        if codes.contains(where: { $0.contains("NotLogined") || $0.contains("NeedLogin") }) {
            return .notLoggedIn
        }
        if let success = outer?["success"] as? Bool, !success {
            return .failure("data.success=false, errorCode \((outer?["errorCode"] as? String) ?? "nil")")
        }
        if let success = inner?["success"] as? Bool, !success {
            return .failure("DataV2.data.success=false, code \((inner?["code"] as? String) ?? "nil")")
        }
        guard let payload = inner?["data"], !(payload is NSNull),
              JSONSerialization.isValidJSONObject(payload),
              let payloadData = try? JSONSerialization.data(withJSONObject: payload) else {
            return .failure("no payload at data.DataV2.data.data")
        }
        return .payload(payloadData)
    }
}
