import Foundation

/// Usage provider for Meta Muse Code (`muse` CLI).
final class MuseUsageProvider: UsageProviderService {
    static let shared = MuseUsageProvider()

    let provider: Provider = .muse

    private let cliService = MuseCLIService.shared

    private init() {}

    func hasCredentials(for profile: Profile) -> Bool {
        cliService.isInstalled()
    }

    func fetchUsage(for profile: Profile) async throws -> ClaudeUsage {
        try await cliService.fetchUsage()
    }
}
