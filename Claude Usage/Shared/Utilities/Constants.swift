import Foundation

/// Application-wide constants
enum Constants {
    // App Group identifier for sharing data between app and widgets
    static let appGroupIdentifier = "group.com.claudeusagetracker.shared"

    // UserDefaults keys
    enum UserDefaultsKeys {
        static let claudeUsageData = "claudeUsageData"
        static let notificationsEnabled = "notificationsEnabled"
        static let refreshInterval = "refreshInterval"
        static let autoStartSessionEnabled = "autoStartSessionEnabled"

        // Statusline component configuration
        static let statuslineShowDirectory = "statuslineShowDirectory"
        static let statuslineShowBranch = "statuslineShowBranch"
        static let statuslineShowUsage = "statuslineShowUsage"
        static let statuslineShowProgressBar = "statuslineShowProgressBar"

        // GitHub star prompt tracking
        static let firstLaunchDate = "firstLaunchDate"
        static let lastGitHubStarPromptDate = "lastGitHubStarPromptDate"
        static let hasStarredGitHub = "hasStarredGitHub"
        static let neverShowGitHubPrompt = "neverShowGitHubPrompt"

        // API usage tracking
        static let apiUsageData = "apiUsageData"
        static let apiTrackingEnabled = "apiTrackingEnabled"
        static let apiSessionKey = "apiSessionKey"
        static let apiOrganizationId = "apiOrganizationId"

        // Menu bar icon style (legacy - kept for backwards compatibility)
        static let menuBarIconStyle = "menuBarIconStyle"
        static let monochromeMode = "monochromeMode"

        // Menu bar icon configuration (new multi-metric system)
        static let menuBarIconConfiguration = "menuBarIconConfiguration"
        static let showIconNames = "showIconNames"
        static let showNextSessionTime = "showNextSessionTime"

        // Per-metric configurations
        static let sessionIconEnabled = "sessionIconEnabled"
        static let sessionIconStyle = "sessionIconStyle"
        static let sessionIconOrder = "sessionIconOrder"

        static let weekIconEnabled = "weekIconEnabled"
        static let weekIconStyle = "weekIconStyle"
        static let weekIconOrder = "weekIconOrder"
        static let weekDisplayMode = "weekDisplayMode"

        static let apiIconEnabled = "apiIconEnabled"
        static let apiIconStyle = "apiIconStyle"
        static let apiIconOrder = "apiIconOrder"
        static let apiDisplayMode = "apiDisplayMode"

        // Localization
        static let appLanguage = "appLanguage"

        // Claude Code notch HUD
        static let notchHUDEnabled = "notchHUDEnabled"
        static let notchHUDAutoHide = "notchHUDAutoHide"
        static let notchHUDPathToken = "notchHUDPathToken"

        // Keep Awake
        static let keepAwakeAutoEnabled = "keepAwakeAutoEnabled"
        static let keepAwakeSleepMode = "keepAwakeSleepMode"
        static let keepAwakeDefaultDuration = "keepAwakeDefaultDuration"
        static let keepAwakeAutoGracePeriod = "keepAwakeAutoGracePeriod"
    }

    // Claude Code notch HUD (hook listener + display)
    enum NotchHUD {
        static let host = "127.0.0.1"
        static let port: UInt16 = 19847
        /// Base URL prefix used in installed hook URLs; also matched by the
        /// installer when stripping our own (or legacy) hook entries.
        static var baseURL: String { "http://\(host):\(port)" }
        /// Session with no events for this long is removed from the HUD.
        static let staleSessionTimeout: TimeInterval = 120
        /// Sessions waiting for the user get a longer grace before removal.
        static let attentionStaleTimeout: TimeInterval = 600
        /// Delay before the HUD hides once every session is idle (auto-hide on).
        static let idleHideDelay: TimeInterval = 5
        /// Expanded HUD collapses back to compact after this long without the
        /// pointer over it (expansion is transient, like the iOS island).
        static let expandedAutoCollapseDelay: TimeInterval = 8
        /// Hook body cap. Sized off a sample of real Claude Code hook
        /// traffic: the median over-cap body was ~210 KB and the max
        /// ~680 KB (image Reads dominate; Claude Code downscales images before
        /// base64, so multi-MB bodies don't occur). 1 MiB covers 100% of the
        /// measured population with headroom. Over-cap bodies from an
        /// authorized sender are drained and answered 200, never 413.
        static let maxBodyBytes = 1_048_576
        static let maxHeaderBytes = 8_192
        /// Upper bound on draining an over-cap body before acknowledging.
        static let maxDrainBytes = 8_388_608
        /// A connection may live at most this long, whatever state it is in.
        static let connectionDeadline: TimeInterval = 10
        /// Concurrent connection cap; real hook connections are millisecond-lived.
        static let maxConcurrentConnections = 64
    }

    // Claude Code paths
    enum ClaudePaths {
        /// Get the REAL user home directory (not sandboxed container)
        static var homeDirectory: URL {
            // Try to get real home from environment variable
            if let home = ProcessInfo.processInfo.environment["HOME"] {
                return URL(fileURLWithPath: home)
            }
            // Fallback to FileManager (might be sandboxed)
            return FileManager.default.homeDirectoryForCurrentUser
        }

        static var claudeDirectory: URL {
            if let configDir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
                return URL(fileURLWithPath: configDir)
            }
            return homeDirectory.appendingPathComponent(".claude")
        }

        static var projectsDirectory: URL {
            claudeDirectory.appendingPathComponent("projects")
        }

        static var credentialsFile: URL {
            claudeDirectory.appendingPathComponent(".credentials.json")
        }

        /// Candidate paths for Claude Code's main config file (`.claude.json`),
        /// which holds `oauthAccount` (email, accountUuid, organizationName, etc.)
        /// Claude Code historically stores this at `~/.claude.json`, but when
        /// `CLAUDE_CONFIG_DIR` is set the file lives at `$CLAUDE_CONFIG_DIR/.claude.json`.
        /// We probe both locations to be resilient to either layout.
        static var claudeConfigCandidates: [URL] {
            var candidates: [URL] = []
            // Respect CLAUDE_CONFIG_DIR first if set
            if let configDir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
                candidates.append(URL(fileURLWithPath: configDir).appendingPathComponent(".claude.json"))
            }
            // Default location: ~/.claude.json
            candidates.append(homeDirectory.appendingPathComponent(".claude.json"))
            // Some setups place it inside ~/.claude/
            candidates.append(homeDirectory.appendingPathComponent(".claude").appendingPathComponent(".claude.json"))
            return candidates
        }
    }

    // Refresh intervals (in seconds)
    enum RefreshIntervals {
        static let menuBar: TimeInterval = 30        // 30 seconds
        static let widgetSmall: TimeInterval = 900   // 15 minutes
        static let widgetMedium: TimeInterval = 900  // 15 minutes
        static let widgetLarge: TimeInterval = 1800  // 30 minutes
    }

    // Session window (5 hours in seconds)
    static let sessionWindow: TimeInterval = 5 * 60 * 60

    // Weekly window (7 days in seconds)
    static let weeklyWindow: TimeInterval = 7 * 24 * 60 * 60

    // Weekly limit (tokens)
    static let weeklyLimit = 1_000_000

    // Notification thresholds (percentages)
    enum NotificationThresholds {
        static let warning: Double = 75.0
        static let high: Double = 90.0
        static let critical: Double = 95.0
    }

    // GitHub repository
    static let githubRepoURL = "https://github.com/hamed-elfayome/Claude-Usage-Tracker"

    // GitHub star prompt timing (in seconds)
    enum GitHubPromptTiming {
        static let initialDelay: TimeInterval = 24 * 60 * 60  // 1 day
        static let reminderInterval: TimeInterval = 10 * 24 * 60 * 60  // 10 days (between 7-14 days)
    }

    // Feedback prompt timing (in seconds)
    enum FeedbackPromptTiming {
        static let initialDelay: TimeInterval = 7 * 24 * 60 * 60  // 7 days
        static let reminderInterval: TimeInterval = 7 * 24 * 60 * 60  // 7 days
    }

    // API Endpoints
    enum APIEndpoints {
        static let claudeBase = "https://claude.ai/api"
        static let consoleBase = "https://console.anthropic.com/api"
        /// Default ChatGPT backend base for Codex usage. Overridable per-user
        /// via `chatgpt_base_url` in `~/.codex/config.toml`.
        static let codexBase = "https://chatgpt.com/backend-api"
        static let codexTokenRefresh = "https://auth.openai.com/oauth/token"
        /// Default Mistral platform API base for Mistral Vibe billing endpoints.
        static let mistralVibeBase = "https://api.mistral.ai/v1"
    }

    // UI Timing
    enum UITiming {
        static let popoverCloseDelay: TimeInterval = 0.15
        static let refreshAnimationDuration: TimeInterval = 1.0
        static let hoverAnimationDuration: TimeInterval = 0.2
        static let transitionDuration: TimeInterval = 0.3
    }

    // Window Sizes
    enum WindowSizes {
        static let settingsWindow = NSSize(width: 720, height: 750)
        static let popoverSize = NSSize(width: 320, height: 600)
        /// Height of the system NSPopover arrow (macOS standard ~13pt)
        static let popoverArrowHeight: CGFloat = 13
    }

    // GitHub Repository Info
    enum GitHub {
        static let owner = "hamed-elfayome"
        static let repo = "Claude-Usage-Tracker"
        static let repoURL = "https://github.com/\(owner)/\(repo)"
    }
}
