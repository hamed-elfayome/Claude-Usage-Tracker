//
//  ProviderRegistry.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-07-15.
//

import Foundation

/// The single seam between the app and its usage providers. Everything that
/// needs provider-specific data or behavior resolves it here — descriptors
/// for declarative facts (branding, capabilities), services for fetching.
///
/// Adding a provider = one descriptor entry + one service entry + a folder
/// under `Shared/Services/Providers/<Name>/`. See docs/ADDING_A_PROVIDER.md.
enum ProviderRegistry {

    // MARK: - Descriptors

    private static let descriptors: [Provider: ProviderDescriptor] = [
        .anthropic: ProviderDescriptor(
            id: .anthropic,
            displayName: "Anthropic",
            logoAssetName: "ProviderLogoAnthropic",
            logoSystemSymbolFallback: "sparkle",
            statusPageURL: URL(string: "https://status.claude.com/api/v2/status.json"),
            capabilities: ProviderCapabilities(
                tokenCounts: true,
                perModelBreakdown: true,
                consoleBilling: true,
                cliAccountSync: true,
                sessionWindow: true,
                autoStartSession: true,
                overageChecks: true,
                personalSpend: true,
                credits: false,
                profileSwitching: .cliSwap
            ),
            credentialSections: [.claudeAI, .apiConsole, .cliAccount],
            toolSections: [.claudeCode, .notchHUD],
            primaryWindowLabelKey: "usage.window.session",
            longWindow: .weekly,
            setupHintKey: "setup.choose_provider.anthropic_hint"
        ),
        .codex: ProviderDescriptor(
            id: .codex,
            displayName: "OpenAI Codex",
            logoAssetName: "ProviderLogoOpenAI",
            logoSystemSymbolFallback: "circle.hexagongrid",
            statusPageURL: URL(string: "https://status.openai.com/api/v2/status.json"),
            capabilities: ProviderCapabilities(
                tokenCounts: false,
                perModelBreakdown: false,
                consoleBilling: false,
                cliAccountSync: false,
                sessionWindow: true,
                autoStartSession: false,
                overageChecks: false,
                personalSpend: false,
                credits: true,
                profileSwitching: .trackingOnly
            ),
            credentialSections: [.codexAccount],
            toolSections: [],
            primaryWindowLabelKey: "usage.window.session",
            longWindow: .weekly,
            setupHintKey: "setup.choose_provider.codex_hint"
        ),
        .antigravity: ProviderDescriptor(
            id: .antigravity,
            displayName: "Google Antigravity",
            logoAssetName: "ProviderLogoAntigravity",
            logoSystemSymbolFallback: "scope",
            // Google publishes no Statuspage-compatible feed for Antigravity.
            statusPageURL: nil,
            capabilities: ProviderCapabilities(
                tokenCounts: false,
                perModelBreakdown: false,
                consoleBilling: false,
                cliAccountSync: false,
                sessionWindow: true,
                autoStartSession: false,
                overageChecks: false,
                personalSpend: false,
                credits: false,
                profileSwitching: .trackingOnly
            ),
            credentialSections: [.antigravityAccount],
            toolSections: [],
            primaryWindowLabelKey: "usage.window.session",
            longWindow: .weekly,
            setupHintKey: "setup.choose_provider.antigravity_hint"
        ),
        .muse: ProviderDescriptor(
            id: .muse,
            displayName: "Muse Code",
            logoAssetName: "ProviderLogoMuse",
            logoSystemSymbolFallback: "terminal",
            statusPageURL: nil,
            capabilities: ProviderCapabilities(
                tokenCounts: false,
                perModelBreakdown: false,
                consoleBilling: false,
                cliAccountSync: false,
                sessionWindow: true,
                autoStartSession: false,
                overageChecks: false,
                personalSpend: false,
                credits: false,
                profileSwitching: .trackingOnly
            ),
            credentialSections: [.museAccount],
            toolSections: [],
            primaryWindowLabelKey: "usage.window.session",
            longWindow: .weekly,
            setupHintKey: "setup.choose_provider.muse_hint"
        ),
        .grok: ProviderDescriptor(
            id: .grok,
            displayName: "Grok",
            logoAssetName: "ProviderLogoGrok",
            logoSystemSymbolFallback: "sparkles",
            // xAI publishes no Statuspage-compatible feed.
            // SuperGrok has one weekly quota, no short window.
            statusPageURL: nil,
            capabilities: ProviderCapabilities(
                tokenCounts: false,
                perModelBreakdown: false,
                consoleBilling: false,
                cliAccountSync: false,
                sessionWindow: false,
                autoStartSession: false,
                overageChecks: false,
                personalSpend: false,
                credits: false,
                profileSwitching: .trackingOnly
            ),
            credentialSections: [.grokAccount],
            toolSections: [],
            primaryWindowLabelKey: "usage.window.session",
            longWindow: .weekly,
            setupHintKey: "setup.choose_provider.grok_hint"
        ),
        .gemini: ProviderDescriptor(
            id: .gemini,
            displayName: "Gemini",
            logoAssetName: "ProviderLogoGemini",
            logoSystemSymbolFallback: "sparkle",
            // Google publishes no Statuspage-compatible feed for the Gemini CLI.
            // The short window is Gemini's daily quota.
            statusPageURL: nil,
            capabilities: ProviderCapabilities(
                tokenCounts: false,
                perModelBreakdown: false,
                consoleBilling: false,
                cliAccountSync: false,
                sessionWindow: true,
                autoStartSession: false,
                overageChecks: false,
                personalSpend: false,
                credits: false,
                profileSwitching: .trackingOnly
            ),
            credentialSections: [.geminiAccount],
            toolSections: [],
            primaryWindowLabelKey: "usage.window.daily",
            longWindow: .weekly,
            setupHintKey: "setup.choose_provider.gemini_hint"
        ),
        .qwencloud: ProviderDescriptor(
            id: .qwencloud,
            displayName: "QwenCloud",
            logoAssetName: "ProviderLogoQwenCloud",
            logoSystemSymbolFallback: "cloud",
            // Alibaba Cloud publishes no Statuspage-compatible feed.
            statusPageURL: nil,
            capabilities: ProviderCapabilities(
                tokenCounts: false,
                perModelBreakdown: false,
                consoleBilling: false,
                cliAccountSync: false,
                // Token Plan has one monthly quota, no 5-hour window.
                sessionWindow: false,
                autoStartSession: false,
                overageChecks: false,
                personalSpend: false,
                // Credit Packs: remaining credits, when the account has any.
                credits: true,
                // One in-app sign-in; v1 tracks a single account.
                profileSwitching: .none
            ),
            credentialSections: [.qwencloudAccount],
            toolSections: [],
            primaryWindowLabelKey: "usage.window.session",
            // Token Plan quotas reset monthly (one window since Sept 2026).
            longWindow: .monthly,
            setupHintKey: "setup.choose_provider.qwencloud_hint"
        ),
    ]

    static func descriptor(for provider: Provider) -> ProviderDescriptor {
        guard let descriptor = descriptors[provider] else {
            fatalError("ProviderRegistry: missing descriptor for \(provider.rawValue)")
        }
        return descriptor
    }

    // MARK: - Services

    static func service(for provider: Provider) -> UsageProviderService {
        switch provider {
        case .anthropic:
            return AnthropicUsageProvider.shared
        case .codex:
            return CodexUsageProvider.shared
        case .antigravity:
            return AntigravityUsageProvider.shared
        case .muse:
            return MuseUsageProvider.shared
        case .grok:
            return GrokUsageProvider.shared
        case .gemini:
            return GeminiUsageProvider.shared
        case .qwencloud:
            return QwenCloudUsageProvider.shared
        }
    }
}
