# Profiles

A profile is one account of one provider (Claude or OpenAI Codex): its credentials, its notifications and its usage history. Each provider has its own profiles and its own **active profile**, so switching your Claude profile never changes your Codex profile.

## Create and switch

1. **Settings → Manage Profiles → Create New Profile**, and choose the provider. It gets a generated name you can change.
2. In the Settings sidebar, pick the profile under its provider and add credentials under **Claude.ai**, **API Console**, **CLI Account**, **Codex Account**, **Gemini**, **Grok**, **Antigravity Account**, **Muse Code CLI** or **QwenCloud Account**. Picking a profile there only selects it for editing.
3. Switch a provider's active profile from the popover's dropdown (it lists only that provider's profiles), from **Set as active** in the sidebar's context menu, or in Manage Profiles.

The menu bar appearance belongs to the provider; each profile keeps its own refresh interval, auto-start setting, spend target and notification thresholds.

How many profiles a provider allows depends on the provider. Claude profiles switch Claude Code's login. Codex profiles only change which account's usage is shown. A provider with a single global login allows one profile.

## One provider or all of them in the menu bar

With **Show Multiple Profiles** off, the menu bar shows the **primary provider's** active profile (choose it in Manage Profiles; Claude by default). The popover lists every other provider below it, each with its own profile switcher, and all of them refresh in the background at their own intervals.

**Manage Profiles → Show Multiple Profiles** puts one item per selected provider in the menu bar, each showing that provider's active profile. Click an item to open that provider's numbers, with its profile switcher at the top.

Turn on **Show every selected profile** to get one item per profile instead, and pick the profiles one by one: two accounts of the same provider then sit side by side, each refreshed on its own login. A setup that already showed two profiles of one provider keeps this after the update.

In this mode you choose one compact style for all items (rings, bar, percentage or dot). Turn off **Show Session Usage** to show only each item's weekly value; **Show Week Usage** adds the weekly value next to the session one.

## Profile icon

Each profile has an icon. It shows in the centre of its menu bar ring (with **Show profile label** off), under its compact dot (with the label on), and in the popover. Click the icon next to the profile's name in **Manage Profiles** to choose:

- **Initial letter** (the default): the first letter of the profile name, as in earlier versions.
- **Provider logo**: the Claude or OpenAI mark.
- **A symbol**: work, home, leisure, study, school, side project, personal, favourite, fast, nature, travel, team, client or code.

The provider logos come from [Simple Icons](https://simpleicons.org) (CC0). The marks are trademarks of their owners and only identify the service.

## Claude Code follows the active profile

Under **CLI Account**, **Sync from Claude Code** copies the login Claude Code is using into the profile. From then on, switching to that profile switches Claude Code's login too.

If a profile's saved login can no longer be refreshed, the switch is cancelled and your current login is left alone, so running Claude Code sessions are not logged out. Run `/login` in Claude Code with that account and switch again.

## Auto-switch

**Manage Profiles → Auto-Switch Profile** moves to the next Claude profile with room when the active one reaches its session limit. It never moves to another provider. The next-profile shortcut cycles the primary provider's profiles.

## Terminal launchers

To run different Claude Code accounts side by side:

1. On the profile, **Settings → General → Install Launcher**.
2. Run `claude-<profile>` in a terminal. It opens Claude Code with that profile's own config directory; sign in once with `/login`.
3. The app notices the new login and links it to the profile. Usage tracking follows that account from then on.

Plain `claude` keeps following the active profile, with one exception. Switching to a profile that has its own launcher login leaves plain `claude` signed in as it was: copying that login across would put one sign-in in two places, and whichever Claude Code refreshed it second would be logged out. Use the profile's `claude-<profile>` command for that account.

Removing a launcher never deletes its login.

## OpenAI Codex profiles

When you create a profile, choose **OpenAI Codex** as its provider to track Codex limits in the same menu bar.

- It reads your existing `~/.codex/auth.json`, or credentials you paste under **Codex Account**.
- Codex's 5-hour and weekly windows appear as the session and weekly rows.
- Codex Pro has no 5-hour limit, so those profiles show the week only.
- Claude-only features (statusline, auto-start, Dynamic Island) are hidden for Codex profiles.

## Google Antigravity profiles

Choose **Google Antigravity** as the provider to track Antigravity quota.

- You need the Antigravity CLI (`agy`) installed and signed in: run `agy` once in a terminal.
- The app runs `agy --print /usage`, which uses no tokens and no model turn, and reads the remaining quota from its output. It stores no Google credential.
- Antigravity models share limits per group. The popover lists every group's windows, starting with the group the menu bar shows. Pick that group under **Antigravity Account** → **Menu Bar Quota**:
  - **Claude & GPT models** (the default): the 5-hour window as the session metric and the weekly window as the week metric.
  - **Gemini models**: the weekly window only, unless your plan also has a Gemini 5-hour window.
- The same group drives notifications, history and widgets.
- A window nobody has used yet shows no reset time in the popover, because it has no reset running.
- `agy` has one Google login, so every Antigravity profile shows that same account. Several Antigravity profiles share one `agy` call per refresh.
- `agy` is found in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` or your login shell's `PATH`. Set `AGY_BIN` to point at a different binary.
- Antigravity has no status page the app can read, so the popover shows no service status for these profiles.
- The Antigravity logo is the mark from Google's [antigravity.google](https://antigravity.google) site icon, drawn in one colour. It is Google's trademark and only identifies the service.

## Gemini profiles

Choose **Gemini** as the provider to track the Gemini CLI's daily quota for each model.

- Install the [Gemini CLI](https://github.com/google-gemini/gemini-cli), run `gemini` and choose **Login with Google**. The app uses that login (`~/.gemini/oauth_creds.json`, or `$GEMINI_CLI_HOME/.gemini`).
- It reads the quota the way the CLI's `/stats` does: two read-only requests to Google's Code Assist service. No prompt is sent and no quota is used.
- When the saved access token has expired, the app refreshes it with the OAuth client of the gemini-cli installed on your Mac and keeps the new token in memory. The CLI's login file is never changed. If the app can't find an installed gemini-cli, run `gemini` once to refresh the login.
- The popover lists every model with its daily quota, reset time and pace. The menu bar shows the most-used model.
- Works with Gemini Code Assist Standard and Enterprise and with Google Workspace accounts. If Google reports that an account isn't served through the Gemini CLI (this can be the case for personal, AI Pro and Ultra accounts), the app says so, and an **Antigravity** profile reports Gemini model quota instead.
- API-key and Vertex AI setups of the Gemini CLI have no quota to read and aren't supported.
- The Gemini CLI has one Google login per Mac, so every Gemini profile shows that account.

## SuperGrok profiles

Choose **Grok** as the provider to track a SuperGrok weekly quota.

- You need Grok Build (the `grok` CLI) installed and signed in. The app asks the CLI for its billing data over its local protocol; this starts no prompt and uses no tokens. It never reads or stores the CLI token.
- Each Grok profile has its own Grok home directory (`GROK_HOME`). The first one uses the CLI's default; for another account, enter a different directory when you create the profile, then run `grok login` with `GROK_HOME` set to it. Two profiles can't share a directory, and a profile's directory can't change after setup.
- SuperGrok reports a weekly quota only, so these profiles show the weekly value alone. A failed refresh keeps the last reading.
- Grok has no status page the app can read, so the popover shows no service status for these profiles.

## QwenCloud profiles

Choose **QwenCloud** as the provider to track a QwenCloud Token Plan (Individual edition, international site). Sign in once with your Alibaba Cloud account in the browser. The popover shows one monthly bar, your plan, and any Credit Pack balance. QwenCloud has a single profile. Details: [providers/qwencloud.md](providers/qwencloud.md).

Adding another provider is documented in [ADDING_A_PROVIDER.md](ADDING_A_PROVIDER.md).
