# Profiles

A profile is one account of one provider (Claude or OpenAI Codex): its credentials, its notifications and its usage history. Each provider has its own profiles and its own **active profile**, so switching your Claude profile never changes your Codex profile.

## Create and switch

1. **Settings → Manage Profiles → Create New Profile**, and choose the provider. It gets a generated name you can change.
2. In the Settings sidebar, pick the profile under its provider and add credentials under **Claude.ai**, **API Console**, **CLI Account** or **Codex Account**. Picking a profile there only selects it for editing.
3. Switch a provider's active profile from the popover's dropdown (it lists only that provider's profiles), from **Set as active** in the sidebar's context menu, or in Manage Profiles.

The menu bar appearance belongs to the provider; each profile keeps its own refresh interval, auto-start setting, spend target and notification thresholds.

How many profiles a provider allows depends on the provider. Claude profiles switch Claude Code's login. Codex profiles only change which account's usage is shown. A provider with a single global login allows one profile.

## One provider or all of them in the menu bar

With **Show Multiple Profiles** off, the menu bar shows the **primary provider's** active profile (choose it in Manage Profiles; Claude by default). The popover lists every other provider below it, each with its own profile switcher, and all of them refresh in the background at their own intervals.

**Manage Profiles → Show Multiple Profiles** puts one item per selected provider in the menu bar, each showing that provider's active profile. Click an item to open that provider's numbers, with its profile switcher at the top.

In this mode you choose one compact style for all items (rings, bar, percentage or dot).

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

Adding another provider is documented in [ADDING_A_PROVIDER.md](ADDING_A_PROVIDER.md).
