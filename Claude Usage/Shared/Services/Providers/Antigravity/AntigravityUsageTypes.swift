import Foundation

// MARK: - CLI Version

/// Semantic version parsed from `agy --version` (e.g. `1.5.32`).
struct AntigravityCLIVersion: Comparable, Equatable {
    let major: Int
    let minor: Int
    let patch: Int

    static let minSupportedUsageVersion = AntigravityCLIVersion(major: 1, minor: 1, patch: 11)
    static let minUsageSubcommandVersion = AntigravityCLIVersion(major: 1, minor: 5, patch: 22)

    var formatted: String {
        "\(major).\(minor).\(patch)"
    }

    init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// Extracts the first `MAJOR.MINOR.PATCH` version tuple from `agy --version` output.
    static func parse(_ raw: String) -> AntigravityCLIVersion? {
        let pattern = #"(\d+)\.(\d+)\.(\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let r1 = Range(match.range(at: 1), in: raw),
              let r2 = Range(match.range(at: 2), in: raw),
              let r3 = Range(match.range(at: 3), in: raw),
              let major = Int(raw[r1]),
              let minor = Int(raw[r2]),
              let patch = Int(raw[r3]) else {
            return nil
        }
        return AntigravityCLIVersion(major: major, minor: minor, patch: patch)
    }

    static func < (lhs: AntigravityCLIVersion, rhs: AntigravityCLIVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    /// Selects the appropriate non-billing CLI arguments for the detected `agy` version.
    static func argsForVersion(_ version: AntigravityCLIVersion) throws -> [String] {
        if version >= minUsageSubcommandVersion {
            return ["usage", "--output-format", "json"]
        }
        if version >= minSupportedUsageVersion {
            return ["-p", "/usage", "--output-format", "json", "--print-timeout", "20s"]
        }
        throw AppError(
            code: .apiInvalidResponse,
            message: "error.antigravity_unsupported_version".localized(with: version.formatted),
            technicalDetails: "agy \(version.formatted) is older than minimum supported \(minSupportedUsageVersion.formatted)",
            isRecoverable: true,
            recoverySuggestion: "error.antigravity_unsupported_version.suggestion".localized
        )
    }
}

// MARK: - Tolerant DTOs

struct AntigravityUsageEnvelope: Decodable {
    let status: String?
    let error: String?
    let conversationId: String?
    let numTurns: Int?
    let deniedActions: [String]?
    let command: AntigravityUsageCommand?

    private enum CodingKeys: String, CodingKey {
        case status
        case error
        case conversationId = "conversation_id"
        case numTurns = "num_turns"
        case deniedActions = "denied_actions"
        case command
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        conversationId = try? c.decodeIfPresent(String.self, forKey: .conversationId)
        numTurns = try? c.decodeIfPresent(Int.self, forKey: .numTurns)
        deniedActions = try? c.decodeIfPresent([String].self, forKey: .deniedActions)
        command = try? c.decodeIfPresent(AntigravityUsageCommand.self, forKey: .command)
    }
}

struct AntigravityUsageCommand: Decodable {
    let name: String?
    let data: AntigravityUsageData?

    private enum CodingKeys: String, CodingKey {
        case name, data
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        data = try? c.decodeIfPresent(AntigravityUsageData.self, forKey: .data)
    }
}

struct AntigravityUsageData: Decodable {
    let description: String?
    let groups: [AntigravityUsageGroup]?

    private enum CodingKeys: String, CodingKey {
        case description, groups
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        groups = try? c.decodeIfPresent([AntigravityUsageGroup].self, forKey: .groups)
    }
}

struct AntigravityUsageGroup: Decodable {
    let name: String?
    let description: String?
    let buckets: [AntigravityUsageBucketDTO]?

    private enum CodingKeys: String, CodingKey {
        case name, description, buckets
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        buckets = try? c.decodeIfPresent([AntigravityUsageBucketDTO].self, forKey: .buckets)
    }
}

struct AntigravityUsageBucketDTO: Decodable {
    let id: String?
    let name: String?
    let description: String?
    let window: String?
    let remainingFraction: Double?
    let resetTime: String?
    let disabled: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, name, description, window
        case remainingFraction = "remaining_fraction"
        case resetTime = "reset_time"
        case disabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        window = try? c.decodeIfPresent(String.self, forKey: .window)
        remainingFraction = try? c.decodeIfPresent(Double.self, forKey: .remainingFraction)
        resetTime = try? c.decodeIfPresent(String.self, forKey: .resetTime)
        disabled = try? c.decodeIfPresent(Bool.self, forKey: .disabled)
    }
}

// MARK: - Parsed Reading & Mapping

struct AntigravityUsageReading: Equatable {
    let buckets: [UsageBucket]
    let description: String?

    /// Projects multi-pool buckets onto `ClaudeUsage`.
    /// The top-level session/weekly fields track the most constrained bucket in each
    /// window so the menu bar icon, widgets, history, and notifications reflect the
    /// tightest limit, while `usageBuckets` preserves all pools for the popover.
    func toClaudeUsage(now: Date = Date(), includeThirdParty: Bool = true) -> ClaudeUsage {
        let activeBuckets = includeThirdParty ? buckets : buckets.filter { !$0.isThirdPartyPool }
        let sessionBuckets = activeBuckets.filter { $0.windowKind == .session }
        let weeklyBuckets = activeBuckets.filter { $0.windowKind == .weekly }

        let primarySession = mostConstrainedBucket(in: sessionBuckets)
        let primaryWeekly = mostConstrainedBucket(in: weeklyBuckets)

        return ClaudeUsage(
            sessionTokensUsed: 0,
            sessionLimit: 0,
            sessionPercentage: primarySession?.usedPercentage ?? 0,
            sessionResetTime: primarySession?.resetTime ?? now.addingTimeInterval(Constants.sessionWindow),
            hasSessionLimit: !sessionBuckets.isEmpty,
            hasWeeklyLimit: !weeklyBuckets.isEmpty,
            weeklyTokensUsed: 0,
            weeklyLimit: 0,
            weeklyPercentage: primaryWeekly?.usedPercentage ?? 0,
            weeklyResetTime: primaryWeekly?.resetTime ?? now.addingTimeInterval(Constants.weeklyWindow),
            opusWeeklyTokensUsed: 0,
            opusWeeklyPercentage: 0,
            sonnetWeeklyTokensUsed: 0,
            sonnetWeeklyPercentage: 0,
            sonnetWeeklyResetTime: nil,
            designWeeklyTokensUsed: 0,
            designWeeklyPercentage: 0,
            designWeeklyResetTime: nil,
            fableWeeklyTokensUsed: 0,
            fableWeeklyPercentage: 0,
            fableWeeklyResetTime: nil,
            costUsed: nil,
            costLimit: nil,
            costCurrency: nil,
            overageBalance: nil,
            overageBalanceCurrency: nil,
            personalSpendUsed: nil,
            personalSpendCurrency: nil,
            planType: nil,
            creditsBalance: nil,
            creditsUnlimited: nil,
            usageBuckets: activeBuckets,
            lastUpdated: now,
            userTimezone: .current
        )
    }

    private func mostConstrainedBucket(in candidates: [UsageBucket]) -> UsageBucket? {
        candidates.max { lhs, rhs in
            if lhs.usedPercentage != rhs.usedPercentage {
                return lhs.usedPercentage < rhs.usedPercentage
            }
            // Tie-breaker: earliest non-nil resetTime is more urgent.
            switch (lhs.resetTime, rhs.resetTime) {
            case let (lDate?, rDate?):
                return lDate > rDate
            case (nil, _?):
                return true
            case (_?, nil):
                return false
            case (nil, nil):
                return false
            }
        }
    }
}

// MARK: - Parser

enum AntigravityUsageParser {
    private static let fractionalISOFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let standardISOFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func parseStdout(_ stdout: String) throws -> AntigravityUsageReading {
        let envelopes = extractEnvelopes(from: stdout)

        for envelope in envelopes where didRunModelTurn(envelope) {
            throw AppError(
                code: .apiInvalidResponse,
                message: "error.antigravity_model_turn".localized,
                technicalDetails: "agy usage envelope unexpectedly ran a model turn (num_turns=\(envelope.numTurns ?? 0))",
                isRecoverable: true,
                recoverySuggestion: "error.antigravity_model_turn.suggestion".localized
            )
        }

        for envelope in envelopes {
            if envelope.status == "SUCCESS",
               envelope.command?.name == "usage",
               let data = envelope.command?.data,
               let groups = data.groups {
                let parsedBuckets = parseGroups(groups)
                if !groups.isEmpty && parsedBuckets.isEmpty {
                    throw AppError(
                        code: .apiParsingFailed,
                        message: "error.antigravity_invalid_response".localized,
                        technicalDetails: "No valid quota buckets found in agy usage response",
                        isRecoverable: true
                    )
                }
                return AntigravityUsageReading(
                    buckets: parsedBuckets,
                    description: trimmedNonEmpty(data.description)
                )
            }
        }

        if let errorMessage = envelopes.compactMap({ $0.status == "ERROR" ? trimmedNonEmpty($0.error) : nil }).first {
            let lower = errorMessage.lowercased()
            if lower.contains("sign in") || lower.contains("login") || lower.contains("auth") || lower.contains("credential") {
                throw AppError(
                    code: .providerAuthExpired,
                    message: "error.antigravity_auth_required".localized,
                    technicalDetails: errorMessage,
                    isRecoverable: true,
                    recoverySuggestion: "error.antigravity_auth_required.suggestion".localized
                )
            }
            throw AppError(
                code: .apiServerError,
                message: "error.antigravity_server_error".localized,
                technicalDetails: errorMessage,
                isRecoverable: true
            )
        }

        throw AppError(
            code: .apiInvalidResponse,
            message: "error.antigravity_invalid_response".localized,
            technicalDetails: "No valid usage JSON envelope found in agy output",
            isRecoverable: true
        )
    }

    private static func extractEnvelopes(from stdout: String) -> [AntigravityUsageEnvelope] {
        let decoder = JSONDecoder()
        var result: [AntigravityUsageEnvelope] = []
        for line in stdout.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{") else { continue }
            if let data = trimmed.data(using: .utf8),
               let envelope = try? decoder.decode(AntigravityUsageEnvelope.self, from: data) {
                result.append(envelope)
            }
        }
        return result
    }

    private static func didRunModelTurn(_ envelope: AntigravityUsageEnvelope) -> Bool {
        if let turns = envelope.numTurns, turns > 0 {
            return true
        }
        if let denied = envelope.deniedActions, !denied.isEmpty {
            return true
        }
        return trimmedNonEmpty(envelope.conversationId) != nil
    }

    private static func parseGroups(_ groups: [AntigravityUsageGroup]) -> [UsageBucket] {
        var result: [UsageBucket] = []

        for group in groups {
            guard let rawGroupName = trimmedNonEmpty(group.name),
                  let rawBuckets = group.buckets else {
                continue
            }

            let displayGroupName = normalizeGroupName(rawGroupName)
            var groupBuckets: [UsageBucket] = []

            for rawBucket in rawBuckets {
                guard rawBucket.disabled != true,
                      let id = trimmedNonEmpty(rawBucket.id),
                      let fraction = rawBucket.remainingFraction,
                      fraction.isFinite else {
                    continue
                }

                let usedPercent = min(100.0, max(0.0, ((1.0 - fraction) * 100.0).rounded()))
                let windowKind = mapWindowKind(rawBucket.window)
                let windowLabel = formatWindowLabel(windowKind: windowKind, rawWindow: rawBucket.window, rawName: rawBucket.name)
                let resetDate = parseResetDate(rawBucket.resetTime)

                groupBuckets.append(UsageBucket(
                    id: id,
                    groupName: displayGroupName,
                    windowLabel: windowLabel,
                    windowKind: windowKind,
                    usedPercentage: usedPercent,
                    resetTime: resetDate
                ))
            }

            // Keep 5h before weekly within each group (matching Orca).
            groupBuckets.sort { sortOrder($0.windowKind) < sortOrder($1.windowKind) }
            result.append(contentsOf: groupBuckets)
        }

        return result
    }

    private static func sortOrder(_ kind: UsageBucket.WindowKind) -> Int {
        switch kind {
        case .session: return 0
        case .weekly: return 1
        case .other: return 2
        }
    }

    private static func normalizeGroupName(_ name: String) -> String {
        switch name.lowercased() {
        case "gemini models":
            return "Gemini"
        case "claude and gpt models":
            return "Claude/GPT"
        default:
            return name
        }
    }

    private static func mapWindowKind(_ raw: String?) -> UsageBucket.WindowKind {
        switch trimmedNonEmpty(raw)?.lowercased() {
        case "5h":
            return .session
        case "weekly":
            return .weekly
        default:
            return .other
        }
    }

    private static func formatWindowLabel(
        windowKind: UsageBucket.WindowKind,
        rawWindow: String?,
        rawName: String?
    ) -> String {
        switch windowKind {
        case .session:
            return "5h"
        case .weekly:
            return "menubar.weekly".localized
        case .other:
            return trimmedNonEmpty(rawWindow) ?? trimmedNonEmpty(rawName) ?? ""
        }
    }

    private static func parseResetDate(_ raw: String?) -> Date? {
        guard let text = trimmedNonEmpty(raw) else { return nil }
        let date = fractionalISOFormatter.date(from: text) ?? standardISOFormatter.date(from: text)
        guard let date, date.timeIntervalSince1970 > 0 else { return nil }
        return date
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
