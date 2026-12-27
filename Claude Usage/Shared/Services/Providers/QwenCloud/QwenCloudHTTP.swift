//
//  QwenCloudHTTP.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//
//  Endpoints and the HTTP seam for the QwenCloud provider. The OAuth client
//  id, scope and hosts are the official bailian CLI's own (Intl site,
//  ap-southeast-1), from github.com/modelstudioai/cli
//  (packages/core/src/auth/aliyun-config.ts). Verified end to end against a
//  live account on 2026-12-07.
//

import Foundation

enum QwenCloudEndpoints {
    /// The official bailian CLI's public OAuth client id (Intl site).
    static let clientID = "4102369295402391842"
    static let scope = "openid /internal/bailian/cli"

    static let authorize = URL(string: "https://signin.alibabacloud.com/oauth2/v1/auth")!
    static let token = URL(string: "https://oauth.alibabacloud.com/v1/token")!
    static let exchange = URL(string: "https://oauth.alibabacloud.com/v1/exchange")!
    static let revoke = URL(string: "https://oauth.alibabacloud.com/v1/revoke")!

    /// ModelStudio OpenAPI (`GenerateCLIAccessToken`, version 2026-02-10).
    static let modelStudioHost = "modelstudio.ap-southeast-1.aliyuncs.com"
    static let cliTokenPath = "/modelstudio/cli/generateAccessToken"
    static let cliTokenAction = "GenerateCLIAccessToken"
    static let cliTokenVersion = "2026-02-10"

    /// The CLI's console gateway (Intl, ap-southeast-1).
    static let gateway = URL(string: "https://bailian-singapore-cs.alibabacloud.com/cli/api.json")!
    static let gatewayAction = "IntlBroadScopeAspnGateway"
    static let gatewayProduct = "sfm_bailian"
    static let region = "ap-southeast-1"

    static let callbackPath = "/oauth/callback"
}

/// Sends one request. Injected so tests run the auth chain and gateway
/// client without the network.
protocol QwenCloudHTTPTransport {
    /// - Parameter logBody: whether the network log may record the response
    ///   body. `false` for every auth call: those bodies carry tokens.
    func send(_ request: URLRequest, logBody: Bool) async throws -> (data: Data, statusCode: Int)
}

struct QwenCloudURLSessionTransport: QwenCloudHTTPTransport {
    func send(_ request: URLRequest, logBody: Bool) async throws -> (data: Data, statusCode: Int) {
        let startTime = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            NetworkLoggerService.shared.logRequest(
                url: Self.loggableURL(request.url),
                method: request.httpMethod ?? "GET",
                requestBody: nil,  // auth bodies carry codes and tokens; gateway bodies are not useful
                responseData: logBody ? data : nil,
                statusCode: statusCode,
                duration: Date().timeIntervalSince(startTime),
                error: nil
            )
            return (data, statusCode)
        } catch {
            NetworkLoggerService.shared.logRequest(
                url: Self.loggableURL(request.url),
                method: request.httpMethod ?? "GET",
                requestBody: nil,
                responseData: nil,
                statusCode: nil,
                duration: Date().timeIntervalSince(startTime),
                error: error
            )
            throw error
        }
    }

    /// The URL without its query: no QwenCloud request puts a secret in the
    /// query today, but the log must not depend on that staying true.
    private static func loggableURL(_ url: URL?) -> String {
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "" }
        components.query = nil
        return components.string ?? ""
    }
}

enum QwenCloudFormEncoding {
    /// RFC 3986 unreserved characters; everything else is percent-encoded
    /// (spaces as `%20`, `/` as `%2F`), the same for query strings and
    /// `application/x-www-form-urlencoded` bodies.
    private static let unreserved: CharacterSet = {
        var set = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(127)))
        set.insert(charactersIn: "-._~")
        return set
    }()

    static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    /// `key=value&…` in the order given.
    static func encode(_ pairs: [(String, String)]) -> String {
        pairs.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&")
    }

    static func formRequest(url: URL, pairs: [(String, String)], bearer: String? = nil) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bearer {
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = Data(encode(pairs).utf8)
        return request
    }
}
