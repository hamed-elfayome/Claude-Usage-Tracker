//
//  MistralVibeUsageProvider.swift
//  Claude Usage
//
//  UsageProviderService adapter for Mistral Vibe CLI.
//

import Foundation

final class MistralVibeUsageProvider: UsageProviderService {
    static let shared = MistralVibeUsageProvider()

    let provider: Provider = .mistralVibe

    private let authService = MistralVibeAuthService.shared
    private let apiService = MistralVibeAPIService.shared

    private init() {}

    func hasCredentials(for profile: Profile) -> Bool {
        profile.hasUsageCredentials
    }

    func fetchUsage(for profile: Profile) async throws -> ClaudeUsage {
        if profile.mistralVibeAPIKey == nil {
            let (activeProfileId, allProfiles) = await MainActor.run {
                (ProfileManager.shared.activeProfile(for: .mistralVibe)?.id, ProfileManager.shared.profiles)
            }
            guard Self.mayUseSharedCLICredentials(profile, activeProfileId: activeProfileId, profiles: allProfiles) else {
                throw AppError(
                    code: .providerCredentialsNotFound,
                    message: "error.mistral_vibe_credentials_not_found".localized,
                    technicalDetails: "Non-active profile '\(profile.name)' has no per-profile Mistral API key, and local CLI credentials could belong to another Mistral Vibe profile",
                    isRecoverable: true,
                    recoverySuggestion: "error.mistral_vibe_credentials_not_found.suggestion".localized
                )
            }
        }

        let credentials = try authService.loadCredentials(for: profile)
        let reading = try await apiService.fetchReading(credentials: credentials)
        return MistralVibeAPIService.mapToUsage(reading)
    }

    /// The active profile may always use local CLI credentials. A non-active
    /// profile may do so only when it is the single Mistral Vibe profile
    /// without a per-profile API key.
    static func mayUseSharedCLICredentials(
        _ profile: Profile,
        activeProfileId: UUID?,
        profiles: [Profile]
    ) -> Bool {
        if profile.id == activeProfileId { return true }
        let sharingProfiles = profiles.filter { $0.provider == .mistralVibe && $0.mistralVibeAPIKey == nil }
        return sharingProfiles.count == 1 && sharingProfiles.first?.id == profile.id
    }
}
