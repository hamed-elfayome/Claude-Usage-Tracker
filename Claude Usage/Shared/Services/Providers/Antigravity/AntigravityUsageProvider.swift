import Foundation

/// Usage provider for Google Antigravity (`agy` CLI).
final class AntigravityUsageProvider: UsageProviderService {
    static let shared = AntigravityUsageProvider()

    let provider: Provider = .antigravity

    private let cliService = AntigravityCLIService.shared

    private init() {}

    func hasCredentials(for profile: Profile) -> Bool {
        cliService.isInstalled()
    }

    func fetchUsage(for profile: Profile) async throws -> ClaudeUsage {
        try await cliService.fetchUsage(includeThirdParty: profile.showAntigravityThirdPartyModels)
    }
}
