//
//  QwenCloudSetupView.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//

import SwiftUI

/// Wizard step for QwenCloud: sign in through the browser, then start
/// tracking. The sign-in is stored on the active profile before `onDone`,
/// which flips the profile's provider.
struct QwenCloudSetupView: View {
    let onDone: () -> Void
    let onBack: () -> Void

    @State private var signInTask: Task<Void, Never>?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                ZStack {
                    Circle()
                        .fill(Color.purple.opacity(0.12))
                        .frame(width: 80, height: 80)

                    ProviderLogoView(provider: .qwencloud, size: 36)
                        .foregroundColor(.purple)
                }

                Text("setup.qwencloud.title".localized)
                    .font(.system(size: 24, weight: .bold))

                Text("setup.qwencloud.description".localized)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 60)

                if signInTask != nil {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("qwencloud.waiting_for_browser".localized)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Button("common.cancel".localized) { signInTask?.cancel() }
                    }
                } else {
                    Button(action: startSignIn) {
                        HStack(spacing: 8) {
                            Image(systemName: "safari")
                            Text("qwencloud.sign_in".localized)
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 28)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 60)
                }

                Button(action: {
                    signInTask?.cancel()
                    onBack()
                }) {
                    Text("common.back".localized)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .frame(width: 580, height: 680)
        .onDisappear { signInTask?.cancel() }
    }

    private func startSignIn() {
        errorMessage = nil
        guard let profileId = ProfileManager.shared.activeProfile?.id else { return }
        signInTask = Task { @MainActor in
            defer { signInTask = nil }
            do {
                try await QwenCloudAccountView.signIn(profileId: profileId)
                onDone()
            } catch let error as AppError where error.code == .providerSignInCancelled {
                // Cancelled: stay on this step.
            } catch is CancellationError {
            } catch {
                errorMessage = (error as? AppError)?.message ?? error.localizedDescription
            }
        }
    }
}
