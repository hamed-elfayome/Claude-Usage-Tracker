//
//  GeminiAccountView.swift
//  Claude Usage
//
//  Gemini profiles: shows whether the Gemini CLI's Google login is on this
//  Mac and tests the quota read. Also the setup wizard's Gemini step
//  (`onDone` / `onBack` set).
//

import SwiftUI

struct GeminiAccountView: View {
    var onDone: (() -> Void)? = nil
    var onBack: (() -> Void)? = nil

    @State private var signedIn = false
    @State private var email: String?
    @State private var cliInstalled = false
    @State private var isTesting = false
    @State private var testResult: TestResult?

    private enum TestResult {
        case success(String)
        case failure(String)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                SettingsPageHeader(title: "gemini.title".localized, subtitle: "gemini.subtitle".localized)
                statusCard
                loginCard
                Text("gemini.privacy_note".localized)
                    .font(DesignTokens.Typography.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if onDone != nil || onBack != nil {
                    HStack {
                        if let onBack {
                            Button("common.back".localized, action: onBack)
                        }
                        Spacer()
                        if let onDone {
                            // Reads the quota first: an account Google doesn't serve through
                            // the CLI gets the reason here, not a profile that never works.
                            Button("gemini.use_gemini".localized) {
                                testConnection { if $0 { onDone() } }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!signedIn || isTesting)
                        }
                    }
                }
            }
            .padding()
        }
        .onAppear(perform: rescan)
    }

    private var statusCard: some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            Circle()
                .fill(signedIn ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: DesignTokens.StatusDot.standard, height: DesignTokens.StatusDot.standard)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.extraSmall) {
                Text(signedIn ? "gemini.signed_in".localized : "gemini.not_signed_in".localized)
                    .font(DesignTokens.Typography.bodyMedium)
                if let email {
                    Text(email)
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            Button {
                testConnection()
            } label: {
                if isTesting { ProgressView().controlSize(.small) } else { Text("gemini.test_connection".localized) }
            }
            .disabled(isTesting || !signedIn)
        }
        .padding(DesignTokens.Spacing.medium)
        .background(DesignTokens.Colors.cardBackground)
        .cornerRadius(DesignTokens.Radius.card)
        .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.card).strokeBorder(DesignTokens.Colors.cardBorder, lineWidth: 1))
    }

    private var loginCard: some View {
        SettingsSectionCard(title: "gemini.login_title".localized, subtitle: "gemini.login_subtitle".localized) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                if !signedIn {
                    Text(cliInstalled ? "gemini.login_hint".localized : "gemini.install_hint".localized)
                        .font(DesignTokens.Typography.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(cliInstalled ? "gemini" : "npm install -g @google/gemini-cli")
                        .font(DesignTokens.Typography.monospaced)
                        .textSelection(.enabled)
                }
                Text("gemini.accounts_note".localized)
                    .font(DesignTokens.Typography.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("gemini.rescan".localized, action: rescan)
                    if let testResult {
                        Spacer()
                        switch testResult {
                        case .success(let text):
                            Label(text, systemImage: "checkmark.circle.fill")
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.green)
                        case .failure(let text):
                            Label(text, systemImage: "xmark.circle.fill")
                                .font(DesignTokens.Typography.caption)
                                .foregroundColor(.red)
                                .lineLimit(3)
                        }
                    }
                }
            }
        }
    }

    /// File reads and PATH lookups happen off the main thread.
    private func rescan() {
        testResult = nil
        Task.detached {
            let exists = GeminiOAuthCredentials.fileExists()
            let mail = GeminiOAuthCredentials.load()?.email
            let installed = GeminiCLILocator.executable() != nil
            await MainActor.run {
                signedIn = exists
                email = mail
                cliInstalled = installed
            }
        }
    }

    private func testConnection(completion: ((Bool) -> Void)? = nil) {
        isTesting = true
        testResult = nil
        Task {
            do {
                let usage = try await GeminiUsageProvider.shared.fetchUsage(forceRefresh: true)
                let models = usage.quotas.count
                let used = Int(usage.sessionPercentage)
                await MainActor.run {
                    testResult = .success("gemini.test_success".localized(with: models, used))
                    isTesting = false
                    completion?(true)
                }
            } catch {
                let message = (error as? AppError).map { [$0.message, $0.recoverySuggestion].compactMap { $0 }.joined(separator: " ") }
                    ?? error.localizedDescription
                await MainActor.run {
                    testResult = .failure(message)
                    isTesting = false
                    completion?(false)
                }
            }
        }
    }
}
