import SwiftUI
import UserNotifications

// MARK: - Visual Effect Backgrounds

/// Full-window vibrancy background — same approach as the popover's VisualEffectBackground.
/// Using NSViewRepresentable inside SwiftUI means the entire view tree is SwiftUI-managed,
/// so there is no opaque flash on deminiaturize or appearance change.
struct SettingsBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        if OpaqueBackground.isRequired {
            return OpaqueBackground.make(dark: 0.12, light: 0.95)
        }

        let container = NSView()

        let effectView = NSVisualEffectView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.isEmphasized = true
        effectView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(effectView)

        let tintView = NSView()
        tintView.wantsLayer = true
        if NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            tintView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
        } else {
            tintView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.4).cgColor
        }
        tintView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(tintView)

        NSLayoutConstraint.activate([
            effectView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            effectView.topAnchor.constraint(equalTo: container.topAnchor),
            effectView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            tintView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            tintView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            tintView.topAnchor.constraint(equalTo: container.topAnchor),
            tintView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if OpaqueBackground.isRequired {
            OpaqueBackground.apply(to: nsView, dark: 0.12, light: 0.95)
            return
        }

        if let tintView = nsView.subviews.last {
            tintView.wantsLayer = true
            if NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                tintView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
            } else {
                tintView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.4).cgColor
            }
        }
    }
}

struct SidebarVisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        if OpaqueBackground.isRequired {
            return OpaqueBackground.make(dark: 0.09, light: 0.92)
        }

        let container = NSView()

        let effectView = NSVisualEffectView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.isEmphasized = true
        effectView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(effectView)

        let tintView = NSView()
        tintView.wantsLayer = true
        if NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            tintView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        } else {
            tintView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.5).cgColor
        }
        tintView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(tintView)

        NSLayoutConstraint.activate([
            effectView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            effectView.topAnchor.constraint(equalTo: container.topAnchor),
            effectView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            tintView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            tintView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            tintView.topAnchor.constraint(equalTo: container.topAnchor),
            tintView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if OpaqueBackground.isRequired {
            OpaqueBackground.apply(to: nsView, dark: 0.09, light: 0.92)
            return
        }

        if let tintView = nsView.subviews.last {
            tintView.wantsLayer = true
            if NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                tintView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
            } else {
                tintView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.5).cgColor
            }
        }
    }
}

/// Borderless window that keeps rounded corners, shadow, and drag-to-move.
final class BorderlessSettingsWindow: NSWindow {
    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask,
                  backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .miniaturizable],
                   backing: backing, defer: flag)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        isRestorable = false

        // Round corners via the content view's layer
        contentView?.wantsLayer = true
        contentView?.layer?.cornerRadius = 10
        contentView?.layer?.masksToBounds = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // Borderless windows don't route Cmd+W to performClose: automatically (and
    // performClose: needs a close button, which a borderless window lacks), so
    // close directly to support the standard shortcut (#223, #252). close()
    // still fires windowWillClose, so MenuBarManager's dock-icon cleanup runs.
    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "w" {
            close()
            return
        }
        super.keyDown(with: event)
    }
}

/// Builds the settings window — fully borderless, no system titlebar.
enum SettingsWindowBuilder {
    static func makeWindow(size: CGSize) -> NSWindow {
        let window = BorderlessSettingsWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        let hostingView = NSHostingView(rootView:
            SettingsView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        )
        hostingView.translatesAutoresizingMaskIntoConstraints = false

        window.contentView?.addSubview(hostingView)
        if let contentView = window.contentView {
            NSLayoutConstraint.activate([
                hostingView.topAnchor.constraint(equalTo: contentView.topAnchor),
                hostingView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
                hostingView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                hostingView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            ])
        }

        return window
    }
}

// MARK: - Custom Traffic Light Buttons

struct TrafficLightButtons: View {
    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        HStack(spacing: 8) {
            TrafficLightButton(type: .close)
            TrafficLightButton(type: .miniaturize)
        }
    }
}

struct TrafficLightButton: View {
    enum ButtonType {
        case close, miniaturize, zoom

        var activeColor: Color {
            switch self {
            case .close: return Color(nsColor: NSColor(red: 1.0, green: 0.38, blue: 0.34, alpha: 1.0))
            case .miniaturize: return Color(nsColor: NSColor(red: 1.0, green: 0.74, blue: 0.18, alpha: 1.0))
            case .zoom: return Color(nsColor: NSColor(red: 0.15, green: 0.78, blue: 0.24, alpha: 1.0))
            }
        }

        var icon: String {
            switch self {
            case .close: return "xmark"
            case .miniaturize: return "minus"
            case .zoom: return "plus"
            }
        }
    }

    let type: ButtonType
    @State private var isHovered = false
    @Environment(\.controlActiveState) private var controlActiveState

    private var isActive: Bool { controlActiveState == .key }

    var body: some View {
        Circle()
            .fill(isActive ? type.activeColor : Color.primary.opacity(0.15))
            .frame(width: 12, height: 12)
            .overlay {
                if isHovered && isActive {
                    Image(systemName: type.icon)
                        .font(.system(size: 7, weight: .bold))
                        .foregroundColor(.black.opacity(0.5))
                }
            }
            .onHover { isHovered = $0 }
            .onTapGesture { performAction() }
    }

    private func performAction() {
        guard let window = NSApp.keyWindow else { return }
        switch type {
        case .close: window.close()
        case .miniaturize: window.miniaturize(nil)
        case .zoom: window.zoom(nil)
        }
    }
}

/// Professional, native macOS Settings interface with multi-profile support
struct SettingsView: View {
    @State private var selectedSection: SettingsSection = .appearance
    /// The profile page last shown, reopened when a profile is picked while
    /// an app-wide page is open (Apple: restore the most recently viewed pane).
    @State private var lastProfileSection: SettingsSection = .appearance
    /// Set when the locked Appearance page sends the user to Manage Profiles:
    /// that page then scrolls to its Multi-Provider Display section.
    @State private var revealMultiProviderSettings = false
    @StateObject private var profileManager = ProfileManager.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            // Sidebar with Profile Switcher
            VStack(spacing: 0) {
                // Traffic light buttons
                HStack {
                    TrafficLightButtons()
                    Spacer()
                }
                .padding(.leading, 12)
                .padding(.top, 12)

                // Everything between the window buttons and the bottom bar
                // scrolls: with several providers it no longer fits the window.
                GeometryReader { geometry in
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            // Profile Section (Switcher + Credentials + Settings)
                            ProfileSectionContainer(selectedSection: $selectedSection, lastProfileSection: lastProfileSection)
                                .padding(.top, 8)

                            // Sponsor placement (content comes from the site's endpoint)
                            SponsorSlotCard(selectedSection: $selectedSection)
                                .padding(.top, 8)

                            Spacer(minLength: 14)

                            // App Settings Section
                            AppSettingsSection(selectedSection: $selectedSection)
                                .padding(.bottom, 4)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: geometry.size.height)
                    }
                }

                // Bottom bar: About, Debug, Support, Updates
                BottomBarSection(selectedSection: $selectedSection)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .padding(.top, 4)
            }
            .background(SidebarVisualEffect())
            .frame(width: 190)

            // Content
            VStack(spacing: 0) {
                // Profile pages name the profile they edit, so a profile picked
                // in the tree always shows up here (app-wide pages have no scope).
                if selectedSection.isProfilePage, let profile = profileManager.settingsProfile {
                    ProfileScopeHeader(profile: profile)
                }

                Group {
                    switch selectedSection {
                    // Credentials
                    case .claudeAI:
                        PersonalUsageView()
                    case .apiConsole:
                        APIBillingView()
                    case .cliAccount:
                        CLIAccountView()
                    case .codexAccount:
                        CodexAccountView()
                    case .antigravityAccount:
                        AntigravityAccountView()
                    case .museAccount:
                        MuseAccountView()
                    case .grokAccount:
                        GrokAccountView()
                    case .geminiAccount:
                        GeminiAccountView()
                    case .mistralVibeAccount:
                        MistralVibeAccountView()

                    // Profile Settings
                    case .appearance:
                        AppearanceSettingsView(onOpenMultiProviderSettings: {
                            revealMultiProviderSettings = true
                            selectedSection = .manageProfiles
                        })
                    case .general:
                        GeneralSettingsView()
                    case .history:
                        UsageHistoryView()

                    // Shared Settings
                    case .appSettings:
                        AppSettingsView()
                    case .manageProfiles:
                        ManageProfilesView(revealMultiProviderSettings: $revealMultiProviderSettings)
                    case .language:
                        LanguageSettingsView()
                    case .claudeCode:
                        ClaudeCodeView()
                    case .notchHUD:
                        NotchHUDSettingsView()
                    case .keepAwake:
                        KeepAwakeSettingsView()
                    case .shortcuts:
                        ShortcutsSettingsView()
                    case .updates:
                        UpdatesSettingsView()
                    case .support:
                        SupportView()
                    case .mobileApp:
                        MobileAppView()
                    case .popover:
                        PopoverSettingsView()
                    case .debug:
                        DebugNetworkLogView()
                    case .about:
                        AboutView()
                    case .sponsor:
                        SponsorSectionView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                colorScheme == .dark
                    ? Color.black.opacity(0.15)
                    : Color.white.opacity(0.3)
            )
        }
        .frame(minWidth: 720, maxWidth: 720, maxHeight: .infinity)
        .background(SettingsBackground())
        .onChangeCompat(of: selectedSection) { section in
            if section.isProfilePage { lastProfileSection = section }
        }
        .onAppear {
            // Don't open on a page that multi-provider display has locked
            if selectedSection == .appearance, profileManager.displayMode == .multi,
               let provider = profileManager.settingsProfile?.provider {
                selectedSection = SettingsSection.appearance.landingPage(for: provider, appearanceLocked: true)
            }
        }
    }
}

// MARK: - Profile Scope Header

/// "Provider › Profile" above every profile page, so it is always clear which
/// profile the page edits.
struct ProfileScopeHeader: View {
    let profile: Profile
    @StateObject private var profileManager = ProfileManager.shared

    private var isActive: Bool { profileManager.activeProfileIds[profile.provider] == profile.id }
    /// "Active" only means something when the provider has another profile
    /// to switch to.
    private var hasSiblings: Bool {
        profileManager.profiles.contains { $0.provider == profile.provider && $0.id != profile.id }
    }
    /// A profile named after its provider would read "Codex › Codex".
    private var showsProfileName: Bool {
        profile.name.compare(profile.provider.descriptor.displayName,
                             options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ProviderLogoView(provider: profile.provider, size: 12)
                    .foregroundColor(.secondary)
                if showsProfileName {
                    Text(profile.provider.descriptor.displayName)
                        .foregroundColor(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundColor(.secondary)
                        .accessibilityHidden(true)
                }
                Text(profile.name)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                if isActive && hasSiblings {
                    Text("settings.scope.active".localized)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.adaptiveGreen)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.adaptiveGreen.opacity(0.12)))
                }
                Spacer()
            }
            .font(.system(size: 11))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)

            Divider()
        }
    }
}

// MARK: - Profile Section Container

struct ProfileSectionContainer: View {
    @Binding var selectedSection: SettingsSection
    var lastProfileSection: SettingsSection = .appearance
    @StateObject private var profileManager = ProfileManager.shared

    var profileSections: [SettingsSection] {
        SettingsSection.allCases.filter { $0.isProfileSetting && !$0.isCredential }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Provider → profile tree: pick the profile to edit
            ProviderProfileTree(selectedSection: $selectedSection, lastProfileSection: lastProfileSection)
                .padding(8)

            Divider()
                .padding(.horizontal, 8)

            // Credentials
            VStack(alignment: .leading, spacing: 4) {
                Text("section.credentials".localized)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 6)

                ProfileCredentialCardsRow(selectedSection: $selectedSection)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
            }

            Divider()
                .padding(.horizontal, 8)

            // Profile Settings
            VStack(alignment: .leading, spacing: 4) {
                Text("section.settings".localized)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 6)

                VStack(spacing: 4) {
                    ForEach(profileSections, id: \.self) { section in
                        Button {
                            selectedSection = section
                        } label: {
                            SettingMiniButton(
                                icon: section.icon,
                                title: section.title,
                                isSelected: selectedSection == section
                            )
                        }
                        .buttonStyle(.plain)
                        .help(section.description)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }

            // The provider's own tools: app-wide, so labelled for all its profiles
            if let provider = profileManager.settingsProfile?.provider,
               !provider.descriptor.toolSections.isEmpty {
                Divider()
                    .padding(.horizontal, 8)

                VStack(alignment: .leading, spacing: 4) {
                    Text("section.provider_all_profiles".localized(with: provider.descriptor.displayName.uppercased()))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.top, 6)

                    VStack(spacing: 4) {
                        ForEach(provider.descriptor.toolSections, id: \.self) { section in
                            Button {
                                selectedSection = section
                            } label: {
                                SettingMiniButton(
                                    icon: section.icon,
                                    title: section.title,
                                    isSelected: selectedSection == section
                                )
                            }
                            .buttonStyle(.plain)
                            .help(section.description)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Sponsor Slot

/// The sponsor placement in the settings sidebar. Its content comes from
/// `SponsorService`: a sponsor when there is one, otherwise the open-placement
/// card. Clicking shows the linked page in the content area; with no page to
/// show, the open placement writes an email as before.
struct SponsorSlotCard: View {
    @Binding var selectedSection: SettingsSection
    @ObservedObject private var service = SponsorService.shared

    private static let contactMailURL = URL(
        string: "mailto:hamedelfayome@gmail.com?subject=Claude%20Usage%20Tracker%20%E2%80%94%20Sponsorship"
    )

    private var isSelected: Bool { selectedSection == .sponsor }

    var body: some View {
        Button(action: open) {
            Group {
                if let sponsor = service.slot.sponsor {
                    sponsorLabel(sponsor)
                } else {
                    availableLabel
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(isSelected ? 0.08 : 0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        Color.primary.opacity(0.12),
                        style: StrokeStyle(lineWidth: 1, dash: service.slot.sponsor == nil ? [4, 3] : [])
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(service.slot.sponsor?.url.host ?? service.slot.contactURL?.host ?? "hamedelfayome@gmail.com")
        .onAppear { service.refreshIfNeeded() }
    }

    private func open() {
        if service.slot.sponsor != nil || service.slot.contactURL != nil {
            selectedSection = .sponsor
        } else if let url = Self.contactMailURL {
            NSWorkspace.shared.open(url)
        }
    }

    private var availableLabel: some View {
        VStack(spacing: 5) {
            Image(systemName: "star.circle")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.secondary)
            Text("sponsor.slot_title".localized)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Text("sponsor.slot_cta".localized)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.accentColor)
        }
    }

    private func sponsorLabel(_ sponsor: SponsorSlot.Sponsor) -> some View {
        VStack(spacing: 5) {
            Text("sponsor.label".localized)
                .font(.system(size: 8, weight: .semibold))
                .foregroundColor(.secondary)
            if let logoURL = sponsor.logoURL {
                AsyncImage(url: logoURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: 120, maxHeight: 26)
            }
            Text(sponsor.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(1)
            if let tagline = sponsor.tagline {
                Text(tagline)
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            if let callToAction = sponsor.callToAction {
                Text(callToAction)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.accentColor)
                    .lineLimit(1)
            }
        }
    }
}

/// Content area for the sponsor placement: the sponsor's page, or the
/// sponsorship page while the placement is open.
struct SponsorSectionView: View {
    @ObservedObject private var service = SponsorService.shared

    var body: some View {
        if let url = service.slot.sponsor?.url ?? service.slot.contactURL {
            SponsorPageView(url: url)
        } else {
            // The sponsor was withdrawn while this section was open.
            Text("sponsor.slot_title".localized)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - App Settings Section

struct AppSettingsSection: View {
    @Binding var selectedSection: SettingsSection
    @StateObject private var profileManager = ProfileManager.shared

    var sharedSections: [SettingsSection] {
        // A provider's tool pages (Claude CLI, Dynamic Island) are listed under
        // that provider while any profile uses it; here only otherwise, so
        // they stay reachable. The Claude Code statusline page then shows only
        // while its scripts are installed, so the user can uninstall them.
        let usedProviders = Set(profileManager.profiles.map(\.provider))
        return SettingsSection.allCases.filter {
            guard !$0.isProfileSetting && !$0.isCredential && !$0.isBottomBarItem, $0 != .sponsor else { return false }
            let owners = $0.toolOwners
            if owners.isEmpty { return true }
            if !owners.isDisjoint(with: usedProviders) { return false }
            return $0 != .claudeCode || StatuslineService.shared.isInstalled
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("section.app_all_profiles".localized)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
                .padding(.horizontal, 4)

            ForEach(sharedSections, id: \.self) { section in
                SidebarItem(
                    icon: section.icon,
                    title: section.title,
                    description: section.description,
                    isSelected: selectedSection == section
                ) {
                    selectedSection = section
                }
            }
        }
    }
}

struct BottomBarSection: View {
    @Binding var selectedSection: SettingsSection
    @State private var hoveredItem: String?

    var items: [SettingsSection] {
        SettingsSection.allCases.filter { $0.isBottomBarItem }
    }

    var body: some View {
        VStack(spacing: 6) {
            Divider()

            HStack(spacing: 0) {
                ForEach(items, id: \.self) { section in
                    Button {
                        selectedSection = section
                    } label: {
                        bottomBarLabel(
                            icon: section.icon,
                            label: section.shortLabel,
                            isSelected: selectedSection == section,
                            isHovered: hoveredItem == section.rawValue
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        hoveredItem = hovering ? section.rawValue : nil
                    }
                    .help(section.title)
                }

                // Quit button
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    bottomBarLabel(
                        icon: "power",
                        label: "common.quit".localized,
                        isSelected: false,
                        isHovered: hoveredItem == "quit",
                        hoverColor: Color.red.opacity(0.1)
                    )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredItem = hovering ? "quit" : nil
                }
                .help("common.quit".localized)
            }
        }
    }

    private func bottomBarLabel(icon: String, label: String, isSelected: Bool, isHovered: Bool, hoverColor: Color? = nil) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(isSelected ? .white : .secondary)
                .frame(height: 14)

            Text(label)
                .font(.system(size: 8, weight: .medium))
                .foregroundColor(isSelected ? .white.opacity(0.9) : .secondary.opacity(0.7))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(isSelected ? SettingsColors.primary : (isHovered ? (hoverColor ?? Color.primary.opacity(0.06)) : Color.clear))
        )
        .contentShape(Rectangle())
    }
}

enum SettingsSection: String, CaseIterable {
    // Credentials (not shown in sidebar)
    case claudeAI
    case apiConsole
    case cliAccount
    case codexAccount
    case antigravityAccount
    case museAccount
    case grokAccount
    case geminiAccount
    case mistralVibeAccount

    // Profile Settings
    case appearance
    case general
    case history

    // Shared Settings
    case appSettings
    case manageProfiles
    case language
    case claudeCode
    case notchHUD
    case keepAwake
    case shortcuts
    case updates
    case support
    case mobileApp
    case popover
    case debug
    case about
    /// The sponsor's page. Reached from the sponsor card, never listed in the sidebar.
    case sponsor

    var title: String {
        switch self {
        case .claudeAI: return "section.claudeai_title".localized
        case .apiConsole: return "section.api_console_title".localized
        case .cliAccount: return "section.cli_account_title".localized
        case .codexAccount: return "section.codex_account_title".localized
        case .antigravityAccount: return "section.antigravity_account_title".localized
        case .museAccount: return "section.muse_account_title".localized
        case .grokAccount: return "section.grok_account_title".localized
        case .geminiAccount: return "section.gemini_account_title".localized
        case .mistralVibeAccount: return "section.mistral_vibe_account_title".localized
        case .appearance: return "section.appearance_title".localized
        case .general: return "section.general_title".localized
        case .history: return "section.history_title".localized
        case .appSettings: return "section.app_settings_title".localized
        case .manageProfiles: return "section.manage_profiles_title".localized
        case .language: return "language.title".localized
        case .claudeCode: return "settings.claude_cli".localized
        case .notchHUD: return "notch.hud.section_title".localized
        case .keepAwake: return "section.keep_awake_title".localized
        case .shortcuts: return "section.shortcuts_title".localized
        case .updates: return "settings.updates".localized
        case .support: return "section.support_title".localized
        case .mobileApp: return "section.mobile_app_title".localized
        case .popover: return "section.popover_title".localized
        case .debug: return "section.debug_title".localized
        case .about: return "settings.about".localized
        case .sponsor: return "sponsor.label".localized
        }
    }

    var icon: String {
        switch self {
        case .claudeAI: return "key.fill"
        case .apiConsole: return "dollarsign.circle.fill"
        case .cliAccount: return "terminal.fill"
        case .codexAccount: return "terminal.fill"
        case .antigravityAccount: return "terminal.fill"
        case .museAccount: return "terminal.fill"
        case .grokAccount: return "sparkles"
        case .geminiAccount: return "sparkle"
        case .mistralVibeAccount: return "terminal.fill"
        case .appearance: return "paintbrush.fill"
        case .general: return "gearshape.fill"
        case .history: return "chart.bar.xaxis"
        case .appSettings: return "power"
        case .manageProfiles: return "person.2.fill"
        case .language: return "globe"
        case .claudeCode: return "chevron.left.forwardslash.chevron.right"
        case .notchHUD: return "inset.filled.topthird.rectangle"
        case .keepAwake: return "cup.and.saucer.fill"
        case .shortcuts: return "keyboard"
        case .updates: return "arrow.down.circle.fill"
        case .support: return "heart.fill"
        case .mobileApp: return "iphone"
        case .popover: return "rectangle.topthird.inset.filled"
        case .debug: return "ladybug.fill"
        case .about: return "info.circle.fill"
        case .sponsor: return "star.circle"
        }
    }

    var description: String {
        switch self {
        case .claudeAI: return "section.claudeai_desc".localized
        case .apiConsole: return "section.api_console_desc".localized
        case .cliAccount: return "section.cli_account_desc".localized
        case .codexAccount: return "section.codex_account_desc".localized
        case .antigravityAccount: return "section.antigravity_account_desc".localized
        case .museAccount: return "section.muse_account_desc".localized
        case .grokAccount: return "section.grok_account_desc".localized
        case .geminiAccount: return "section.gemini_account_desc".localized
        case .mistralVibeAccount: return "section.mistral_vibe_account_desc".localized
        case .appearance: return "section.appearance_desc".localized
        case .general: return "section.general_desc".localized
        case .history: return "section.history_desc".localized
        case .appSettings: return "section.app_settings_desc".localized
        case .manageProfiles: return "section.manage_profiles_desc".localized
        case .language: return "language.subtitle".localized
        case .claudeCode: return "settings.claude_cli.description".localized
        case .notchHUD: return "notch.hud.section_desc".localized
        case .keepAwake: return "section.keep_awake_desc".localized
        case .shortcuts: return "section.shortcuts_desc".localized
        case .updates: return "settings.updates.description".localized
        case .support: return "section.support_desc".localized
        case .mobileApp: return "section.mobile_app_desc".localized
        case .popover: return "section.popover_desc".localized
        case .debug: return "section.debug_desc".localized
        case .about: return "settings.about.description".localized
        case .sponsor: return ""
        }
    }

    var shortLabel: String {
        switch self {
        case .about: return "About"
        case .debug: return "Debug"
        case .support: return "Support"
        default: return title
        }
    }

    var isCredential: Bool {
        switch self {
        case .claudeAI, .apiConsole, .cliAccount, .codexAccount, .antigravityAccount, .museAccount, .grokAccount, .geminiAccount, .mistralVibeAccount:
            return true
        default:
            return false
        }
    }

    /// A page that edits one profile (its credentials or its settings), as
    /// opposed to an app-wide page.
    var isProfilePage: Bool { isCredential || isProfileSetting }

    /// The page to show for `provider`'s profile when this page was the last
    /// profile page viewed: a credential page of another provider becomes the
    /// provider's first credential page.
    func profilePage(for provider: Provider) -> SettingsSection {
        guard isCredential else { return isProfileSetting ? self : .appearance }
        let sections = provider.descriptor.credentialSections
        return sections.contains(self) ? self : (sections.first ?? .appearance)
    }

    /// `profilePage(for:)`, except that it never lands on Appearance while
    /// multi-provider display locks it: the provider's account page opens instead.
    func landingPage(for provider: Provider, appearanceLocked: Bool) -> SettingsSection {
        let page = profilePage(for: provider)
        guard page == .appearance, appearanceLocked else { return page }
        return provider.descriptor.credentialSections.first ?? .general
    }

    /// Providers that list this page among their tools.
    var toolOwners: Set<Provider> {
        Set(Provider.allCases.filter { $0.descriptor.toolSections.contains(self) })
    }

    var isProfileSetting: Bool {
        switch self {
        case .appearance, .general, .history:
            return true
        default:
            return false
        }
    }

    var isBottomBarItem: Bool {
        switch self {
        case .about, .debug, .support:
            return true
        default:
            return false
        }
    }
}

// MARK: - Sidebar Item

struct SidebarItem: View {
    let icon: String
    let title: String
    let description: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(isSelected ? .white : .secondary)
                    .frame(width: 12)

                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                    .foregroundColor(isSelected ? .white : .primary)

                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(isSelected ? SettingsColors.primary : (isHovered ? Color.primary.opacity(0.06) : Color.clear))
            )
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(description)
    }
}

// MARK: - Profile Credential Cards Row

struct ProfileCredentialCardsRow: View {
    @Binding var selectedSection: SettingsSection
    @StateObject private var profileManager = ProfileManager.shared
    @State private var credentials: ProfileCredentials?

    /// Credential sections come from the active profile's provider descriptor,
    /// so each provider shows only its own credential cards.
    private var credentialSections: [SettingsSection] {
        (profileManager.settingsProfile?.provider ?? .anthropic).descriptor.credentialSections
    }

    var body: some View {
        VStack(spacing: 4) {
            ForEach(credentialSections, id: \.self) { section in
                Button {
                    selectedSection = section
                } label: {
                    CredentialMiniCard(
                        icon: section.icon,
                        title: cardTitle(for: section),
                        isConnected: isConnected(section),
                        isSelected: selectedSection == section
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear {
            loadCredentials()
        }
        .onChangeCompat(of: profileManager.settingsProfile?.id) { _ in
            loadCredentials()
            // A credential section from another provider may still be selected
            // after a profile switch — snap back to a section that exists.
            if selectedSection.isCredential, !credentialSections.contains(selectedSection) {
                selectedSection = credentialSections.first ?? .general
            }
        }
    }

    private func cardTitle(for section: SettingsSection) -> String {
        switch section {
        case .claudeAI: return "Claude.ai"
        case .apiConsole: return "API Console"
        case .cliAccount: return "CLI Account"
        case .codexAccount: return "Codex CLI"
        case .antigravityAccount: return "Antigravity CLI"
        case .museAccount: return "Muse Code CLI"
        case .grokAccount: return "Grok CLI"
        case .geminiAccount: return "Gemini CLI"
        case .mistralVibeAccount: return "Mistral Vibe CLI"
        default: return section.title
        }
    }

    private func isConnected(_ section: SettingsSection) -> Bool {
        switch section {
        case .claudeAI: return credentials?.hasClaudeAI ?? false
        case .apiConsole: return credentials?.apiSessionKey != nil
        case .cliAccount: return profileManager.settingsProfile?.hasCliAccount ?? false
        case .codexAccount, .antigravityAccount, .museAccount, .grokAccount, .geminiAccount, .mistralVibeAccount: return profileManager.settingsProfile?.hasUsageCredentials ?? false
        default: return false
        }
    }

    private func loadCredentials() {
        guard let profile = profileManager.settingsProfile else { return }
        credentials = try? ProfileStore.shared.loadProfileCredentials(profile.id)
    }
}

struct CredentialMiniCard: View {
    let icon: String
    let title: String
    let isConnected: Bool
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            // Icon
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(isSelected ? .white : (isConnected ? .green : .gray))
                .frame(width: 12)

            // Title
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                .foregroundColor(isSelected ? .white : .primary)

            Spacer()

            // Status indicator
            Circle()
                .fill(isSelected ? Color.white.opacity(0.9) : (isConnected ? Color.green : Color.gray.opacity(0.3)))
                .frame(width: 5, height: 5)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(isSelected ? SettingsColors.primary : (isHovered ? Color.primary.opacity(0.06) : Color.clear))
        )
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct SettingMiniButton: View {
    let icon: String
    let title: String
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            // Icon
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(isSelected ? .white : .secondary)
                .frame(width: 12)

            // Title
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                .foregroundColor(isSelected ? .white : .primary)

            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(isSelected ? SettingsColors.primary : (isHovered ? Color.primary.opacity(0.06) : Color.clear))
        )
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
