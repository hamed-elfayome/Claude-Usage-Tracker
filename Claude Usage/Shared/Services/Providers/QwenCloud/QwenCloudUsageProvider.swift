//
//  QwenCloudUsageProvider.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//
//  QwenCloud Token Plan (Individual edition, Intl site). One account, signed
//  in through the app (`profileSwitching: .none`). Each refresh resolves a
//  gateway token once, then runs the usage call (primary) alongside the
//  subscription, quota-config and Credit Pack calls (best effort).
//

import Foundation

@MainActor
final class QwenCloudUsageProvider: UsageProviderService {
    static let shared = QwenCloudUsageProvider()

    nonisolated let provider: Provider = .qwencloud

    private let auth: QwenCloudAuthService
    private let api: QwenCloudAPIService

    init(auth: QwenCloudAuthService? = nil, api: QwenCloudAPIService? = nil) {
        self.auth = auth ?? .shared
        self.api = api ?? .shared
    }

    nonisolated func hasCredentials(for profile: Profile) -> Bool {
        profile.hasQwenCloudSignIn
    }

    func fetchUsage(for profile: Profile) async throws -> ClaudeUsage {
        let snapshot = try await fetchSnapshot(for: profile)
        return QwenCloudUsageMapper.mapToUsage(snapshot, previous: profile.claudeUsage)
    }

    /// The raw responses, for the settings view's "Test connection".
    func fetchSnapshot(for profile: Profile, forceRefresh: Bool = false) async throws -> QwenCloudSnapshot {
        let token = try await auth.cliAccessToken(profileId: profile.id, forceRefresh: forceRefresh)
        do {
            return try await fetchAll(cliToken: token)
        } catch is QwenCloudNotLoggedIn {
            // The cached gateway token expired: rebuild the whole chain once
            // (rotating the refresh token) and redo every call.
            LoggingService.shared.log("QwenCloud: gateway session expired; refreshing the token chain")
            auth.invalidateCLIToken(profileId: profile.id)
            let fresh = try await auth.cliAccessToken(profileId: profile.id, forceRefresh: true)
            do {
                return try await fetchAll(cliToken: fresh)
            } catch is QwenCloudNotLoggedIn {
                throw QwenCloudErrors.authExpired("Gateway still reports NotLogined after a full token refresh")
            }
        }
    }

    /// Usage is primary; the three side calls run in parallel with it and
    /// their failures (including `NotLogined`) only leave fields nil. Side
    /// calls never trigger a token refresh.
    private func fetchAll(cliToken: String) async throws -> QwenCloudSnapshot {
        let api = self.api
        async let usageData = api.call(.usage, cliToken: cliToken)
        async let subscriptionData = try? api.call(.subscription, cliToken: cliToken)
        async let quotaConfigData = try? api.call(.quotaConfig, cliToken: cliToken)
        async let addonData = try? api.call(.addonList, cliToken: cliToken)

        let usage: QwenCloudUsageResponse
        do {
            usage = try JSONDecoder().decode(QwenCloudUsageResponse.self, from: try await usageData)
        } catch let error as DecodingError {
            throw AppError(
                code: .apiParsingFailed,
                message: "error.qwencloud_invalid_response".localized,
                technicalDetails: "usage payload is not a JSON object: \(error.localizedDescription)",
                isRecoverable: true
            )
        }

        var snapshot = QwenCloudSnapshot(usage: usage)
        snapshot.subscription = await Self.decode(QwenCloudSubscription.self, subscriptionData)
        snapshot.quotaConfig = await Self.decode(QwenCloudQuotaConfig.self, quotaConfigData)
        snapshot.addons = await Self.decode(QwenCloudAddonList.self, addonData)
        if let addons = snapshot.addons, addons.isTruncated {
            LoggingService.shared.logWarning(
                "QwenCloud: addon/list reports \(addons.total ?? 0) Credit Packs but returned \(addons.items.count); the balance undercounts"
            )
        }
        return snapshot
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
