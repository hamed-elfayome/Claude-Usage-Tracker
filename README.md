<div align="center">
  <a href="mailto:hamedelfayome@gmail.com?subject=Claude%20Usage%20Tracker%20%E2%80%94%20Sponsorship"><img src="https://claudetracker.com/asset/sponsor.svg" alt="Sponsor slot available — get in touch: hamedelfayome@gmail.com" height="44"></a>
</div>

<br>

<div align="center">
  <a href="https://github.com/hamed-elfayome/claude-telegram"><img src=".github/claude-telegram.svg" alt="New: total control of Claude Code from your phone, via Telegram. Live screen, any key, every slash command, all sessions. Open source. Get it." width="720"></a>
</div>

<br>

<div align="center">
  <a href="https://claudetracker.com/#fleet"><img src="https://claudetracker.com/map.svg" alt="Claude Usage Tracker — a native macOS menu bar app for real-time monitoring of AI coding usage limits: Claude, OpenAI Codex, Google Gemini and xAI Grok. Live worldwide distribution map." width="100%"></a>

  <a href="https://claudetracker.com"><img src="https://claudetracker.com/asset/languages.svg?list=English%2CEspa%C3%B1ol%2CFran%C3%A7ais%2CDeutsch%2CItaliano%2CPortugu%C3%AAs%2CPortugu%C3%AAs%20(BR)%2C%E6%97%A5%E6%9C%AC%E8%AA%9E%2C%ED%95%9C%EA%B5%AD%EC%96%B4%2C%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87%2C%E7%B9%81%E9%AB%94%E4%B8%AD%E6%96%87%2CT%C3%BCrk%C3%A7e%2C%D0%A3%D0%BA%D1%80%D0%B0%D1%97%D0%BD%D1%81%D1%8C%D0%BA%D0%B0%2C%D0%A0%D1%83%D1%81%D1%81%D0%BA%D0%B8%D0%B9%2CTi%E1%BA%BFng%20Vi%E1%BB%87t%2C%D9%81%D8%A7%D8%B1%D8%B3%DB%8C" alt="Localized in 16 languages" width="100%"></a>

  <br>

  <a href="https://github.com/hamed-elfayome/Claude-Usage-Tracker/releases/latest/download/Claude-Usage.zip"><img src="https://claudetracker.com/asset/download.svg" alt="Download for macOS — latest release, ~6 MB, signed &amp; notarized" height="78"></a>

  <br>

  <a href="https://www.buymeacoffee.com/hamedelfayome"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="54"></a>

  <img src="https://claudetracker.com/asset/specs.svg?items=macOS%2013.0%2B%20(Ventura)%2C~6%20MB%2CNative%20Swift%20%2F%20SwiftUI%2COfficially%20Signed" alt="macOS 13.0+ (Ventura) · ~6 MB · Native Swift/SwiftUI · Officially Signed" height="40" align="middle"> 
  <a href="https://claudetracker.com"><img src="https://claudetracker.com/asset/website.svg" alt="claudetracker.com — live stats &amp; install" height="30" hspace="4" align="middle"></a>

</div>

---

**Claude Usage Tracker** is a native macOS menu bar app that shows how much of your AI coding limits you have used, and when they reset. It started with Claude and now tracks **Claude, OpenAI Codex, Google Gemini and xAI Grok** (plus Google Antigravity and Meta Muse Code), for as many accounts as you have, side by side if you like.

<div align="center">
  <img src=".github/settings.gif" alt="A walkthrough of the settings window" width="600">
  <img src=".github/icon.jpg" alt="Menu bar icon" height="180">
  <img src=".github/popover.png" alt="Usage popover" width="200">
</div>

## Supported services

| Service | What it tracks | Where the app reads it |
|---|---|---|
| **Claude** (claude.ai, Claude Code) | 5-hour session, weekly limit, per-model weekly limits (Fable, Opus, Sonnet, Design), extra usage, Enterprise monthly spend and spend limit, API Console billing | Your Claude Code login, a claude.ai sign-in, or a session key |
| **OpenAI Codex** | 5-hour and weekly windows, plan, credits (Codex Pro shows the week only) | The Codex CLI login (`~/.codex/auth.json`) |
| **Google Gemini** | Daily quota for each Gemini model | The Gemini CLI's Google login; Code Assist Standard / Enterprise and Workspace accounts |
| **xAI Grok** (SuperGrok) | Weekly quota, several accounts with one Grok home each | The signed-in Grok CLI |
| **Google Antigravity** | Claude & GPT and Gemini model groups (5-hour and weekly) | The signed-in `agy` CLI |
| **Meta Muse Code** | 5-hour window and weekly allowance | The signed-in `muse` CLI |

None of these reads spends quota: the app never sends a prompt, and CLI logins are read, not copied. If Google doesn't serve your account through the Gemini CLI (this can be the case for personal, AI Pro and Ultra accounts), an Antigravity profile reports Gemini model quota too.

## Install

**Homebrew** (recommended)

```bash
brew install --cask hamed-elfayome/claude-usage/claude-usage-tracker
```

**Direct download:** get [Claude-Usage.zip](https://github.com/hamed-elfayome/Claude-Usage-Tracker/releases/latest/download/Claude-Usage.zip), unzip it, and drag `Claude Usage.app` to Applications.

**Nix:** `nix-shell -p claude-usage-tracker`, or add `claude-usage-tracker` to `home.packages`.

**From source:** clone the repository, open `Claude Usage.xcodeproj` in Xcode, and run.

The app is signed and notarized, needs macOS 13 (Ventura) or later, and updates itself (Settings → Updates). Desktop widgets need macOS 14.

## Get started

On first launch the setup wizard asks which service to track. Pick one and follow the step it shows:

| You use | Do this |
|---|---|
| [Claude Code](https://claude.com/claude-code), logged in | Choose Anthropic. The app finds the login on its own. |
| A claude.ai account | Settings → Claude.ai → **Sign in to Claude.ai**, then pick your organization (or paste a session key under **Advanced**). |
| Codex CLI | Choose OpenAI Codex. It reads the Codex login. |
| Gemini CLI | Run `gemini`, choose *Login with Google*, then choose Gemini. |
| Grok CLI | Sign in with `grok login`, then choose Grok. |
| Antigravity or Muse Code | Sign in to the CLI (`agy` / `muse login`), then choose it. |

Add more accounts or services any time in **Settings → Manage Profiles**. Click the menu bar icon to see your numbers. The [setup guide](docs/setup.md) and [profiles guide](docs/profiles.md) cover every path step by step.

## What it does

**Tracks every limit**
- Session, weekly, daily and per-model limits, with the reset time for each, and nothing invented: a reset the service doesn't report shows as unknown
- Extra usage, Enterprise month-to-date spend against your organization's limit, and API Console spend with a daily chart and per-key breakdown
- Plans with no 5-hour limit (Claude Ultra, Codex Pro, Grok) show their weekly number first
- History charts for session, weekly and billing data

**Tells you if you're on pace**
- A time marker on every bar: how far through the window you are, coloured by projected pace
- How far ahead of or under pace you are, in time ("1h 20m ahead of pace")
- Optional working hours and days, so pace counts only the time you actually work, and weekends can be left out
- A **Limiting Quota** metric that shows whichever limit will stop you first

**Shows it where you look**
- Menu bar icon in five styles, one icon per metric or one per account, with the number inside the ring or the time beside the battery if you like
- **Multi-Provider Display**: one item per service, or every selected profile side by side (two Claude accounts at once)
- An icon per profile: its initial, the service's logo, or one of 14 symbols
- Popover with every limit, a profile switcher per service, the service's status page, and model rows you can hide
- Six desktop widgets, small to extra large, each following a profile or a service
- Used or remaining percentages, three colour modes, sharp on Retina whatever display is main, 16 languages

**Handles several accounts**
- Unlimited profiles; each service keeps its own active profile, so switching Claude accounts leaves Codex alone
- Switching a Claude profile switches your Claude Code login with it, and a profile whose saved login expired can still be switched to and re-linked
- Auto-switch to the next profile of the same service when one runs out
- `claude-<profile>` terminal commands that always open a given account

**Works with Claude Code**
- A terminal statusline: directory, branch, model and live reasoning effort, context, usage, pace, reset time, prompt-cache hit rate, Fable and weekly usage
- Dynamic Island (beta): what Claude Code is doing, at the notch
- Keep Awake: stops the Mac sleeping while Claude Code works

**Looks after itself**
- Notifications at 75%, 90%, 95% and thresholds you add
- Auto-start a new session when the last one resets
- Global keyboard shortcuts, launch at login, headless Macs supported
- Lost the menu bar icon? Open the app again from Finder or Spotlight and Settings opens

## Guides

| Guide | What's in it |
|---|---|
| [Setup](docs/setup.md) | Signing in to Claude three ways, API Console billing, where settings live |
| [Profiles](docs/profiles.md) | Several accounts and services, Multi-Provider Display, profile icons, Codex, Gemini, Grok, Antigravity, Muse and QwenCloud profiles, terminal launchers |
| [Claude Code](docs/claude-code.md) | Statusline setup and components, Dynamic Island, Keep Awake |
| [Widgets](docs/widgets.md) | The six desktop widgets and how to pick a profile |
| [Troubleshooting](docs/troubleshooting.md) | Sign-in errors, missing icon, statusline problems |
| [Adding a provider](docs/ADDING_A_PROVIDER.md) | For contributors: how providers plug in |

## What's new

- **v3.5.0**: **Google Gemini** (daily quota per model, from the Gemini CLI login), **xAI Grok** (#368), **Google Antigravity** (#378) and **Meta Muse Code** (#390) providers; **one active profile per service** with Multi-Provider Display (#382), keeping side-by-side profiles for people who track two accounts; **working hours and the Limiting Quota metric** (#383); **profile icons** (#381); monthly spend limits (#372); live reasoning effort in the statusline (#376); pace distance in the popover (#306); hideable model rows (#247); Russian localization (#369) — 16 languages. Fixes: reset times after claude.ai's format change (#391), Settings crash on macOS 13/14 (#388), memory growth on signed builds (#366), leaked pipes (#393), white popover on macOS 26 (#384), blurry menu bar on mixed displays (#374), profile-switch crash and dead-login dead end (#386, #363). Thanks to 10 community contributors.

- **v3.4.0 (2026-11-13)**: desktop widgets, Keep Awake, macOS 13 support, Fable weekly metric, weekends out of weekly pace, Enterprise monthly spend, prompt-cache hit rate, and a long list of sign-in and stability fixes; Persian localization.

Earlier releases are in the [changelog](CHANGELOG.md).

## Privacy and security

- Credentials the app stores are kept in the macOS Keychain, never in plain files. CLI logins (Codex, Gemini, Grok, Antigravity, Muse) stay where the CLI keeps them; the app reads them and never rewrites them.
- Usage data stays on your Mac. There is no account and no cloud sync.
- The app only contacts the services you track, over HTTPS: claude.ai and Anthropic's API, OpenAI's Codex usage endpoint, Google's Code Assist quota endpoint (and Google's OAuth token endpoint to refresh an expired Gemini CLI token), and each tracked service's public status page. Grok, Antigravity and Muse are read through their own CLIs.
- It sends one anonymous heartbeat a day containing the app version, and nothing else.
- The sponsor placement in Settings reads a small JSON file from claudetracker.com, at most every 6 hours, with no cookies or identifiers.
- Updates are delivered over HTTPS and verified by signature.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Contributing

Pull requests are welcome. For a larger change, open an issue first so we can agree on the approach. [CONTRIBUTING.md](CONTRIBUTING.md) has the setup, the localization requirement and the conventions.

<img src="https://contrib.rocks/image?repo=hamed-elfayome/Claude-Usage-Tracker" alt="Contributors" height="30px" />

### Special Thanks

A huge thank you to everyone who contributed code, translations, bug reports, and pull requests. Your effort makes this project possible:

<a href="https://github.com/novastate"><img src="https://github.com/novastate.png" width="40" height="40" alt="novastate" title="novastate"></a>
<a href="https://github.com/heathdutton"><img src="https://github.com/heathdutton.png" width="40" height="40" alt="heathdutton" title="heathdutton"></a>
<a href="https://github.com/tsvikas"><img src="https://github.com/tsvikas.png" width="40" height="40" alt="tsvikas" title="tsvikas"></a>
<a href="https://github.com/kynoptic"><img src="https://github.com/kynoptic.png" width="40" height="40" alt="kynoptic" title="kynoptic"></a>
<a href="https://github.com/bezlant"><img src="https://github.com/bezlant.png" width="40" height="40" alt="bezlant" title="bezlant"></a>
<a href="https://github.com/trickart"><img src="https://github.com/trickart.png" width="40" height="40" alt="trickart" title="trickart"></a>
<a href="https://github.com/Ali-Aldahmani"><img src="https://github.com/Ali-Aldahmani.png" width="40" height="40" alt="Ali-Aldahmani" title="Ali-Aldahmani"></a>
<a href="https://github.com/cuvitx"><img src="https://github.com/cuvitx.png" width="40" height="40" alt="cuvitx" title="cuvitx"></a>
<a href="https://github.com/fratrik"><img src="https://github.com/fratrik.png" width="40" height="40" alt="fratrik" title="fratrik"></a>
<a href="https://github.com/HipHoff"><img src="https://github.com/HipHoff.png" width="40" height="40" alt="HipHoff" title="HipHoff"></a>
<a href="https://github.com/thetoaster"><img src="https://github.com/thetoaster.png" width="40" height="40" alt="thetoaster" title="thetoaster"></a>
<a href="https://github.com/ChristianWolfJohannsen"><img src="https://github.com/ChristianWolfJohannsen.png" width="40" height="40" alt="ChristianWolfJohannsen" title="ChristianWolfJohannsen"></a>
<a href="https://github.com/thraizz"><img src="https://github.com/thraizz.png" width="40" height="40" alt="thraizz" title="thraizz"></a>
<a href="https://github.com/omrilotan"><img src="https://github.com/omrilotan.png" width="40" height="40" alt="omrilotan" title="omrilotan"></a>
<a href="https://github.com/paderinandrey"><img src="https://github.com/paderinandrey.png" width="40" height="40" alt="paderinandrey" title="paderinandrey"></a>
<a href="https://github.com/polosok-net"><img src="https://github.com/polosok-net.png" width="40" height="40" alt="polosok-net" title="polosok-net"></a>
<a href="https://github.com/dp-p"><img src="https://github.com/dp-p.png" width="40" height="40" alt="dp-p" title="dp-p"></a>
<a href="https://github.com/Jan-Pleva"><img src="https://github.com/Jan-Pleva.png" width="40" height="40" alt="Jan-Pleva" title="Jan-Pleva"></a>

## License

MIT. See [LICENSE](LICENSE).

This application is not affiliated with, endorsed by, or sponsored by Anthropic PBC, OpenAI, Google, xAI or Meta. Claude is a trademark of Anthropic PBC; Codex of OpenAI; Gemini and Antigravity of Google; Grok of xAI; Muse of Meta. The service logos shown in the app only identify the service. This is an independent third-party tool created for personal usage monitoring.

This project is developed with AI-assisted workflows, primarily Claude Code.

---

<div align="center">
  <sub>Built for people who code with AI</sub>
</div>
