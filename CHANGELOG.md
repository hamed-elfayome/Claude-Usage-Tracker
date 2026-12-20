# Changelog

All notable changes to Claude Usage Tracker will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Notify! publishing**: your usage can now go to your phone. Link a [Notify!](https://getnotifyapp.com) device in Settings → Notify! and the app pushes what the menu bar shows (each shown provider's active profile) to three surfaces: a Live Activity tile carrying up to six windows side by side, a Lock Screen widget showing one window as a ring or a bar, and a Home Screen widget carrying the same tile but staying where you put it. Each surface can be switched off on its own, and the Lock Screen widget's window can be picked or left on "whichever needs attention most". Off by default. What leaves the Mac is provider names, window labels, percentages and reset countdowns, and nothing else. The device token uses the same hardened Keychain path as the per-profile secrets (#292), the save is confirmed by reading it back, and it is never written anywhere else, so **the app must be signed to link a device**: an ad-hoc build (Xcode with no development team) can reach no Keychain at all, and the pane says so rather than reporting a link that did not save. See [docs/features/notify.md](docs/features/notify.md).

## [3.5.0] - 2026-12-19

### Added

- **Google Antigravity provider** (#377, PR #378): track Antigravity quota beside Claude and Codex. The app runs the signed-in Antigravity CLI (`agy --print /usage`, which uses no tokens) and stores no Google credential. The popover lists every quota group; each profile picks the group its menu bar shows: Claude & GPT models (5-hour and weekly) or Gemini models (weekly). Every Antigravity profile shares one `agy` call per refresh — thanks @polosok-net
- **Meta Muse Code provider** (PR #390): reads the 5-hour window, weekly allowance and plan from the local `muse usage --json` (Muse Code 1.4.13+), without starting a model turn — thanks @dp-p
- **Gemini provider**: tracks the Gemini CLI's daily quota for each model, read with the CLI's own Google login in two read-only requests (no prompt, no tokens). The popover lists every model; the menu bar shows the most-used one. Works with Code Assist Standard/Enterprise and Workspace accounts; accounts Google reports as not served through the Gemini CLI are pointed to the Antigravity provider.
- **SuperGrok provider** (PR #368): tracks the weekly SuperGrok quota of one or more Grok accounts, each profile with its own Grok CLI home. The app asks the signed-in Grok CLI for its billing data (no prompt, no tokens) and never reads or stores the CLI token. Failed refreshes keep the last reading — thanks @paderinandrey
- **Russian localization** (PR #369): Russian (Русский) is now available as the 16th interface language, in the app and the desktop widgets — thanks @paderinandrey
- **Profile icons** (#379, PR #381): each profile picks the glyph shown in its menu bar ring, compact dot and popover badge: its initial letter (the default, as before), the provider logo, or one of 14 symbols. Click the icon in Manage Profiles to change it. The Claude and OpenAI marks now ship in the app instead of SF Symbol stand-ins — thanks @polosok-net
- **Monthly spend limit** (PR #372): on plans whose only limit is the organization's monthly spend limit, the popover and the menu bar show month-to-date spend against that limit instead of an empty weekly reading — thanks @omrilotan
- **Working hours and the limiting quota** (#367, PR #383): optional working days and hours make pace count only working time, and a new Limiting Quota menu bar metric shows the quota that will actually stop you first (a quota at 100% is shown as exhausted; otherwise the one forecast to run out soonest within working time). Off by default — thanks @Jan-Pleva
- **Hide model rows in the popover** (#247): Settings → Popover → Model limits can hide the Sonnet, Design and Fable rows.
- **Distance from pace** (#306): with the pace marker on, each popover row says how far ahead of or under even pace you are, e.g. "1h 20m ahead of pace".
- **Number inside the ring** (#184): the Icon with Bar style can show the percentage inside the circle.
- **Reasoning effort in the statusline** (#376): an optional addition to the model segment shows the session's live effort level, e.g. `Opus 5.5 · high`. Off by default.
- **Show weekly only in Multi-Profile Display** (#373): a new Show Session Usage switch; off, every profile shows its weekly value alone.

### Fixed

- **Reset times** (#391, PR #392): claude.ai now sends reset times without fractional seconds, which the app could not read, so the session reset always showed "now + 5h" and the weekly reset a made-up Monday — thanks @fratrik
- **Settings crash on macOS 13 and 14** (#388): opening Settings crashed on systems older than macOS 15.
- **Unknown reset times are no longer invented** (#391): when claude.ai reports no reset (or one the app can't read), the popover and menu bar show none instead of "now + 5h" or "next Monday", fake session resets are no longer logged in History, and the statusline takes the reset from Claude Code.
- **Battery style shows the percentage and the time together** (#195), e.g. "45% 2H", instead of the time replacing the percentage.
- **Muse could hang a refresh** when its CLI ignored SIGTERM or a child kept its output open; it now runs with a hard deadline. Muse and Antigravity no longer show made-up reset times, and Grok closes its pipes even when the CLI fails to start.
- **Re-running the setup wizard** on an existing profile keeps that profile shown, instead of making another profile active.
- **Multi-mode menu bar items keep their width** when a reading has no 5-hour window or the active profile changes (a width change crashes macOS 26).
- **Possible crash on quit**: the menu bar icon renderer is kept for the app's lifetime.
- **Memory growth on signed builds** (#366, PR #371): every refresh re-read unchanged keychain secrets, and each read left a small memory region behind (about 900 MB after six days) — thanks @thetoaster
- **Leaked pipes** (#393, PR #394): the `security` and `zsh` calls never closed their pipes, which piled up to thousands after a few days — thanks @HipHoff. The new Antigravity and Muse runners close theirs too.
- **Crash when switching profile from the popover on macOS 26** (PR #386) — thanks @ChristianWolfJohannsen
- **Switching to a profile whose saved login has expired** (#363, #396, PR #364): instead of a dead end, a "Switch Anyway" option activates the profile without touching the live login, so you can run `/login` for it — thanks @thraizz
- **A profile could show another account's usage** (#362): when its own login was missing or expired, a profile borrowed the live Claude Code login even when that login provably belonged to a different account.
- **White popover on macOS 26** (#384): the popover background took the system's light/dark mode instead of the menu bar's, so with a dark menu bar on a light-mode Mac it drew white text on a white background.
- **Blurry menu bar text with a non-Retina main display** (#374): menu bar images are drawn at the sharpest attached screen's resolution, not the main screen's.
- **No way back in after the menu bar icon disappeared** (#346): opening the app again from Finder, Spotlight or Launchpad now opens Settings.
- **Pace on the Sonnet, Design and Fable rows** (PR #370): these rows now get the same pace colouring and markers as All models — thanks @omrilotan
- **Menu bar spacing with multiple profiles** (#316, PR #381): each profile's item is now as wide as a standard menu bar item instead of about 1.5 times as wide.
- **Monthly Spend on Enterprise profiles** (#375): when claude.ai reports the member's spend next to the limit, that figure is shown rather than the separate spend report, which could read 0.00.
- **Possible crash when Settings or the setup wizard rebuilt a Claude page on macOS 15**: each view made its own API service, and freeing one during layout could abort in the Swift runtime; the views now share one.
- **Profiles can no longer be lost after an upgrade**: one unreadable profile no longer drops every other profile, unreadable data is never overwritten by a new default profile, and each new app version keeps a backup of the stored profiles (with passwords and keys removed).

### Changed

- **Upgrade note — menu bar appearance per service**: all profiles of a service now share one menu bar appearance in single mode. On upgrade each service takes the look of its active profile, so a second Claude profile with a different look takes the first one's. A copy of the old settings (without secrets) is kept as `profiles_v3_backup_<version>`.
- **Downgrade note**: version 3.4.0 doesn't know the Gemini, Grok, Antigravity or Muse providers and treats such profiles as Claude ones. Remove them before downgrading.
- **Providers without a status page show no status** in the popover header, instead of Anthropic's.
- **Setup wizard provider hints come from the provider registry**, so each provider card shows its own hint.
- **Settings sidebar fits any number of providers**: the window buttons and the bottom bar stay put while the rest scrolls; only the provider you are editing lists its profiles, the others fold to one row; the sponsor card moved to the bottom.
- **Setup wizard shows providers in a two-column grid** of equal cards, so more providers fit the window instead of being cut off at its edges.
- **Claude Code pages sit under Anthropic in Settings**: Claude CLI (statusline) and Dynamic Island are listed in the provider box as "Anthropic · All profiles" while you edit a Claude profile, and under "App" only when you have no Claude profile. The sponsor card is back between the provider box and the app settings.
- **Usage levels no longer rely on colour alone**: popover bars at warning or critical level show a "!" circle or a triangle beside the percentage, and VoiceOver reads the level.
- **⌘R refreshes and ⌘, opens Settings** while the popover has focus; the button tooltips show the shortcuts.
- **The app-wide "Settings" page is now "Startup"**: it only holds Launch at Login, and its old name clashed with the profile's Settings group.
- **Switching the popover between providers no longer animates one provider's bar into the other's.**
- **Less noise in the Settings profile list**: "Active" and the green dot show only when a provider has more than one profile, and a profile named after its provider is no longer shown as "Codex › Codex".
- **Popover header buttons have names**: Refresh and Settings show a tooltip and are read by VoiceOver; the keep-awake button reports its state to VoiceOver.
- **History shows API Billing only for providers with a billing console**, and the weekend-pace hint no longer assumes you use Claude.
- **Multi-provider display no longer opens Settings on a locked page**: picking a profile opens its account page instead of the locked Appearance page, whose banner now says where the menu bar look is set and links there; turning multi-provider display off is a secondary link.
- **Settings show which profile you are editing**: every profile page starts with the provider and profile name. Picking a profile in the sidebar while an app-wide page is open now opens that profile's last viewed page instead of doing nothing visible; on app-wide pages the profile highlight turns grey, and their sidebar group is labelled "App · All profiles".
- **Each provider's popover shows its own service status**: in multi mode the OpenAI popover shows OpenAI's status page, no longer the primary provider's.
- **Each provider keeps its own active profile**: switching your Claude profile no longer changes your Codex profile, and the reverse. Auto-switch at 100% session usage and the next-profile shortcut now stay within one provider.
- **Menu bar appearance belongs to the provider**: all profiles of a provider share one icon configuration.
- **Menu bar and popover per provider**: Multi-Profile Display is now Multi-Provider Display, with one menu bar item per shown provider; its popover has a profile switcher for that provider only. In single mode the menu bar shows a primary provider of your choice, and the popover also shows the full usage of every other provider, each with its own switcher. Every provider's active profile refreshes at its own interval. The active-profile underline and its setting are gone, since every menu bar item now shows its provider's active profile.
- **Side-by-side profiles stay available**: Manage Profiles → Show every selected profile keeps one menu bar item per profile, so two accounts of one provider can still sit side by side. Setups that showed two profiles of one provider keep this on after the update.
- **Settings sidebar lists providers and their profiles**: picking a profile there edits it without switching to it; "Set as active" in its context menu switches. Manage Profiles is grouped by provider.
- **Widgets know about providers**: a widget can follow the active profile of a chosen provider, and the overview widget lists every profile of each provider shown in the menu bar, grouped by provider.
- **Claude Code integration follows the Claude profile**: the statusline and the claude.ai client use the active Claude profile even when another provider is primary.
- **Status row follows the provider**: it opens the provider's own status page and is hidden for providers without one.

## [3.4.0] - 2026-11-13

### Added

- **Persian localization** (PR #353): Persian (فارسی) is now available as the 15th interface language, with common technical terms (Token, API, CLI, Claude, Opus, Sonnet) kept in English — thanks @aliafshany
- **Fable weekly usage in the menu bar and the statusline** (#318, #323): an optional menu bar metric and an optional Claude Code statusline segment, both off by default.
- **Exclude weekends from weekly pace** (#326, PR #327): the weekly time marker and pace can pause over the weekend — thanks @BlaisedEstais
- **Monthly spend for Enterprise members** (#287, PR #288): the popover shows the member's own month-to-date spend, with an optional monthly target — thanks @judy
- **Keep Awake** (PR #282): keeps the Mac awake while Claude Code is working, or on a manual timer. Automatic mode asks before adding its Claude Code hooks and reports when it cannot detect activity — thanks @wmwallace
- **Desktop widgets** (PR #304): six WidgetKit widgets — Session Usage, Usage Overview (medium, large, extra large), Active Profile, Usage Rings, Usage Dial and Next Reset. Each meter is a track or ring cut into the window's hours or days, with a marker for how far through the window it is now. The single-profile widgets have a profile picker (Edit Widget); left empty, they follow the active profile — thanks @keito4 for the original extension
- **macOS 13 (Ventura) support** (PR #339): the app now runs on macOS 13; desktop widgets still need macOS 14 — thanks @olegbukatchuk
- **Clearer popover percentages** (#269, PR #359): each percentage is followed by "used" or "remaining" — thanks @Diocto
- **Prompt-cache hit rate in the statusline** (PR #332): optional segment showing the cache hit rate and the cause of a recent miss — thanks @lathe-agent-oa

### Changed

- **The sponsor placement in Settings is loaded from claudetracker.com**: the app asks `https://claudetracker.com/api/sponsor` at most every 6 hours, with no cookies or identifiers, and opens the linked page inside the settings window in a browser view that shares no data with the app's sign-in views. With no answer it shows the built-in placeholder.
- **Minimum macOS is now 13.0 (Ventura)**; desktop widgets need macOS 14.

### Bug Fixes

- **Profile switch no longer logs Claude Code out when a saved login is dead** (#331, PR #345): a snapshot whose refresh is rejected is not written over the live login — thanks @OfficialCodeVoyage
- **Usage history file no longer grows without bound** (#337, PR #338): spurious reset detections are gone, old files are pruned, and the file is not rewritten on every refresh — thanks @iosue-iulianus
- **E3006 right after a successful sign-in** (#319, PR #320): Cloudflare's partitioned `cf_clearance` cookie now travels with claude.ai requests — thanks @Gythiro
- **403 "Invalid authorization for organization" after signing in again** (#266): an organization left over from a previous sign-in is no longer kept, and a claude.ai organization is preferred over an API-only one.
- **Plans without a 5-hour limit** (#356, PR #357, PR #342): the session metric is hidden on Claude Ultra and Codex Pro, and weekly becomes the primary metric — thanks @healingpro and @joshuagruenstein
- **Auto-start respects the weekly limit and cleans up after itself** (#334, PR #349): no start when the week is exhausted and extra usage is off, temporary conversations are deleted after a failed start, and failed starts back off instead of repeating every 5 minutes — thanks @thedandano
- **macOS 26 crash in the popover and settings backgrounds** (#333, PR #279): macOS 26 and later use an opaque background and opt out of Liquid Glass; earlier systems keep the blur — thanks @RaulVargasP
- **Multi-profile display: a Codex profile keeps refreshing while a Claude profile is active** (#335).
- **Pinned profiles keep their login to themselves** (#355): Re-sync no longer captures the default Claude Code login into a profile pinned to another keychain entry, and switching to such a profile no longer copies its login over the default one. Plain `claude` therefore stays signed in as it was when you switch to a launcher-linked profile.
- **Statusline no longer blanks when the app's cache is over 5 minutes old** (#322): it falls back to the rate limits Claude Code reports to the statusline, and after that shows the last reading with its age, e.g. `(stale 13m)`.
- **Extra Usage is labelled as the organization's figure** (#325) when the account also reports the member's own spend.
- **Statusline scripts are left alone when unchanged or unused** (#321, #191): the installed script is rewritten only when it changed, a hand-edited copy is backed up first, and nothing is refreshed unless Claude Code's settings actually run this statusline.
- **Per-model weekly quotas for CLI-only profiles** (PR #276) — thanks @RaulVargasP
- **Plans that report no usage limits** (#312): the popover says so, where it used to show 0% and a 5-hour countdown.
- **Tighter spacing between compact dots in multi-profile mode** (#316).
- **Menu bar recolors immediately when the menu bar tint changes** (PR #315), **single running instance** (PR #344), and **Dynamic Island fixes**: the SessionStart hook is installed as a command hook, sessions are named after their project or custom title, and background agent work reads as working (PR #343, PR #284) — thanks @wmwallace

## [3.3.0] - 2026-08-29

### Major Features

- **Per-profile terminal launchers** (partially addresses #235): Settings → General can now install a `claude-<profile>` command that runs Claude Code with that profile's own `CLAUDE_CONFIG_DIR` — so `claude` keeps following the active profile while `claude-work` always opens your work account. After a one-time `/login` in the launcher session, the app detects the new keychain entry and pins the profile to it, so usage tracking follows that account without ever rotating its tokens.
- **Multi-provider architecture with OpenAI Codex support** (#229): profiles can now track OpenAI Codex usage alongside Anthropic. Codex profiles read `~/.codex/auth.json` (OAuth or API-key shapes), refresh tokens automatically with an atomic `0600` write-back, and map the 5-hour/weekly rate windows onto the familiar session/weekly rows. Built on a provider registry (`docs/ADDING_A_PROVIDER.md`) so future providers are additive. *Codex support is covered by mocked tests only and has not yet been verified against a live Codex account.*

### Added

- **Vietnamese localization** (PR #295): Vietnamese (Tiếng Việt) is now available as the 14th interface language, with common technical terms (Token, API, CLI, Claude, Opus, Sonnet) kept in English — thanks @haitranwang

### Security

- **Keychain migration no longer silently no-ops on Developer ID builds** (#292, PR #302): the shipped builds lack the entitlement the data-protection keychain requires, so per-profile secrets were stranded in the cleartext plist despite the 3.2.0 migration. Unentitled-but-stably-signed builds now fall back to the file-based login keychain — thanks @lathe-agent-oa. A follow-up gates the fallback on a stable signing identity (Team ID), so ad-hoc dev/test builds never trigger the login-keychain password prompt.

### Bug Fixes

- **Popover now appears over full-screen apps** (#298, PR #310): the popover's backing window joins all Spaces (`.canJoinAllSpaces` + `.fullScreenAuxiliary`) instead of relying on app activation — thanks @carloronconi
- **False "credentials expired" (E3000) from Cloudflare challenges** (#277, PR #303): Cloudflare clearance cookies now ride along on every claude.ai request, challenge pages are reported as a temporary service issue instead of an auth failure, and installed statusline scripts are regenerated on launch — thanks @lathe-agent-oa
- **Dynamic Island presents on the built-in notched display** (#294, PR #301): the HUD now targets the MacBook's notch even when an external monitor is the primary display — thanks @lathe-agent-oa
- **macOS 26 multi-profile crashes fixed** (PR #280, PR #289): status items are created and updated at a coarse fixed length, avoiding the recursive variable-width layout solve that overflowed the stack with 2+ profile icons — thanks @RaulVargasP
- **Transient E1000 on profile switch eliminated** (PR #290): an explicit switch now refreshes the incoming profile's token before applying it, background monitoring never rotates tokens owned by external tools (e.g. `cux`), and profiles without a live credential show their last-known usage instead of an error dialog — thanks @RaulVargasP
- **Auto-start no longer re-opens a session window that is already running** (PR #293): starting is gated on the live `resets_at` from the API, so an open-but-unused window at 0% isn't "started" again — thanks @simonstrumse
- **Auto-start and auto-switch notifications respect the per-profile notifications toggle** (PR #283) — thanks @hbourget
- **Dynamic Island hook server no longer rejects ordinary payloads with 413** (PR #305): the request-body cap now fits real hook events and the listener is bounded — thanks @lathe-agent-oa

### Removed

- **Peak hours indicator**: Anthropic removed the peak-hour limit reduction on Claude Code for Pro and Max accounts on 2026-05-06 (["Higher usage limits for Claude and a compute deal with SpaceX"](https://www.anthropic.com/news/higher-limits-spacex)), so the flame icon, the session-card highlight, and the "Session limits are consumed faster during peak hours" popover were all reporting a policy that no longer exists. The indicator, its setting, and the `popover.peak_hours*` strings in all localizations have been removed.

## [3.2.0] - 2026-07-12

### Major Features

- **Dynamic Island (Beta)**: A minimal notch HUD showing what Claude Code is doing in real time — session status, current tool ("Editing Settings.swift", "swift build…"), and a gentle pulse when Claude is waiting for your input in the terminal. Click to expand into a live session list with durations; auto-hides when idle; floating pill on displays without a notch. Passive by design: the app observes Claude Code through 8 read-only, token-secured local hooks and can never approve or answer anything on your behalf. Enable it in Settings → Dynamic Island.
- **Claude Fable Weekly Usage Tracking** (from PR #271): New Fable usage row in the popover, plus Design/Fable columns in history and CSV export — thanks @yelloduxx
- **New `limits[]` Usage Format** (from PR #271): claude.ai moved per-model usage into a `limits[]` array (legacy `seven_day_*` fields are null now); Opus/Sonnet/Design/Fable rows parse from it again — thanks @yelloduxx
- **Claude Design Weekly Usage Tracking** (PR #221): Design usage row in the popover (hidden when 0) — thanks @47vigen

### Security (GHSA-mfxh-xpwm-23c7 / #267)

- **Profile credentials moved to the Keychain**: Claude.ai session keys, API keys, and CLI OAuth tokens no longer live in cleartext in UserDefaults. Uses the data-protection keychain (no password prompts, ever); existing credentials migrate automatically and are only removed from the old location after a verified Keychain write — zero re-login required.
- **Statusline scripts no longer world-readable**: generated scripts embedding the session key are now `0700`.

### Reliability

- **Profile wipe on upgrade prevented** (via PR #271): pre-3.2.0 profile data with an older usage-cache shape failed decoding and wiped all profiles; decoding is now backward- and forward-tolerant — thanks @yelloduxx
- **Profile switching no longer forces re-login** (#263, PR #242, PR #264): three compounding bugs fixed — the app refreshed the active account's OAuth tokens behind Claude Code's back (consuming its refresh token), mistook same-account token rotation for a different account (never capturing rotations), and let a stale `.credentials.json` shadow the fresher keychain. Switching now refreshes the incoming profile's token, mirrors the active account read-only, and compares accounts by `accountUuid` — thanks @Taeknology (keychain pin + refresh) and @AlvaroTena (identity-guard diagnosis with a controlled A/B experiment)
- **Usage history moved out of UserDefaults** (#260): multi-MB history blobs pushed the preferences domain past macOS's 4 MB hard limit, silently dropping ALL settings writes (including credentials). History now lives in per-profile files with one-time migration.
- **Tracker no longer goes dormant after sleep** (#268): an expired token while Claude Code is idle is refreshed once and handed back via the system keychain.
- **macOS 26 sign-in fixes** (from PR #271): cookie-store polling (the observer never fires on macOS 26), post-login auto-reload, transient-401 retry, and Cloudflare-challenge detection — thanks @yelloduxx

### Bug Fixes

- **Popover layout-recursion crash on macOS 26/27** (PR #265): native popover animation fed an unbounded layout loop; replaced with a SwiftUI entrance animation + click-race debounce — thanks @wmwallace
- **macOS 26 crash in menu bar icon refresh** (PR #231): `NSImage.tiffRepresentation` replaced with a `CGImage`-based equality hash — thanks @hbourget
- **Menu bar item disappears after Cmd-drag-out** (PR #251, fixes #222): `isVisible` forced true at creation so a persisted `false` can't suppress the item — thanks @mlarocque
- **Popover hidden behind full-screen apps** (PR #257, fixes #256): activate before showing + `.fullScreenAuxiliary` on the detached panel — thanks @ernestjsf
- **Menu bar color thresholds relaxed to 70% / 90%** (PR #232): fewer false-alarm warnings now that plan limits are higher — thanks @hbourget
- **Close settings window with Cmd+W** (#223, #252)
- **429 usage probes** (from PR #271): rate-limited responses still carry the unified rate-limit headers — parse them instead of failing exactly when usage is maxed — thanks @yelloduxx
- **Menu bar icon reverting to default for CLI-authenticated users** (PR #220) — thanks @nfarina

### Performance & Localization

- Cached system-credentials availability check (was a blocking keychain XPC round-trip on every menu bar repaint) — thanks @yelloduxx
- Localization parity across all 13 languages (backfilled drifted keys, removed stale keys); Dynamic Island fully localized

### Contributors

- **@yelloduxx** (Duxxie) — limits[] format, Fable tracking, macOS 26 sign-in fixes, profile-wipe guard, perf fixes
- **@Taeknology** — per-profile keychain source pin + OAuth auto-refresh
- **@AlvaroTena** (Alvaro Tena) — profile-switching identity-guard diagnosis and fix
- **@wmwallace** (William Wallace) — popover layout-recursion crash fix
- **@hbourget** (Hugo) — macOS 26 crash fix, color thresholds
- **@mlarocque** (Michael Larocque) — menu bar visibility fix
- **@ernestjsf** (Ernest Jusuf) — popover over full-screen apps
- **@nfarina** (Nick Farina) — menu bar icon fix for CLI-authenticated users
- **@47vigen** (Vigen Pouya) — Claude Design weekly usage tracking

## [3.1.1] - 2026-04-21

### New Features

- **Traditional Chinese (zh-Hant) Localization** (PR #218): Full translation for all UI strings — language count increased from 12 to 13
- **Stable Menu Bar Item Positions** (PR #214): NSStatusItems now have stable `autosaveName` so menu bar managers (e.g. Ice) can remember item positions across app restarts

### Bug Fixes

- **Sign-In Shows Fresh Login Page**: Clear all claude.ai/anthropic cookies before sign-in; use real NSPanel popup for Google SSO (fixes "One moment please..." stuck screen); added `WKHTTPCookieStoreObserver` for immediate session key detection after login
- **Cross-Profile Credential Contamination** (PR #215): Prevent credentials from leaking between profiles during `resyncBeforeSwitching`; restrict system keychain fallback to active profile only
- **Menu Bar Items Disappearing on Config Changes** (PR #214): Config toggles (icon style, week display, labels) no longer destroy/recreate all status items; new `.multiProfileConfigChanged` notification separates visual tweaks from actual mode switches
- **Peak Hours Observer Leak** (PR #214): Remove `peakHoursObserver` in `cleanup()` to prevent observer leaks and duplicate notifications
- **Missing Translations for Multiprofile Icon Styles** (#216): Added translations for `style_circles`, `style_bars`, `style_dots`, `style_percent` in ko, es, fr, de, it, ja, pt

### UI Improvements

- **Manual Session Key Always Visible**: Replaced collapsed DisclosureGroup with always-visible section and OR divider in both Personal and API Console credential views
- **Removed Incorrect CLI Tracking Note**: Removed the yellow "Usage tracking uses Claude.ai credentials" note from CLI Account view

### Contributors

- **@fcamblor** (Frederic Camblor) — Menu bar item persistence fix (#214), cross-profile credential contamination fix (#215)
- **@ryanjan666** (Ryan) — Traditional Chinese localization (#218)
- **@ddotz** — Reported missing Korean i18n keys (#216)

---

## [3.1.0] - 2026-04-14

### Right-Click Context Menu

- **Native macOS Context Menu**: Right-click any status bar icon to access Refresh, Settings (Cmd+,), and Quit (Cmd+Q) — left-click continues to open the popover as before
- Fully localized across all 12 supported languages

### Per-Element Color Customization for Statusline

- **Individual Segment Colors**: Assign independent colors to each statusline element (session, daily, weekly, extra usage segments) for fine-grained visual differentiation in the menu bar

### Weekly & Extra Usage Segments in Statusline

- **Expanded Statusline**: Dedicated weekly and extra usage segments now rendered alongside session usage in the statusline
- **Independent Weekly Display**: Show/hide weekly segment and separate weekly toggle options

### Active Profile Indicator

- **Green Underline Marker**: The currently active profile's icon in multi-profile menu bar mode now displays a green underline, making the live profile immediately identifiable

### Nix Installation Option

- **Nix Package**: Added `nix` as a supported installation method (nix-shell and home-manager)

### New Localizations

- **Brazilian Portuguese (pt-BR)**: Full translation including all weekly/extra usage keys
- **Turkish (Turkce)**: Full translation for all UI strings
- **Ukrainian (Ukrainska)**: Full translation, including missing keys and corrected region code (`ua` -> `uk`)
- Language count increased from 9 to 12

### Peak Hours Indicator

- **Peak Hours Detection**: A flame icon appears in the menu bar during Anthropic's peak hours (weekdays 5–11 AM PT), with a popover showing end time and countdown in your local timezone
- Configurable via Settings — enable or disable the indicator per preference

### Analytics

- **24-Hour Heartbeat Ping**: Anonymous heartbeat sent once every 24 hours to track active app usage — payload contains only app version, no PII or credentials

### Bug Fixes

- **Popover EXC_BAD_ACCESS on Profile Switch**: Fixed crash caused by async `performClose` race condition that reassigned the content view controller mid-teardown when clicking a different profile's menu bar icon while the popover is already shown
- **Popover Constraint Cycle on Detach**: Fixed crash when dragging the popover to a floating window — caused by width mismatch between `NSHostingController` preferred size (320pt) and the SwiftUI view's fixed frame (280pt)
- **"Unable" Usage with System Keychain Credentials** (#210): `Profile.hasUsageCredentials` now mirrors the full fallback chain (profile creds + system Keychain) via `hasAnyAvailableCredentials()`; `MenuBarManager` always instantiated before setup wizard
- **App Hangs on Launch** (#179): All `/usr/bin/security` invocations bounded with hard timeouts (3s/5s); stuck subprocesses terminated via SIGTERM/SIGKILL; resolved keychain service name cached to UserDefaults
- **oauthAccount Not Updated on Profile Switch** (#175): `syncToProfile()` and `resyncBeforeSwitching()` now capture and restore `oauthAccount` from `~/.claude.json`; config lookup probes `CLAUDE_CONFIG_DIR`, `~/.claude.json`, and `~/.claude/.claude.json`
- **E3000 Unauthorized Error** (PR #204): Added browser-like HTTP headers (User-Agent, Referer, Origin) to claude.ai session requests
- **Popover Positioning Offset** (PR #200): Corrected vertical offset so the popover appears flush below the menu bar icon
- **showRemainingPercentage in Multi-Profile Mode** (PR #205): Setting now consistently applied across all multi-profile slots and the multi-profile popover view
- **Pace Marker Hidden in Monochrome Mode** (PR #178): `isTemplate` set to `false` when pace markers are visible
- **Statusline Cache in Multi-Profile Refresh**: Usage cache file now written during multi-profile refreshes so the statusline script has up-to-date data
- **Extra Top Padding in Popover**: Removed unnecessary top padding causing a whitespace gap
- **12 Missing zh-ch Localization Keys**: Added 12 missing Simplified Chinese keys that were falling back to English
- **Ukrainian Region Code**: Corrected from `ua` to `uk` in Xcode project file

### Contributors

- **@andrealufino** (Andrea Mario Lufino) — Per-element statusline color customization (#208)
- **@vcekron** (Vi Kronberg) — Weekly/extra usage segments (#177), pace marker monochrome fix (#178)
- **@myrison** (Jason Cumberland) — Active profile indicator, multi-profile remaining % fix (#205)
- **@yelloduxx** (Duxxie) — E3000 browser headers fix (#204)
- **@usizu** (Aks) — Popover positioning fix (#200)
- **@Myzel394** — Nix installation option (#211)
- **@Hudson3384** (Hudson Arruda) — Brazilian Portuguese localization (#189)
- **@unkownpr** (Semih Silistre) — Turkish localization (#170)
- **@ZelikSV** (Serhii Zelik) — Ukrainian localization and region code fixes
- **@Antony7e4** (Anthony Li) — Reported #210
- **@Estrarc** (citizen of glass) — Reported #179
- **@AlvaroTena** (Alvaro Tena) — Reported #175

---

## [3.0.3] - 2026-03-10

### 6-Tier Pace System

- **Pace Status Engine**: New `PaceStatus` enum with 6 urgency tiers — Comfortable, On Track, Warming, Pressing, Critical, Runaway — projecting end-of-period usage from current consumption rate
- **Pace Marker on Menu Bar**: Bold `┃` marker drawn at elapsed-time position on progress bars, colored by 6-tier pace (green → teal → yellow → orange → red → purple)
- **Pace Marker on Statusline**: ANSI-colored `┃` inserted into the ASCII progress bar at the correct elapsed position in the terminal
- **Pace Marker on Popover**: Time marker upgraded from 1.5px line to 2.5px rounded rectangle, colored by pace status
- **Independent Toggles**: "Show Pace Marker" and "Pace tier colors" are independently controllable in both menu bar and statusline settings

### 3 Color Modes (Menu Bar + Statusline)

- **Multi-Color**: Threshold-based colors for usage indicators (default behavior)
- **Greyscale**: No colors — adapts to menu bar appearance / terminal theme
- **Single Color**: User picks a custom hex color applied to all elements
- **Color Mode UI**: New "Statusline Colors" settings card with 3 selectable mode buttons and ColorPicker for Single Color
- **Backwards Compatible**: Old `monochromeMode: true/false` automatically migrated to new `colorMode` system

### Label & Formatting Toggles

- **Show/Hide "Ctx:" Label**: Toggle the `Ctx:` prefix on context display
- **Show/Hide "Usage:" Label**: Toggle the `Usage:` prefix on usage display
- **Show/Hide "Reset:" Label**: Toggle the `Reset:` prefix on reset time
- **24-Hour Time Format**: Override system time format for reset time display (both statusline and preview)

### Terminal-Matching Preview

- **ANSI Color Preview**: ClaudeCodeView preview now renders with ANSI-equivalent terminal colors — blue for directory, green for branch, yellow for model, magenta for profile, cyan for context, 10-level gradient for usage
- **Live Pace Colors**: Pace marker in preview colored by real pace tier when step colors are enabled
- **Real Data**: Preview uses actual usage data when available instead of static demo values

### New Utilities

- **Color+Extensions.swift**: `Color(hex:)` init, `toHex()` method, `hexString` property, and `NSColor(hex:)` for hex color conversion
- **Date.roundedToNearestMinute()**: Strips seconds from reset time to prevent display flickering

### Bug Fixes

- **CPU Spin-Loop Fix**: Fixed 104% CPU caused by per-button `effectiveAppearance` KVO creating infinite redraw loops — replaced with single `NSApp` observer + image data cache deduplication
- **Reset Time Rounding**: Reset time now rounds to nearest minute to prevent "pinballing" between e.g. 6:59 and 7:00
- **Pace Marker Restoration**: Pace marker preserved correctly after session resets

### Refactoring

- **MenuBarManager**: Removed empty `observeAppearanceChanges()` no-op and unused `appearanceObserver`; simplified `statusBarAppearanceDidChange()` by removing debounce timer (safe due to image cache)
- **StatusBarUIManager**: `image.isTemplate` set before assigning to `button.image` to avoid extra KVO; template mode disabled when pace marker is active
- **WindowCoordinator**: Removed `sizingOptions` workaround; uses `Constants.WindowSizes.popoverSize`
- **PopoverContentView**: Removed `.fixedSize(horizontal: false, vertical: true)` that caused layout issues
- **MenuBarIconConfiguration**: Replaced `monochromeMode: Bool` with `colorMode: MenuBarColorMode` + `singleColorHex`; custom `encode(to:)` no longer writes legacy key

### Localization

- Updated all 9 localization files with new keys for pace marker, color mode, and label toggles
- New keys: `claudecode.component_pace_marker`, `claudecode.pace_marker_info`, `appearance.show_pace_marker_title`, `appearance.show_pace_marker_description`, `appearance.pace_marker_section_title`

### Contributors

- **reowens** (Robert Owens) — 6-tier pace system, color mode system (Multi-Color/Greyscale/Single Color), pace markers for menu bar and statusline, terminal-matching preview with ANSI colors, label toggles, 24-hour time format, CPU spin-loop fix in menu bar rendering, pace marker restoration after session reset

---

## [3.0.2] - 2026-03-10

### API Cost Tracking & Usage Monitoring

- **API Cost Dashboard**: Monthly API cost tracking with daily bar chart, per-API-key breakdown, and per-model cost details — fetched from Console `/usage_cost` endpoint
- **Rate Limit Header Usage**: CLI OAuth usage now fetched via Messages API rate limit headers (`anthropic-ratelimit-unified-*`) instead of the disabled `/api/oauth/usage` endpoint — uses a minimal Haiku request for near-zero cost
- **Expired Session Window Handling**: New `effectiveSessionPercentage` returns 0% when the 5-hour session window has expired, preventing stale high percentages from persisting in the UI, menu bar icon, notifications, and auto-switch logic

### Browser-Based Authentication

- **WKWebView Sign-In**: Embedded browser authentication for both Claude.ai and Anthropic Console — auto-extracts `sessionKey` cookie after login, including Google SSO support
- **Session Key Expiry Tracking**: Cookie expiry date stored per profile with visual status indicators (expired/expiring soon/time remaining) in API Console settings
- **Manual Key Fallback**: Manual session key entry preserved under an "Advanced: Manual Session Key" disclosure group in all credential views and the setup wizard

### Popover UI Overhaul

- **Auto-Sizing Popover**: Popover height now dynamically matches content via `intrinsicContentSize` instead of a fixed 600px frame — grows/shrinks based on available data
- **Header Redesign**: Removed logo image; added settings gear icon button alongside refresh in the header with hover animations
- **Footer Removed**: Quit button removed from popover footer — quit is now in the settings bottom bar
- **API Cost Card**: New expandable card showing total monthly cost, daily cost bar chart, and per-key model breakdown with tap-to-expand source rows

### Time Display & Formatting

- **3-Way Time Display**: Replaced binary "show remaining time" toggle with a segmented picker — choose Reset Time, Remaining Time, or Both (e.g., "Resets in 3h 45m (Today 3:59pm)")
- **Time Format Preference**: New setting for 12-hour, 24-hour, or system-default time format — applied across all popover reset times, chart labels, and usage history timestamps
- **Improved Duration Strings**: Multi-day durations now show "Xd Yh" format instead of just "X days"

### Settings & Navigation

- **App Settings Section**: New settings page for app-wide preferences (launch at login) with `gearshape.2.fill` icon
- **Bottom Bar Labels**: Settings bottom bar items now show both icon and text label; added Quit button with red hover
- **Updates Removed from Bottom Bar**: Updates section moved out of the bottom bar for cleaner layout

### Visual & Color Improvements

- **Adaptive Green**: All hardcoded `Color.green` replaced with `Color.adaptiveGreen` — dark forest green in light mode, bright green in dark mode for better contrast on translucent surfaces
- **Chart Axis Fix**: Billing cycle chart x-axis now uses proper `Date` values instead of string labels, fixing irregular spacing

### Notifications

- **Session Key Expiry Alert**: Scheduled notification 24 hours before API session key expires with automatic immediate send if already within the window
- **Notification Dedup Fix**: Threshold-based notification identifiers now use the configured threshold level (not current percentage) to prevent duplicate alerts when usage fluctuates

### Localization

- **9 Languages Updated**: All localization files updated with ~17 new keys per language for time display settings, browser authentication, app settings section, and combined reset time format
- **New Keys**: `menubar.resets_both`, `popover.time_display*`, `popover.time_format*`, `personal.signin_*`, `section.app_settings_*`

### Technical

- **Console API Deduplication**: All Console GET requests now go through a shared `consoleRequest()` helper with automatic network logging
- **API Usage Always Fetched**: Removed `loadAPITrackingEnabled()` gate — API usage is fetched whenever credentials are available
- **Profile Data Isolation**: Non-active profile popover no longer leaks the active profile's API console data

---

## [3.0.1] - 2026-03-08

### Added

- **Popover Settings Tab**: New app-wide settings tab under "Popover" to customize popover display
- **Show Remaining Time**: Option to display countdown to reset (e.g., "Resets in 3h 45m") instead of absolute reset time (e.g., "Resets Today 3:59am") — applies to both single and multi-profile popovers

### Fixed

- **Multi-Display CPU Usage**: Fixed high CPU usage when connected to multiple displays — appearance change observers now debounced to prevent redundant redraws

---

## [3.0.0] - 2026-03-08

### Major Release — Headless Mode, Usage History, Global Shortcuts & UI Overhaul

A massive update with 14+ new features, 7+ bug fixes, and 12 ported improvements from the novastate fork. This release introduces headless Mac support, interactive usage history charts, global keyboard shortcuts, auto-switch profiles, a borderless vibrancy settings window, and much more.

### Added

- **Headless Mode**: Remote Desktop support for headless Mac environments (Mac mini/Mac Studio with no monitor at boot)
- **Usage History Tracking**: Interactive timeline charts (session, weekly, billing) with 5h/24h/7d/30d scales, export to JSON/CSV
- **Global Keyboard Shortcuts**: Configurable hotkeys (Toggle Popover, Refresh, Open Settings, Next Profile) via Carbon API — no Accessibility permission required
- **Auto-Switch Profiles**: Automatically switch to next available profile when session limit reached
- **In-App Feedback Prompt**: Feedback form shown after 7 days, anonymous analytics-only
- **Mobile App "Coming Soon"**: Interest-collection painted door for future mobile companion
- **Support Page**: Buy Me a Coffee integration with GitHub Sponsors
- **Network Logging & Debug View**: Timed network capture sessions with request/response detail viewer
- **Claude Code Statusline — Model Name**: Display current model (Opus, Sonnet) in CLI statusline
- **Claude Code Statusline — Context Window**: Show context usage as percentage or token count
- **Claude Code Statusline — Profile Name**: Show active profile name in CLI statusline
- **Time-Elapsed Marker**: Visual tick marks on progress indicators showing time elapsed in period
- **Pace-Aware Coloring**: Color indicators based on projected end-of-period usage
- **Multi-Profile Percentage Style**: New "30 · 4" percentage text icon style for multi-profile mode
- **Simplified Chinese (zh-cn)**: Full localization (9th language) — contributed by qianmoQ
- **Simplified Setup Wizard**: CLI auto-detection on first launch (ported from novastate fork)
- **Keychain Service Name Discovery**: Compatibility with Claude Code v2.1.52+ hashed keychain names (ported)
- **Wake-from-Sleep Refresh**: Auto-refresh with 10s debounce after waking from sleep (ported)
- **Stale Data & Error Banners**: Credential expired, refresh failed, and staleness warnings in popover (ported)
- **Overage Credit Grant Balance**: Display overage balance in popover (ported)
- **Custom Notification Thresholds**: User-defined percentage thresholds with sound picker (ported)
- **CLAUDE_CONFIG_DIR Support**: Respect custom Claude config directory environment variable (ported)
- **Statusline Usage Cache**: Instant CLI rendering via usage cache file (ported)
- **200+ new localization strings** across all 9 languages

### Changed

- **Borderless Settings Window**: Full vibrancy design with custom traffic lights, HUD material, rounded corners
- **Settings Sidebar Redesign**: Bottom bar with About/Debug/Support/Updates, fixed 190pt width
- **Popover Vibrancy Background**: Always-active NSVisualEffectView with tint overlay
- **Standardized Design Tokens**: Translucent card/input/border colors for vibrancy compatibility
- **ClaudeCodeView Redesigned**: Single settings card with hierarchical sub-options
- **Credential Fallback Chain**: 3-tier priority (Claude.ai → CLI OAuth → Keychain)
- **Credential File Fallback**: Read from .credentials.json → Keychain → regex extraction
- **Multi-Profile API Fetching**: Each profile's API console usage now fetched independently
- **Appearance Observation**: Per-button effectiveAppearance observation for wallpaper changes
- **Circle/Ring Direction**: Progress rings now draw clockwise from 12 o'clock
- **Detached Popover**: Uses NSPanel with HUD style instead of NSWindow
- **Header Logo**: Template rendering for automatic light/dark adaptation
- **Settings Window Size**: Increased to 720×750
- **Profile Deletion**: Cleans up usage history and tracking data
- **Per-Profile Notification Tracking**: Independent threshold state per profile (ported)

### Fixed

- **Notification Persistence**: Sent notifications now persist across app restarts via UserDefaults
- **Notification Deduplication**: Threshold-level identifiers prevent duplicate alerts at each percentage
- **Overage Limit Fetching**: Now fetched in parallel with usage data when enabled
- **RTL Shortcuts Icon**: Corrected icon for right-to-left locale accounts
- **Dark Mode Detection**: Uses bestMatch for reliable appearance detection + cache invalidation
- **CLI Context Window**: Accurate context display in statusline bash script
- **Titlebar Separator**: Hidden via view hierarchy traversal for clean borderless look
- **Token Expiry**: Milliseconds vs seconds fix for CLI OAuth tokens (ported)
- **SIGSEGV Crash**: Removed synchronous Process spawn from SwiftUI body evaluation (ported)
- **Menu Bar Re-Enable**: Deferred icon update to next run loop after re-enabling (ported)

### Contributors

- **SteveBlackUK** — Model name display option for statusline
- **eliasyin** — Usage history tracking with interactive timeline charts
- **qianmoQ** — Simplified Chinese (zh-cn) localization
- **novastate** — Fork contributions: simplified CLI onboarding, keychain discovery, credential security, resilience features
- **heathdutton** — Auto-rotate profiles on session limit, CLI OAuth multi-profile fix, profile name in statusline, menu bar re-enable fix
- **tsvikas** — Time-elapsed marker on progress bars
- **kynoptic** — Clockwise progress arc fix
- **khromov** — Extra usage balance

---

## [2.3.0] - 2026-01-23

### Major Release - Multi-Profile Menu Bar Display & Enhanced UI

This release introduces a revolutionary multi-profile menu bar display system, allowing you to monitor multiple Claude accounts simultaneously. Combined with intelligent color adaptation, unified usage calculations, and the ability to show remaining vs. used percentages, v2.3.0 transforms how you track usage across all your profiles.

### Added

#### Multi-Profile Menu Bar Display
- **Simultaneous Multi-Profile Monitoring** - Display multiple profiles at once in the menu bar
  - New "Multi" display mode shows all profiles side-by-side
  - Each profile displays with its own configured icon style and settings
  - Dynamically updates when switching between Single/Multi display modes
  - Profiles automatically refresh independently based on their refresh intervals
  - Click any profile icon to open popover for that specific profile

- **Profile Display Mode Toggle** - Switch between display modes easily
  - **Single Mode**: Shows only the active profile (previous behavior)
  - **Multi Mode**: Shows all profiles simultaneously in menu bar
  - Toggle available in Manage Profiles settings
  - Mode persists across app restarts
  - Smooth transitions when switching modes

- **Intelligent Profile Icon Management**
  - Each profile maintains its own status bar button and icon
  - Independent icon styling per profile (Battery, Progress Bar, Percentage, etc.)
  - Per-profile monochrome mode settings respected
  - Automatic cleanup when profiles are deleted
  - Proper ordering maintained when creating/deleting profiles

#### Remaining vs. Used Percentage Display
- **Configurable Percentage Display** (contributed by [@eliasyin](https://github.com/eliasyin))
  - New toggle: "Show remaining percentage instead of used percentage"
  - Available in Appearance settings per profile
  - Flips the display logic: 75% used → 25% remaining
  - Also inverts color coding: green for high remaining, red for low remaining
  - Applies to all menu bar icon styles
  - Helps users focus on "budget left" rather than "budget spent"

#### Unified Usage Status Calculation
- **UsageStatusCalculator** - New centralized utility for consistent usage calculations
  - Single source of truth for determining usage levels across the app
  - Handles both "used" and "remaining" percentage modes
  - Color coding logic (green/orange/red) automatically adapts to display mode
  - Comprehensive test coverage (UsageStatusCalculatorTests with 10+ test cases)
  - Used by MenuBarIconRenderer, PopoverContentView, and all icon renderers

#### Enhanced Menu Bar Icon Rendering
- **Improved Multi-Metric Icon Support**
  - Support for displaying different metrics per profile (session/weekly/API)
  - Each profile can show different icon styles for the same metric
  - Proper spacing and ordering when multiple profiles displayed
  - Icons automatically update when profile settings change

- **Adaptive Color Handling**
  - Intelligent color inversion for remaining percentage mode
  - Colors adapt to both dark/light mode AND percentage display mode
  - Proper monochrome mode handling in all scenarios
  - Smooth color transitions when toggling display modes

### Changed

#### MenuBarIconRenderer Architecture
- **Global Configuration Support** - Extended icon renderer to accept global settings
  - New `globalConfig: MenuBarIconConfiguration` parameter
  - Passes `showRemainingPercentage` setting to all icon renderers
  - Consistent behavior across all 5 icon styles
  - API text style updated to respect monochrome mode

- **MetricData Structure** - Enhanced data model for icon rendering
  - Added `showRemaining` parameter to metric data extraction
  - Properly handles percentage inversion throughout rendering pipeline
  - Color calculations now context-aware (used vs. remaining)

#### MenuBarManager Enhancements
- **Multi-Profile Management** - Complete rewrite to support multi-profile display
  - New `statusBarButtons` dictionary tracks all profile buttons
  - New `currentPopoverButton` tracks which profile popover is open
  - `setupMenuBarIcons()` creates buttons for all profiles in Multi mode
  - `updateAllMenuBarIcons()` refreshes all visible profile icons
  - `cleanupRemovedProfiles()` removes icons for deleted profiles

- **Profile-Aware Refresh System**
  - `refreshUsageData()` now accepts optional `forProfile` parameter
  - Can refresh single profile or all profiles
  - Each profile uses its own refresh interval
  - Independent refresh timers per profile
  - Proper error handling per profile

- **Improved Popover Management**
  - `togglePopover(for:)` method accepts profile parameter
  - Only one popover open at a time (closes others when opening new one)
  - Popover properly positioned relative to the clicked profile icon
  - Profile context passed to PopoverContentView

#### Profile Store & Manager
- **Display Mode Persistence** - ProfileStore now saves display mode preference
  - `saveDisplayMode()` and `loadDisplayMode()` methods
  - Defaults to `.single` for backward compatibility
  - Mode syncs across all app instances

- **Profile Manager Observable Updates**
  - `@Published var displayMode: ProfileDisplayMode` for reactive UI
  - `toggleDisplayMode()` method for easy switching
  - UI automatically updates when display mode changes

#### Appearance Settings
- **New Appearance Options** - Enhanced AppearanceSettingsView
  - Added "Show Remaining Percentage" toggle
  - Clear description explaining the feature
  - Real-time preview updates when toggling
  - Setting saved per profile

#### Manage Profiles View
- **Display Mode Selector** - New UI for switching display modes
  - Visual picker showing Single vs. Multi mode
  - Descriptive explanations for each mode
  - Instant switching with live preview
  - Highlights current mode

### Fixed

#### Icon Rendering Bugs
- **Color Inversion Edge Cases** - Proper color handling in all scenarios
  - Fixed monochrome mode not applying to API icons
  - Fixed color transitions when switching percentage modes
  - Fixed icon flickering when toggling display modes

#### Multi-Profile Stability
- **Profile Switching Reliability** - Improved profile change handling
  - Fixed icons not updating when switching active profile
  - Fixed popover showing wrong profile data after switch
  - Fixed refresh timers not respecting per-profile intervals
  - Fixed memory leaks when creating/deleting profiles rapidly

#### Menu Bar Layout
- **Icon Spacing and Ordering** - Consistent icon arrangement
  - Fixed icons appearing in wrong order
  - Fixed spacing inconsistencies with multiple profiles
  - Fixed icon overlap on smaller screens
  - Proper cleanup prevents ghost icons

### Contributors
- [@eliasyin](https://github.com/eliasyin) - Remaining percentage display feature

---

## [2.2.3] - 2026-01-18

### Added
- **Setup wizard banners**: Claude Code info (shows when CLI credentials exist) and data migration (import from previous versions)
- Manual migration with auto-close on success
- Complete localization in 8 languages

---

## [2.2.2] - 2026-01-18

### Added

#### CLI OAuth Authentication Fallback
- **Robust authentication system** with automatic fallback
  - Prioritizes claude.ai session key as primary authentication method
  - Falls back to Claude Code CLI OAuth when session key unavailable
  - System Keychain integration for CLI OAuth tokens
  - Automatic token expiration checking in Profile model
  - Seamless authentication without user intervention

### Changed

#### Auto-Start Session Improvements
- **Simplified auto-start logic** for better reliability
  - Removed complex reset detection mechanism
  - Direct 0% session check for cleaner trigger logic
  - Updated model selection to ensure proper usage tracking
  - More predictable auto-start behavior

### Technical Improvements

- Enhanced ClaudeAPIService with multi-authentication support
- ClaudeCodeSyncService improvements for better token management
- Network client entitlements for proper API access
- Image asset refinements

---

## [2.2.1] - 2026-01-14

### Added
- **Sonnet Weekly Usage Tracking**: Display Claude Sonnet 3.5 specific weekly usage alongside total weekly usage
  - New `sonnetWeeklyTokensUsed` and `sonnetWeeklyPercentage` fields in ClaudeUsage model
  - Added to popover display with localization support in all 8 languages
  - Parsed from `seven_day_sonnet_3_5` API field

### Fixed
- **Auto-Start Session Reliability**: Fixed auto-start sessions not working after Mac sleep/wake
  - Added `NSWorkspace.didWakeNotification` observer to detect Mac wake events
  - Performs immediate check when Mac wakes from sleep to catch session resets that occurred during sleep
  - Added immediate initial check on service startup to populate state correctly
  - Implemented debouncing (10-second window) to prevent duplicate checks
  - Set timer tolerance to 30 seconds for energy efficiency
  - Sessions now reliably auto-start even after extended sleep periods

---

## [2.2.0] - 2026-01-12

### Major Release - Multi-Profile Management System 

This major release introduces comprehensive multi-profile support, allowing you to manage unlimited Claude accounts with automatic credential switching and per-profile settings. Combined with Claude Code CLI integration and Korean language support, v2.2.0 represents a significant evolution of the application.

### Added

#### Multi-Profile System
- **Unlimited Profiles**: Create and manage unlimited profiles for different Claude accounts
  - Each profile has isolated credentials, settings, and usage data
  - Fun auto-generated names ("Quantum Llama", "Sneaky Penguin", "Turbo Sloth", etc.)
  - Custom naming support - rename profiles to whatever you prefer
  - Profile deletion (minimum 1 profile enforced)
  - Last used timestamp tracking

- **Profile Switcher**: Quick profile switching in multiple locations
  - Popover header dropdown with profile badges
  - Settings sidebar picker with visual indicators
  - Dedicated "Manage Profiles" tab for full profile management
  - Profile badges show Claude.ai and CLI credential status

- **Per-Profile Settings**: Each profile maintains independent configuration
  - Credentials: Claude.ai session key, organization ID, API keys
  - Appearance: Icon style, monochrome mode (5 icon styles available)
  - Refresh interval: 5-300 seconds
  - Auto-start sessions: Enable/disable per profile
  - Notifications: Independent threshold alerts (75%, 90%, 95%)
  - Usage data: Tracked and stored separately per profile

#### Claude Code CLI Integration
- **ClaudeCodeSyncService**: New service for CLI credential management
  - One-click sync from currently logged-in Claude Code account
  - Reads credentials from system Keychain (`Claude Code-credentials`)
  - Stores credentials per-profile for isolated management
  - Security command integration for Keychain read/write operations

- **Automatic Credential Switching**: Seamless CLI account switching
  - When changing profiles, CLI credentials automatically update
  - System Keychain updated with selected profile's credentials
  - Claude Code automatically switches to the profile's account
  - Smart re-sync before switching captures any CLI login changes

- **CLI Account Settings Tab**: Dedicated UI for CLI management
  - Sync status display (synced/not synced)
  - Masked access token display
  - Subscription type and scopes information
  - One-click sync and remove operations
  - Last synced timestamp

- **Automatic Statusline Updates**: Terminal statusline stays in sync
  - Statusline scripts auto-update when switching profiles
  - Organization ID and session key injected automatically
  - No manual reconfiguration needed

#### Auto-Start Session Service (Per-Profile)
- **AutoStartSessionService**: Background monitoring for all profiles
  - 5-minute check cycle monitors all profiles with auto-start enabled
  - Detects session resets (usage drops to 0%)
  - Automatically initializes new sessions using Claude 3.5 Haiku
  - Per-profile auto-start toggle in General settings
  - Notification on successful auto-start
  - Works independently for each profile

#### Korean Language Support
- **8th Language Added**: Full Korean (한국어) localization
  - 497 localized strings added to ko.lproj/Localizable.strings
  - Complete UI translation for all new features
  - Profile management, CLI account, and settings strings
  - Language badge: 🇰🇷

#### Reorganized Settings Interface
- **New Settings Structure**: Modern sidebar with profile switcher
  - Profile switcher at top of sidebar
  - Credentials section: Claude.AI, API Console, CLI Account
  - Profile Settings: Appearance, General
  - App-Wide Settings: Manage Profiles, Language, Claude Code, Updates, About

- **New Settings Tabs**:
  - **Manage Profiles**: Full profile CRUD operations
  - **CLI Account**: Claude Code credential sync management
  - **Language Settings**: Dedicated language selection tab (previously in General)

- **DesignTokens**: Centralized design system
  - Typography, spacing, colors, icons standardized
  - Consistent UI across all settings views
  - Reusable components (SettingsComponents.swift)

#### New Models & Architecture
- **Profile Model** (Shared/Models/Profile.swift)
  - Complete profile representation with all settings
  - Credentials stored directly in profile (encrypted in UserDefaults)
  - Computed properties: hasClaudeAI, hasAPIConsole, hasUsageCredentials
  - Per-profile usage data storage

- **ProfileManager** (Shared/Services/ProfileManager.swift)
  - Centralized profile lifecycle management
  - Observable with `@Published` properties (Combine framework)
  - Async profile activation with CLI credential sync
  - Thread-safe switching with semaphore
  - Create, update, delete, toggle selection operations

- **ProfileStore** (Shared/Storage/ProfileStore.swift)
  - Profile-specific storage (separate from app-wide settings)
  - Saves/loads profiles, active profile ID, display mode
  - UserDefaults integration with App Groups support

- **SharedDataStore** (Shared/Storage/SharedDataStore.swift)
  - App-wide settings (language, statusline, GitHub prompt, etc.)
  - Separated from profile-specific DataStore

- **ProfileMigrationService** (Shared/Services/ProfileMigrationService.swift)
  - Automatic migration from v2.1.x to multi-profile system
  - Migrates credentials from old Keychain keys
  - Migrates settings (icon config, refresh interval, notifications, auto-start)
  - One-time migration on first launch of v2.2.0
  - Migration flag: `didMigrateToProfilesV3`

- **FunnyNameGenerator** (Shared/Utilities/FunnyNameGenerator.swift)
  - 30 fun profile names (Quantum Llama, Sneaky Penguin, Turbo Sloth, etc.)
  - Ensures uniqueness across profiles
  - Fallback to "Profile XXXX" when names exhausted

- **NotificationSettings Model** (Shared/Models/NotificationSettings.swift)
  - Per-profile notification configuration
  - Threshold toggles: 75%, 90%, 95%
  - Profile name for notification messages

- **ProfileDisplayMode Enum** (Shared/Models/ProfileDisplayMode.swift)
  - `.single`: Show only active profile (current implementation)
  - `.multi`: Reserved for future multi-profile menu bar display

#### New Views
- **ManageProfilesView** (Views/Settings/App/ManageProfilesView.swift)
  - Full profile management interface
  - Profile list with inline name editing
  - Create, delete, activate operations
  - Profile status badges
  - Info card explaining profile features

- **CLIAccountView** (Views/Settings/Credentials/CLIAccountView.swift)
  - CLI account sync management
  - Status card with sync indicator
  - Credential display (masked tokens)
  - Subscription info display
  - Sync and remove operations

- **LanguageSettingsView** (Views/Settings/App/LanguageSettingsView.swift)
  - Dedicated language selection interface
  - Previously embedded in General settings
  - 8 language options with flags

- **Reorganized Settings Views**:
  - PersonalUsageView → Views/Settings/Credentials/
  - APIBillingView → Views/Settings/Credentials/
  - AppearanceSettingsView → Views/Settings/Profile/
  - GeneralSettingsView → Views/Settings/Profile/

#### Enhanced Localization
- **200+ New Strings Per Language**:
  - Profile management strings
  - CLI account strings
  - Settings reorganization strings
  - New tabs and sections
  - All 7 existing languages updated (de, en, es, fr, it, ja, pt)

### Changed

#### Settings Architecture
- **Sidebar-Based Navigation**: Replaced tab-based settings with sidebar
  - Profile switcher integrated into sidebar
  - Credentials, Profile Settings, and App Settings sections
  - More scalable for future features

- **Profile-Aware Components**: All settings respect active profile
  - Credentials apply to active profile only
  - Appearance changes affect active profile
  - Notifications configured per profile

- **SettingsSection Enum**: Expanded and reorganized
  - Credentials: `.claudeAI`, `.apiConsole`, `.cliAccount`
  - Profile Settings: `.appearance`, `.general`
  - App-Wide: `.manageProfiles`, `.language`, `.claudeCode`, `.updates`, `.about`

#### Popover Interface
- **Profile Switcher Header**: New compact profile selector
  - Dropdown menu showing all profiles
  - Profile badges (CLI , Claude.ai , active indicator)
  - "Manage Profiles" quick action
  - Active profile name prominently displayed

#### Data Storage
- **Profile-Based Storage**: Credentials now stored per-profile
  - Each profile stores credentials directly in Profile model
  - Encrypted in UserDefaults (App Groups)
  - No more shared session keys

- **Separated Datastores**:
  - ProfileStore: Profile-specific data
  - SharedDataStore: App-wide settings (language, statusline, etc.)
  - DataStore: Legacy compatibility (being phased out)

#### Menu Bar Manager
- **Profile-Aware Refresh**: Fetches usage for active profile
  - Observes ProfileManager `@Published` properties via Combine
  - Automatic data refresh on profile switch
  - Updates menu bar icons with active profile's configuration
  - Restart refresh timer with profile's interval

- **Automatic Profile Switch Handling**:
  - Clears current usage data before switch
  - Updates refresh interval from new profile
  - Triggers immediate refresh after activation
  - Updates statusline scripts if credentials available

### Fixed

#### Migration Integration
- **ProfileMigrationService Now Called**: Added to AppDelegate
  - Migration runs before ProfileManager.loadProfiles()
  - Automatically migrates v2.1.x settings to first profile
  - Credentials, icon config, refresh interval, notifications preserved
  - One-time migration with flag tracking

### Technical Improvements

#### Architecture
- **Protocol-Oriented Design**: ProfileManager uses Observable pattern
  - `@Published` properties for reactive UI updates
  - Combine framework integration
  - Main Actor isolation for thread safety

- **Service Layer**:
  - ClaudeCodeSyncService for CLI integration
  - AutoStartSessionService for background monitoring
  - ProfileMigrationService for seamless upgrades

- **Centralized Profile Activation**:
  - Single `activateProfile(id)` method handles all switches
  - Automatic CLI credential application
  - Statusline script updates
  - Re-sync of current profile before leaving

#### Code Organization
- **20 New Files Added**:
  - 4 Models: Profile, NotificationSettings, ProfileDisplayMode, (+ ProfileCredentials)
  - 4 Services: ProfileManager, ClaudeCodeSyncService, AutoStartSessionService, ProfileMigrationService
  - 2 Storage: ProfileStore, SharedDataStore
  - 1 Utility: FunnyNameGenerator
  - 6 Views: ManageProfilesView, CLIAccountView, LanguageSettingsView, + reorganized credential views
  - 3 Components: DesignTokens, SettingsComponents, ThresholdIndicator

- **File Reorganization**:
  - Settings views organized into subdirectories (Credentials/, Profile/, App/)
  - Cleaner project structure
  - Better separation of concerns

#### Stats
- **64 Files Changed**: 8,201 insertions(+), 2,409 deletions(-)
- **Net Addition**: ~5,800 lines of code
- **New Swift Files**: 20
- **Updated Localizations**: 8 languages (7 existing + 1 new Korean)

### Breaking Changes

#### Automatic Migration
- **First Launch Migration**: Automatic conversion to multi-profile system
  - Existing configuration becomes first profile
  - Fun name auto-generated (e.g., "Quantum Llama")
  - All credentials and settings preserved
  - Old Keychain keys kept for safety (can be cleaned up later)
  - Migration flag prevents re-running

#### Storage Changes
- **Profile-Based Storage**: Credentials now per-profile
  - Old single-set credentials migrated to first profile
  - New profiles start fresh
  - App Groups UserDefaults for future widget support

### Security Notes

- **CLI Credentials Stored Securely**: Per-profile in UserDefaults (encrypted)
- **System Keychain Integration**: Reads/writes Claude Code credentials via `security` command
- **Credential Isolation**: Each profile's credentials completely isolated
- **Migration Safety**: Old Keychain keys preserved during migration

---

## [2.1.2] - 2026-01-10

### Fixed

#### Statusline Script Updates
- **Conditional Script Updates** - Scripts now only update if already installed
  - Added `updateScriptsIfInstalled()` method with installation check
  - Prevents errors when statusline is not configured
  - Changed `isInstalled()` to computed property for cleaner syntax
  - Fixes issue where app tried to update non-existent scripts

#### Organization ID Handling
- **Direct Organization Injection** - Organization ID now injected into scripts instead of fetching via API
  - Removed API call from Swift statusline script (`fetchOrganizationId()`)
  - Organization ID read from injected value (similar to session key)
  - Eliminates unnecessary network requests during statusline execution
  - Improves performance and reliability

#### Error Handling
- **New Error Case** - Added `organizationNotConfigured` error
  - Clear error message when organization not set
  - Better user feedback during statusline configuration
  - Prevents script installation with incomplete settings

### Contributors
- [@oomathias](https://github.com/oomathias) - Organization ID injection fix

---

## [2.1.1] - 2026-01-05

### Added

#### Next Session Time Display (contributed by [@khromov](https://github.com/khromov))
- **Session reset countdown in menu bar icon** - See exactly when your next 5-hour session starts
  - Displays time until next session in HH:MM format (e.g., "2:45" for 2 hours 45 minutes)
  - Shows "in <1h" when less than an hour remains
  - Automatically updates as time progresses
  - Toggle on/off in Appearance Settings
  - Works with all icon styles
  - Clean, compact display that fits naturally in the menu bar

#### Enhanced Date Utilities
- **New time formatting helpers** in Date+Extensions
  - `timeUntilSessionReset(from:)` - Calculates hours and minutes until next session
  - `formattedTimeUntilReset(from:)` - Returns human-readable time string

### Changed

#### Menu Bar Icon Configuration
- **Extended MenuBarIconConfig** - New `showTimeToNextSession` property
  - Per-metric configuration support
  - Persistent storage via DataStore
  - Default: enabled for better user awareness

#### Appearance Settings
- **Session time toggle** - New option in Appearance Settings tab
  - Easy enable/disable of time-to-next-session display
  - Located in MetricIconCard for per-metric control
  - Applies to all configured menu bar icons

### Fixed

- **Time formatting for sessions under 1 hour** - Fixed display bug showing incorrect format
  - Properly shows "in <1h" when less than 60 minutes remain
  - Prevents confusion with negative or invalid time displays

### Contributors
- [@khromov](https://github.com/khromov) (Stanislav Khromov) - Next session time display feature

---

## [2.1.0] - 2025-12-29

### Enhanced User Experience - Smart Setup Wizard & Modern APIs

This release brings a completely redesigned setup experience with a 3-step wizard flow that makes configuration intuitive and error-free. Combined with modernized notification APIs and critical UX fixes, v2.1.0 significantly improves the onboarding and daily usage experience.

### Added

#### 3-Step Wizard Setup Flow (contributed by [@alexbartok](https://github.com/alexbartok))
- **Redesigned Initial Setup Wizard** - Complete overhaul of first-run experience
  - **Step 1: Enter Session Key** - Test your session key without saving
    - Non-destructive validation using new `testSessionKey()` API method
    - Discovers all organizations associated with your account
    - Clear validation feedback with detailed error messages
    - Auto-advances to next step on success

  - **Step 2: Select Organization** - Choose which organization to track
    - Visual organization selector with radio buttons
    - Displays organization name and UUID
    - Auto-selects first organization for convenience
    - Prevents common 403 errors from wrong organization selection

  - **Step 3: Confirm & Save** - Review and finalize configuration
    - Configuration summary with masked session key
    - Selected organization details
    - Auto-start session toggle (moved from Step 1)
    - Only saves to Keychain when explicitly confirmed

- **Visual Progress Indicator**
  - Step circles (1, 2, 3) with color-coded states
  - Connecting lines turn green when steps are completed
  - Current step highlighted in accent color
  - Completed steps show checkmark icons

- **Personal Usage Settings Wizard** - Settings tab now uses same 3-step flow
  - Consistent UX between initial setup and settings configuration
  - Smart organization preservation (only clears when key actually changes)
  - Clear navigation with Back/Next buttons
  - Prevents accidental data loss during reconfiguration

#### Modern Notification System
- **UNUserNotificationCenter Integration** - Replaced deprecated macOS 11.0 APIs
  - Migrated from `NSUserNotification` to `UNUserNotificationCenter`
  - All notifications now use modern UserNotifications framework
  - Success notifications for user-triggered actions
  - Proper notification categories (`SUCCESS_ALERT`, `INFO_ALERT`, `USAGE_ALERT`)

- **Centralized Notification Architecture**
  - New `sendSuccessNotification()` method in NotificationManager
  - All notification logic consolidated in NotificationManager service
  - Silent success notifications (no sound, 2-second auto-dismiss)
  - Consistent error logging and handling

### Changed

#### API Service Enhancements (contributed by [@alexbartok](https://github.com/alexbartok))
- **Non-Destructive Session Key Testing**
  - New `testSessionKey()` method validates without saving to Keychain
  - Returns list of discovered organizations
  - Prevents premature saving that caused configuration issues
  - Enables proper organization selection before commitment

- **Smart Organization Preservation**
  - Enhanced `saveSessionKey()` with `preserveOrgIfUnchanged` parameter
  - Only clears organization ID when session key actually changes
  - Prevents data loss during reconfiguration
  - Targeted refresh notifications (session key vs. organization changes)

- **Notification Extensions**
  - New `.organizationChanged` notification for independent organization updates
  - MenuBarManager observes organization changes separately from session key
  - More granular refresh control

### Fixed

#### Menu Bar Icon Flicker (contributed by [@alexbartok](https://github.com/alexbartok))
- **Smooth Refresh Experience** - Icons no longer briefly show zeros during data refresh
  - Removed clearing of usage data during refresh process
  - Old data remains visible until new data arrives
  - Prevents visual "flashing" that was jarring to users
  - Maintains professional appearance during background updates

#### Setup Wizard Issues (contributed by [@alexbartok](https://github.com/alexbartok))
- **Fixed 403 Errors** - Resolved critical issue where saving after organization selection would fail
  - "Test Connection" and "Save" no longer clear organization IDs prematurely
  - Proper organization selection workflow prevents API authentication errors
  - Smart preservation ensures configuration consistency

- **Visual Guidance** - Users now have clear indication of setup progress
  - No more confusion about what step they're on
  - Clear path forward with visual progress indicator
  - Prevents incomplete configurations

#### Deprecation Warnings
- **Eliminated NSUserNotification Warnings** - Removed all 3 macOS 11.0 deprecation warnings
  - Replaced deprecated APIs throughout MenuBarManager
  - App now fully compatible with modern macOS notification system
  - Cleaner build output with no deprecation warnings
  - Future-proof notification implementation

### Technical Improvements

#### Architecture
- **Protocol Conformance** - NotificationManager follows service-oriented architecture
  - All notification code centralized in dedicated service
  - No direct UNUserNotificationCenter usage in MenuBarManager
  - Clean separation of concerns
  - Permission requests handled by AppDelegate with proper delegate setup

#### Code Organization
- **Wizard State Machine** - Proper state management for multi-step flows
  - `SetupWizardStep` enum for type-safe step tracking
  - `SetupWizardState` struct encapsulates all wizard data
  - Clean component separation (EnterKeyStepSetup, SelectOrgStepSetup, ConfirmStepSetup)
  - Reusable visual components (SetupStepCircle, SetupStepLine, SetupStepHeader)

#### DataStore Enhancements
- **Organization ID Management**
  - New methods for loading/saving organization IDs
  - Supports smart preservation logic
  - Clean data migration path

### Contributors
- [@alexbartok](https://github.com/alexbartok) (Alex Bartok) - 3-step wizard setup flow, organization selection, smart preservation logic, menu bar icon flicker fix

---

## [2.0.0] - 2025-12-28

### Major Release - Professional Grade Security & User Experience

This major release represents a significant milestone for Claude Usage Tracker, bringing professional-grade features including official Apple code signing, automatic updates, and enterprise-level security.

### Added

#### Official Apple Code Signing
- **Professionally signed application** with Apple Developer certificate
  - No more security warnings or workarounds on installation
  - Seamless installation experience like any other Mac app
  - Full macOS Gatekeeper compatibility
  - Users can now install by simply double-clicking the app

#### Automatic Updates (Sparkle Framework)
- **In-app update system** powered by Sparkle framework
  - Automatic update checking and notifications
  - One-click update installation
  - Secure update delivery with code signature verification
  - New Updates Settings tab for managing update preferences
  - Configurable update check frequency
  - Release notes displayed within the app

#### Enhanced Security
- **Keychain Integration** - Session keys now stored securely in macOS Keychain
  - Migration from file-based and UserDefaults storage to Keychain
  - Automatic one-time migration on first launch of v2.0
  - Enhanced security for API credentials
  - KeychainService and KeychainMigrationService implementation
  - Secure storage for both web and API session keys

#### Multi-Language Support (Internationalization)
- **6 Language Support** - Comprehensive localization across the entire application
  - English (en)
  - Spanish (es)
  - French (fr)
  - German (de)
  - Italian (it)
  - Portuguese (pt)
- **Language Switcher** in General Settings
  - LanguageManager and LocalizationManager for dynamic language switching
  - Localized strings for all UI components
  - Localized notification messages
  - Validation script for ensuring translation completeness

#### Multi-Metric Menu Bar Icons
- **Multiple Simultaneous Icons** - Display separate menu bar icons for different metrics
  - Configure independent icons for session, weekly, and opus usage
  - MenuBarIconConfig for flexible icon configuration
  - MenuBarIconRenderer for modular rendering logic
  - Per-metric customization (icon style, monochrome mode)
  - Global settings with metric-specific overrides

#### Advanced Error Handling System
- **Comprehensive Error Framework** - Professional error handling throughout the app
  - AppError enum with categorized error types
  - ErrorLogger for detailed error tracking
  - ErrorPresenter for user-friendly error messages
  - ErrorRecovery with automatic recovery suggestions
  - Enhanced error feedback in UI components
  - Improved debugging and troubleshooting

#### Session Key Validation
- **Robust Validation System** - Enhanced session key validation and API security
  - SessionKeyValidator with comprehensive validation rules
  - Format validation (sk-ant-sid01- prefix)
  - Length validation
  - Character set validation
  - URLBuilder for safer API endpoint construction
  - Comprehensive test coverage (SessionKeyValidatorTests, URLBuilderTests)

#### Network Monitoring
- **Network Change Detection** - Automatic network status monitoring
  - NetworkMonitor service for connectivity tracking
  - Automatic retry on network restoration
  - Better handling of offline scenarios
  - User feedback when network is unavailable

#### Launch at Login
- **System Auto-Start** - Launch the app automatically on macOS login
  - LaunchAtLoginManager for system integration
  - Toggle in Session Management settings
  - Proper cleanup on disable
  - System-level integration (not login item)

#### Code of Conduct
- **Contributor Covenant Code of Conduct** - Community guidelines and standards
  - Clear behavioral standards
  - Enforcement procedures
  - Community pledge

### Changed

#### API Service Architecture
- **Refactored API Service** - Cleaner, more maintainable code structure
  - ClaudeAPIService split into extensions (ConsoleAPI, Types)
  - Improved organization ID fetching with session key parameter
  - Enhanced error handling throughout API layer
  - Better separation of concerns

#### Icon Rendering System
- **Modularized Icon Rendering** - Extracted to dedicated components
  - MenuBarIconRenderer for centralized rendering logic
  - MenuBar/MenuBarManager+IconRendering.swift extension
  - Optimized appearance change observation
  - Better performance and maintainability

#### Popover Management
- **Multi-Popover Support** - Track and manage multiple menu bar buttons
  - currentPopoverButton tracking
  - Enhanced togglePopover for multiple buttons
  - Improved cleanup and resource management
  - Better state management

#### Setup Wizard
- **Streamlined First-Run Experience** - Simplified setup flow
  - Removed icon style settings from wizard
  - Immediate data refresh on session key save
  - Session key observer for reactive updates
  - Faster time-to-first-use

#### UI Refinements
- **Window Management** - All custom windows made non-restorable
  - Cleaner state management
  - Better user experience
  - Adjusted control sizes in popover and about view
  - Improved refresh button styling

### Technical Improvements

#### Testing
- **Comprehensive Test Coverage** - Added unit tests for critical components
  - SessionKeyValidatorTests - Validation logic testing
  - URLBuilderTests - API endpoint construction testing
  - DataStoreTests - Storage layer testing
  - DateExtensionsTests - Date utility testing
  - ClaudeUsageTests - Core functionality testing

#### CI/CD Pipeline
- **Automated Release Workflow** - Professional release pipeline
  - GitHub Actions for building, signing, and notarizing
  - Automatic appcast generation for Sparkle updates
  - Automated Homebrew cask updates
  - Changelog-based release notes
  - Code signing and notarization with Apple
  - Multi-step release process automation

#### Code Quality
- **Improved Code Organization** - Better structure and maintainability
  - Protocol-oriented design enhancements
  - Cleaner service layer
  - Reduced code duplication
  - Better whitespace and formatting consistency
  - Enhanced documentation

### Fixed

- **Migration Safety** - Keychain migration handles all edge cases
- **Network Resilience** - Better handling of network interruptions
- **Error Recovery** - Improved recovery from API failures
- **Multi-Display Support** - Better handling in multi-popover scenarios

### Breaking Changes

- **Keychain Migration** - Session keys automatically migrated from file/UserDefaults to Keychain
  - Migration happens automatically on first launch of v2.0
  - No user action required
  - Old storage methods deprecated
  - Users upgrading from v1.x will experience seamless migration

### Security Notes

- All session keys now stored in macOS Keychain (most secure option)
- App signed with Apple Developer certificate (enhanced trust)
- Automatic updates delivered over HTTPS with signature verification
- No breaking changes to API integration

---

## [1.6.2] - 2025-12-22

### Fixed

#### Settings UI Improvement
- **Fixed sidebar tab click area** in Settings window
    - Tabs now respond to clicks anywhere in the tab area, not just on the text
    - Added `.contentShape(Rectangle())` to make entire button area clickable
    - Improves user experience by making tab navigation more intuitive

### Changed

#### Release Pipeline Improvements
- **Fixed GitHub Actions release workflow** to create working app bundles
    - Added ad-hoc code signing to prevent "damaged app" errors on macOS
    - Changed from `zip` to `ditto` for ZIP creation to preserve code signatures
    - Updated from `macos-15` to `macos-14` runner for better compatibility
    - Removed `xcpretty` dependency that was causing build failures
- **Enhanced Homebrew Cask automation workflow**
    - Added download verification with file size checks
    - Added validation that cask file updates succeed
    - Better error handling throughout the workflow
- **Automated release process** now works end-to-end:
    1. Push tag → Builds app with signing
    2. Creates GitHub Release with working ZIP
    3. Automatically updates Homebrew tap

---

## [1.6.1] - 2025-12-21

### Fixed

#### Critical Performance Issue - High CPU Usage (Issue #48)
- **Resolved excessive CPU consumption** affecting users with multiple displays
    - Fixed 10-35% CPU usage during normal operation (now ~2-9%)
    - CPU usage was scaling with number of connected displays (14% single → 35% triple display)
    - Particularly affected users with:
        - Multiple displays (2-3 monitors)
        - High-end Macs (M2 Max, M1 Pro)
        - Retina displays
        - Stage Manager enabled

#### Root Cause
- Menu bar icon was being redrawn from scratch **every 30 seconds**
- macOS creates multiple "replicants" of menu bar items for each display, Space/Desktop, and Stage Manager
- Each redraw triggered complex bezier path drawing and forced macOS to re-render for every replicant
- ~45% of CPU time was spent in `_updateReplicantsUnlessMenuIsTracking` → `renderInContext`

#### Performance Optimizations Implemented
1. **Image Caching System** (MenuBar/MenuBarManager.swift)
    - Intelligent caching that only regenerates images when visual factors change
    - Cache key based on: percentage, appearance, icon style, and monochrome mode
    - 70% CPU reduction - Reuses cached images when nothing has changed

2. **Removed Deprecated UserDefaults.synchronize()** (Shared/Storage/DataStore.swift)
    - Removed 12 instances of blocking synchronize() calls
    - Deprecated since macOS 10.14 - UserDefaults auto-syncs periodically
    - 10% CPU reduction - Eliminated unnecessary main thread blocking

3. **Debounced Replicant Updates** (MenuBar/MenuBarManager.swift)
    - Added 100ms debounce timer to prevent rendering congestion
    - 10% CPU reduction - Prevents overlapping render operations

4. **Optimized Appearance Observer** (MenuBar/MenuBarManager.swift)
    - Changed from observing button appearance to NSApp appearance
    - 5% CPU reduction - Fewer redundant redraws

5. **Smart Cache Invalidation**
    - Cache clears only when necessary (appearance changes, icon style changes)
    - Forces fresh render only when visual factors actually change

#### Performance Results

| Configuration | Before | After | Improvement |
|---------------|--------|-------|-------------|
| Single Display | 14% | ~2-3% | **80% reduction** |
| Dual Display | 20-25% | ~4-6% | **75-80% reduction** |
| Triple Display | 30-35% | ~6-9% | **70-75% reduction** |

#### Technical Details
- Cache hit rate: Expected 95%+ (refresh every 30s, percentage changes slowly)
- Memory impact: +~50KB per cached image (negligible)
- Cached path: O(1) string comparison only
- Uncached path: O(n) full image rendering (unchanged)

---

## [1.6.0] - 2025-12-21

### Added

#### API Console Usage Tracking
- **New API Settings Tab** - Configure API console usage tracking separately from web usage
  - API session key input field with validation
  - Organization ID configuration
  - Dual tracking capability: Monitor both claude.ai web usage and API console usage simultaneously
  - API billing view integration

- **API Usage Display** - Enhanced popover shows API console usage data
  - Real-time API usage statistics
  - Separate tracking from web usage metrics
  - Seamless integration with existing usage views

- **ClaudeAPIService Enhancements** - Extended API service to support multiple endpoints
  - API console endpoint integration (`https://api.anthropic.com/v1/organization/{org_id}/usage`)
  - Dual authentication support (session cookie + API key)
  - Parallel usage data fetching for both web and API

#### Customizable Menu Bar Icon Styles
- **5 Icon Style Options** - Choose your preferred menu bar display mode
  - **Battery Style**: Classic battery indicator with fill level (original style)
  - **Progress Bar**: Horizontal progress bar with percentage display
  - **Percentage Only**: Minimalist text-only display
  - **Icon with Bar**: Claude icon with integrated progress bar
  - **Compact**: Space-efficient minimal design

- **New Appearance Settings Tab** - Dedicated UI for visual customization
  - Icon style picker with visual previews
  - Live preview showing how each style looks
  - Monochrome mode toggle (see below)
  - Real-time updates when changing styles

- **Monochrome Mode** - Optional black & white icon aesthetic
  - Toggle for minimalist monochrome menu bar icons
  - Removes colored indicators for clean appearance
  - Works with all icon styles
  - Perfect for users who prefer subtle menu bar presence

- **StatusBarUIManager** - New component for menu bar icon rendering
  - Centralized icon drawing logic for all styles
  - Handles style switching seamlessly
  - Manages monochrome mode rendering
  - Optimized drawing performance

#### Redesigned Settings Interface
- **Modular Settings Architecture** - Complete refactor with separate view files
  - **APIBillingView**: API console billing and usage display
  - **AboutView**: Version info, credits, and links
  - **AppearanceSettingsView**: Icon styles and visual preferences (new)
  - **ClaudeCodeView**: Terminal statusline configuration
  - **GeneralSettingsView**: Session key and refresh settings
  - **NotificationsSettingsView**: Alert preferences
  - **PersonalUsageView**: Individual usage tracking
  - **SessionManagementView**: Auto-start configuration

- **New Design System** - Reusable component library for consistent UI
  - **SettingsCard**: Bordered container component for grouping settings
  - **SettingToggle**: Standardized toggle switch with description
  - **SettingsButton**: Consistent button styling (primary, secondary, danger variants)
  - **SettingsInputField**: Text input with validation states
  - **SettingsStatusBox**: Status message display with color coding
  - **SettingsHeader**: Section headers with consistent styling
  - **Typography System**: Standardized text styles (title, heading, body, caption, small)
  - **Spacing System**: Consistent padding and margin values
  - **Color System**: Centralized color definitions for light/dark mode

- **IconStylePicker Component** - Visual icon style selection interface
  - Grid layout with style previews
  - Hover effects and selection states
  - Clear style descriptions
  - Intuitive selection UX

#### Core Architecture Improvements
- **Protocol-Oriented Design** - Enhanced modularity and testability
  - **APIServiceProtocol**: Service layer abstraction
  - **NotificationServiceProtocol**: Notification system interface
  - **StorageProvider**: Storage abstraction for data persistence
  - Dependency injection support for better testing

- **Coordinator Pattern Implementation**
  - **UsageRefreshCoordinator**: Orchestrates automatic data refresh cycles
  - **WindowCoordinator**: Manages popover and detached window lifecycle
  - **StatusBarUIManager**: Coordinates menu bar icon rendering
  - Separation of concerns between navigation and business logic

- **LoggingService** - Centralized logging system
  - Categorized log levels (debug, info, warning, error)
  - Consistent logging across the application
  - Helps with debugging and troubleshooting
  - Production-ready with configurable verbosity

- **ValidationState Model** - Type-safe validation state representation
  - States: idle, validating, success, error
  - Used across settings UI for consistent validation feedback
  - Improves UX with clear validation states

#### Enhanced Data Storage
- **Extended DataStore Capabilities**
  - Icon style preference persistence
  - Monochrome mode setting storage
  - API configuration storage (API key, organization ID)
  - Appearance preferences management
  - App Groups support for future widget integration

- **Constants Utility** - Centralized configuration keys
  - API endpoint definitions
  - UI constant values
  - UserDefaults keys
  - Improved code maintainability

#### UI/UX Improvements
- **Standardized Settings Sections** - Consistent headers and spacing across all tabs
  - SettingsHeader component for uniform section titles
  - Standardized padding using Spacing design system
  - Improved visual hierarchy

- **Enhanced Conversation Deletion** - Improved initialization message handling
  - `sendInitializationMessage` now includes conversation cleanup
  - Prevents conversation clutter from auto-start sessions
  - More reliable session initialization

### Fixed

- **Settings Layout Consistency** - Adjusted spacing and alignment across all settings views
  - Uniform padding in General, Notifications, Session, and Claude Code tabs
  - Consistent component spacing throughout settings interface
  - Better visual balance in About view

### Technical Improvements

- **MenuBarManager Enhancements**
  - Integration with StatusBarUIManager for multi-style icon rendering
  - Support for icon style switching
  - Monochrome mode handling
  - Improved refresh coordination

- **Notification Extensions** - Added notification name constants
  - `Notification.Name.iconStyleChanged`
  - `Notification.Name.monochromeChanged`
  - Reactive UI updates on preference changes

- **Improved Code Organization**
  - Separated UI components from business logic
  - Clear file structure with dedicated folders
  - Reusable design system components
  - Reduced code duplication

### Documentation

- **Comprehensive README Overhaul**
  - Restructured for feature-first documentation
  - Getting Started section moved before Features
  - Condensed Features section for better readability
  - Added Table of Contents for easy navigation
  - Removed decorative emojis for professional tone
  - Enhanced Architecture section with system diagram
  - Updated API Integration docs for dual endpoints
  - Added Prerequisites and Quick Start Guide sections
  - Expanded Settings documentation covering all 7 tabs

---

## [1.5.0] - 2025-12-16

### Added

#### GitHub Star Prompt
- **New "Star Us" Feature** - Encourages community engagement
  - GitHub star prompt displayed in settings after 24 hours of usage
  - One-time prompt with "Star on GitHub" and "Maybe Later" options
  - Opens GitHub repository in browser on confirmation
  - Smart tracking to prevent repeated prompts
  - Non-intrusive timing ensures positive user experience

- **GitHubService** - New service for GitHub-related operations
  - Opens repository URL in default browser
  - Handles GitHub interactions
  - Extensible for future GitHub integrations

- **Enhanced DataStore** - Star prompt tracking capabilities
  - `shouldShowStarPrompt()`: Determines if prompt should be shown based on install time
  - `markStarPromptShown()`: Records when prompt was displayed
  - Install time tracking for timing calculations
  - Persistent storage of prompt state

#### Contributors Section
- **New Contributors Display** in About settings
  - Shows project contributors with avatars from contrib.rocks
  - Dynamic image loading from GitHub API
  - Professional attribution section
  - Acknowledges community contributions

### Fixed

#### Popover UI Improvements
- **Enhanced Status Display** - Improved Claude system status UI in popover
  - Better visual hierarchy for status information
  - Refined spacing and layout
  - Improved readability of status messages
  - More polished overall appearance

### Technical Improvements

- **MenuBarManager Updates**
  - Integration with star prompt logic
  - Proper timing checks for prompt display
  - State management for prompt lifecycle

- **AppDelegate Enhancements**
  - Install time recording on first launch
  - Initialization of tracking mechanisms

### Documentation

- **Updated Popover Screenshot** - New popover.png reflecting latest UI improvements
- **README Updates** - Added contributors section and updated documentation

---

## [1.4.0] - 2025-12-15

### Added

#### Claude System Status Indicator
- **Real-time Claude API Status** - Live status indicator in the popover footer
  - Fetches status from `status.claude.com` API (Statuspage)
  - Color-coded indicators: 🟢 Green (operational), 🟡 Yellow (minor), 🟠 Orange (major), 🔴 Red (critical), ⚪ Gray (unknown)
  - Displays current status description (e.g., "All Systems Operational")
  - Clickable row opens status.claude.com for detailed information
  - Hover tooltip and subtle hover effect for better UX
  - 10-second timeout prevents UI blocking on slow connections

- **New ClaudeStatusService** - Dedicated service for status monitoring
  - Async/await implementation with proper error handling
  - Automatic status refresh alongside usage data
  - Graceful fallback to "Status Unknown" on failures

- **ClaudeStatus Model** - Type-safe status representation
  - `StatusIndicator` enum: none, minor, major, critical, unknown
  - `StatusColor` enum for consistent color mapping
  - Static factories for common states (.unknown, .operational)

#### Detachable Popover
- **Floating Window Mode** - Drag the popover to detach it into a standalone window
  - Detaches by dragging the popover away from the menu bar
  - Floating window stays above other windows (`NSWindow.Level.floating`)
  - Close button only (minimal chrome) for clean appearance
  - Window properly cleans up when closed
  - Menu bar icon click toggles/closes detached window

#### GitHub Issue Templates
- **Bug Report Template** (`bug_report.yml`) - Structured bug reporting
  - Description, steps to reproduce, app version, macOS version fields
  - Additional context section for logs/screenshots
  
- **Feature Request Template** (`feature_request.yml`) - Feature suggestions
  - Problem/use case, proposed solution, alternatives considered
  
- **Documentation Template** (`documentation.yml`) - Docs improvements
  - Issue location, suggested improvement fields

- **Config** (`config.yml`) - Links to GitHub Discussions for questions

#### Developer Documentation
- **CONTRIBUTING.md** - Comprehensive contributor guide
  - Development setup and prerequisites
  - Project structure overview
  - Code style guidelines (Swift API Design Guidelines)
  - Commit message conventions (Conventional Commits)
  - Branch naming conventions
  - Pull request process with checklist
  - Release process documentation

### Fixed

#### Popover Behavior
- **Close on Outside Click** - Popover now properly closes when clicking outside
  - Global event monitor for left and right mouse clicks
  - Automatically stops monitoring when popover closes or detaches
  - Prevents accidental dismissal while interacting with popover

#### About View
- **Dynamic Version Display** - Version number now reads from app bundle
  - Pulls `CFBundleShortVersionString` from `Bundle.main`
  - Falls back to "Unknown" if unavailable
  - No more hardcoded version strings to update

### Technical Improvements

- **MenuBarManager Enhancements**
  - Added `@Published var status: ClaudeStatus` for reactive status updates
  - Integrated `ClaudeStatusService` for parallel status fetching
  - `NSPopoverDelegate` implementation for detachable window support
  - `NSWindowDelegate` for proper window lifecycle management
  - Event monitor management for outside click detection

- **PopoverContentView Updates**
  - New `ClaudeStatusRow` component with hover effects
  - `SmartFooter` now displays live Claude status
  - Smooth animations for status transitions

### Contributors
- [@hamed-elfayome](https://github.com/hamed-elfayome) (Hamed Elfayome) - Project creator and maintainer
- [@ggfevans](https://github.com/ggfevans) - Claude status indicator, detachable popover, outside click fix, dynamic version, issue templates, contributing guide

---

## [1.3.0] - 2025-12-14

### Added

#### Claude Code Terminal Integration
- **New Claude Code Settings Tab** - Dedicated UI for configuring terminal statusline integration
  - Toggle individual components (directory, git branch, usage, progress bar)
  - Live preview showing exactly how your statusline will appear
  - One-click installation with automated script deployment
  - Visual component selection with clear descriptions

- **Terminal Statusline Display** - Real-time usage monitoring directly in your Claude Code terminal
  - **Current Directory**: Shows working directory name with blue highlight
  - **Git Branch**: Live branch indicator with ⎇ icon (automatically detected)
  - **Usage Percentage**: Session usage with 10-level color gradient (green → yellow → orange → red)
  - **Progress Bar**: Optional 10-segment visual indicator (▓░) for at-a-glance status
  - **Reset Time**: Countdown showing when your 5-hour session resets
  - **Format Example**: `my-project │ ⎇ main │ Usage: 25% ▓▓░░░░░░░░ → Reset: 3:45 PM`

- **Automated Installation** - Scripts installed to `~/.claude/` directory
  - `fetch-claude-usage.swift`: Swift script for fetching usage data from Claude API
  - `statusline-command.sh`: Bash script that builds the statusline display
  - `statusline-config.txt`: Configuration file storing component preferences
  - Automatic updates to Claude Code's `settings.json`
  - Secure file permissions (755) set automatically

- **Smart Color Coding** - 10-level gradient provides visual feedback
  - 0-10%: Dark green (safe zone)
  - 11-30%: Green shades (light usage)
  - 31-50%: Yellow-green to olive (moderate usage)
  - 51-70%: Yellow to orange (elevated usage)
  - 71-90%: Dark orange to red (high usage)
  - 91-100%: Deep red (critical usage)

- **Flexible Configuration**
  - Mix and match any combination of components
  - Preview updates in real-time as you toggle options
  - Easy enable/disable with Apply and Reset buttons
  - Settings persist across app restarts

#### Validation & Error Handling
- **Session Key Validation** - Checks for valid session key before allowing statusline configuration
  - Clear error message if session key is not configured
  - Prevents installation failures by validating prerequisites
  - Directs users to General tab for API setup

- **Component Validation** - Ensures at least one component is selected before applying
  - Prevents empty statusline configurations
  - User-friendly error messages

### Fixed

- **Config File Formatting** - Removed unwanted leading whitespace in statusline configuration file
  - Ensures proper parsing by bash script
  - Prevents configuration read errors

- **Conditional Cast Warning** - Removed redundant cast in `ClaudeAPIService.swift`
  - Cleaned up overage data handling code
  - Improved code clarity

- **Bash Script Percentage Display** - Fixed double percent sign (`%%`) in statusline output
  - Now correctly displays single `%` (e.g., "Usage: 25%" instead of "Usage: 25%%")

### Technical Improvements

- Added `StatuslineService` for managing Claude Code integration
  - Embedded Swift and Bash scripts for portability
  - File management and permission handling
  - Claude Code settings.json integration
  - Installation and configuration management

- Enhanced `DataStore` with statusline preferences
  - Save/load methods for component visibility settings
  - Default values (all components enabled by default)
  - Persistent storage across app launches

- New `StatuslineView` SwiftUI interface
  - Live preview with dynamic updates
  - Clean, modern UI matching app design
  - Status message feedback for user actions
  - Validation and error handling

- Updated `Constants` with statusline-related keys
  - UserDefaults keys for component preferences
  - Centralized configuration management

### Documentation

- **Comprehensive README Updates**
  - New "Claude Code Integration" section with full setup guide
  - Component table with descriptions and examples
  - Color coding reference
  - Troubleshooting guide
  - Multiple example configurations
  - Updated version badges to v1.3.0

- **Inline Code Documentation**
  - Detailed comments in StatuslineService
  - Clear explanations of Swift and Bash scripts
  - Function-level documentation

---

## [1.2.0] - 2025-12-13

### Added

#### Extra Usage Cost Tracking
- **Real-time cost monitoring** for Claude Extra usage (contributed by [@khromov](https://github.com/khromov))
  - Displays current spending vs. budget limit (e.g., 15.38 / 25.00 EUR)
  - Visual progress indicator with percentage tracking
  - Seamlessly integrated below Weekly usage in the popover interface
  - Automatically appears when Claude Extra usage is enabled on your account

### Contributors
- [@khromov](https://github.com/khromov) (Stanislav Khromov) - Extra usage cost tracking feature

---

## [1.1.0] - 2025-12-13

### Added

#### Auto-Start Session Feature
- **New Session Management Tab** in Settings with dedicated UI for session automation
- **Auto-start session on reset** - Automatically initializes a new session when the current session hits 0%
  - Sends a simple "Hi" message to Claude 3.5 Haiku (cheapest model)
  - Ensures you always have a fresh 5-hour session ready without manual intervention
  - Configurable toggle in Settings → Session
  - Detailed "How it works" section explaining the feature with visual icons

#### Enhanced Notifications
- **Session Auto-Start Notification** - Get notified when a new session is automatically initialized
  - Title: "Session Auto-Started"
  - Message: Confirms that your fresh 5-hour session is ready
- **Notifications Enabled Confirmation** - Immediate feedback when enabling notifications
  - Title: "Notifications Enabled"
  - Message: Explains what alerts you'll receive (75%, 90%, 95% thresholds + session resets)
  - Helps users confirm their notification settings are working

#### UI Improvements
- New **Session settings tab** with professional layout and clear feature explanations
- **Increased Settings window size** from 600x550 to 720x600 for better content visibility
- Enhanced notification permission handling with proper authorization checks

### Fixed

#### Menu Bar Icon Visibility
- **Appearance adaptation** - Menu bar icon now properly adapts to light/dark mode and wallpaper changes
  - Icon outline and "Claude" text now render in appropriate colors (black on light, white on dark)
  - Keeps colored progress indicator (green/orange/red) for status visibility
  - Real-time updates when system appearance changes
  - No need to restart the app when switching themes

#### Notification System
- **Added UNUserNotificationCenterDelegate** to AppDelegate for proper menu bar app notification support
  - Notifications now display while the app is running (menu bar apps are always "foreground")
  - Implemented `willPresent` delegate method to show banners and sounds
  - Set notification center delegate on app launch
- **Fixed notification delivery** - Notifications now properly appear on screen instead of being silently suppressed

### Technical Improvements
- Added appearance change observer using KVO on `effectiveAppearance`
- Proper notification authorization status checking before sending alerts
- Clean error handling for auto-start session initialization
- Production-ready code with debug logging removed

---

## [1.0.0] - 2025-12-13

### Added
- Initial release
- Real-time Claude usage monitoring (session, weekly, and Opus-specific)
- Menu bar integration with battery-style progress indicator
- Smart notifications at usage thresholds (75%, 90%, 95%)
- Session reset notifications
- Setup wizard for first-run configuration
- Secure session key storage with restricted permissions (0600)
- Auto-refresh with configurable intervals (5-120 seconds)
- Settings interface for API, General, Notifications, and About sections
- Detailed usage dashboard with countdown timers
- Support for macOS 14.0+ (Sonoma and later)

[3.1.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v3.0.3...v3.1.0
[3.0.3]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v3.0.2...v3.0.3
[3.0.2]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v3.0.1...v3.0.2
[3.0.1]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v3.0.0...v3.0.1
[3.0.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v2.3.0...v3.0.0
[2.3.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v2.2.3...v2.3.0
[2.2.3]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v2.2.2...v2.2.3
[2.2.2]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v2.2.1...v2.2.2
[2.2.1]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v2.2.0...v2.2.1
[2.2.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v2.1.2...v2.2.0
[2.1.2]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v2.1.1...v2.1.2
[2.1.1]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v2.1.0...v2.1.1
[2.1.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v1.6.2...v2.0.0
[1.6.2]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v1.6.1...v1.6.2
[1.6.1]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v1.5.0...v1.6.0
[1.5.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/hamed-elfayome/Claude-Usage-Tracker/releases/tag/v1.0.0
