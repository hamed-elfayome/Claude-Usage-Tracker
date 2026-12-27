//
//  QwenCloudAccountView.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//
//  Settings view for the QwenCloud profile: sign in through the browser
//  (Alibaba Cloud account, Intl site), test the connection, sign out.
//

import SwiftUI

struct QwenCloudAccountView: View {
    @StateObject private var profileManager = ProfileManager.shared

    @State private var signInTask: Task<Void, Never>?
    @State private var signInError: String?
    @State private var isTesting = false
    /// True while a sign-out's background revoke runs: one sign-out at a time.
    @State private var isSigningOut = false
    @State private var testResult: TestResult?

    private enum TestResult {
        case success([String])
        case failure(String)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                SettingsPageHeader(
                    title: "qwencloud.title".localized,
                    subtitle: "qwencloud.subtitle".localized
                )

                if let profile = profileManager.settingsProfile {
                    accountCard(for: profile)
                    if profile.hasQwenCloudSignIn {
                        connectionCard(for: profile)
                    }
                }
            }
            .padding()
        }
        .onDisappear { signInTask?.cancel() }
    }

    // MARK: - Account

    private func accountCard(for profile: Profile) -> some View {
        let stored = QwenCloudStoredCredentials.parse(profile.qwencloudCredentialsJSON)

        return SettingsSectionCard(
            title: "qwencloud.account_title".localized,
            subtitle: "qwencloud.account_subtitle".localized
        ) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                HStack(spacing: DesignTokens.Spacing.iconText) {
                    Image(systemName: stored != nil ? "checkmark.circle.fill" : "person.crop.circle.badge.questionmark")
                        .font(.system(size: DesignTokens.Icons.standard))
                        .foregroundColor(stored != nil ? .green : .secondary)
                        .frame(width: DesignTokens.Spacing.iconFrame)

                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                        Text(stored != nil ? "qwencloud.signed_in".localized : "qwencloud.not_signed_in".localized)
                            .font(DesignTokens.Typography.body)
                        if let signedInAt = stored?.signedInAt {
                            Text("qwencloud.signed_in_at".localized(with: Self.relativeString(signedInAt)))
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.secondary)
                        } else if stored == nil {
                            Text("qwencloud.sign_in_hint".localized)
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                HStack(spacing: DesignTokens.Spacing.medium) {
                    if signInTask != nil {
                        ProgressView().controlSize(.small)
                        Text("qwencloud.waiting_for_browser".localized)
                            .font(DesignTokens.Typography.caption)
                            .foregroundColor(.secondary)
                        Button("common.cancel".localized) { signInTask?.cancel() }
                    } else if stored != nil {
                        Button("qwencloud.sign_in_again".localized) { startSignIn(for: profile) }
                        Button("qwencloud.sign_out".localized, role: .destructive) { signOut(profile) }
                            .disabled(isSigningOut)
                    } else {
                        Button("qwencloud.sign_in".localized) { startSignIn(for: profile) }
                            .buttonStyle(.borderedProminent)
                    }
                }

                if let signInError {
                    Label(signInError, systemImage: "xmark.circle.fill")
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Connection test

    private func connectionCard(for profile: Profile) -> some View {
        SettingsSectionCard(
            title: "qwencloud.connection_title".localized,
            subtitle: "qwencloud.connection_subtitle".localized
        ) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                Button {
                    testConnection(for: profile)
                } label: {
                    if isTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("qwencloud.test_connection".localized)
                    }
                }
                .disabled(isTesting || signInTask != nil)

                switch testResult {
                case .success(let lines):
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                        Label("qwencloud.test_success".localized, systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        ForEach(lines, id: \.self) { line in
                            Text(line)
                                .foregroundColor(.secondary)
                        }
                    }
                    .font(DesignTokens.Typography.caption)
                case .failure(let message):
                    Label(message, systemImage: "xmark.circle.fill")
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                case nil:
                    EmptyView()
                }
            }
        }
    }

    // MARK: - Actions

    private func startSignIn(for profile: Profile) {
        signInError = nil
        testResult = nil
        let profileId = profile.id
        signInTask = Task { @MainActor in
            defer { signInTask = nil }
            do {
                try await Self.signIn(profileId: profileId)
                NotificationCenter.default.post(name: .credentialsChanged, object: nil)
            } catch let error as AppError where error.code == .providerSignInCancelled {
                // The user cancelled: nothing to report.
            } catch is CancellationError {
            } catch {
                signInError = (error as? AppError)?.message ?? error.localizedDescription
            }
        }
    }

    /// Runs the browser sign-in and stores the result on the profile. Shared
    /// with the setup wizard.
    @MainActor
    static func signIn(profileId: UUID) async throws {
        let tokens = try await QwenCloudSignInFlow().run()
        try QwenCloudAuthService.shared.completeSignIn(tokens, profileId: profileId)
    }

    /// Deletes the sign-in and tells the app at once; the token revoke runs
    /// in the background and never delays the credential refresh.
    private func signOut(_ profile: Profile) {
        guard !isSigningOut else { return }
        isSigningOut = true
        testResult = nil
        signInError = nil
        let revoke = QwenCloudAuthService.shared.signOut(profileId: profile.id)
        NotificationCenter.default.post(name: .credentialsChanged, object: nil)
        Task { @MainActor in
            await revoke?.value
            isSigningOut = false
        }
    }

    private func testConnection(for profile: Profile) {
        isTesting = true
        testResult = nil
        Task { @MainActor in
            do {
                let snapshot = try await QwenCloudUsageProvider.shared.fetchSnapshot(for: profile)
                testResult = .success(Self.summaryLines(snapshot))
            } catch {
                testResult = .failure((error as? AppError)?.message ?? error.localizedDescription)
            }
            isTesting = false
        }
    }

    /// Plan, monthly usage, Credit Packs and reset, as far as reported.
    static func summaryLines(_ snapshot: QwenCloudSnapshot) -> [String] {
        var lines: [String] = []
        let usage = QwenCloudUsageMapper.mapToUsage(snapshot)

        if let subscription = snapshot.subscription, let spec = subscription.specCode {
            var plan = "qwencloud.test_plan".localized(with: spec.capitalized)
            if let status = subscription.status { plan += " · \(status)" }
            if let days = subscription.remainingDays {
                plan += " · " + "qwencloud.test_remaining_days".localized(with: days)
            }
            lines.append(plan)
        }

        if let monthly = snapshot.usage.window(count: 1, unit: .month) {
            let credits = QwenCloudUsageMapper.credits(monthly, specCode: snapshot.subscription?.specCode,
                                                       quotaConfig: snapshot.quotaConfig)
            let percent = String(format: "%.1f", usage.weeklyPercentage)
            if let used = credits.used, let total = credits.total {
                lines.append("qwencloud.test_monthly_credits".localized(with: percent, Self.number(used), Self.number(total)))
            } else {
                lines.append("qwencloud.test_monthly".localized(with: percent))
            }
            if let reset = usage.knownWeeklyResetTime {
                lines.append("qwencloud.test_reset".localized(with: Self.dateString(reset)))
            }
        } else if usage.hasSessionLimit || usage.hasWeeklyLimit {
            lines.append("qwencloud.test_legacy".localized(with: String(format: "%.1f", usage.sessionPercentage),
                                                             String(format: "%.1f", usage.weeklyPercentage)))
        } else {
            lines.append("qwencloud.test_no_windows".localized)
        }

        if let balance = usage.creditsBalance {
            lines.append("qwencloud.test_credit_packs".localized(with: Self.number(balance)))
        }
        return lines
    }

    private static func number(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(Int(value))
    }

    private static func dateString(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
    }

    private static func relativeString(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
