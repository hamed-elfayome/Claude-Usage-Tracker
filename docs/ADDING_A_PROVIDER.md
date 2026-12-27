# Adding a Usage Provider

Every provider lives behind one seam: `ProviderRegistry`. UI and services
never check `provider == .something` — they read **capability flags** from the
provider's `ProviderDescriptor`, and they fetch through the provider's
`UsageProviderService`. Adding a provider is therefore an additive checklist;
no core files (`MenuBarManager`, `ProfileManager`, `PopoverContentView`,
`SetupWizardView`) should need editing.

The reference implementation is Codex:
`Shared/Services/Providers/Codex/`. For a provider that signs in through the
browser itself (OAuth + PKCE with a loopback redirect, rotating refresh token
kept in the Keychain), see QwenCloud (`Shared/Services/Providers/QwenCloud/`). For a provider read through its own CLI
instead of an HTTP API, see Antigravity (`Shared/Services/Providers/Antigravity/`):
a bounded subprocess runner, a binary locator, and one cached fetch shared by
every profile of a single-login CLI.

## Data model contract

Usage maps onto `ClaudeUsage` (percentages + reset dates are the common
denominator every provider has):

- primary/short window → `sessionPercentage` / `sessionResetTime`
- secondary/long window → `weeklyPercentage` / `weeklyResetTime`
- no token counts? leave `*TokensUsed`/`*Limit` at **0** — the UI hides
  token-based rows, the icon falls back to percentages, and history/CSV
  suppress token columns via the `tokenCounts` capability
- plan / credits (if reported) → `planType`, `creditsBalance`, `creditsUnlimited`
- long window that is not a week (e.g. QwenCloud's subscription month) →
  set `weeklyWindowLength` to its length in seconds so pace and time
  markers are right, and set the descriptor's `longWindow` to `.monthly`
  (its `secondaryWindowLabelKey` names the popover bar; weekly providers
  use `.weekly`)
- no short (5-hour) window? set the `sessionWindow` capability to `false`
  so Settings hide the Session metric, the Session Reset alert and the
  session line in History

## Checklist

1. **Enum case** — add to `Provider` (`Shared/Models/Provider.swift`).
   The raw value is persisted in `profiles_v3`; never rename it. Older app
   versions decode unknown values as `.anthropic` by design.

2. **Folder** — `Shared/Services/Providers/<Name>/` containing:
   - `<Name>AuthService.swift` — credential discovery (config file, keychain,
     env), refresh, and persistence. If tokens rotate, write refreshed tokens
     back to wherever the CLI/tool expects them (atomic temp-file + rename,
     preserve unknown JSON keys — see `CodexAuthService.writeBackToAuthFile`).
   - `<Name>APIService.swift` (+ `+Types.swift`) — fetch + **tolerant** DTOs
     (per-field `try?` decoding; a new server field must never fail the whole
     response) + mapping to `ClaudeUsage`.
   - `<Name>UsageProvider.swift` — conforms to `UsageProviderService`
     (`hasCredentials(for:)`, `fetchUsage(for:)`, optionally
     `fetchUsageForActiveProfile(_:)` if the active profile has a broader auth
     chain).

3. **Registry entry** — `ProviderRegistry.descriptors` (displayName, logo,
   status page URL if Statuspage-compatible — `nil` hides the status row
   rather than showing another provider's status — capability flags,
   credential sections, setup hint key) and `ProviderRegistry.service(for:)`.

4. **Capabilities** — set every `ProviderCapabilities` flag deliberately.
   `false` must cleanly hide/no-op the feature. Most new providers want
   everything `false` except maybe `credits`.

   `profileSwitching` says how the provider handles several profiles:
   - `.none`: one profile only. No switcher, no "Add profile", and
     `ProfileManager.createProfile` returns the existing profile. Choose
     this when the tool has a single global login the app cannot swap
     (the safe default).
   - `.trackingOnly`: several profiles, each with its own stored credential;
     switching only changes which account's usage is shown. CLI files are
     never written (Codex).
   - `.cliSwap`: switching rewrites the CLI's live login, and auto-switch
     at 100% session usage is allowed (Anthropic).

   Each provider keeps its own active profile
   (`ProfileManager.activeProfile(for:)`); activating a profile never
   changes another provider's.

5. **Secrets** — if the provider stores a manual credential on the profile:
   add a field to `Profile` (mirroring `codexCredentialsJSON`: excluded from
   plist encoding, included under `includeSecretsKey`), a
   `KeychainService.ProfileSecretField` case, and the hydrate/persist lines in
   `ProfileStore`.

6. **Credentials UI** — a `SettingsSection` case (`isCredential: true`, title
   + icon + description) and a view modeled on `CodexAccountView` (detect →
   manual paste → test connection). Route it in `SettingsView`'s content
   switch and list it in the descriptor's `credentialSections`.

7. **Setup wizard** — the descriptor's `setupHintKey` (the line under the
   provider card in `ProviderChoiceSetupView`), a `SetupMode` case routed in
   `SetupWizardView`, and a setup view modeled on `CodexSetupView`.

8. **Logo** — asset named per the descriptor's `logoAssetName` in
   Assets.xcassets (template rendering); the SF Symbol fallback covers the
   interim.

9. **Localization** — add the new keys to all lproj dirs under `Resources/`
   (see the "Multi-Provider / OpenAI Codex" block for the pattern).

10. **Tests** — fixture-based decode tests (missing fields, malformed fields,
    unknown enum values), auth parsing variants, and a 0-token mapping test.
    See `CodexProviderTests`.

## Rules every provider must follow

These come from real bugs; the release review checks them.

- **Never spend the quota you measure.** Read usage with a request or CLI command that runs no model turn, and guard against a CLI update turning it into a prompt (see the Antigravity breaker: a reply with model turns stops all calls until restart).
- **Run CLIs through `AntigravityProcessRunner`.** It has one deadline, escalates SIGTERM to SIGKILL, caps output and closes every pipe. Releasing a `Pipe` does not close its file descriptors (#393).
- **Stored async closures must be `@concurrent`.** A plain one needs `swift_getExtendedFunctionTypeMetadata`, which only exists from macOS 15, and crashes macOS 13/14 (#388). Check with `nm -u` on a Release build.
- **Never invent a reset time.** If the service reports none, store a placeholder and set `sessionResetKnown` / `weeklyResetKnown` to `false`; display and pace code use `knownSessionResetTime` / `knownWeeklyResetTime` (#391).
- **Windows that are neither 5 hours nor a week** (e.g. Gemini's daily quota): list them in `ClaudeUsage.quotas` with the right `UsageQuota.Window`; the popover shows those rows in place of session/weekly, with the correct pace.
- **Never write another tool's login files**, and never log tokens or CLI output that can contain an email.
- **`toolSections`** in the descriptor lists app-wide pages that belong to the provider (Anthropic's statusline and Dynamic Island); most providers leave it empty.

## What you should NOT need to touch

`MenuBarManager`, `ProfileManager`, `PopoverContentView`, `SetupWizardView`
(beyond the setup-mode routing), `UsageHistoryService`, `NotificationManager`,
`MenuBarIconRenderer`. If a change seems to require editing one of these,
the right fix is usually a new capability flag, not a provider check.
