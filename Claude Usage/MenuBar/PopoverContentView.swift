import SwiftUI
import Charts

// MARK: - Opaque fallback for macOS 26+
/// On macOS 26 (Tahoe) and later, hosting an `NSVisualEffectView` material under
/// SwiftUI content can crash inside the system's material pipeline
/// (`MaterialProviderBox.resolveLayers`, no app frames; #279, #333). Those
/// systems get a plain, theme-aware opaque layer instead. Earlier systems keep
/// the vibrancy background.
enum OpaqueBackground {
    static var isRequired: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    static func make(dark: CGFloat, light: CGFloat) -> NSView {
        OpaqueBackgroundView(dark: dark, light: light)
    }

    static func apply(to view: NSView, dark: CGFloat, light: CGFloat) {
        if let view = view as? OpaqueBackgroundView {
            view.setTones(dark: dark, light: light)
            return
        }
        view.wantsLayer = true
        let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        view.layer?.backgroundColor = NSColor(calibratedWhite: isDark ? dark : light, alpha: 1.0).cgColor
    }
}

/// Picks its shade from its own effective appearance, not the app's, and repaints
/// when that changes (#384). On macOS 26 a menu bar popover takes the menu bar's
/// appearance, which follows the wallpaper and can differ from the system's: a
/// light-mode Mac with a dark menu bar draws white text, and the old app-wide check
/// put that text on the light shade, so the popover rendered white on white.
final class OpaqueBackgroundView: NSView {
    private var dark: CGFloat
    private var light: CGFloat

    init(dark: CGFloat, light: CGFloat) {
        self.dark = dark
        self.light = light
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func setTones(dark: CGFloat, light: CGFloat) {
        guard dark != self.dark || light != self.light else { return }
        self.dark = dark
        self.light = light
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = NSColor(calibratedWhite: isDark ? dark : light, alpha: 1.0).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

// MARK: - Always-active vibrancy background
struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        if OpaqueBackground.isRequired {
            return OpaqueBackground.make(dark: 0.12, light: 0.96)
        }

        let container = NSView()

        // Base vibrancy layer
        let effectView = NSVisualEffectView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.isEmphasized = true
        effectView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(effectView)

        // Solid tint overlay for more density
        let tintView = NSView()
        tintView.wantsLayer = true
        if NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            tintView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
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
            OpaqueBackground.apply(to: nsView, dark: 0.12, light: 0.96)
            return
        }

        // Update tint for appearance changes
        if let tintView = nsView.subviews.last {
            tintView.wantsLayer = true
            if NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                tintView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
            } else {
                tintView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.4).cgColor
            }
        }
    }
}

/// Native macOS popover interface - minimal, flat, system-style
struct PopoverContentView: View {
    @ObservedObject var manager: MenuBarManager
    let onRefresh: () -> Void
    let onPreferences: () -> Void

    @State private var isRefreshing = false
    @State private var showInsights = false
    // Drives a custom entrance animation. The native NSPopover open animation is
    // disabled (see MenuBarManager) because its animated window resize recurses
    // infinitely on macOS 26/27; this fades/scales the content in from the top
    // instead — a pure SwiftUI transform on a fixed-size view, so it can't trigger
    // the window-resize loop.
    @State private var appeared = false
    @StateObject private var profileManager = ProfileManager.shared

    // Computed properties for multi-profile mode support
    private var displayUsage: ClaudeUsage {
        manager.clickedProfileUsage ?? manager.usage
    }

    private var displayAPIUsage: APIUsage? {
        // When viewing a non-active profile, use only that profile's API data
        // to avoid leaking the active profile's console data
        if manager.clickedProfileUsage != nil {
            return manager.clickedProfileAPIUsage
        }
        return manager.apiUsage
    }

    private var viewingProfile: Profile? {
        manager.clickedProfileId.flatMap { id in
            profileManager.profiles.first(where: { $0.id == id })
        } ?? profileManager.activeProfile
    }

    /// Provider of the profile being viewed (clicked profile in multi-profile
    /// mode, else the active profile).
    private var displayProvider: Provider {
        viewingProfile?.provider ?? .anthropic
    }

    /// Monthly spend target of the profile being viewed (clicked profile in
    /// multi-profile mode, else the active profile).
    private var displayMonthlySpendLimitCents: Double? {
        viewingProfile?.monthlySpendLimitCents
    }

    private var displayedActualUsage: ClaudeUsage? {
        if profileManager.displayMode == .multi {
            return viewingProfile?.claudeUsage
        }
        return profileManager.activeProfile?.claudeUsage
    }

    private var displayWorkingTimeSchedule: WorkingTimeSchedule? {
        if profileManager.displayMode == .multi {
            return profileManager.multiProfileConfig.workingTimeSchedule.active
        }
        return profileManager.activeProfile?.iconConfig.workingTimeSchedule.active
    }

    private var displayExcludeWeekends: Bool {
        if profileManager.displayMode == .multi {
            return profileManager.multiProfileConfig.excludeWeekendsFromWeeklyPace
        }
        return profileManager.activeProfile?.iconConfig.excludeWeekendsFromWeeklyPace ?? false
    }

    private var showLimitingQuota: Bool {
        viewingProfile?.iconConfig.config(for: .limiting)?.isEnabled == true
    }

    private var limitingQuotaAssessment: QuotaAssessment? {
        guard showLimitingQuota else { return nil }
        return LimitingQuotaEvaluator.select(
            usage: displayedActualUsage,
            workingTimeSchedule: displayWorkingTimeSchedule,
            excludeWeekends: displayExcludeWeekends
        )
    }

    var body: some View {
        let workingTimeSchedule = displayWorkingTimeSchedule
        let limitingAssessment = limitingQuotaAssessment

        VStack(alignment: .leading, spacing: 0) {
            // Header
            SmartHeader(
                usage: displayUsage,
                status: manager.status(for: displayProvider),
                isRefreshing: isRefreshing,
                onRefresh: {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        isRefreshing = true
                    }
                    onRefresh()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            isRefreshing = false
                        }
                    }
                },
                onManageProfiles: onPreferences,
                onPreferences: onPreferences,
                clickedProfileId: manager.clickedProfileId
            )

            PopoverDivider()

            // Error / stale data banners
            if manager.hasCredentialError {
                StatusBannerView(
                    icon: "exclamationmark.triangle.fill",
                    message: "popover.banner.credentials_expired".localized,
                    color: .orange
                ) {
                    onPreferences()
                }
            } else if manager.consecutiveRefreshFailures >= 3 {
                StatusBannerView(
                    icon: "arrow.clockwise.circle.fill",
                    message: String(format: "popover.banner.refresh_failed".localized, manager.consecutiveRefreshFailures),
                    color: .yellow
                ) {
                    onRefresh()
                }
            } else if let lastRefresh = manager.lastSuccessfulRefreshTime,
                      Date().timeIntervalSince(lastRefresh) > 300 {
                let minutesAgo = Int(Date().timeIntervalSince(lastRefresh) / 60)
                StatusBannerView(
                    icon: "clock.fill",
                    message: String(format: "popover.banner.updated_ago".localized, minutesAgo),
                    color: .orange
                ) {
                    onRefresh()
                }
            }

            // Viewing usage tag: in every-profile mode several items can belong to one
            // provider, so name the profile whose numbers are shown.
            if profileManager.displayMode == .multi, profileManager.showsEveryProfile,
               let viewingProfile = manager.clickedProfileId.flatMap({ id in
                   profileManager.profiles.first(where: { $0.id == id })
               }) ?? profileManager.activeProfile {
                HStack(spacing: 8) {
                    // Profile initials avatar
                    ZStack {
                        Circle()
                            .fill(Color.accentColor.opacity(0.15))
                            .frame(width: 20, height: 20)

                        ProfileBadgeView(profile: viewingProfile, glyphSize: 11, initialsFontSize: 8)
                            .foregroundColor(.accentColor)
                    }

                    Text(viewingProfile.name)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    if viewingProfile.provider != .anthropic && viewingProfile.icon != .providerLogo {
                        ProviderLogoView(provider: viewingProfile.provider, size: 10)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if viewingProfile.id == profileManager.activeProfile(for: viewingProfile.provider)?.id {
                        Text("settings.scope.active".localized)
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundColor(.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.12))
                            )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(0.03))
                )
                .padding(.horizontal, 10)
                .padding(.top, 6)
            }

            // Usage
            SmartUsageDashboard(
                usage: displayUsage,
                apiUsage: displayAPIUsage,
                provider: displayProvider,
                monthlySpendLimitCents: displayMonthlySpendLimitCents,
                workingTimeSchedule: workingTimeSchedule,
                limitingQuotaKind: limitingAssessment?.candidate.kind
            )
            // One identity per viewed profile: switching between providers
            // redraws the rows instead of animating one provider's bar into
            // the other's (the long-window row is shared by every provider).
            .id(viewingProfile?.id)

            // Single mode: every other provider, each with its own switcher
            if profileManager.displayMode == .single {
                OtherProvidersStack(primaryProvider: displayProvider, onManageProfiles: onPreferences)
            }

            if let limitingAssessment {
                LimitingQuotaSummaryView(assessment: limitingAssessment)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            // Contextual Insights
            if showInsights {
                PopoverDivider()
                ContextualInsights(usage: displayUsage)
                    .transition(.opacity)
            }

        }
        .padding(.bottom, 8)
        .frame(width: 280)
        .background(VisualEffectBackground())
        .opacity(appeared ? 1 : 0)
        .scaleEffect(appeared ? 1 : 0.96, anchor: .top)
        .onAppear {
            appeared = false
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                appeared = true
            }
        }
    }
}

// MARK: - Native Divider

struct PopoverDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, 16)
    }
}

// MARK: - Profile Switcher Compact (for header)

struct ProfileSwitcherCompact: View {
    @StateObject private var profileManager = ProfileManager.shared
    @State private var isHovered = false
    /// The provider whose profiles this switcher lists.
    let provider: Provider
    let onManageProfiles: () -> Void
    var font: Font = .system(size: 13, weight: .bold)

    private var providerProfiles: [Profile] { profileManager.profiles(for: provider) }
    private var activeProfile: Profile? { profileManager.activeProfile(for: provider) }
    private var switching: ProfileSwitching { provider.descriptor.capabilities.profileSwitching }

    var body: some View {
        if switching.allowsMultipleProfiles && providerProfiles.count > 1 {
            menu
        } else if switching.allowsMultipleProfiles {
            // One profile: no switching, but offer to add another.
            alignedMenu {
                addProfileButton
            }
        } else {
            label
        }
    }

    private var label: some View {
        Text(activeProfile?.name ?? "popover.no_profile".localized)
            .font(font)
            .foregroundColor(.primary)
            .lineLimit(1)
    }

    private var addProfileButton: some View {
        Button(action: onManageProfiles) {
            HStack {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 12))
                Text(String(format: "popover.add_provider_profile".localized, provider.descriptor.displayName))
                    .font(.system(size: 12, weight: .medium))
            }
        }
    }

    /// A borderless Menu draws its label as a pop-up button title, inset 3pt
    /// from the leading edge, so a dropdown name sat right of the provider
    /// line above it. Give the Menu an empty (hidden) title and draw the name
    /// as plain text on top: it lines up exactly like the non-menu label, and
    /// the whole row (with the Menu's chevron) still opens the menu.
    private func alignedMenu<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack(alignment: .leading) {
            Menu(content: content) { label.hidden() }
                .menuStyle(.borderlessButton)
                .buttonStyle(.plain)
                // The popover window can hand this Menu first-responder status on open,
                // which draws an accent-colored focus ring around the header label.
                .focusEffectDisabledCompat()
            label.allowsHitTesting(false)
        }
    }

    private var menu: some View {
        alignedMenu {
            ForEach(providerProfiles) { profile in
                Button(action: {
                    Task {
                        // Switching inside a provider never changes which
                        // provider the menu bar shows.
                        await profileManager.activateProfile(profile.id, setsPrimary: false, interactive: true)
                    }
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "person.circle.fill")
                            .font(.system(size: 12))

                        Text(profile.name)
                            .font(.system(size: 12, weight: .medium))

                        Spacer()

                        HStack(spacing: 4) {
                            if profile.hasCliAccount {
                                Image(systemName: "terminal.fill")
                                    .font(.system(size: 9))
                                    .foregroundColor(.adaptiveGreen)
                            }

                            if profile.claudeSessionKey != nil {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 9))
                                    .foregroundColor(.blue)
                            }

                            if profile.id == activeProfile?.id {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                }
            }

            Divider()

            addProfileButton
        }
    }
}

// MARK: - Smart Header Component
struct SmartHeader: View {
    let usage: ClaudeUsage
    let status: ClaudeStatus
    let isRefreshing: Bool
    let onRefresh: () -> Void
    let onManageProfiles: () -> Void
    let onPreferences: () -> Void
    var clickedProfileId: UUID? = nil

    @StateObject private var profileManager = ProfileManager.shared

    private var statusColor: Color {
        switch status.indicator.color {
        case .green: return .adaptiveGreen
        case .yellow: return .yellow
        case .orange: return .orange
        case .red: return .red
        case .gray: return .gray
        }
    }

    private var isMultiProfileMode: Bool {
        profileManager.displayMode == .multi
    }

    private var clickedProfile: Profile? {
        guard let id = clickedProfileId else { return nil }
        return profileManager.profiles.first { $0.id == id }
    }

    /// Multi mode: the clicked item's provider. Single mode: the primary provider.
    private var headerProvider: Provider {
        if isMultiProfileMode, let clicked = clickedProfile { return clicked.provider }
        return profileManager.activeProfile?.provider ?? profileManager.primaryProvider
    }

    /// The provider's human status page (the descriptor holds the Statuspage
    /// API endpoint; the page is its scheme + host).
    private var statusPageURL: URL? {
        guard let api = headerProvider.descriptor.statusPageURL,
              let scheme = api.scheme, let host = api.host else { return nil }
        return URL(string: "\(scheme)://\(host)")
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                // Provider, so the popover never relies on profile names to
                // say whose usage this is
                HStack(spacing: 4) {
                    ProviderLogoView(provider: headerProvider, size: 10)
                    Text(headerProvider.descriptor.displayName)
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(.secondary)

                ProfileSwitcherCompact(provider: headerProvider, onManageProfiles: onManageProfiles)

                // Status (only for providers with a status page)
                if let statusPage = statusPageURL {
                Button(action: {
                    NSWorkspace.shared.open(statusPage)
                }) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 6, height: 6)

                        Text(status.description)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .help("popover.status_open_help".localized(with: statusPage.host ?? ""))
                }
            }

            Spacer()

            HStack(alignment: .center, spacing: 2) {
                // Keep awake
                KeepAwakeHeaderButton()

                // Refresh
                HeaderIconButton(
                    icon: "arrow.clockwise",
                    label: "common.refresh".localized,
                    shortcut: "r",
                    isRefreshing: isRefreshing,
                    action: onRefresh
                )
                .disabled(isRefreshing)

                // Settings
                HeaderIconButton(
                    icon: "gearshape.fill",
                    label: "common.settings".localized,
                    shortcut: ",",
                    fontSize: 12,
                    action: onPreferences
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Header Icon Button
struct HeaderIconButton: View {
    let icon: String
    /// Tooltip and VoiceOver name: the button shows only an icon.
    let label: String
    /// ⌘-key shortcut, shown in the tooltip ("Refresh (⌘R)").
    var shortcut: Character? = nil
    var fontSize: CGFloat = 10.5
    var isRefreshing: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 10, height: 10)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: fontSize, weight: .medium))
                        .imageScale(.medium)
                }
            }
            .foregroundColor(isHovered ? .primary : .secondary)
            .frame(width: 24, height: 24, alignment: .center)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isHovered ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(CommandShortcut(key: shortcut))
        .help(shortcut.map { "\(label) (⌘\(String($0).uppercased()))" } ?? label)
        .accessibilityLabel(label)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}

/// `.keyboardShortcut(key, modifiers: .command)` when a key is given.
private struct CommandShortcut: ViewModifier {
    let key: Character?

    func body(content: Content) -> some View {
        if let key {
            content.keyboardShortcut(KeyEquivalent(key), modifiers: .command)
        } else {
            content
        }
    }
}

// MARK: - Keep Awake Header Button

/// Header toggle for KeepAwakeService. Lights up (with a one-shot ripple and
/// a soft breathing glow) whenever the assertion is held — including holds
/// from auto mode — so it doubles as an "is my Mac staying awake?" indicator.
/// Hovering shows a live status card; right-click offers durations and auto mode.
///
/// The looping glow and steam live in `KeepAwakeAmbientLayerView` (Core
/// Animation), not SwiftUI: a `.repeatForever` animation here re-renders the
/// whole popover every frame while it's open. Only one-shot effects stay in
/// SwiftUI.
struct KeepAwakeHeaderButton: View {
    @ObservedObject private var service = KeepAwakeService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var rippleID = 0
    @State private var showHoverCard = false
    @State private var hoverCardTask: DispatchWorkItem?

    private static let menuDurations: [TimeInterval] = [15 * 60, 3600, 2 * 3600, 8 * 3600]

    private var isActive: Bool { service.isAssertionHeld }
    /// Auto mode is on but not currently holding: dimmed-orange filled cup so
    /// the first click (and every armed idle state) has visible feedback.
    private var isArmed: Bool { service.autoEnabled && !isActive }

    private var iconColor: Color {
        if isActive { return .orange }
        if isArmed { return service.autoModeProblem == nil ? Color.orange.opacity(0.55) : .yellow }
        return isHovered ? .primary : .secondary
    }

    /// A click that would turn auto mode on for the first time adds hooks to
    /// ~/.claude/settings.json, so it asks before doing that.
    private func toggleFromClick() {
        if !service.isManualOn, service.enablingAutoInstallsHooks, !KeepAwakeHookConsent.confirm() {
            return
        }
        service.smartToggle()
    }

    var body: some View {
        Button(action: { toggleFromClick() }) {
            ZStack {
                if !reduceMotion, rippleID > 0, isActive || isArmed {
                    KeepAwakeActivationRipple()
                        .id(rippleID)
                    KeepAwakeActivationRipple(delay: 0.18)
                        .id(-rippleID)
                }

                if isActive {
                    KeepAwakeAmbientLayerView(animates: !reduceMotion)
                        .frame(width: 24, height: 24)
                        .allowsHitTesting(false)
                }

                Image(systemName: isActive || isArmed ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.system(size: 10.5, weight: .medium))
                    .imageScale(.medium)
                    .symbolReplaceTransitionCompat()
                    .symbolBounceCompat(value: isActive)
                    .symbolBounceCompat(value: service.autoEnabled)
                    .shadow(color: isActive ? Color.orange.opacity(0.3) : .clear, radius: 3)
            }
            .foregroundColor(iconColor)
            .frame(width: 24, height: 24, alignment: .center)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(
                        isActive
                            ? Color.orange.opacity(isHovered ? 0.16 : 0.10)
                            : (isArmed
                                ? Color.orange.opacity(isHovered ? 0.12 : 0.06)
                                : (isHovered ? Color.primary.opacity(0.08) : Color.clear))
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The hover card is not read by VoiceOver: name the button and its state
        .accessibilityLabel("section.keep_awake_title".localized)
        .accessibilityValue(isActive || isArmed
            ? (isActive ? "keep_awake.status_active".localized : "keep_awake.state_auto_armed".localized)
            : "keep_awake.state_off".localized)
        .contextMenu {
            if isActive {
                Button("keep_awake.menu_off".localized) { service.smartToggle() }
            } else {
                Button("keep_awake.menu_indefinite".localized) {
                    service.setManual(on: true, duration: 0)
                }
                ForEach(Self.menuDurations, id: \.self) { duration in
                    Button("keep_awake.menu_for".localized(with: KeepAwakeTimeFormat.interval(duration))) {
                        service.setManual(on: true, duration: duration)
                    }
                }
            }
            Divider()
            Toggle("keep_awake.auto".localized, isOn: Binding(
                get: { SharedDataStore.shared.loadKeepAwakeAutoEnabled() },
                set: { enabled in
                    if enabled, service.enablingAutoInstallsHooks, !KeepAwakeHookConsent.confirm() {
                        return
                    }
                    service.setAutoEnabled(enabled)
                }
            ))
        }
        .popover(isPresented: $showHoverCard, arrowEdge: .bottom) {
            KeepAwakeHoverCard(service: service)
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
            hoverCardTask?.cancel()
            if hovering {
                let task = DispatchWorkItem { showHoverCard = true }
                hoverCardTask = task
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: task)
            } else {
                showHoverCard = false
            }
        }
        .onChangeCompat(of: isActive) { active in
            if active { rippleID += 1 }
        }
        .onChangeCompat(of: service.autoEnabled) { enabled in
            // Arming auto (usually the first-ever click) plays the ripple even
            // though no assertion is held yet — the click must feel received.
            if enabled, !isActive {
                rippleID += 1
            }
        }
    }
}

/// Live status card shown while hovering the keep-awake button: current mode
/// (off / on / auto), time remaining or ∞, and what a click will do.
private struct KeepAwakeHoverCard: View {
    @ObservedObject var service: KeepAwakeService

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: service.isAssertionHeld ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(service.isAssertionHeld ? .orange : .secondary)
                    Text("section.keep_awake_title".localized)
                        .font(.system(size: 11, weight: .semibold))
                }

                Text(statusText(at: context.date))
                    .font(.system(size: 11))
                    .foregroundColor(.primary)

                // A manual hold is showing above, but auto is also armed:
                // say so, so its behavior is never a surprise.
                if service.autoEnabled, !service.isAutoHolding, service.isManualOn {
                    Text("keep_awake.state_auto_armed".localized)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                if let problem = service.autoModeProblem {
                    Text(problem.message)
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(hintText)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            .padding(10)
            .frame(width: 230, alignment: .leading)
        }
    }

    private func statusText(at reference: Date) -> String {
        if service.isManualOn {
            guard let expiry = service.manualExpiry else {
                return "keep_awake.state_on_indefinite".localized
            }
            return "keep_awake.state_on_remaining".localized(
                with: KeepAwakeTimeFormat.remaining(until: expiry, from: reference))
        }
        if service.isAutoHolding {
            guard let graceEnd = service.autoGraceExpiry else {
                return "keep_awake.state_auto_active".localized
            }
            return "keep_awake.state_auto_grace".localized(
                with: KeepAwakeTimeFormat.remaining(until: graceEnd, from: reference))
        }
        if service.autoEnabled {
            // Armed but idle: auto will hold as soon as Claude Code works.
            return "keep_awake.state_auto_armed".localized
        }
        return "keep_awake.state_off".localized
    }

    private var hintText: String {
        if service.isManualOn {
            return "keep_awake.hint_click_off".localized
        }
        return service.autoEnabled
            ? "keep_awake.hint_click_auto_off".localized
            : "keep_awake.hint_click_on".localized
    }
}

/// Shared duration formatting for the keep-awake button, menu, and hover card.
enum KeepAwakeTimeFormat {
    static func interval(_ interval: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = interval < 3600 ? [.minute] : [.hour]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: interval) ?? ""
    }

    static func remaining(until deadline: Date, from reference: Date) -> String {
        let remaining = max(0, deadline.timeIntervalSince(reference))
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = remaining < 3600 ? [.minute, .second] : [.hour, .minute]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: remaining) ?? ""
    }
}

/// One-shot expanding ring played on activation; re-created via `.id` so each
/// activation replays it from the start. Two staggered rings give the "drop
/// in water" feel.
private struct KeepAwakeActivationRipple: View {
    var delay: Double = 0
    @State private var expanded = false

    var body: some View {
        Circle()
            .stroke(Color.orange.opacity(expanded ? 0 : 0.6), lineWidth: 1.5)
            .frame(width: 18, height: 18)
            .scaleEffect(expanded ? 1.9 : 0.7)
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.easeOut(duration: 0.6).delay(delay)) {
                    expanded = true
                }
            }
    }
}

// MARK: - Smart Usage Dashboard
struct SmartUsageDashboard: View {
    let usage: ClaudeUsage
    let apiUsage: APIUsage?
    var provider: Provider = .anthropic
    var monthlySpendLimitCents: Double? = nil
    var workingTimeSchedule: WorkingTimeSchedule? = nil
    var limitingQuotaKind: LimitingQuotaCandidate.Kind? = nil
    @StateObject private var profileManager = ProfileManager.shared
    private var capabilities: ProviderCapabilities {
        provider.descriptor.capabilities
    }

    private var showRemainingPercentage: Bool {
        if profileManager.displayMode == .multi {
            return profileManager.multiProfileConfig.showRemainingPercentage
        }
        return profileManager.activeProfile?.iconConfig.showRemainingPercentage ?? false
    }

    private var showTimeMarker: Bool {
        if profileManager.displayMode == .multi {
            return profileManager.multiProfileConfig.showTimeMarker
        }
        return profileManager.activeProfile?.iconConfig.showTimeMarker ?? true
    }

    private var usePaceColoring: Bool {
        if profileManager.displayMode == .multi {
            return profileManager.multiProfileConfig.usePaceColoring
        }
        return profileManager.activeProfile?.iconConfig.usePaceColoring ?? true
    }

    private var showPaceMarker: Bool {
        if profileManager.displayMode == .multi {
            return profileManager.multiProfileConfig.showPaceMarker
        }
        return profileManager.activeProfile?.iconConfig.showPaceMarker ?? true
    }

    /// "78,855 of 80,000 credits left" (or "used") under the long-window bar,
    /// for providers that report a credit allowance (QwenCloud).
    private var creditsSubtitle: String? {
        guard let used = usage.weeklyCreditsUsed, let limit = usage.weeklyCreditsLimit, limit > 0 else { return nil }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        func format(_ value: Double) -> String {
            formatter.string(from: NSNumber(value: value)) ?? String(Int(value))
        }
        return showRemainingPercentage
            ? "popover.credits_left_of".localized(with: format(max(limit - used, 0)), format(limit))
            : "popover.credits_used_of".localized(with: format(min(used, limit)), format(limit))
    }

    private var excludeWeekendsFromWeeklyPace: Bool {
        if profileManager.displayMode == .multi {
            return profileManager.multiProfileConfig.excludeWeekendsFromWeeklyPace
        }
        return profileManager.activeProfile?.iconConfig.excludeWeekendsFromWeeklyPace ?? false
    }

    private var timeDisplay: PopoverTimeDisplay {
        SharedDataStore.shared.loadPopoverTimeDisplay()
    }

    /// The organization reports a monthly spend limit for the member, so the
    /// Monthly Spend bar below tracks a limit and "no limits" would be wrong.
    /// A target the user set themselves doesn't count: it isn't a plan limit.
    private var showsReportedSpendLimit: Bool {
        capabilities.personalSpend
            && usage.personalSpendUsed != nil
            && usage.personalSpendLimit != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Providers that report more quotas than the session/weekly pair
            // (Antigravity's model groups) list all of them; the pair then
            // only drives the menu bar.
            ForEach(usage.quotas) { quota in
                UsageRow(
                    title: quota.titleKey.localized,
                    // Same labels as the session and All models rows of other providers.
                    tag: quota.window == .weekly ? "menubar.weekly".localized : quota.window == .daily ? "menubar.daily".localized : nil,
                    subtitle: quota.window == .session ? "menubar.5_hour_window".localized : nil,
                    usedPercentage: quota.usedPercentage,
                    showRemaining: showRemainingPercentage,
                    resetTime: quota.resetTime,
                    periodDuration: quota.window == .session ? Constants.sessionWindow : quota.window == .daily ? 24 * 3600 : Constants.weeklyWindow,
                    showTimeMarker: showTimeMarker,
                    showPaceMarker: showPaceMarker,
                    usePaceColoring: usePaceColoring,
                    excludeWeekends: quota.window == .weekly && excludeWeekendsFromWeeklyPace,
                    timeDisplay: timeDisplay
                )
            }

            // Primary: Session Usage (absent on plans without a 5-hour window, e.g. Ultra)
            if usage.quotas.isEmpty && usage.hasSessionLimit {
                UsageRow(
                    title: (showRemainingPercentage ? "menubar.session_remaining" : "menubar.session_usage").localized,
                    subtitle: "menubar.5_hour_window".localized,
                    usedPercentage: usage.effectiveSessionPercentage,
                    showRemaining: showRemainingPercentage,
                    resetTime: usage.knownSessionResetTime,
                    periodDuration: Constants.sessionWindow,
                    showTimeMarker: showTimeMarker,
                    showPaceMarker: showPaceMarker,
                    usePaceColoring: usePaceColoring,
                    workingTimeSchedule: workingTimeSchedule,
                    isLimitingQuota: limitingQuotaKind == .session,
                    timeDisplay: timeDisplay
                )
            }

            if usage.designWeeklyTokensUsed > 0 && SharedDataStore.shared.isPopoverModelRowShown(.design) {
                UsageRow(
                    title: "menubar.design_usage".localized,
                    tag: "menubar.weekly".localized,
                    subtitle: nil,
                    usedPercentage: usage.designWeeklyPercentage,
                    showRemaining: showRemainingPercentage,
                    resetTime: usage.designWeeklyResetTime,
                    periodDuration: Constants.weeklyWindow,
                    showTimeMarker: showTimeMarker,
                    showPaceMarker: showPaceMarker,
                    usePaceColoring: usePaceColoring,
                    excludeWeekends: excludeWeekendsFromWeeklyPace,
                    workingTimeSchedule: workingTimeSchedule,
                    isLimitingQuota: limitingQuotaKind == .design,
                    timeDisplay: timeDisplay
                )
            }

            // All Models (Weekly). Absent when the plan reports no limits at all,
            // as the free plan does (#312); a 0% bar there would look like a reading.
            if usage.quotas.isEmpty && usage.hasWeeklyLimit {
                UsageRow(
                    title: "menubar.all_models".localized,
                    // "Weekly", or the provider's own long window ("Monthly")
                    tag: provider.descriptor.secondaryWindowLabelKey.localized,
                    subtitle: creditsSubtitle,
                    usedPercentage: usage.weeklyPercentage,
                    showRemaining: showRemainingPercentage,
                    resetTime: usage.knownWeeklyResetTime,
                    periodDuration: usage.weeklyPeriodDuration,
                    showTimeMarker: showTimeMarker,
                    showPaceMarker: showPaceMarker,
                    usePaceColoring: usePaceColoring,
                    excludeWeekends: excludeWeekendsFromWeeklyPace,
                    workingTimeSchedule: workingTimeSchedule,
                    isLimitingQuota: limitingQuotaKind == .allModels,
                    timeDisplay: timeDisplay
                )
            } else if usage.quotas.isEmpty && !usage.hasSessionLimit && !showsReportedSpendLimit {
                Text("popover.no_limits_reported".localized)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }

            if usage.fableWeeklyTokensUsed > 0 && SharedDataStore.shared.isPopoverModelRowShown(.fable) {
                UsageRow(
                    title: "menubar.fable_usage".localized,
                    tag: "menubar.weekly".localized,
                    subtitle: nil,
                    usedPercentage: usage.fableWeeklyPercentage,
                    showRemaining: showRemainingPercentage,
                    resetTime: usage.fableWeeklyResetTime,
                    periodDuration: Constants.weeklyWindow,
                    showTimeMarker: showTimeMarker,
                    showPaceMarker: showPaceMarker,
                    usePaceColoring: usePaceColoring,
                    excludeWeekends: excludeWeekendsFromWeeklyPace,
                    workingTimeSchedule: workingTimeSchedule,
                    isLimitingQuota: limitingQuotaKind == .fable,
                    timeDisplay: timeDisplay
                )
            }

            if usage.opusWeeklyTokensUsed > 0 {
                UsageRow(
                    title: "menubar.opus_usage".localized,
                    tag: "menubar.weekly".localized,
                    subtitle: nil,
                    usedPercentage: usage.opusWeeklyPercentage,
                    showRemaining: showRemainingPercentage,
                    resetTime: workingTimeSchedule == nil ? nil : usage.opusWeeklyResetTime,
                    periodDuration: workingTimeSchedule == nil ? nil : Constants.weeklyWindow,
                    showTimeMarker: showTimeMarker,
                    showPaceMarker: showPaceMarker,
                    usePaceColoring: usePaceColoring,
                    excludeWeekends: excludeWeekendsFromWeeklyPace,
                    workingTimeSchedule: workingTimeSchedule,
                    isLimitingQuota: limitingQuotaKind == .opus,
                    timeDisplay: timeDisplay
                )
            }

            if usage.sonnetWeeklyTokensUsed > 0 && SharedDataStore.shared.isPopoverModelRowShown(.sonnet) {
                UsageRow(
                    title: "menubar.sonnet_usage".localized,
                    subtitle: nil,
                    usedPercentage: usage.sonnetWeeklyPercentage,
                    showRemaining: showRemainingPercentage,
                    resetTime: usage.sonnetWeeklyResetTime,
                    periodDuration: Constants.weeklyWindow,
                    showTimeMarker: showTimeMarker,
                    showPaceMarker: showPaceMarker,
                    usePaceColoring: usePaceColoring,
                    excludeWeekends: excludeWeekendsFromWeeklyPace,
                    workingTimeSchedule: workingTimeSchedule,
                    isLimitingQuota: limitingQuotaKind == .sonnet,
                    timeDisplay: timeDisplay
                )
            }

            // Extra usage (cost-based)
            if let used = usage.costUsed, let limit = usage.costLimit, let currency = usage.costCurrency, limit > 0 {
                let usedPercentage = (used / limit) * 100.0
                UsageRow(
                    title: "menubar.extra_usage".localized,
                    // When the account also reports the member's own spend, this figure
                    // is the organization's total, not the member's (#325).
                    tag: usage.personalSpendUsed != nil ? "menubar.organization".localized : nil,
                    subtitle: String(format: "%.2f / %.2f %@", used / 100.0, limit / 100.0, currency),
                    usedPercentage: usedPercentage,
                    showRemaining: showRemainingPercentage,
                    resetTime: nil,
                    periodDuration: nil
                )

                // Overage credit grant balance
                if let balance = usage.overageBalance, let balanceCurrency = usage.overageBalanceCurrency {
                    HStack {
                        Text("popover.overage_balance".localized)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(String(format: "%.2f %@", balance / 100.0, balanceCurrency.uppercased()))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(.adaptiveGreen)
                    }
                }
            }

            // Monthly spend (member's own month-to-date; distinct from org-wide Extra Usage)
            if capabilities.personalSpend, let personalUsed = usage.personalSpendUsed {
                MonthlySpendRow(
                    usedMinorUnits: personalUsed,
                    currency: usage.personalSpendCurrency ?? "USD",
                    limitCents: usage.effectiveMonthlySpendLimit(targetCents: monthlySpendLimitCents),
                    showRemaining: showRemainingPercentage
                )
            }

            // Plan / credits (providers that report them, e.g. Codex)
            if usage.planType != nil || usage.creditsUnlimited == true || usage.creditsBalance != nil {
                HStack(spacing: 6) {
                    if let plan = usage.planType {
                        Text(plan.replacingOccurrences(of: "_", with: " ").capitalized)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                    }

                    Spacer()

                    if usage.creditsUnlimited == true {
                        Text("popover.credits_unlimited".localized)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.adaptiveGreen)
                    } else if let balance = usage.creditsBalance {
                        Text("popover.credits_balance".localized(with: String(format: "%.2f", balance)))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.top, 2)
            }

            // API Usage (console-billing providers only)
            if capabilities.consoleBilling, let apiUsage = apiUsage {
                APIUsageCard(apiUsage: apiUsage, showRemaining: showRemainingPercentage, timeDisplay: timeDisplay)

                // API Cost Card (only if cost data is available)
                if let costCents = apiUsage.apiTokenCostCents, costCents > 0 {
                    APICostCard(apiUsage: apiUsage)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - Usage Row (flat, native style)
struct UsageRow: View {
    let title: String
    var tag: String? = nil
    let subtitle: String?
    let usedPercentage: Double
    let showRemaining: Bool
    let resetTime: Date?
    let periodDuration: TimeInterval?
    var showTimeMarker: Bool = true
    var showPaceMarker: Bool = true
    var usePaceColoring: Bool = true
    var excludeWeekends: Bool = false
    var workingTimeSchedule: WorkingTimeSchedule? = nil
    var isLimitingQuota: Bool = false
    var timeDisplay: PopoverTimeDisplay = .resetTime

    private var displayPercentage: Double {
        UsageStatusCalculator.getDisplayPercentage(
            usedPercentage: usedPercentage,
            showRemaining: showRemaining
        )
    }

    private var percentageLabel: String {
        (showRemaining ? "menubar.remaining" : "menubar.used").localized
    }

    var percentageText: String {
        "\(Int(displayPercentage))% \(percentageLabel)"
    }

    private var rawElapsedFraction: Double? {
        UsageStatusCalculator.elapsedFraction(
            resetTime: resetTime,
            duration: periodDuration ?? 0,
            showRemaining: false,
            excludingWeekends: excludeWeekends,
            workingTimeSchedule: workingTimeSchedule
        )
    }

    private var timeMarkerFraction: CGFloat? {
        guard showTimeMarker, let f = rawElapsedFraction else { return nil }
        return CGFloat(showRemaining ? 1.0 - f : f)
    }

    private var paceStatus: PaceStatus? {
        guard showPaceMarker, let elapsed = rawElapsedFraction else { return nil }
        return PaceStatus.calculate(usedPercentage: usedPercentage, elapsedFraction: elapsed)
    }

    private var timeMarkerColor: Color {
        if let pace = paceStatus {
            return pace.swiftUIColor
        }
        return Color(nsColor: .labelColor)
    }

    private var statusLevel: UsageStatusLevel {
        UsageStatusCalculator.calculateStatus(
            usedPercentage: usedPercentage,
            showRemaining: showRemaining,
            elapsedFraction: usePaceColoring ? rawElapsedFraction : nil
        )
    }

    private var statusColor: Color {
        switch statusLevel {
        case .safe: return .adaptiveGreen
        case .moderate: return .orange
        case .critical: return .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Title row with percentage
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        if isLimitingQuota {
                            Image(systemName: "speedometer")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(.accentColor)
                                .accessibilityHidden(true)
                        }

                        Text(title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.primary)

                        if let tag = tag {
                            Text(tag)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(.secondary)
                                .fixedSize()
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    Capsule()
                                        .fill(Color.primary.opacity(0.08))
                                )
                        }
                    }

                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                }

                Spacer(minLength: 4)

                // Number stays prominent; the Used/Remaining word is smaller so
                // the title keeps its room in the 280pt popover.
                HStack(spacing: 3) {
                    UsageLevelSymbol(level: statusLevel, color: statusColor)
                    (Text("\(Int(displayPercentage))%")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                     + Text(" \(percentageLabel)")
                        .font(.system(size: 10, weight: .medium)))
                        .foregroundColor(statusColor)
                        .lineLimit(1)
                        .fixedSize()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(UsageLevelSymbol.spoken(percentageText, level: statusLevel))
            }

            // Progress bar
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(Color.primary.opacity(0.08))

                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(statusColor)
                        .frame(width: geometry.size.width * min(displayPercentage / 100.0, 1.0))
                        .animation(.easeInOut(duration: 0.6), value: displayPercentage)
                }
                .overlay(alignment: .leading) {
                    if let fraction = timeMarkerFraction {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(timeMarkerColor)
                            .frame(width: 2.5, height: 8)
                            .offset(x: round(geometry.size.width * fraction) - 0.75)
                    }
                }
            }
            .frame(height: 4)

            // Reset time, then how far from even pace (#306)
            if let reset = resetTime {
                Text(resetTimeText(for: reset) + (paceOffsetText.map { " · " + $0 } ?? ""))
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    isLimitingQuota ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.1),
                    lineWidth: isLimitingQuota ? 1 : 0.5
                )
        )
    }

    private func resetTimeText(for reset: Date) -> String {
        switch timeDisplay {
        case .resetTime:
            return "menubar.resets_time".localized(with: reset.resetTimeString())
        case .remainingTime:
            return "menubar.resets_in".localized(with: reset.timeRemainingString())
        case .both:
            return "menubar.resets_both".localized(with: reset.timeRemainingString(), reset.resetTimeString())
        }
    }

    /// "1h 20m ahead of pace" / "40m under pace", shown with the pace marker. Hidden
    /// within a minute of even pace.
    private var paceOffsetText: String? {
        // The timeline counts only paced time (weekdays, or working hours when a
        // schedule is on), so the gap converts to the time that actually counts.
        guard showPaceMarker, let period = periodDuration,
              let timeline = UsageStatusCalculator.pacingTimeline(
                resetTime: resetTime, duration: period,
                excludingWeekends: excludeWeekends, workingTimeSchedule: workingTimeSchedule
              ) else { return nil }
        let offset = UsageStatusCalculator.paceOffset(
            usedPercentage: usedPercentage, elapsedFraction: timeline.elapsedFraction,
            period: timeline.totalPacedSeconds
        )
        guard abs(offset) >= 60 else { return nil }
        let amount = Date(timeIntervalSinceNow: abs(offset)).timeRemainingString()
        return (offset > 0 ? "menubar.pace_ahead" : "menubar.pace_under").localized(with: amount)
    }
}

// MARK: - Usage Level Symbol

/// A shape beside a coloured percentage, so the warning and critical levels
/// do not rely on colour alone: nothing when safe, a circled "!" at warning,
/// a triangle at critical.
struct UsageLevelSymbol: View {
    let level: UsageStatusLevel
    let color: Color

    var body: some View {
        if let symbol = Self.symbol(for: level) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(color)
                .help(Self.word(for: level) ?? "")
        }
    }

    static func symbol(for level: UsageStatusLevel) -> String? {
        switch level {
        case .safe: return nil
        case .moderate: return "exclamationmark.circle.fill"
        case .critical: return "exclamationmark.triangle.fill"
        }
    }

    static func word(for level: UsageStatusLevel) -> String? {
        switch level {
        case .safe: return nil
        case .moderate: return "notifications.threshold.warning".localized
        case .critical: return "notifications.threshold.critical".localized
        }
    }

    /// "80% used, Warning" for VoiceOver.
    static func spoken(_ text: String, level: UsageStatusLevel) -> String {
        guard let word = word(for: level) else { return text }
        return "\(text), \(word)"
    }
}

enum LimitingQuotaPopoverFormatter {
    static func quotaName(for kind: LimitingQuotaCandidate.Kind) -> String {
        switch kind {
        case .session: return "menubar.session_usage".localized
        case .allModels: return "menubar.all_models".localized
        case .opus: return "menubar.opus_usage".localized
        case .sonnet: return "menubar.sonnet_usage".localized
        case .design: return "menubar.design_usage".localized
        case .fable: return "menubar.fable_usage".localized
        }
    }

    static func statusText(for assessment: QuotaAssessment) -> String? {
        switch assessment.state {
        case .exhausted:
            return "popover.limiting.exhausted".localized
        case .predictedExhaustion:
            return "popover.limiting.predicted".localized
        case .noForecast:
            switch assessment.noForecastReason {
            case .missingReset:
                return "popover.limiting.reset_unavailable".localized
            case .pacingUnavailable, .noElapsedPacedTime, .noRemainingPacedTime:
                return "popover.limiting.pacing_unavailable".localized
            case .zeroUsage, .exhaustionAtReset, .notExhaustedBeforeReset, .none:
                if let projection = assessment.projectedAtReset, projection.isFinite, projection >= 0 {
                    return "popover.limiting.no_forecast".localized
                }
                return "popover.limiting.pacing_unavailable".localized
            }
        case .resetPending:
            return "popover.limiting.reset_pending".localized
        case .unavailable:
            return nil
        }
    }

    static func detailText(for assessment: QuotaAssessment, now: Date = Date()) -> String? {
        switch assessment.state {
        case .exhausted:
            guard let reset = assessment.candidate.resetTime else { return nil }
            return "menubar.resets_time".localized(with: reset.resetTimeString(from: now))
        case let .predictedExhaustion(date):
            return date.resetTimeString(from: now)
        case .noForecast, .resetPending, .unavailable:
            return nil
        }
    }
}

struct LimitingQuotaSummaryView: View {
    let assessment: QuotaAssessment

    private var statusColor: Color {
        switch assessment.state {
        case .exhausted: return .red
        case .predictedExhaustion: return .orange
        case .noForecast:
            return assessment.projectedAtReset == nil ? .secondary : .adaptiveGreen
        case .resetPending, .unavailable: return .secondary
        }
    }

    private var iconName: String {
        switch assessment.state {
        case .exhausted: return "exclamationmark.circle.fill"
        case .predictedExhaustion: return "clock.badge.exclamationmark"
        case .noForecast: return "checkmark.circle.fill"
        case .resetPending, .unavailable: return "arrow.clockwise"
        }
    }

    var body: some View {
        if let statusText = LimitingQuotaPopoverFormatter.statusText(for: assessment) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: iconName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(statusColor)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(LimitingQuotaPopoverFormatter.quotaName(for: assessment.candidate.kind))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)

                        Text("metric.limiting_name".localized)
                            .font(.system(size: 8, weight: .medium))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                            .lineLimit(1)
                    }

                    Text(statusText)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(statusColor)
                        .fixedSize(horizontal: false, vertical: true)

                    if let detailText = LimitingQuotaPopoverFormatter.detailText(for: assessment) {
                        Text(detailText)
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(statusColor.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(statusColor.opacity(0.2), lineWidth: 0.5)
                    )
            )
        }
    }
}

// MARK: - Monthly Spend Row

/// The member's own month-to-date spend. Renders as a progress bar when the
/// profile has a monthly target; otherwise shows just the amount.
struct MonthlySpendRow: View {
    let usedMinorUnits: Double
    let currency: String
    let limitCents: Double?
    let showRemaining: Bool

    private var usedDollars: Double { usedMinorUnits / 100.0 }

    var body: some View {
        if let limit = limitCents, limit > 0 {
            UsageRow(
                title: "menubar.monthly_spend".localized,
                subtitle: String(format: "%.2f / %.2f %@", usedDollars, limit / 100.0, currency),
                usedPercentage: (usedMinorUnits / limit) * 100.0,
                showRemaining: showRemaining,
                resetTime: nil,
                periodDuration: nil
            )
        } else {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("menubar.monthly_spend".localized)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.primary)
                    Text("popover.monthly_spend_period".localized)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Text(String(format: "%.2f %@", usedDollars, currency))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.adaptiveGreen)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
            )
        }
    }
}

// MARK: - Contextual Insights
struct ContextualInsights: View {
    let usage: ClaudeUsage

    private var insights: [Insight] {
        var result: [Insight] = []

        if usage.effectiveSessionPercentage > 80 {
            result.append(Insight(
                icon: "exclamationmark.triangle.fill",
                color: .orange,
                title: "usage.high_session".localized,
                description: "usage.high_session.desc".localized
            ))
        }

        if usage.weeklyPercentage > 90 {
            result.append(Insight(
                icon: "clock.fill",
                color: .red,
                title: "usage.weekly_approaching".localized,
                description: "usage.weekly_approaching.desc".localized
            ))
        }

        if usage.effectiveSessionPercentage < 20 && usage.weeklyPercentage < 30 {
            result.append(Insight(
                icon: "checkmark.circle.fill",
                color: .adaptiveGreen,
                title: "usage.efficient".localized,
                description: "usage.efficient.desc".localized
            ))
        }

        return result
    }

    var body: some View {
        VStack(spacing: 2) {
            ForEach(insights, id: \.title) { insight in
                HStack(spacing: 8) {
                    Image(systemName: insight.icon)
                        .font(.system(size: 11))
                        .foregroundColor(insight.color)
                        .frame(width: 16)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(insight.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.primary)

                        Text(insight.description)
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
        }
        .padding(.vertical, 4)
    }
}

struct Insight {
    let icon: String
    let color: Color
    let title: String
    let description: String
}

// MARK: - Smart Footer
struct SmartFooter: View {
    let usage: ClaudeUsage
    let status: ClaudeStatus
    @Binding var showInsights: Bool
    let onPreferences: () -> Void

    var body: some View {
        HStack {
            Spacer()
            SmartActionButton(
                icon: "gearshape.fill",
                title: "common.settings".localized,
                action: onPreferences
            )
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - Claude Status Row
struct ClaudeStatusRow: View {
    let status: ClaudeStatus
    @State private var isHovered = false

    private var statusColor: Color {
        switch status.indicator.color {
        case .green: return .adaptiveGreen
        case .yellow: return .yellow
        case .orange: return .orange
        case .red: return .red
        case .gray: return .gray
        }
    }

    var body: some View {
        Button(action: {
            if let url = URL(string: "https://status.claude.com") {
                NSWorkspace.shared.open(url)
            }
        }) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)

                Text(status.description)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(isHovered ? Color.accentColor.opacity(0.1) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovered = hovering
            }
        }
        .help("popover.status_open_help".localized(with: "status.claude.com"))
    }
}

// MARK: - Smart Action Button (kept for backward compatibility)
struct SmartActionButton: View {
    let icon: String
    let title: String
    var isDestructive: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .medium))
                    .frame(width: 12)

                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundColor(isDestructive ? .red : (isHovered ? .primary : .secondary))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - API Cost Card
struct APICostCard: View {
    let apiUsage: APIUsage

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Header
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("API Cost")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.primary)

                    Text("This Month")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                Spacer()

                // Total cost
                if let formatted = apiUsage.formattedAPICost {
                    Text(formatted)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                }
            }

            // Daily cost chart
            DailyCostChart(dailyCosts: apiUsage.sortedDailyCosts, currency: apiUsage.currency)

            // Per-key breakdown (if multiple sources) or flat model list
            if apiUsage.hasMultipleSources {
                VStack(spacing: 6) {
                    ForEach(apiUsage.sortedCostSources) { source in
                        APICostSourceRow(source: source, currency: apiUsage.currency)
                    }
                }
            } else {
                // Single source or no source data — show flat model breakdown
                let models = apiUsage.sortedModelCosts
                if !models.isEmpty {
                    VStack(spacing: 4) {
                        ForEach(models, id: \.model) { item in
                            HStack {
                                Text(item.model)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)

                                Spacer()

                                Text(item.cost)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
        )
    }
}

// MARK: - Daily Cost Chart
struct DailyCostChart: View {
    let dailyCosts: [(date: Date, cents: Double)]
    let currency: String

    private struct DayCost: Identifiable {
        let id: Date
        let dollars: Double
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()

    private var xDomain: ClosedRange<Date> {
        let cal = Calendar.current
        let today = Date()
        let startOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: today))!
        // End of today (start of tomorrow)
        let endOfToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: today))!
        return startOfMonth ... endOfToday
    }

    var body: some View {
        if !dailyCosts.isEmpty {
            let data = dailyCosts.map { DayCost(id: $0.date, dollars: $0.cents / 100.0) }
            let maxValue = data.map(\.dollars).max() ?? 0
            Chart(data) { item in
                BarMark(
                    x: .value("Day", item.id, unit: .day),
                    y: .value("Cost", item.dollars),
                    width: .fixed(12)
                )
                .foregroundStyle(Color.orange.opacity(0.75))
                .cornerRadius(2)
            }
            .chartXScale(domain: xDomain)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { value in
                    AxisValueLabel(centered: true) {
                        if let date = value.as(Date.self) {
                            Text("\(Calendar.current.component(.day, from: date))")
                                .font(.system(size: 7))
                                .foregroundColor(.secondary.opacity(0.6))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3))
                        .foregroundStyle(Color.secondary.opacity(0.15))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(formatDollars(v, max: maxValue))
                                .font(.system(size: 7, design: .rounded))
                                .foregroundColor(.secondary.opacity(0.6))
                        }
                    }
                }
            }
            .chartYScale(domain: 0 ... max(maxValue * 1.15, 0.01))
            .frame(height: 80)
        }
    }

    private func formatDollars(_ amount: Double, max: Double) -> String {
        if max >= 100 {
            return "$\(Int(amount))"
        } else if max >= 1 {
            return String(format: "$%.1f", amount)
        } else {
            return String(format: "$%.2f", amount)
        }
    }
}

// MARK: - API Cost Source Row
struct APICostSourceRow: View {
    let source: APICostSource
    let currency: String
    @State private var isExpanded = false

    var body: some View {
        VStack(spacing: 4) {
            // Source header (tappable to expand)
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            }) {
                HStack(spacing: 6) {
                    Image(systemName: source.sourceType.icon)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 12)

                    Text(source.keyName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    Spacer()

                    Text(source.formattedTotal(currency: currency))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundColor(.primary)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.6))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)

            // Expanded model breakdown
            if isExpanded {
                let models = source.sortedModelCosts(currency: currency)
                VStack(spacing: 3) {
                    ForEach(models, id: \.model) { item in
                        HStack {
                            Text(item.model)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(.secondary)
                                .lineLimit(1)

                            Spacer()

                            Text(item.cost)
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.leading, 24)
                .padding(.trailing, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

// MARK: - API Usage Card
struct APIUsageCard: View {
    let apiUsage: APIUsage
    let showRemaining: Bool
    var timeDisplay: PopoverTimeDisplay = .resetTime

    private var displayPercentage: Double {
        UsageStatusCalculator.getDisplayPercentage(
            usedPercentage: apiUsage.usagePercentage,
            showRemaining: showRemaining
        )
    }

    private var statusLevel: UsageStatusLevel {
        UsageStatusCalculator.calculateStatus(
            usedPercentage: apiUsage.usagePercentage,
            showRemaining: showRemaining
        )
    }

    private var usageColor: Color {
        switch statusLevel {
        case .safe: return .adaptiveGreen
        case .moderate: return .orange
        case .critical: return .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Header
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("menubar.api_credits".localized)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.primary)

                    Text("menubar.anthropic_console".localized)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                Spacer()

                HStack(spacing: 3) {
                    UsageLevelSymbol(level: statusLevel, color: usageColor)
                    Text("\(Int(displayPercentage))%")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(usageColor)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(UsageLevelSymbol.spoken("\(Int(displayPercentage))%", level: statusLevel))
            }

            // Progress bar
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(Color.primary.opacity(0.08))

                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(usageColor)
                        .frame(width: geometry.size.width * min(displayPercentage / 100.0, 1.0))
                        .animation(.easeInOut(duration: 0.6), value: displayPercentage)
                }
            }
            .frame(height: 4)

            // Used / Remaining
            HStack {
                Text(apiUsage.formattedUsed)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)

                Spacer()

                Text(apiUsage.formattedRemaining)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            // Reset Time
            if apiUsage.resetsAt > Date() {
                Text(resetTimeText(for: apiUsage.resetsAt))
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
        )
    }

    private func resetTimeText(for reset: Date) -> String {
        switch timeDisplay {
        case .resetTime:
            return "menubar.resets_time".localized(with: reset.resetTimeString())
        case .remainingTime:
            return "menubar.resets_in".localized(with: reset.timeRemainingString())
        case .both:
            return "menubar.resets_both".localized(with: reset.timeRemainingString(), reset.resetTimeString())
        }
    }
}

// MARK: - Status Banner View
struct StatusBannerView: View {
    let icon: String
    let message: String
    let color: Color
    var onTap: (() -> Void)? = nil

    var body: some View {
        // A Button rather than a tap gesture: the popover belongs to an inactive
        // accessory app, and AppKit only delivers a click-through mouse-down to views
        // that accept first mouse, which a bare tap gesture does not.
        if let onTap {
            Button(action: onTap) {
                bannerContent
            }
            .buttonStyle(.plain)
        } else {
            bannerContent
        }
    }

    private var bannerContent: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundColor(color)
            Text(message)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(1)
            Spacer()
            if onTap != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(color.opacity(0.12))
        .cornerRadius(6)
        .contentShape(Rectangle())
        .padding(.horizontal, 10)
        .padding(.top, 4)
    }
}
