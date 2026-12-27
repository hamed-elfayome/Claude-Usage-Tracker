# QwenCloud Token Plan

Choose **QwenCloud** as the provider to track the monthly quota of a QwenCloud Token Plan.

## What is supported

- **Token Plan, Individual edition, international site** (`home.qwencloud.com`, region `ap-southeast-1`).
- Not supported yet: the mainland China site (`bailian.console.aliyun.com`) and the Team edition. The app only talks to the international endpoints and has not been tried with those accounts.
- One account. QwenCloud has a single profile and no profile switcher.

The `sk-sp-…` API key you use for inference cannot read your quota, so the app does not ask for it.

## Signing in

1. Open **Settings → QwenCloud Account**, or pick **QwenCloud** in the setup wizard.
2. Click **Sign in with Alibaba Cloud**. Your default browser opens Alibaba Cloud's sign-in page.
3. Sign in with the account that holds your Token Plan. The browser then shows "Signed in to QwenCloud" and you can close the tab.

The app uses the same sign-in as Alibaba's official `bailian` CLI: OAuth with PKCE and a one-time listener on `127.0.0.1` that receives the browser's redirect. You don't need to install the CLI. The sign-in times out after two minutes, and **Cancel** stops it.

The app stores only the OAuth refresh token, in the macOS Keychain. It keeps the short-lived tokens built from it (OAuth access token, temporary STS keys, the gateway token) in memory. Alibaba replaces the refresh token on every refresh, so the app saves each new one straight away.

**Sign out** deletes the stored token and asks Alibaba to revoke it, with the same request the CLI sends. If that request fails, the token is still deleted from the Mac.

## What is shown

- **Monthly bar**: the share of this month's credits you have used, with the reset time. Under the bar: "78,855 of 80,000 credits left" (or "used", following your used/remaining setting). The Token Plan has one monthly window (since September 2026), so there is no 5-hour session bar. Pace and time markers use the real length of your subscription month.
- **Plan**: your tier (Lite, Essential, Standard or Pro).
- **Credit Packs**: the credits left in add-on packs, shown only if you have any.
- **Test connection** in Settings shows the plan, status and days left, credits used of the monthly total, the reset time and any Credit Pack balance.

Accounts still on the old 5-hour and weekly windows show those as the session and weekly bars instead.

The usage figure is live: it changes within minutes of use.

## When the sign-in expires

The app refreshes its tokens on its own. If Alibaba stops accepting the refresh token, the app shows **QwenCloud sign-in expired**. Sign in again under **Settings → QwenCloud Account**.

QwenCloud has no status page the app can read, so the popover shows no service status for it.

## How it works

| Step | Request |
|---|---|
| Sign-in | `signin.alibabacloud.com/oauth2/v1/auth` (PKCE), then `POST oauth.alibabacloud.com/v1/token` |
| Refresh | `POST oauth.alibabacloud.com/v1/token`, `grant_type=refresh_token` (the refresh token rotates) |
| STS keys | `POST oauth.alibabacloud.com/v1/exchange` with the OAuth access token |
| Gateway token | `GenerateCLIAccessToken` (ModelStudio `2026-02-10`), signed with ACS3-HMAC-SHA256 |
| Usage | `POST bailian-singapore-cs.alibabacloud.com/cli/api.json`, APIs `…/tokenplan/personal/api/v2/{usage,subscription,quota-config,addon/list}` |

Only the usage call is required. Subscription, quota config and Credit Packs are fetched alongside it, and if one fails its row is hidden. When the gateway reports `NotLogined`, the app rebuilds the token chain once and retries. The code is in `Claude Usage/Shared/Services/Providers/QwenCloud/`.
