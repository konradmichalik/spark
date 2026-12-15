<div align="center">

<img src="assets/spark-logo.png" width="128" alt="">

# Spark

A native macOS menu bar app that shows your Claude Code usage at a glance, color-coded, always visible, zero friction.<br>
Learn more at <a href="https://konradmichalik.github.io/spark/">konradmichalik.github.io/spark</a>

<p>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-6.0-orange" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="License">
</p>

</div>

---

## ✨ Features

- **Usage ring** in the menu bar: twelve dots that fill with current usage, in ink until your warning threshold, then ochre, then red at the critical one
- **Plan and sign-in path** (Pro, Max, Team, etc.) in the tooltip of each provider tab
- **Session, Weekly, Sonnet, Opus & Fable usage** as dot bars or rings with countdown timers to the next reset, a time marker showing whether you're tracking ahead of or behind an even-pace budget, and a pay-as-you-go extra-usage line when you exceed plan limits
- **Session projection** that estimates whether you'll hit the limit before the reset window closes, plus a live **burn rate** (fresh tokens per minute over the last 15 minutes, read from your local transcripts) that reacts before the next API poll
- **Usage history** as dot columns: **Limits** (session as dots, week as a red line, selectable 1h–30d) and **Volume** (daily tokens from permanent history, 7d/30d), both with hover tooltips
- **Stats for any period** (Today / 7d / 30d / All): message count, session count, token totals, local per-model (Sonnet/Opus/Fable) attribution, and a collapsible **Top Projects** breakdown by token volume, plus the optional API cost estimate for the period and per project and how many times the plan price it is worth
- **Active Sessions**: see which Claude Code sessions have had activity in the last 5 minutes, by project
- **Usage Report** window, switchable between week and calendar-month view and navigable back one period at a time: tokens, the change against the period before (a month still running against the same days of the month before) with the average per active day, an optional API cost estimate (off by default, see Settings), a pace graph with each day's session peak as dot columns and the week as a line, a dotted activity calendar of the days with use, the average per weekday for a month, a Claude | Codex | Antigravity | All filter for the whole report when more than one provider counts, each model's share, a cache hit rate warning when caching breaks, and top projects and top sessions that expand with "Show more"
- **Antigravity statistics** _(automatic when available)_: local Antigravity CLI (`agy`) sessions that carry token counts add a tab and report filter. Its plan limits come from the CLI's own `agy usage` command (1.5.22+), which Spark starts while the popover is open. Spark never reads the sign-in and never contacts Google itself
- **Claude and Codex service status** pulled from `status.claude.com` and the Codex components of `status.openai.com`, surfacing only when there's an active incident
- **Native notifications** for warning thresholds, critical levels, limit resets, and service incidents, titled by provider and window (`Claude · Session at 78%`), with a dot ring in the state's colour and one Notification Center thread per provider. A click opens the popover on that provider's tab
- **Smart refresh** that reacts to your actual Claude Code activity: watches your transcripts directly and snaps back to active polling the moment you start working, instead of waiting for the next scheduled check
- **Codex usage** _(automatic when available)_: if the [Codex CLI](https://github.com/openai/codex) is signed in with ChatGPT, a Claude | Codex switch appears in the popover with Codex's plan limits, credits and local session stats, and the menu bar shows the provider of the selected tab
- **Menu bar ring**: twelve dots that fill with usage, as a ring alone or with the provider logo in front
- **Auto-connect** via Claude Code CLI credentials from macOS Keychain
- **Data export** _(opt-in)_: write live usage state to a local JSON file for external consumers such as a Stream Deck plugin, enabled in **Settings → General**
- **URL scheme**: `open spark://show` opens the popover, for tools that cannot click the menu bar, and `?view=<id>` picks the view (on macOS 27 only while the popover is open, see [usage](docs/usage.md#url-scheme))

## 🔥 Installation

### Homebrew

<a href="https://github.com/konradmichalik/homebrew-tap"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fkonradmichalik.github.io%2Fhomebrew-tap%2Fbadges%2Fspark-version.json&style=flat-square&logo=homebrew" alt="Homebrew version"></a>
<a href="https://github.com/konradmichalik/homebrew-tap"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fkonradmichalik.github.io%2Fhomebrew-tap%2Fbadges%2Fspark-downloads.json&style=flat-square&logo=homebrew" alt="Homebrew downloads"></a>

```bash
brew tap konradmichalik/tap
brew install spark
```

### Update

```bash
brew upgrade --cask konradmichalik/tap/spark
```

### Requirements

- macOS 14.0 (Sonoma) or later
- [Claude Code CLI](https://docs.anthropic.com/en/docs/claude-code) installed and authenticated

## ⚙️ Configuration

Spark auto-detects your Claude Code credentials on first launch. If the connection doesn't happen automatically:

1. Click the menu bar icon to open the popover
1. Go to **Settings → Connections**
1. Click **Load from keychain** on the Claude Code card

If you haven't authenticated with Claude Code yet:

```bash
claude auth login
```

> [!TIP]
> After a successful `claude auth login`, Spark picks up the credentials automatically on the next refresh. No restart needed.

<!-- -->

> [!NOTE]
> Spark reads the OAuth token stored by Claude Code CLI in the macOS Keychain through `/usr/bin/security`, the tool Claude Code itself uses to write it: no browser session cookies, no web scraping, no extra setup beyond a working `claude auth login`. macOS should not ask for your login password when Claude Code renews its sign-in. Spark never refreshes the token itself, so it cannot sign Claude Code out. A long-lived token from `claude setup-token` (**Settings → Connections**) is kept in Spark's own Keychain entry. After an update macOS may lock it, and Spark then offers **Unlock keychain** instead of showing a password dialog at launch.

### Codex

Codex needs no setup in Spark. Once `codex login` has stored a ChatGPT sign-in in `~/.codex/auth.json` (or `$CODEX_HOME/auth.json`), Spark shows Codex next to Claude. The menu bar shows the provider of the popover tab you opened last. Turn Codex off with the switch on its card under **Settings → Connections**.

> [!NOTE]
> Spark only reads `auth.json` and never refreshes or rewrites the Codex token, so it cannot sign the CLI out. Not supported yet: sign-ins stored in the Keychain (`cli_auth_credentials_store = keyring`) and a `CODEX_HOME` set only in your shell profile (apps started from Finder or as a login item don't see it, so Spark falls back to `~/.codex`).

## 🐛 Troubleshooting

**No data / "Not connected" state**
Run `claude auth login` to ensure valid credentials exist, then use **Settings → Connections → Load from keychain**.

**Usage figures look stale**
Check the refresh mode in **Settings → General**. In Smart mode, the interval can stretch to 30 min during idle periods. Switch to a fixed interval if you need more frequent updates.

**No Codex tab**
Run `codex login` and sign in with ChatGPT (API-key sign-ins have no plan limits to show), then use **Check again** on the Codex card under **Settings → Connections**.

## 🧑‍💻 Contributing

Please have a look at [`CONTRIBUTING.md`](CONTRIBUTING.md).

## 💎 Credits

Icons by [Tabler Icons](https://tabler.io/icons), licensed under the MIT License.

Bundles the [Doto](https://fonts.google.com/specimen/Doto) font by The Doto Project Authors, licensed under the SIL Open Font License 1.1.

## ⭐ License

This project is licensed under [MIT](LICENSE).
