//
//  MistralVibeAPIService.swift
//  Claude Usage
//
//  Fetches Mistral Vibe plan and budget quota from Mistral's read-only billing
//  endpoints (`GET /v1/billing/budget` and `GET /v1/billing/subscription`).
//  Matches the endpoints used by `vibe/app_server/_billing.py` in mistral-vibe.
//

import Foundation

final class MistralVibeAPIService {
    static let shared = MistralVibeAPIService()

    private init() {}

    // MARK: - URL Resolution

    func apiBaseURL(
        env: [String: String] = ProcessInfo.processInfo.environment,
        configContents: String? = nil
    ) -> URL {
        let resolved: String?
        if let configContents {
            resolved = MistralVibeAuthService.parseMistralAPIBase(from: configContents)
        } else if let contents = try? String(contentsOf: MistralVibeAuthService.shared.configURL(env: env), encoding: .utf8) {
            resolved = MistralVibeAuthService.parseMistralAPIBase(from: contents)
        } else {
            resolved = nil
        }
        return URL(string: resolved ?? Constants.APIEndpoints.mistralVibeBase)
            ?? URL(string: Constants.APIEndpoints.mistralVibeBase)!
    }

    // MARK: - Fetch

    func fetchReading(
        credentials: MistralVibeCredentials,
        env: [String: String] = ProcessInfo.processInfo.environment
    ) async throws -> MistralVibeReading {
        let baseURL = apiBaseURL(env: env)
        async let budgetTask = fetchBudget(baseURL: baseURL, credentials: credentials)
        async let subscriptionTask = fetchSubscription(baseURL: baseURL, credentials: credentials)

        let budget = try await budgetTask
        let subscription = await subscriptionTask
        return MistralVibeReading(budget: budget, subscription: subscription)
    }

    private func fetchBudget(
        baseURL: URL,
        credentials: MistralVibeCredentials
    ) async throws -> MistralVibeBudgetResponse {
        let url = baseURL.appendingPathComponent("billing/budget")
        let (data, statusCode) = try await performGET(url: url, credentials: credentials)

        switch statusCode {
        case .some(200...299):
            do {
                return try JSONDecoder().decode(MistralVibeBudgetResponse.self, from: data)
            } catch {
                throw AppError(
                    code: .apiParsingFailed,
                    message: "error.mistral_vibe_invalid_response".localized,
                    technicalDetails: "Failed to decode billing/budget response: \(error.localizedDescription)",
                    isRecoverable: true
                )
            }
        case .some(401):
            throw AppError(
                code: .providerAuthExpired,
                message: "error.mistral_vibe_auth_expired".localized,
                technicalDetails: "Mistral billing/budget returned HTTP 401",
                isRecoverable: true,
                recoverySuggestion: "error.mistral_vibe_auth_expired.suggestion".localized
            )
        case .some(403):
            throw AppError(
                code: .providerAuthExpired,
                message: "error.mistral_vibe_forbidden".localized,
                technicalDetails: "Mistral billing/budget returned HTTP 403",
                isRecoverable: true,
                recoverySuggestion: "error.mistral_vibe_forbidden.suggestion".localized
            )
        case .some(404):
            throw AppError(
                code: .apiGenericError,
                message: "error.mistral_vibe_unavailable".localized,
                technicalDetails: "Mistral billing/budget returned HTTP 404",
                isRecoverable: true
            )
        default:
            throw AppError(
                code: .apiGenericError,
                message: "error.mistral_vibe_unavailable".localized,
                technicalDetails: "Mistral billing/budget returned HTTP \(statusCode.map(String.init) ?? "unknown")",
                isRecoverable: true
            )
        }
    }

    private func fetchSubscription(
        baseURL: URL,
        credentials: MistralVibeCredentials
    ) async -> MistralVibeSubscriptionResponse? {
        let url = baseURL.appendingPathComponent("billing/subscription")
        guard let (data, statusCode) = try? await performGET(url: url, credentials: credentials),
              let statusCode, (200...299).contains(statusCode) else {
            return nil
        }
        return try? JSONDecoder().decode(MistralVibeSubscriptionResponse.self, from: data)
    }

    private func performGET(
        url: URL,
        credentials: MistralVibeCredentials
    ) async throws -> (Data, Int?) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (header, value) in credentials.authorizationHeaders {
            request.setValue(value, forHTTPHeaderField: header)
        }

        let startTime = Date()
        let (data, response) = try await URLSession.shared.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode

        NetworkLoggerService.shared.logRequest(
            url: url.absoluteString,
            method: "GET",
            requestBody: nil,
            responseData: data,
            statusCode: statusCode,
            duration: Date().timeIntervalSince(startTime),
            error: nil
        )
        return (data, statusCode)
    }

    // MARK: - Mapping

    /// Matches `_CHAT_PLAN_TITLES` in `vibe/app_server/_account.py`.
    static func formatPlanName(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        switch trimmed.uppercased() {
        case "FREE": return "Free"
        case "INDIVIDUAL": return "Pro"
        case "MAX": return "Max"
        case "EDU": return "Student"
        case "TEAM": return "Team"
        default: return trimmed
        }
    }

    static func parseISO8601Date(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: raw) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: raw)
    }

    /// Maps a Mistral Vibe billing reading onto `ClaudeUsage`.
    /// When a `week` window exists, week drives the menu bar (`sessionPercentage`)
    /// and month is the secondary row (`weeklyPercentage`), with `quotas = [.weekly, .monthly]`.
    /// When only month exists (e.g., Free plan), month drives the menu bar.
    static func mapToUsage(_ reading: MistralVibeReading, now: Date = Date()) -> ClaudeUsage {
        var usage = ClaudeUsage.empty
        usage.sessionTokensUsed = 0
        usage.sessionLimit = 0
        usage.weeklyTokensUsed = 0
        usage.weeklyLimit = 0
        usage.planType = formatPlanName(reading.subscription?.planName)
        usage.lastUpdated = now

        guard let vibeBudget = reading.budget.vibeBudget, vibeBudget.hasAllowance else {
            usage.hasSessionLimit = false
            usage.hasWeeklyLimit = false
            usage.sessionPercentage = 0
            usage.weeklyPercentage = 0
            usage.sessionResetKnown = false
            usage.weeklyResetKnown = false
            usage.quotas = []
            return usage
        }

        let weekWindow = vibeBudget.windows.first { $0.name.lowercased() == "week" }
        let monthWindow = vibeBudget.windows.first { $0.name.lowercased() == "month" }

        let monthPct = clampPercentage(monthWindow?.usagePercentage ?? vibeBudget.usagePercentage)
        let monthReset = parseISO8601Date(monthWindow?.resetsAt ?? vibeBudget.resetAt)
        let fallbackMonthReset = monthReset ?? now.addingTimeInterval(30 * 24 * 3600)

        if let weekWindow {
            let weekPct = clampPercentage(weekWindow.usagePercentage)
            let weekReset = parseISO8601Date(weekWindow.resetsAt)
            usage.hasSessionLimit = true
            usage.sessionPercentage = weekPct
            usage.sessionResetTime = weekReset ?? now.addingTimeInterval(Constants.weeklyWindow)
            // Primary slot assumes a 5-hour pace marker; hide it there and show real weekly pace in popover quotas.
            usage.sessionResetKnown = false

            usage.hasWeeklyLimit = true
            usage.weeklyPercentage = monthPct
            usage.weeklyResetTime = fallbackMonthReset
            usage.weeklyResetKnown = false

            usage.quotas = [
                UsageQuota(
                    id: "vibe-week",
                    titleKey: "mistral_vibe.quota.vibe_code",
                    window: .weekly,
                    usedPercentage: weekPct,
                    resetTime: weekReset
                ),
                UsageQuota(
                    id: "vibe-month",
                    titleKey: "mistral_vibe.quota.vibe_code",
                    window: .monthly,
                    usedPercentage: monthPct,
                    resetTime: monthReset
                )
            ]
        } else {
            usage.hasSessionLimit = true
            usage.sessionPercentage = monthPct
            usage.sessionResetTime = fallbackMonthReset
            usage.sessionResetKnown = false

            usage.hasWeeklyLimit = false
            usage.weeklyPercentage = 0
            usage.weeklyResetKnown = false

            usage.quotas = [
                UsageQuota(
                    id: "vibe-month",
                    titleKey: "mistral_vibe.quota.vibe_code",
                    window: .monthly,
                    usedPercentage: monthPct,
                    resetTime: monthReset
                )
            ]
        }

        return usage
    }

    private static func clampPercentage(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 100)
    }
}
