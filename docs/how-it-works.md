# How Spark works

Spark queries `api.anthropic.com/api/oauth/usage` using the OAuth token Claude Code CLI stores in the macOS Keychain. `KeychainService` reads it through `/usr/bin/security` with a 5 second timeout, because Claude Code rewrites the item with that tool and only it is trusted. A failed read counts as not connected, and Spark keeps no copy of the token. Account tier info (Pro, Max, Team, etc.) comes from the same entry and is cached in `UserDefaults`. Service status is fetched from `status.claude.com/api/v2/summary.json`. With "API Cost Estimate" enabled, the public Claude and OpenAI prices are downloaded from the LiteLLM price list on `raw.githubusercontent.com` at most once a day and cached in `pricing.json`. Only the request itself leaves the Mac, no usage data is sent. All network calls run on a background actor; the UI updates on the main thread via `ObservableObject` state.

> [!WARNING]
> Spark relies on an undocumented internal API endpoint. Anthropic may change or remove it without notice. If data stops loading after a CLI update, check for a new Spark release.

## Codex

`CodexState` runs next to `AppState` and stays inert until `CodexAuthReader` finds a ChatGPT sign-in in `$CODEX_HOME/auth.json` (default `~/.codex`). It then polls `chatgpt.com/backend-api/wham/usage`, the endpoint the Codex CLI uses for `/status`, every 5 minutes. The file is re-read before every poll and never written: Codex rotates refresh tokens, so a refresh by Spark would sign the CLI out. A 401 triggers one re-read and retry, then a "run `codex login`" prompt.

Codex service status comes from the OpenAI status page's own endpoint (`status.openai.com/proxy/status.openai.com`), not from its Statuspage-style `summary.json`, which has no incidents and a stale timestamp. Only the components of the page's Codex group and those with Codex in their name count, so an API or ChatGPT incident does not raise a Codex notice. The endpoint is undocumented: a component that is not listed as affected counts as operational, and a failed read, or an `affected_components` value of an unexpected type, shows "Status unavailable". It is polled with the usage poll, only while Codex is connected.

Codex windows are classified by length, not by position: up to 6 hours is the session window, 6 to 8 days the weekly one, anything else (the Free plan's 30-day window, per-model limits) gets its own row. `CodexUsage` maps them onto the existing `UsageData`, so the Claude rows and rings render them unchanged.

The burn rate is read against the user's own baseline: the median and 90th percentile of the active 15-minute windows of the last 14 days. For Claude it is built from the per-window tokens the transcript cache keeps for every file. For Codex it comes from a separate 14-day read of the rollout files, rebuilt at most every six hours while the overview is visible. Below 20 completed windows the fixed thresholds of 20K and 60K tokens per minute apply. The session forecast uses the API's actual session-window duration, reset time, and the recent snapshots in Codex history. The burn rate is recalculated from local rollout files over a separate 15-minute scan, regardless of the selected statistics period. Files modified before the cutoff are skipped; eligible files are read from their start to establish cumulative token baselines. Fresh input plus output is counted, cached input is excluded, and the rate refreshes every minute while the overview is visible so idle samples age out.

Each successful Codex usage update records the session and weekly limits in `~/Library/Application Support/Spark/codex-history.json`, independently of Claude history. The newest 8,640 points survive restarts (about 30 days at five-minute intervals). The shared history display setting controls the overview card; clicking it opens Codex's Limits history with ranges from one hour to 30 days. Missing windows stay absent rather than appearing as 0%. Plans with only additional limits, such as a 30-day window, have no session/week graph. Recording starts with the first successful update; earlier usage is not reconstructed from local token statistics. Codex Volume history scans local rollout files on demand, independently of the selected statistics period, and keeps a 31-day token-by-day window in memory.

Local stats come from the rollout files in `sessions/` and `archived_sessions/`. `token_count` events hold cumulative totals, so `CodexSessionStats` counts the delta between consecutive events at each event's timestamp. `input_tokens` includes cached tokens, which are split out. The current `turn_context` supplies the project working directory used to aggregate Top Projects in Statistics and in the Codex-scoped usage report.

Only sessions that leave a rollout file are counted. Codex Cloud, the desktop app on another machine and the Codex plugin for Claude Code (it starts ephemeral threads that write no rollout) use the plan limits shown from the usage endpoint, but never appear in the local stats.

> [!WARNING]
> The Codex usage endpoint is undocumented as well and has changed shape before. Decoding is lenient: unknown fields are ignored and missing windows are hidden.

## Antigravity

`AntigravityState` runs next to `AppState` and `CodexState` and stays inert until a transcript with token counts exists in `~/.gemini/antigravity-cli/brain/<conversation>/.system_generated/logs/transcript_full.jsonl`. Spark never reads the CLI's credentials or the keyring and never contacts Google itself.

The plan limits come from the CLI: `AntigravityUsageClient` runs `agy usage --output-format json` (needs agy 1.5.22 or later, older versions treat `/usage` as a billed model turn) when the popover opens, at most once a minute, with a timeout and an output cap. The CLI authenticates with its own sign-in and Spark reads only its answer: groups of buckets with `window` (`5h` or `weekly`), `remaining_fraction` and `reset_time`. The most used bucket of each window leads the overview, the rest sit under More limits. Without a successful read the provider reports no snapshot, so the menu bar falls back to Claude.

`AntigravitySessionStats` reads one JSON object per step. Only `PLANNER_RESPONSE` steps carry `input_tokens`, `cache_read_tokens` and `output_tokens`, each the step's own count with `input_tokens` excluding the cached part, so fresh tokens are input plus output. A step index counts once, and a conversation without token fields is absent rather than zero. The format is undocumented and the CLI is closed source: lines that do not decode are skipped. A transcript names no working directory, so there is no project split.

## Project structure

```text
Spark/Sources/
  App/        SparkApp.swift — entry point, menu bar controller
  Models/     Models.swift, AppState.swift, StatsModels.swift, Theme.swift,
              CodexState.swift, CodexUsage.swift, CodexSessionStats.swift,
              CodexTurnSamples.swift, CodexBurnRateRefresh.swift, MenuBarReading.swift,
              AntigravityState.swift, AntigravitySessionStats.swift
  Services/   UsageClient.swift, KeychainService.swift, CodexAuthReader.swift, CodexUsageClient.swift, AntigravityUsageClient.swift, AntigravityHome.swift
  Views/      MenuBarView, ClaudeLogoShape
  Views/Settings/    SettingsView and one file per tab, the shared settings rows and cards
  Views/Report/      WeeklyReportView and its sections
  Views/Popover/     PopoverHeader, the overview and the detail screens (History, Active Sessions,
              Statistics, More Limits, Not connected)
  Views/Components/  DotBar, DotRing, PaperSegments, PaperButtonStyle, WarningBanner, Tooltip,
              TablerIcon, NotificationRingImage
```

> [!NOTE]
> The project uses [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml`) so the `.xcodeproj` is fully derived — never edit it by hand.

## Adding an icon

Icons are bundled Tabler outline SVGs (`Spark/Assets.xcassets/Icons/`), wrapped by the `TablerIcon` enum and rendered with `TablerIconView`. To add one: add the enum case in `TablerIcon.swift`, add the same name to the `ICONS` array in `scripts/fetch-tabler-icons.sh`, re-run the script, then `make xcode`. `ICONS` takes the raw Tabler asset name (`adjustments-horizontal`), not the Swift case name (`adjustmentsHorizontal`) — the script builds both the download URL and the image-set directory name from that string, so a camel-cased entry downloads nothing and generates an asset no case can find. Skip a step and `TablerIconTests` goes red — either the new case has no asset, or (running the script without adding a case) a stale `.imageset` ships with nothing pointing at it.
