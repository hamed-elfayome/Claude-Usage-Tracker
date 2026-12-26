import SwiftUI
import AppKit

// MARK: - Setup Mode (Auto-detect vs Manual)

enum SetupMode {
    case chooseProvider
    case loading
    case cliDetected(credentials: String)
    case manualSetup
    case codexSetup
    case antigravitySetup
    case museSetup
    case grokSetup(profileID: UUID, initialHomePath: String)
    case geminiSetup
    case mistralVibeSetup
}

// MARK: - Wizard State Machine

enum SetupWizardStep: Int, Comparable {
    case enterKey = 1
    case selectOrg = 2
    case confirm = 3

    static func < (lhs: SetupWizardStep, rhs: SetupWizardStep) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct SetupWizardState {
    var currentStep: SetupWizardStep = .enterKey
    var sessionKey: String = ""
    var validationState: ValidationState = .idle
    var testedOrganizations: [ClaudeAPIService.AccountInfo] = []
    var selectedOrgId: String? = nil
    var autoStartSessionEnabled: Bool = false
    var showInstructions: Bool = false
    var showingAuthSheet: Bool = false
}

/// Professional, native macOS setup wizard with 3-step flow
struct SetupWizardView: View {
    @Environment(\.dismiss) var dismiss
    @State private var wizardState = SetupWizardState()
    @State private var hasClaudeCodeCredentials = false
    @State private var isMigrating = false
    @State private var migrationMessage: String?
    @State private var setupMode: SetupMode = .chooseProvider
    private let apiService = ClaudeAPIService.forViews

    var body: some View {
        switch setupMode {
        case .chooseProvider:
            // NOTE: selecting a card only navigates — the profile's provider
            // is mutated exclusively on flow COMPLETION (see applyProvider
            // call sites), so Back/Skip never leaves the profile converted
            // to a provider the user was merely exploring.
            ProviderChoiceSetupView(
                onSelect: { provider in
                    switch provider {
                    case .anthropic:
                        // The profile becomes Anthropic once setup completes
                        // (startTrackingWithCLI / the manual flow), not on Back.
                        setupMode = .loading
                    case .codex:
                        setupMode = .codexSetup
                    case .antigravity:
                        setupMode = .antigravitySetup
                    case .muse:
                        setupMode = .museSetup
                    case .gemini:
                        setupMode = .geminiSetup
                    case .mistralVibe:
                        setupMode = .mistralVibeSetup
                    case .grok:
                        if let profile = ProfileManager.shared.activeProfile {
                            let path = profile.provider == .grok
                                ? (profile.grokHomePath ?? "")
                                : GrokHome.suggestedPath(in: ProfileManager.shared.profiles, excluding: profile.id)
                            setupMode = .grokSetup(profileID: profile.id, initialHomePath: path)
                        }
                    }
                },
                onSkip: { dismiss() }
            )

        case .loading:
            VStack(spacing: 16) {
                ProgressView()
                Text("setup.cli_detecting".localized)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            .frame(width: 580, height: 680)
            .onAppear { detectCLICredentials() }

        case .cliDetected(let credentials):
            CLIDetectedSetupView(
                credentials: credentials,
                onStartTracking: { startTrackingWithCLI(credentials: credentials) },
                onManualSetup: { setupMode = .manualSetup }
            )

        case .manualSetup:
            manualSetupBody

        case .codexSetup:
            CodexSetupView(
                onDone: {
                    // Provider flips to codex only now — setup completed.
                    applyProvider(.codex)
                    NotificationCenter.default.post(name: .credentialsChanged, object: nil)
                    dismiss()
                },
                onBack: { setupMode = .chooseProvider }
            )

        case .antigravitySetup:
            AntigravitySetupView(
                onDone: { pool in
                    // Provider flips to antigravity only now — setup completed.
                    applyProvider(.antigravity)
                    ProfileManager.shared.setActiveAntigravityPool(pool)
                    dismiss()
                },
                onBack: { setupMode = .chooseProvider }
            )

        case .museSetup:
            MuseSetupView(
                onDone: {
                    applyProvider(.muse)
                    NotificationCenter.default.post(name: .credentialsChanged, object: nil)
                    dismiss()
                },
                onBack: { setupMode = .chooseProvider }
            )

        case .geminiSetup:
            GeminiAccountView(onDone: {
                applyProvider(.gemini)
                NotificationCenter.default.post(name: .credentialsChanged, object: nil)
                dismiss()
            }, onBack: { setupMode = .chooseProvider })
            .frame(width: 580, height: 680)

        case .mistralVibeSetup:
            MistralVibeSetupView(
                onDone: {
                    applyProvider(.mistralVibe)
                    NotificationCenter.default.post(name: .credentialsChanged, object: nil)
                    dismiss()
                },
                onBack: { setupMode = .chooseProvider }
            )

        case .grokSetup(let profileID, let initialHomePath):
            GrokAccountView(setupProfileID: profileID, initialHomePath: initialHomePath, onDone: { homePath in
                let manager = ProfileManager.shared
                guard let configured = GrokUsageProvider.setupProfile(
                    for: profileID, activeID: manager.activeProfile?.id,
                    profiles: manager.profiles, homePath: homePath
                ), var profile = manager.profiles.first(where: { $0.id == profileID }) else {
                    setupMode = .chooseProvider
                    return
                }
                // Store the CLI directory first, then flip the provider through
                // changeProvider so per-provider state moves with it.
                profile.grokHomePath = configured.grokHomePath
                if profile.provider != .grok {
                    profile.claudeUsage = nil
                    profile.apiUsage = nil
                }
                manager.updateProfile(profile)
                applyProvider(.grok)
                NotificationCenter.default.post(name: .credentialsChanged, object: nil)
                dismiss()
            }, onBack: { setupMode = .chooseProvider })
            .frame(width: 580, height: 680)
        }
    }

    /// Sets the chosen provider on the active profile (the wizard always
    /// configures the active profile).
    private func applyProvider(_ provider: Provider) {
        guard let profile = ProfileManager.shared.activeProfile,
              profile.provider != provider else { return }
        // Carries the per-provider active profile, primary and menu bar state along
        ProfileManager.shared.changeProvider(of: profile.id, to: provider)
    }

    /// Detects CLI credentials and sets the appropriate setup mode
    private func detectCLICredentials() {
        Task {
            do {
                if let credentials = try ClaudeCodeSyncService.shared.readSystemCredentials(),
                   let _ = ClaudeCodeSyncService.shared.extractAccessToken(from: credentials),
                   !ClaudeCodeSyncService.shared.isTokenExpired(credentials) {
                    await MainActor.run {
                        hasClaudeCodeCredentials = true
                        setupMode = .cliDetected(credentials: credentials)
                    }
                    return
                }
            } catch { }

            await MainActor.run {
                setupMode = .manualSetup
            }
        }
    }

    /// Saves CLI credentials to the active profile and dismisses the wizard
    private func startTrackingWithCLI(credentials: String) {
        guard let profileId = ProfileManager.shared.activeProfile?.id else {
            setupMode = .manualSetup
            return
        }

        do {
            try ClaudeCodeSyncService.shared.syncToProfile(profileId)
            applyProvider(.anthropic)
            NotificationCenter.default.post(name: .credentialsChanged, object: nil)
            dismiss()
        } catch {
            LoggingService.shared.logError("Failed to sync CLI credentials: \(error)")
            setupMode = .manualSetup
        }
    }

    private var manualSetupBody: some View {
        VStack(spacing: 0) {
            // Header with logo and progress indicator
            VStack(spacing: 16) {
                // Logo and title
                HStack(spacing: 2) {
                    Image("WizardLogo")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 80, height: 80)

                    VStack(spacing: 8) {
                        Text("setup.welcome.title".localized)
                            .font(.system(size: 24, weight: .semibold))

                        Text("setup.welcome.subtitle".localized)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.top, 32)

                // Step progress indicator
                HStack(spacing: 8) {
                    SetupStepCircle(number: 1, isCurrent: wizardState.currentStep == .enterKey, isCompleted: wizardState.currentStep > .enterKey)
                    SetupStepLine(isCompleted: wizardState.currentStep > .enterKey)
                    SetupStepCircle(number: 2, isCurrent: wizardState.currentStep == .selectOrg, isCompleted: wizardState.currentStep > .selectOrg)
                    SetupStepLine(isCompleted: wizardState.currentStep > .selectOrg)
                    SetupStepCircle(number: 3, isCurrent: wizardState.currentStep == .confirm, isCompleted: false)
                    Spacer()
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 16)
            }

            Divider()

            // Claude Code info section - compact (only show if credentials exist)
            if hasClaudeCodeCredentials {
                HStack(spacing: 12) {
                    Image(systemName: "terminal")
                        .font(.system(size: 16))
                        .foregroundColor(.purple)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("wizard.claude_code_info_title".localized)
                            .font(.system(size: 12, weight: .medium))
                        Text("wizard.claude_code_info_description".localized)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }

                    Spacer()

                    Button(action: {
                        dismiss()
                    }) {
                        Text("wizard.claude_code_skip_setup".localized)
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color.purple.opacity(0.08))

                Divider()
            }

            // Migration section - compact (only show if migration not completed yet)
            if MigrationService.shared.shouldShowMigrationOption() {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 16))
                        .foregroundColor(.blue)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("wizard.migrate_old_data".localized)
                            .font(.system(size: 12, weight: .medium))

                        if let message = migrationMessage {
                            Text(message)
                                .font(.system(size: 11))
                                .foregroundColor(.green)
                                .lineLimit(1)
                        } else {
                            Text("wizard.migrate_description_short".localized)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        Button(action: migrateOldData) {
                            HStack {
                                if isMigrating {
                                    ProgressView()
                                        .scaleEffect(0.6)
                                } else {
                                    Text("wizard.migrate_button".localized)
                                        .font(.system(size: 11))
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isMigrating)

                        Button(action: skipMigration) {
                            Text("wizard.skip_migration".localized)
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                        .disabled(isMigrating)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color.blue.opacity(0.08))

                Divider()
            }

            // Step content based on wizard state
            Group {
                switch wizardState.currentStep {
                case .enterKey:
                    EnterKeyStepSetup(wizardState: $wizardState, apiService: apiService)
                case .selectOrg:
                    SelectOrgStepSetup(wizardState: $wizardState)
                case .confirm:
                    ConfirmStepSetup(wizardState: $wizardState, apiService: apiService, dismiss: dismiss)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: wizardState.currentStep)
        }
        .frame(width: 580, height: 680)
        .onAppear {
            // Load auto-start preference from active profile
            if let activeProfile = ProfileManager.shared.activeProfile {
                wizardState.autoStartSessionEnabled = activeProfile.autoStartSessionEnabled
            }
        }
    }

    // MARK: - Migration Functions

    private func migrateOldData() {
        isMigrating = true
        migrationMessage = nil

        Task {
            do {
                let count = try MigrationService.shared.migrateFromAppGroup()
                await MainActor.run {
                    isMigrating = false
                    migrationMessage = String(format: "wizard.migration_success".localized, count)
                    // Reload profiles to reflect migrated data
                    ProfileManager.shared.loadProfiles()
                }

                // Auto-close wizard after successful migration
                // Give user a moment to see the success message
                try? await Task.sleep(nanoseconds: 1_500_000_000) // 1.5 seconds

                await MainActor.run {
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isMigrating = false
                    migrationMessage = String(format: "wizard.migration_failed".localized, error.localizedDescription)
                }
            }
        }
    }

    private func skipMigration() {
        // Mark migration as completed (declined) so we don't ask again
        UserDefaults.standard.set(true, forKey: "HasMigratedFromAppGroup")
        migrationMessage = "wizard.migration_skipped".localized
    }
}

// MARK: - Step 1: Enter Key

struct EnterKeyStepSetup: View {
    @Environment(\.dismiss) var dismiss
    @Binding var wizardState: SetupWizardState
    let apiService: ClaudeAPIService

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Step header
                    SetupStepHeader(stepNumber: 1, title: "setup.step.get_session_key".localized)

                    Text("setup.step.get_session_key.description".localized)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)

                    // Primary: Sign in via embedded browser
                    VStack(alignment: .leading, spacing: 8) {
                        Text("personal.signin_description".localized)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)

                        Button(action: { wizardState.showingAuthSheet = true }) {
                            HStack(spacing: 6) {
                                Image(systemName: "globe")
                                    .font(.system(size: 12))
                                Text("personal.signin_button".localized)
                                    .font(.system(size: 12))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        .disabled(wizardState.validationState == .validating)
                    }
                    .sheet(isPresented: $wizardState.showingAuthSheet) {
                        ConsoleAuthSheet(
                            title: "personal.signin_sheet_title".localized,
                            loginURL: URL(string: "https://claude.ai/login")!,
                            cookieDomain: "claude.ai",
                            onSuccess: { result in
                                wizardState.showingAuthSheet = false
                                wizardState.sessionKey = result.sessionKey
                                testConnectionAfterAuth()
                            },
                            onCancel: {
                                wizardState.showingAuthSheet = false
                            }
                        )
                    }

                    // Fallback: Manual session key entry
                    DisclosureGroup("personal.advanced_manual_key".localized) {
                        VStack(alignment: .leading, spacing: 12) {
                            // Action buttons
                            HStack(spacing: 10) {
                                Button(action: {
                                    if let url = URL(string: "https://claude.ai") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }) {
                                    HStack {
                                        Image(systemName: "safari")
                                        Text("setup.open_claude_ai".localized)
                                    }
                                    .font(.system(size: 12))
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)

                                Button(action: { wizardState.showInstructions.toggle() }) {
                                    HStack {
                                        Image(systemName: wizardState.showInstructions ? "chevron.up" : "chevron.down")
                                        Text(wizardState.showInstructions ? "setup.hide_instructions".localized : "setup.show_instructions".localized)
                                    }
                                    .font(.system(size: 12))
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }

                            // Instructions (expandable)
                            if wizardState.showInstructions {
                                VStack(alignment: .leading, spacing: 8) {
                                    InstructionRow(text: "setup.instruction.step1".localized)
                                    InstructionRow(text: "setup.instruction.step2".localized)
                                    InstructionRow(text: "setup.instruction.step3".localized)
                                    InstructionRow(text: "setup.instruction.step4".localized)
                                }
                                .padding(16)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                )
                            }

                            Divider()

                            // Session key input
                            VStack(alignment: .leading, spacing: 12) {
                                Text("personal.label_session_key".localized)
                                    .font(.system(size: 13, weight: .medium))

                                TextField("personal.placeholder_session_key".localized, text: $wizardState.sessionKey)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12, design: .monospaced))
                                    .padding(10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(Color(nsColor: .textBackgroundColor))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .strokeBorder(Color.gray.opacity(0.2), lineWidth: 1)
                                            )
                                    )

                                Text("setup.paste_session_key".localized)
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }

                            HStack {
                                Spacer()

                                Button(action: testConnection) {
                                    if case .validating = wizardState.validationState {
                                        ProgressView()
                                            .scaleEffect(0.6)
                                            .frame(width: 100)
                                    } else {
                                        Text("wizard.test_connection".localized)
                                            .frame(width: 100)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(wizardState.sessionKey.isEmpty || wizardState.validationState == .validating)
                            }
                        }
                        .padding(.top, 8)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)

                    // Validation Status
                    if case .success(let message) = wizardState.validationState {
                        WizardStatusBox(message: message, type: .success)
                    } else if case .error(let message) = wizardState.validationState {
                        WizardStatusBox(message: message, type: .error)
                    }
                }
                .padding(32)
            }

            Divider()

            // Footer
            HStack {
                Button("common.cancel".localized) {
                    // Dismiss handled by parent
                }
                .buttonStyle(.bordered)

                Spacer()
            }
            .padding(20)
        }
    }

    private func testConnectionAfterAuth() {
        wizardState.validationState = .validating

        Task {
            do {
                let organizations = try await apiService.testSessionKeyWithRetry(wizardState.sessionKey)

                await MainActor.run {
                    wizardState.testedOrganizations = organizations
                    wizardState.validationState = .success("Connection successful! Found \(organizations.count) organization(s)")

                    withAnimation {
                        wizardState.currentStep = .selectOrg
                    }
                }
            } catch {
                let appError = AppError.wrap(error)
                ErrorLogger.shared.log(appError, severity: .error)

                await MainActor.run {
                    let errorMessage = "\(appError.message)\n\nError Code: \(appError.code.rawValue)"
                    wizardState.validationState = .error(errorMessage)
                }
            }
        }
    }

    private func testConnection() {
        let validator = SessionKeyValidator()
        let validationResult = validator.validationStatus(wizardState.sessionKey)

        guard validationResult.isValid else {
            wizardState.validationState = .error(validationResult.errorMessage ?? "Invalid")
            return
        }

        wizardState.validationState = .validating

        Task {
            do {
                // READ-ONLY TEST - does NOT save to Keychain
                let organizations = try await apiService.testSessionKey(wizardState.sessionKey)

                await MainActor.run {
                    wizardState.testedOrganizations = organizations
                    wizardState.validationState = .success("Connection successful! Found \(organizations.count) organization(s)")

                    // Auto-advance to next step
                    withAnimation {
                        wizardState.currentStep = .selectOrg
                    }
                }

            } catch {
                let appError = AppError.wrap(error)
                ErrorLogger.shared.log(appError, severity: .error)

                await MainActor.run {
                    let errorMessage = "\(appError.message)\n\nError Code: \(appError.code.rawValue)"
                    wizardState.validationState = .error(errorMessage)
                }
            }
        }
    }
}

// MARK: - Step 2: Select Organization

struct SelectOrgStepSetup: View {
    @Binding var wizardState: SetupWizardState

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Step header
                    SetupStepHeader(stepNumber: 2, title: "wizard.select_organization".localized)

                    Text("wizard.select_org_title".localized)
                        .font(.system(size: 13))

                    Text("wizard.select_org_subtitle".localized)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                    // Organization list with radio buttons
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(wizardState.testedOrganizations, id: \.uuid) { org in
                            HStack(spacing: 12) {
                                Image(systemName: wizardState.selectedOrgId == org.uuid ? "circle.fill" : "circle")
                                    .foregroundColor(wizardState.selectedOrgId == org.uuid ? .accentColor : .secondary)
                                    .font(.system(size: 14))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(org.name)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(org.uuid)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }

                                Spacer()
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(wizardState.selectedOrgId == org.uuid ? Color.accentColor.opacity(0.1) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(wizardState.selectedOrgId == org.uuid ? Color.accentColor : Color.gray.opacity(0.3), lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                wizardState.selectedOrgId = org.uuid
                            }
                        }
                    }
                }
                .padding(32)
            }

            Divider()

            // Footer
            HStack {
                Button("common.back".localized) {
                    withAnimation {
                        wizardState.currentStep = .enterKey
                    }
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("common.next".localized) {
                    withAnimation {
                        wizardState.currentStep = .confirm
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(wizardState.selectedOrgId == nil)
            }
            .padding(20)
        }
        .onAppear {
            // Auto-select first org if none selected
            // Also replaces a selection carried over from a previous sign-in that the
            // account just tested does not belong to (#266).
            wizardState.selectedOrgId = ClaudeAPIService.preferredOrganization(
                from: wizardState.testedOrganizations,
                current: wizardState.selectedOrgId
            )?.uuid ?? wizardState.selectedOrgId
        }
    }
}

// MARK: - Step 3: Confirm & Save

struct ConfirmStepSetup: View {
    @Binding var wizardState: SetupWizardState
    let apiService: ClaudeAPIService
    let dismiss: DismissAction
    @State private var isSaving = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Step header
                    SetupStepHeader(stepNumber: 3, title: "wizard.review_config".localized)

                    // Summary Card
                    VStack(alignment: .leading, spacing: 16) {
                        Text("wizard.config_summary".localized)
                            .font(.system(size: 14, weight: .semibold))

                        // Session Key (masked)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("wizard.session_key".localized)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary)
                            Text(maskSessionKey(wizardState.sessionKey))
                                .font(.system(size: 11, design: .monospaced))
                        }

                        Divider()

                        // Selected Organization
                        VStack(alignment: .leading, spacing: 6) {
                            Text("wizard.organization".localized)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary)
                            if let selectedOrg = wizardState.testedOrganizations.first(where: { $0.uuid == wizardState.selectedOrgId }) {
                                Text(selectedOrg.name)
                                    .font(.system(size: 13))
                                Text(String(format: "wizard.organization_id".localized, selectedOrg.uuid))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(16)
                    .background(Color.secondary.opacity(0.05))
                    .cornerRadius(10)

                    // Auto-start session option
                    VStack(alignment: .leading, spacing: 10) {
                        Divider()

                        HStack(spacing: 6) {
                            Text("setup.auto_start_session".localized)
                                .font(.system(size: 13, weight: .semibold))

                            Text("session.beta_badge".localized)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.orange)
                                )
                        }

                        Text("setup.auto_start_session.description".localized)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Toggle(isOn: $wizardState.autoStartSessionEnabled) {
                            Text("setup.enable_auto_start".localized)
                                .font(.system(size: 12, weight: .medium))
                        }
                        .toggleStyle(.switch)
                    }
                }
                .padding(32)
            }

            Divider()

            // Footer
            HStack {
                Button("common.back".localized) {
                    withAnimation {
                        wizardState.currentStep = .selectOrg
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isSaving)

                Spacer()

                Button(action: saveConfiguration) {
                    if isSaving {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 100)
                    } else {
                        Text("common.done".localized)
                            .frame(width: 100)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSaving)
            }
            .padding(20)
        }
    }

    private func saveConfiguration() {
        isSaving = true

        Task {
            do {
                guard let profileId = ProfileManager.shared.activeProfile?.id else {
                    throw NSError(domain: "SetupWizard", code: 1, userInfo: [
                        NSLocalizedDescriptionKey: "No active profile found"
                    ])
                }

                // Save to profile-specific Keychain using the refactored pattern
                var creds = try ProfileStore.shared.loadProfileCredentials(profileId)
                creds.claudeSessionKey = wizardState.sessionKey
                creds.organizationId = wizardState.selectedOrgId
                try ProfileStore.shared.saveProfileCredentials(profileId, credentials: creds)

                // Also update the Profile model with the new credentials
                if var profile = ProfileManager.shared.activeProfile {
                    if profile.provider != .anthropic {
                        let id = profile.id
                        ProfileManager.shared.changeProvider(of: id, to: .anthropic)
                        profile = ProfileManager.shared.profiles.first(where: { $0.id == id }) ?? profile
                    }
                    profile.claudeSessionKey = wizardState.sessionKey
                    profile.organizationId = wizardState.selectedOrgId
                    profile.autoStartSessionEnabled = wizardState.autoStartSessionEnabled
                    ProfileManager.shared.updateProfile(profile)
                    LoggingService.shared.log("SetupWizard: Updated profile model with new credentials")
                }

                // Update statusline scripts if installed
                try? StatuslineService.shared.updateScriptsIfInstalled()

                // Mark setup as completed (shared setting)
                SharedDataStore.shared.saveHasCompletedSetup(true)

                await MainActor.run {
                    // Reset circuit breaker on successful credential save
                    ErrorRecovery.shared.recordSuccess(for: .api)

                    // Trigger immediate refresh of usage data
                    NotificationCenter.default.post(name: .credentialsChanged, object: nil)

                    isSaving = false
                    dismiss()
                }

            } catch {
                let appError = AppError.wrap(error)
                ErrorLogger.shared.log(appError, severity: .error)

                await MainActor.run {
                    let errorMessage = "\(appError.message)\n\nError Code: \(appError.code.rawValue)"
                    wizardState.validationState = .error(errorMessage)
                    isSaving = false

                    // Go back to first step to show error
                    withAnimation {
                        wizardState.currentStep = .enterKey
                    }
                }
            }
        }
    }

    private func maskSessionKey(_ key: String) -> String {
        guard key.count > 20 else { return "•••••••••" }
        let prefix = String(key.prefix(12))
        let suffix = String(key.suffix(4))
        return "\(prefix)•••••\(suffix)"
    }
}

// MARK: - Visual Components

struct SetupStepHeader: View {
    let stepNumber: Int
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            Text("\(stepNumber)")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.accentColor))

            Text(title)
                .font(.system(size: 16, weight: .semibold))
        }
    }
}

struct SetupStepCircle: View {
    let number: Int
    let isCurrent: Bool
    let isCompleted: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(backgroundColor)
                .frame(width: 24, height: 24)

            if isCompleted {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
            } else {
                Text("\(number)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(textColor)
            }
        }
    }

    private var backgroundColor: Color {
        if isCompleted { return .green }
        if isCurrent { return .accentColor }
        return Color.gray.opacity(0.3)
    }

    private var textColor: Color {
        isCurrent ? .white : .secondary
    }
}

struct SetupStepLine: View {
    let isCompleted: Bool

    var body: some View {
        Rectangle()
            .fill(isCompleted ? Color.green : Color.gray.opacity(0.3))
            .frame(width: 40, height: 2)
    }
}

// MARK: - Supporting Views

struct InstructionRow: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
                .font(.system(size: 11))
                .foregroundColor(.secondary)

            Text(text)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct WizardStatusBox: View {
    let message: String
    let type: StatusType

    enum StatusType {
        case success, error

        var color: Color {
            switch self {
            case .success: return .green
            case .error: return .red
            }
        }

        var icon: String {
            switch self {
            case .success: return "checkmark.circle.fill"
            case .error: return "xmark.circle.fill"
            }
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: type.icon)
                .font(.system(size: 12))
            Text(message)
                .font(.system(size: 12))
        }
        .foregroundColor(type.color)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(type.color.opacity(0.1))
        )
    }
}

// MARK: - CLI Detected Setup View
struct CLIDetectedSetupView: View {
    let credentials: String
    let onStartTracking: () -> Void
    let onManualSetup: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                // Terminal icon
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.12))
                        .frame(width: 80, height: 80)

                    Image(systemName: "terminal.fill")
                        .font(.system(size: 36))
                        .foregroundColor(.green)
                }

                // Title
                Text("setup.cli_detected.title".localized)
                    .font(.system(size: 24, weight: .bold))

                // Description
                Text("setup.cli_detected.description".localized)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 60)

                // Start tracking button
                Button(action: onStartTracking) {
                    HStack(spacing: 8) {
                        Image(systemName: "chart.bar.fill")
                        Text("setup.cli_detected.start".localized)
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                // Manual setup link
                Button(action: onManualSetup) {
                    Text("setup.cli_detected.manual".localized)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .frame(width: 580, height: 680)
    }
}

// MARK: - Provider Choice (wizard step 0)

/// First wizard step: pick which provider this profile tracks. Anthropic
/// continues into the existing Claude flow; other providers branch to their
/// own setup views. Cards come from the registry, so new providers appear
/// automatically.
struct ProviderChoiceSetupView: View {
    let onSelect: (Provider) -> Void
    let onSkip: () -> Void

    /// Two equal columns of equal-height cards: any number of providers fits
    /// the 580 pt wizard (a single row clips once there are more than three).
    private static let columns = [
        GridItem(.fixed(232), spacing: 12),
        GridItem(.fixed(232), spacing: 12)
    ]

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                HStack(spacing: 2) {
                    Image("WizardLogo")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 80, height: 80)

                    VStack(spacing: 8) {
                        Text("setup.welcome.title".localized)
                            .font(.system(size: 24, weight: .semibold))

                        Text("setup.choose_provider.subtitle".localized)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }

                LazyVGrid(columns: Self.columns, spacing: 12) {
                    ForEach(Provider.allCases, id: \.self) { provider in
                        WizardProviderCard(provider: provider) { onSelect(provider) }
                    }
                }

                Button(action: onSkip) {
                    Text("setup.choose_provider.skip".localized)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .frame(width: 580, height: 680)
    }
}

/// One provider in the wizard's choice grid: logo, name, and what it tracks.
private struct WizardProviderCard: View {
    let provider: Provider
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ProviderLogoView(provider: provider, size: 28)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(provider.descriptor.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(provider.descriptor.setupHintKey.localized)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(width: 232, height: 76)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.primary.opacity(isHovered ? 0.18 : 0.1), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Muse Code Setup

/// Wizard step for Meta Muse Code profiles: detects the local `muse` CLI
/// and optionally tests `muse usage --json` before activating the profile.
struct MuseSetupView: View {
    let onDone: () -> Void
    let onBack: () -> Void

    @State private var detectedPath: String?
    @State private var detectedVersion: MuseCLIVersion?
    @State private var isTesting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                ZStack {
                    Circle()
                        .fill((detectedPath != nil ? Color.green : Color.orange).opacity(0.12))
                        .frame(width: 80, height: 80)

                    ProviderLogoView(provider: .muse, size: 36)
                        .foregroundColor(detectedPath != nil ? .green : .orange)
                }

                if let path = detectedPath {
                    Text("setup.muse_detected.title".localized)
                        .font(.system(size: 24, weight: .bold))

                    VStack(spacing: 6) {
                        Text("setup.muse_detected.description".localized)
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 60)

                        Text(detectedVersion.map { "\(path) (v\($0.formatted))" } ?? path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12))
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 48)
                    }

                    Button(action: testAndStart) {
                        HStack(spacing: 8) {
                            if isTesting {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "chart.bar.fill")
                            }
                            Text("setup.cli_detected.start".localized)
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 28)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isTesting)
                } else {
                    Text("setup.muse_not_detected.title".localized)
                        .font(.system(size: 24, weight: .bold))

                    Text("setup.muse_not_detected.description".localized)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 60)

                    Button("muse.rescan".localized) {
                        detect()
                    }
                    .buttonStyle(.bordered)
                }

                Button(action: onBack) {
                    Text("common.back".localized)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .frame(width: 580, height: 680)
        .onAppear { detect() }
    }

    private func detect() {
        errorMessage = nil
        detectedPath = MuseCLIService.shared.resolveExecutablePath()
        Task {
            let detected = await MuseCLIService.shared.detectCLI()
            await MainActor.run {
                detectedPath = detected?.path
                detectedVersion = detected?.version
            }
        }
    }

    private func testAndStart() {
        isTesting = true
        errorMessage = nil
        Task {
            do {
                _ = try await MuseCLIService.shared.fetchUsage()
                await MainActor.run {
                    isTesting = false
                    onDone()
                }
            } catch {
                let message = (error as? AppError)?.message ?? error.localizedDescription
                await MainActor.run {
                    isTesting = false
                    errorMessage = message
                }
            }
        }
    }
}

// MARK: - Codex Setup

/// Wizard step for OpenAI Codex profiles: detect the Codex CLI's auth.json,
/// or accept manually pasted credentials.
struct CodexSetupView: View {
    let onDone: () -> Void
    let onBack: () -> Void

    @State private var detected: CodexCredentials?
    @State private var manualJSON = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.12))
                        .frame(width: 80, height: 80)

                    ProviderLogoView(provider: .codex, size: 36)
                        .foregroundColor(.green)
                }

                if let detected {
                    Text("setup.codex_detected.title".localized)
                        .font(.system(size: 24, weight: .bold))

                    Text(detected.email.map { "codex.signed_in_as".localized(with: $0) }
                         ?? "setup.codex_detected.description".localized)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 60)

                    Button(action: onDone) {
                        HStack(spacing: 8) {
                            Image(systemName: "chart.bar.fill")
                            Text("setup.cli_detected.start".localized)
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 28)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    Text("setup.codex_not_detected.title".localized)
                        .font(.system(size: 24, weight: .bold))

                    Text("setup.codex_not_detected.description".localized)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 60)

                    VStack(alignment: .leading, spacing: 8) {
                        TextEditor(text: $manualJSON)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(width: 380, height: 80)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                            )

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 11))
                                .foregroundColor(.red)
                        }
                    }

                    Button(action: saveManual) {
                        Text("codex.manual_save".localized)
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 28)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(manualJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Button(action: onBack) {
                    Text("common.back".localized)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .frame(width: 580, height: 680)
        .onAppear {
            detected = try? CodexAuthService.shared.loadFromAuthFile()
        }
    }

    private func saveManual() {
        errorMessage = nil
        guard CodexAuthService.parse(Data(manualJSON.utf8)) != nil else {
            errorMessage = "error.codex_credentials_invalid".localized
            return
        }
        guard var profile = ProfileManager.shared.activeProfile else { return }
        profile.codexCredentialsJSON = manualJSON
        ProfileManager.shared.updateProfile(profile)
        onDone()
    }
}

// MARK: - Mistral Vibe Setup

/// Wizard step for Mistral Vibe profiles: auto-detect local Vibe CLI credentials
/// or accept a manually entered Mistral API key.
struct MistralVibeSetupView: View {
    let onDone: () -> Void
    let onBack: () -> Void

    @State private var detected: MistralVibeCredentials?
    @State private var manualAPIKey = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.12))
                        .frame(width: 80, height: 80)

                    ProviderLogoView(provider: .mistralVibe, size: 36)
                        .foregroundColor(.green)
                }

                if detected != nil {
                    Text("setup.mistral_vibe_detected.title".localized)
                        .font(.system(size: 24, weight: .bold))

                    Text("setup.mistral_vibe_detected.description".localized)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 60)

                    Button(action: onDone) {
                        HStack(spacing: 8) {
                            Image(systemName: "chart.bar.fill")
                            Text("setup.cli_detected.start".localized)
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 28)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    Text("setup.mistral_vibe_not_detected.title".localized)
                        .font(.system(size: 24, weight: .bold))

                    Text("setup.mistral_vibe_not_detected.description".localized)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 60)

                    VStack(alignment: .leading, spacing: 8) {
                        SecureField("mistral_vibe.manual_placeholder".localized, text: $manualAPIKey)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 380)

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 11))
                                .foregroundColor(.red)
                        }
                    }

                    Button(action: saveManual) {
                        Text("mistral_vibe.manual_save".localized)
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 28)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(manualAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Button(action: onBack) {
                    Text("common.back".localized)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .frame(width: 580, height: 680)
        .onAppear {
            detected = MistralVibeAuthService.shared.detectCLICredentials(includeKeychain: false)
        }
    }

    private func saveManual() {
        errorMessage = nil
        let trimmed = manualAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "error.mistral_vibe_credentials_not_found".localized
            return
        }
        guard var profile = ProfileManager.shared.activeProfile else { return }
        profile.mistralVibeAPIKey = trimmed
        ProfileManager.shared.updateProfile(profile)
        onDone()
    }
}

#Preview {
    SetupWizardView()
}
