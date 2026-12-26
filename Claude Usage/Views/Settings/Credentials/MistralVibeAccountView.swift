//
//  MistralVibeAccountView.swift
//  Claude Usage
//
//  Credentials view for Mistral Vibe profiles: auto-detects the Vibe CLI's
//  credentials (`MISTRAL_API_KEY`, `~/.vibe/.env`, `~/.vibe/oidc_tokens.json`,
//  or Keychain fallback), with an optional per-profile Mistral API key stored
//  in the Keychain and a connection test against `/v1/billing/budget`.
//

import SwiftUI

struct MistralVibeAccountView: View {
    @StateObject private var profileManager = ProfileManager.shared

    @State private var detectedCredentials: MistralVibeCredentials?
    @State private var manualAPIKey: String = ""
    @State private var isTesting = false
    @State private var testResult: TestResult?
    @State private var saveError: String?

    private enum TestResult {
        case success(plan: String?, percentage: Double)
        case failure(String)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                SettingsPageHeader(
                    title: "mistral_vibe.title".localized,
                    subtitle: "mistral_vibe.subtitle".localized
                )

                if let profile = profileManager.settingsProfile {
                    statusCard(for: profile)
                    detectionCard(for: profile)
                    manualEntryCard(for: profile)
                }
            }
            .padding()
        }
        .onAppear { refreshDetection() }
    }

    // MARK: - Status

    private func statusCard(for profile: Profile) -> some View {
        let usesManual = profile.mistralVibeAPIKey != nil
        let connected = usesManual || detectedCredentials != nil

        return HStack(spacing: DesignTokens.Spacing.medium) {
            Circle()
                .fill(connected ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: DesignTokens.StatusDot.standard, height: DesignTokens.StatusDot.standard)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                Text(connected ? "mistral_vibe.connected".localized : "mistral_vibe.not_connected".localized)
                    .font(DesignTokens.Typography.bodyMedium)

                if usesManual {
                    Text("mistral_vibe.source_manual".localized)
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.secondary)
                } else if let source = detectedCredentials?.source {
                    Text(sourceDescription(for: source))
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Button {
                testConnection(for: profile)
            } label: {
                if isTesting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text("mistral_vibe.test_connection".localized)
                }
            }
            .disabled(isTesting || !connected)
        }
        .padding(DesignTokens.Spacing.medium)
        .background(DesignTokens.Colors.cardBackground)
        .cornerRadius(DesignTokens.Radius.card)
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                .strokeBorder(DesignTokens.Colors.cardBorder, lineWidth: 1)
        )
    }

    // MARK: - Auto-detection

    private func detectionCard(for profile: Profile) -> some View {
        SettingsSectionCard(
            title: "mistral_vibe.cli_detection_title".localized,
            subtitle: "mistral_vibe.cli_detection_subtitle".localized
        ) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                if let credentials = detectedCredentials {
                    HStack(spacing: DesignTokens.Spacing.iconText) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: DesignTokens.Icons.standard))
                            .foregroundColor(.green)
                            .frame(width: DesignTokens.Spacing.iconFrame)

                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                            Text("mistral_vibe.cli_detected".localized)
                                .font(DesignTokens.Typography.body)
                            Text(sourceDescription(for: credentials.source))
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    if profile.mistralVibeAPIKey == nil {
                        Text("mistral_vibe.live_read_note".localized)
                            .font(DesignTokens.Typography.caption)
                            .foregroundColor(.secondary)
                    }
                } else {
                    HStack(spacing: DesignTokens.Spacing.iconText) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: DesignTokens.Icons.standard))
                            .foregroundColor(.orange)
                            .frame(width: DesignTokens.Spacing.iconFrame)

                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                            Text("mistral_vibe.cli_not_detected".localized)
                                .font(DesignTokens.Typography.body)
                            Text("mistral_vibe.cli_not_detected_hint".localized)
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                HStack {
                    Button("mistral_vibe.rescan".localized) {
                        refreshDetection(includeKeychain: true)
                    }

                    if let result = testResult {
                        switch result {
                        case .success(let plan, let percentage):
                            let pct = Int(percentage.rounded())
                            Label(
                                plan.map { "mistral_vibe.test_success_plan".localized(with: $0, pct) }
                                    ?? "mistral_vibe.test_success".localized(with: pct),
                                systemImage: "checkmark.circle.fill"
                            )
                            .font(DesignTokens.Typography.caption)
                            .foregroundColor(.green)
                        case .failure(let message):
                            Label(message, systemImage: "xmark.circle.fill")
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.red)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Manual API key

    private func manualEntryCard(for profile: Profile) -> some View {
        SettingsSectionCard(
            title: "mistral_vibe.manual_title".localized,
            subtitle: "mistral_vibe.manual_subtitle".localized
        ) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                if profile.mistralVibeAPIKey != nil {
                    HStack(spacing: DesignTokens.Spacing.iconText) {
                        Image(systemName: "key.fill")
                            .font(.system(size: DesignTokens.Icons.standard))
                            .foregroundColor(.accentColor)
                            .frame(width: DesignTokens.Spacing.iconFrame)
                        Text("mistral_vibe.manual_saved".localized)
                            .font(DesignTokens.Typography.body)
                        Spacer()
                        Button("mistral_vibe.manual_remove".localized, role: .destructive) {
                            saveManualAPIKey(nil, for: profile)
                        }
                    }
                } else {
                    SecureField("mistral_vibe.manual_placeholder".localized, text: $manualAPIKey)
                        .font(DesignTokens.Typography.monospaced)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        Button("mistral_vibe.manual_save".localized) {
                            saveManualAPIKey(manualAPIKey, for: profile)
                        }
                        .disabled(manualAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if let saveError {
                            Text(saveError)
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.red)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func sourceDescription(for source: MistralVibeCredentialSource) -> String {
        switch source {
        case .manualAPIKey: return "mistral_vibe.source_manual".localized
        case .environment: return "mistral_vibe.source_env".localized
        case .dotenvFile: return "mistral_vibe.source_dotenv".localized
        case .oidcFile: return "mistral_vibe.source_oidc".localized
        case .keychainAPIKey, .keychainOIDC: return "mistral_vibe.source_keychain".localized
        }
    }

    private func refreshDetection(includeKeychain: Bool = false) {
        detectedCredentials = MistralVibeAuthService.shared.detectCLICredentials(includeKeychain: includeKeychain)
    }

    private func saveManualAPIKey(_ key: String?, for profile: Profile) {
        saveError = nil
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let key, (trimmed?.isEmpty ?? true) {
            saveError = "error.mistral_vibe_credentials_not_found".localized
            return
        }
        var updated = profile
        updated.mistralVibeAPIKey = (trimmed?.isEmpty == false) ? trimmed : nil
        profileManager.updateProfile(updated)
        if updated.mistralVibeAPIKey == nil {
            manualAPIKey = ""
        }
        NotificationCenter.default.post(name: .credentialsChanged, object: nil)
    }

    private func testConnection(for profile: Profile) {
        isTesting = true
        testResult = nil
        Task {
            do {
                let usage = try await MistralVibeUsageProvider.shared.fetchUsage(for: profile)
                await MainActor.run {
                    testResult = .success(plan: usage.planType, percentage: usage.sessionPercentage)
                    isTesting = false
                }
            } catch {
                let message = (error as? AppError)?.message ?? error.localizedDescription
                await MainActor.run {
                    testResult = .failure(message)
                    isTesting = false
                }
            }
        }
    }
}
