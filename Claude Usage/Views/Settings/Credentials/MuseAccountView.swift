//
//  MuseAccountView.swift
//  Claude Usage
//
//  Credentials view for Meta Muse Code profiles: detects the local `muse`
//  CLI, runs `muse usage --json` silently (0 tokens), and displays the
//  detected subscription tier or actionable errors.
//

import SwiftUI

struct MuseAccountView: View {
    @StateObject private var profileManager = ProfileManager.shared

    @State private var detectedPath: String?
    @State private var detectedVersion: MuseCLIVersion?
    @State private var isDetecting = false
    @State private var isTesting = false
    @State private var testResult: TestResult?

    private enum TestResult {
        case success(tier: String?, sessionPct: Double, weeklyPct: Double)
        case failure(String)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                SettingsPageHeader(
                    title: "muse.title".localized,
                    subtitle: "muse.subtitle".localized
                )

                if let profile = profileManager.settingsProfile {
                    statusCard(for: profile)
                    detectionCard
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
                Text(connected ? "muse.connected".localized : "muse.not_connected".localized)
                    .font(DesignTokens.Typography.bodyMedium)

                if connected {
                    Text("muse.source_cli".localized)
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
                    Text("muse.test_connection".localized)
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
            title: "muse.cli_detection_title".localized,
            subtitle: "muse.cli_detection_subtitle".localized
        ) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                if let path = detectedPath {
                    HStack(spacing: DesignTokens.Spacing.iconText) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: DesignTokens.Icons.standard))
                            .foregroundColor(.green)
                            .frame(width: DesignTokens.Spacing.iconFrame)

                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                            Text("muse.cli_detected".localized)
                                .font(DesignTokens.Typography.body)
                            Text(path)
                                .font(DesignTokens.Typography.monospaced)
                                .foregroundColor(.secondary)
                            if let version = detectedVersion {
                                Text("muse.cli_version".localized(with: version.formatted))
                                    .font(DesignTokens.Typography.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    Text("muse.live_read_note".localized)
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.secondary)
                } else {
                    HStack(spacing: DesignTokens.Spacing.iconText) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: DesignTokens.Icons.standard))
                            .foregroundColor(.orange)
                            .frame(width: DesignTokens.Spacing.iconFrame)

                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                            Text("muse.cli_not_detected".localized)
                                .font(DesignTokens.Typography.body)
                            Text("muse.cli_not_detected_hint".localized)
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                HStack {
                    Button("muse.rescan".localized) {
                        refreshDetection()
                    }
                    .disabled(isDetecting)

                    if let result = testResult {
                        Spacer()
                        switch result {
                        case .success(let tier, let sessionPct, let weeklyPct):
                            let summary: String = {
                                let stats = "\(Int(sessionPct.rounded()))% / \(Int(weeklyPct.rounded()))%"
                                if let tier {
                                    return "\(tier) (\(stats))"
                                }
                                return stats
                            }()
                            Label(
                                "muse.test_success".localized(with: summary),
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

    // MARK: - Actions

    private func refreshDetection() {
        isDetecting = true
        detectedPath = MuseCLIService.shared.resolveExecutablePath()
        testResult = nil
        Task {
            let detected = await MuseCLIService.shared.detectCLI()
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
                let usage = try await MuseUsageProvider.shared.fetchUsage(for: profile)
                await MainActor.run {
                    testResult = .success(
                        tier: usage.planType,
                        sessionPct: usage.sessionPercentage,
                        weeklyPct: usage.weeklyPercentage
                    )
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
