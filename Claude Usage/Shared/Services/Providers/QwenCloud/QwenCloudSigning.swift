//
//  QwenCloudSigning.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//
//  Pure crypto helpers for the QwenCloud sign-in and token chain: PKCE
//  (RFC 7636, S256) and Alibaba Cloud's ACS3-HMAC-SHA256 request signature
//  (github.com/modelstudioai/cli packages/core/src/client/acs.ts). Both take
//  their random inputs as parameters so tests can check known answers.
//

import Foundation
import CryptoKit
import Security

// MARK: - PKCE

struct QwenCloudPKCE: Equatable {
    let verifier: String
    let challenge: String
    let state: String

    /// A fresh verifier (32 random bytes, base64url) with its S256
    /// challenge, and a random `state`.
    static func generate() -> QwenCloudPKCE {
        let verifier = base64URL(randomBytes(32))
        return QwenCloudPKCE(verifier: verifier, challenge: challenge(for: verifier), state: base64URL(randomBytes(16)))
    }

    /// `BASE64URL(SHA256(ASCII(verifier)))`, without padding.
    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func randomBytes(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        if SecRandomCopyBytes(kSecRandomDefault, count, &bytes) != errSecSuccess {
            // SecRandomCopyBytes does not fail in practice; never fall back to a fixed value.
            var generator = SystemRandomNumberGenerator()
            bytes = (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        }
        return Data(bytes)
    }
}

// MARK: - ACS3-HMAC-SHA256

/// Temporary STS credentials from `/v1/exchange`.
struct QwenCloudSTSCredentials: Equatable {
    let accessKeyId: String
    let accessKeySecret: String
    let securityToken: String
    let expiration: Date?
}

enum QwenCloudACS3Signer {
    static let algorithm = "ACS3-HMAC-SHA256"

    /// Headers for a signed ModelStudio OpenAPI call, `Authorization`
    /// included. `date` and `nonce` are inputs so the result is
    /// deterministic under test.
    static func signedHeaders(
        method: String = "POST",
        host: String,
        path: String,
        query: String = "",
        action: String,
        version: String,
        body: Data = Data(),
        credentials: QwenCloudSTSCredentials,
        date: Date,
        nonce: String
    ) -> [String: String] {
        let payloadHash = hexSHA256(body)
        var headers: [String: String] = [
            "host": host,
            "content-type": "application/json",
            "x-acs-action": action,
            "x-acs-version": version,
            "x-acs-date": acsDate(date),
            "x-acs-signature-nonce": nonce,
            "x-acs-content-sha256": payloadHash,
            "x-acs-security-token": credentials.securityToken,
        ]

        let signedNames = headers.keys
            .filter { $0 == "host" || $0 == "content-type" || $0.hasPrefix("x-acs-") }
            .sorted()
        let canonicalHeaders = signedNames
            .map { "\($0):\(headers[$0]!.trimmingCharacters(in: .whitespaces))\n" }
            .joined()
        let signedHeaderList = signedNames.joined(separator: ";")
        let canonicalRequest = [method, path, query, canonicalHeaders, signedHeaderList, payloadHash]
            .joined(separator: "\n")
        let stringToSign = "\(algorithm)\n\(hexSHA256(Data(canonicalRequest.utf8)))"
        let key = SymmetricKey(data: Data(credentials.accessKeySecret.utf8))
        let signature = HMAC<SHA256>.authenticationCode(for: Data(stringToSign.utf8), using: key)
            .map { String(format: "%02x", $0) }
            .joined()

        headers["authorization"] = "\(algorithm) Credential=\(credentials.accessKeyId),SignedHeaders=\(signedHeaderList),Signature=\(signature)"
        return headers
    }

    /// `yyyy-MM-dd'T'HH:mm:ss'Z'` in UTC.
    static func acsDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }

    static func hexSHA256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
