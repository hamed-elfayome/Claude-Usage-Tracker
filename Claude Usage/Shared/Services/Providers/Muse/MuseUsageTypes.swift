import Foundation

/// Parsed semantic version of the local `muse` CLI (e.g. `1.5.0-R11039.1`).
struct MuseCLIVersion: Equatable, Comparable {
    let major: Int
    let minor: Int
    let patch: Int
    let raw: String

    /// `muse usage --json` was introduced in Muse Code 1.4.13; older builds
    /// interpret unknown subcommands as a chat prompt.
    static let minimumUsageVersion = MuseCLIVersion(major: 1, minor: 4, patch: 13, raw: "1.4.13")

    init(major: Int, minor: Int, patch: Int, raw: String = "") {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.raw = raw.isEmpty ? "\(major).\(minor).\(patch)" : raw
    }

    var formatted: String {
        "\(major).\(minor).\(patch)"
    }

    var supportsUsageCommand: Bool {
        self >= Self.minimumUsageVersion
    }

    static func < (lhs: MuseCLIVersion, rhs: MuseCLIVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    static func parse(_ text: String) -> MuseCLIVersion? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let pattern = #"(\d+)\.(\d+)\.(\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let majorRange = Range(match.range(at: 1), in: trimmed),
              let minorRange = Range(match.range(at: 2), in: trimmed),
              let patchRange = Range(match.range(at: 3), in: trimmed),
              let major = Int(trimmed[majorRange]),
              let minor = Int(trimmed[minorRange]),
              let patch = Int(trimmed[patchRange]) else {
            return nil
        }

        return MuseCLIVersion(major: major, minor: minor, patch: patch, raw: trimmed)
    }
}

struct MuseUsageWindow: Equatable {
    let usedPercent: Double
    let resetsAt: Date?
}

struct MuseUsageReading: Equatable {
    let tier: String?
    let window: MuseUsageWindow?
    let weekly: MuseUsageWindow?

    func toClaudeUsage(now: Date = Date()) -> ClaudeUsage {
        var usage = ClaudeUsage(
            sessionTokensUsed: 0,
            sessionLimit: 0,
            sessionPercentage: window?.usedPercent ?? 0,
            sessionResetTime: window?.resetsAt ?? now.addingTimeInterval(5 * 3600),
            hasSessionLimit: window != nil,
            hasWeeklyLimit: weekly != nil,
            weeklyTokensUsed: 0,
            weeklyLimit: 0,
            weeklyPercentage: weekly?.usedPercent ?? 0,
            weeklyResetTime: weekly?.resetsAt ?? now.nextMonday1259pm(),
            opusWeeklyTokensUsed: 0,
            opusWeeklyPercentage: 0,
            sonnetWeeklyTokensUsed: 0,
            sonnetWeeklyPercentage: 0,
            designWeeklyTokensUsed: 0,
            designWeeklyPercentage: 0,
            fableWeeklyTokensUsed: 0,
            fableWeeklyPercentage: 0,
            planType: tier,
            lastUpdated: now,
            userTimezone: .current
        )
        // A window muse reports without a reset gets a placeholder that is never
        // shown or used for pace (#391).
        usage.sessionResetKnown = window?.resetsAt != nil
        usage.weeklyResetKnown = weekly?.resetsAt != nil
        return usage
    }
}

enum MuseUsageParser {
    /// Checks `muse --help` output for a `usage` subcommand under `Commands:`
    /// so unversioned installs never accidentally pass `usage` as a prompt.
    static func helpListsUsageCommand(_ helpText: String) -> Bool {
        let clean = stripANSI(helpText)
        let lines = clean.components(separatedBy: .newlines)

        var inCommandsSection = false
        for line in lines {
            if !inCommandsSection {
                if line.range(of: #"^Commands:\s*$"#, options: .regularExpression) != nil {
                    inCommandsSection = true
                }
                continue
            }

            // A non-empty line starting with a non-whitespace character ends the Commands block.
            if !line.isEmpty, let first = line.first, !first.isWhitespace {
                break
            }

            if line.range(of: #"^\s+usage(?:\s{2,}|\s*$)"#, options: .regularExpression) != nil {
                return true
            }
        }
        return false
    }

    static func parseStdout(_ stdout: String, now: Date = Date()) throws -> MuseUsageReading {
        let clean = stripANSI(stdout).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            throw AppError(
                code: .apiInvalidResponse,
                message: "error.muse_invalid_response".localized,
                technicalDetails: "Empty stdout from muse usage --json",
                isRecoverable: true
            )
        }

        let object = try decodeJSONObject(from: clean)

        guard let schemaVersion = numberValue(object["schemaVersion"]), schemaVersion == 1,
              object.keys.contains("allowance") else {
            throw AppError(
                code: .apiInvalidResponse,
                message: "error.muse_invalid_response".localized,
                technicalDetails: "Unexpected muse usage schema (expected schemaVersion 1 and allowance)",
                isRecoverable: true
            )
        }

        let reason = object["reason"] as? String

        if object["allowance"] is NSNull {
            throw missingAllowanceError(reason: reason)
        }

        guard let allowance = object["allowance"] as? [String: Any] else {
            throw AppError(
                code: .apiInvalidResponse,
                message: "error.muse_invalid_response".localized,
                technicalDetails: "muse usage allowance field is not a JSON object",
                isRecoverable: true
            )
        }

        let window = try parseWindow(allowance["window"])
        let weekly = try parseWindow(allowance["weekly"])

        if window == nil && weekly == nil {
            throw missingAllowanceError(reason: reason)
        }

        let rawTier = allowance["tier"] as? String
        let tier = (rawTier?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }

        return MuseUsageReading(tier: tier, window: window, weekly: weekly)
    }

    // MARK: - Helpers

    private static func decodeJSONObject(from text: String) throws -> [String: Any] {
        if let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }

        // Fallback if log lines precede or follow the JSON line.
        for line in text.components(separatedBy: .newlines).reversed() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{"),
                  let data = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            return obj
        }

        throw AppError(
            code: .apiInvalidResponse,
            message: "error.muse_invalid_response".localized,
            technicalDetails: "Could not parse JSON from muse usage output",
            isRecoverable: true
        )
    }

    private static func parseWindow(_ raw: Any?) throws -> MuseUsageWindow? {
        guard let raw, !(raw is NSNull) else { return nil }

        guard let dict = raw as? [String: Any],
              let usedPercent = numberValue(dict["usedPercent"]),
              usedPercent.isFinite,
              usedPercent >= 0 else {
            throw AppError(
                code: .apiInvalidResponse,
                message: "error.muse_invalid_response".localized,
                technicalDetails: "Malformed window object in muse usage output",
                isRecoverable: true
            )
        }

        var resetsAt: Date?
        if let rawReset = dict["resetsAtMs"], !(rawReset is NSNull) {
            guard let ms = numberValue(rawReset), ms.isFinite, ms > 0 else {
                throw AppError(
                    code: .apiInvalidResponse,
                    message: "error.muse_invalid_response".localized,
                    technicalDetails: "Invalid resetsAtMs in muse usage output",
                    isRecoverable: true
                )
            }
            resetsAt = Date(timeIntervalSince1970: ms / 1000.0)
        }

        let clamped = min(100.0, max(0.0, usedPercent))
        return MuseUsageWindow(usedPercent: clamped, resetsAt: resetsAt)
    }

    private static func missingAllowanceError(reason: String?) -> AppError {
        switch reason {
        case "api_key":
            return AppError(
                code: .providerCredentialsNotFound,
                message: "error.muse_api_key".localized,
                isRecoverable: true,
                recoverySuggestion: "error.muse_api_key.suggestion".localized
            )
        case "no_allowance":
            return AppError(
                code: .providerCredentialsNotFound,
                message: "error.muse_no_allowance".localized,
                isRecoverable: true
            )
        default:
            return AppError(
                code: .apiInvalidResponse,
                message: "error.muse_no_allowance".localized,
                technicalDetails: reason.map { "reason=\($0)" },
                isRecoverable: true
            )
        }
    }

    private static func numberValue(_ raw: Any?) -> Double? {
        if let n = raw as? NSNumber {
            // Reject booleans bridged as NSNumber.
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.doubleValue
        }
        return nil
    }

    private static func stripANSI(_ text: String) -> String {
        text.replacingOccurrences(
            of: "\u{001B}\\[[0-9;]*[A-Za-z]",
            with: "",
            options: .regularExpression
        )
    }
}
