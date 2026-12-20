//
//  GeminiUsageProvider.swift
//  Claude Usage
//
//  Gemini CLI quota. Google reports a quota per model that resets daily; the
//  popover lists every model, and the menu bar shows the most-used one. The
//  CLI has one Google login per Mac, so every Gemini profile shares one
//  cached reading (like Antigravity).
//

import Foundation

nonisolated enum GeminiUsageMapper {
    /// Readable model name: "gemini-2.5-pro" → "Gemini 2.5 Pro".
    static func displayName(forModel id: String) -> String {
        id.split(separator: "-").map { part -> String in
            let word = String(part)
            if word.first?.isNumber == true { return word }
            return word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    /// Least quota left first; ties by model id so the order is stable.
    static func tighterFirst(_ a: GeminiQuotaBucket, _ b: GeminiQuotaBucket) -> Bool {
        if a.remainingFraction != b.remainingFraction { return a.remainingFraction < b.remainingFraction }
        return a.modelID < b.modelID
    }

    static func usage(from reading: GeminiQuotaReading, now: Date = Date()) -> ClaudeUsage {
        // One bucket per model: the tightest if a model reports several token types.
        var tightest: [String: GeminiQuotaBucket] = [:]
        for bucket in reading.buckets {
            if let existing = tightest[bucket.modelID], existing.remainingFraction <= bucket.remainingFraction { continue }
            tightest[bucket.modelID] = bucket
        }
        let models = tightest.values.sorted(by: tighterFirst)

        var usage = ClaudeUsage.empty
        usage.planType = reading.tierName
        usage.weeklyLimit = 0
        usage.hasWeeklyLimit = false
        usage.quotas = models.map { bucket in
            UsageQuota(
                id: bucket.modelID,
                titleKey: displayName(forModel: bucket.modelID),
                window: .daily,
                usedPercentage: (1 - bucket.remainingFraction) * 100,
                resetTime: bucket.resetTime
            )
        }
        guard let primary = models.first else {
            // No model has a quota yet (the CLI shows none before first use either).
            usage.hasSessionLimit = false
            return usage
        }
        // The menu bar's primary slot carries the most-used model. Its window is a
        // day, not the 5 hours the slot's pace marker assumes, so the reset is
        // marked unknown there; the popover rows show the real daily pace.
        usage.hasSessionLimit = true
        usage.sessionPercentage = (1 - primary.remainingFraction) * 100
        usage.sessionResetTime = primary.resetTime ?? now.addingTimeInterval(24 * 3600)
        usage.sessionResetKnown = false
        usage.lastUpdated = now
        return usage
    }
}

@MainActor
final class GeminiUsageProvider: UsageProviderService {
    static let shared = GeminiUsageProvider()

    let provider: Provider = .gemini

    private let client: GeminiQuotaClient
    private let maxAge: TimeInterval
    private var cached: (at: Date, reading: GeminiQuotaReading)?
    private var inFlight: Task<GeminiQuotaReading, Error>?

    init(client: GeminiQuotaClient = GeminiQuotaClient(), maxAge: TimeInterval = 10) {
        self.client = client
        self.maxAge = maxAge
    }

    func hasCredentials(for profile: Profile) -> Bool {
        GeminiOAuthCredentials.fileExists(at: client.credentialsURL)
    }

    func fetchUsage(for profile: Profile) async throws -> ClaudeUsage {
        try await fetchUsage(forceRefresh: false)
    }

    /// `forceRefresh` bypasses the shared reading ("Test connection").
    func fetchUsage(forceRefresh: Bool) async throws -> ClaudeUsage {
        GeminiUsageMapper.usage(from: try await reading(forceRefresh: forceRefresh))
    }

    func reading(forceRefresh: Bool = false) async throws -> GeminiQuotaReading {
        if !forceRefresh, let cached, Date().timeIntervalSince(cached.at) < maxAge { return cached.reading }
        if let inFlight { return try await inFlight.value }
        let client = self.client
        let task = Task { () throws -> GeminiQuotaReading in
            do {
                return try await client.fetch()
            } catch let error as GeminiError {
                throw error.appError
            }
        }
        inFlight = task
        defer { inFlight = nil }
        let reading = try await task.value
        cached = (Date(), reading)
        return reading
    }
}
