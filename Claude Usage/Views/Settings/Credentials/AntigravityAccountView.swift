//
//  AntigravityAccountView.swift
//  Claude Usage
//
//  Credentials view for Google Antigravity profiles: detects the local `agy`
//  CLI, runs `agy usage --output-format json` silently (0 tokens), and
//  displays detected quota pools or actionable errors.
//

import SwiftUI

struct AntigravityAccountView: View {
    @StateObject private var profileManager = ProfileManager.shared

    @State private var detectedPath: String?
    @State private var detectedVersion: AntigravityCLIVersion?
    @State private var isDetecting = false
    @State private var isTesting = false
    @State private var testResult: TestResult?

    private enum TestResult {
        case success(poolCount: Int)
        case failure(String)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                SettingsPageHeader(
                    title: "antigravity.title".localized,
                    subtitle: "antigravity.subtitle".localized
                )

                if let profile = profileManager.activeProfile {
                    statusCard(for: profile)
                    detectionCard
                    displayOptionsCard(for: profile)
                }
            }
            .padding()
        }
        .onAppear { refreshDetection() }
    }

    // MARK: - Status

    private func statusCard(for profile: Profile) -> some View {
        let connected = detectedPath != nil

        return HStack(spacing: DesignTokens.Spacing.medium) {
            Circle()
                .fill(connected ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: DesignTokens.StatusDot.standard, height: DesignTokens.StatusDot.standard)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                Text(connected ? "antigravity.connected".localized : "antigravity.not_connected".localized)
                    .font(DesignTokens.Typography.bodyMedium)

                if connected {
                    Text("antigravity.source_cli".localized)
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
                    Text("antigravity.test_connection".localized)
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

    private var detectionCard: some View {
        SettingsSectionCard(
            title: "antigravity.cli_detection_title".localized,
            subtitle: "antigravity.cli_detection_subtitle".localized
        ) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                if let path = detectedPath {
                    HStack(spacing: DesignTokens.Spacing.iconText) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: DesignTokens.Icons.standard))
                            .foregroundColor(.green)
                            .frame(width: DesignTokens.Spacing.iconFrame)

                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                            Text("antigravity.cli_detected".localized)
                                .font(DesignTokens.Typography.body)
                            Text(path)
                                .font(DesignTokens.Typography.monospaced)
                                .foregroundColor(.secondary)
                            if let version = detectedVersion {
                                Text("antigravity.cli_version".localized(with: version.formatted))
                                    .font(DesignTokens.Typography.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    Text("antigravity.live_read_note".localized)
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.secondary)
                } else {
                    HStack(spacing: DesignTokens.Spacing.iconText) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: DesignTokens.Icons.standard))
                            .foregroundColor(.orange)
                            .frame(width: DesignTokens.Spacing.iconFrame)

                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                            Text("antigravity.cli_not_detected".localized)
                                .font(DesignTokens.Typography.body)
                            Text("antigravity.cli_not_detected_hint".localized)
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                HStack {
                    Button("antigravity.rescan".localized) {
                        refreshDetection()
                    }
                    .disabled(isDetecting)

                    if let result = testResult {
                        Spacer()
                        switch result {
                        case .success(let poolCount):
                            Label(
                                "antigravity.test_success".localized(with: poolCount),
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

    // MARK: - Display Options

    private func displayOptionsCard(for profile: Profile) -> some View {
        SettingsSectionCard(
            title: "antigravity.display_options_title".localized,
            subtitle: "antigravity.display_options_subtitle".localized
        ) {
            Toggle(isOn: Binding(
                get: { profile.showAntigravityThirdPartyModels },
                set: { newValue in
                    var updated = profile
                    updated.showAntigravityThirdPartyModels = newValue
                    profileManager.updateProfile(updated)
                    NotificationCenter.default.post(name: .credentialsChanged, object: nil)
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("antigravity.show_third_party_title".localized)
                        .font(DesignTokens.Typography.body)
                    Text("antigravity.show_third_party_desc".localized)
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
        }
    }

    // MARK: - Actions

    private func refreshDetection() {
        isDetecting = true
        detectedPath = AntigravityCLIService.shared.resolveExecutablePath()
        testResult = nil
        Task {
            let detected = await AntigravityCLIService.shared.detectCLI()
            await MainActor.run {
                detectedPath = detected?.path
                detectedVersion = detected?.version
                isDetecting = false
            }
        }
    }

    private func testConnection(for profile: Profile) {
        isTesting = true
        testResult = nil
        Task {
            do {
                let usage = try await AntigravityUsageProvider.shared.fetchUsage(for: profile)
                let poolCount = usage.usageBuckets?.count ?? 0
                await MainActor.run {
                    testResult = .success(poolCount: poolCount)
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
