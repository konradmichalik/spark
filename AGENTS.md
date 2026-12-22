# AGENTS.md

## Project overview

Spark is a native macOS menu bar app (SwiftUI, Swift 6) that displays Claude Code usage metrics. It reads the OAuth token from the macOS Keychain, fetches usage from `api.anthropic.com/api/oauth/usage` and shows a fill-ring icon with the percentage in the menu bar. If the OpenAI Codex CLI is signed in with ChatGPT, it also shows Codex usage behind a Claude | Codex switch. Local Antigravity CLI (`agy`) sessions with token counts add a third tab with statistics, and the CLI's own `agy usage` command adds its plan limits. Requires macOS 14+ and Xcode 16+. The repository is `konradmichalik/spark`.

## Structure

- `Spark/Sources/App/`: app entry (`SparkApp.swift`)
- `Spark/Sources/Models/`: `AppState` (`@MainActor`, `ObservableObject`, the Claude provider), `CodexState` (the Codex provider), `AntigravityState` (local stats plus limits read through the CLI), `UsageSource` and `ProviderSnapshot` (the protocol both providers conform to, so the menu bar and the popover frame read values instead of naming a provider), `ProviderReportData` (one provider's numbers in the usage report, which `ReportScoping` adds up over a `ReportScope`'s providers), `MenuBarReading` (what the menu bar shows across both), usage and stats models, transcript caches, persistence
- `Spark/Sources/Services/`: `KeychainService`, `UsageClient`, `CLIVersionClient`, `TranscriptFileWatcher`, `SparkCredentialStore`, `CodexAuthReader`, `CodexUsageClient`, `CodexStatusClient`, `AntigravityHome`, `AntigravityUsageClient`, `NotificationPoster` (delivers the notices worded in `Models/SparkNotice.swift`)
- `Spark/Sources/Views/Popover/`: the popover screens (`PopoverHeader`, `UsageBlocks`, `OverviewParts`, `OverviewScreen`, `ProviderScreens` (the one place a screen is picked by provider) with `AntigravityScreens`, `HistoryScreen`, `SessionsScreen`, `StatisticsScreen`, `LimitsScreen`, `NotConnectedScreen`, shared `DetailParts` and `DotColumnsChart`); pure helpers in `Spark/Sources/Models/OverviewModels.swift`, `DetailModels.swift`, `HistoryDetail.swift`, `AllLimits.swift`
- `Spark/Sources/Views/`: `MenuBarView` (popover root and navigation), `MenuBarWindowTopPinner` (fits the popover window to its content and keeps it under the menu bar, since `MenuBarExtra` does not do that reliably, attached in `SparkApp`), `PopoverSupport` (status row), `Views/Settings/` (`SettingsView` and one file per tab, `SettingsComponents`), `Views/Report/` (`WeeklyReportView` with the two-level navigation, `ReportScopeBar` (provider filter and breadcrumb), `ReportWindowFitter`; level 1 `ReportOverview` with `ReportTotalsCard` and `ReportTopList`; level 2 `ReportActivityScreen`, `ReportLimitsScreen`, `ReportBreakdownScreen`; shared `ReportSections`, `ReportDayColumns`, `ReportColumnParts`, `ReportLimitSparkline`, `ReportBreakdownRowView`; pure helpers in `Models/ReportText.swift`, `ReportCardText.swift`, `ReportScoping.swift`, `ReportDaySeries.swift`, `ReportDayText.swift`, `ReportColumns.swift`, `ReportLimits.swift`, `ReportBreakdown.swift`, `ReportLayout.swift`, `ActivityFigures.swift`, `WeekdayProfile.swift`), `Views/Components/` (`PaperSegments`, `PaperButtonStyle`, `WarningBanner`, `TablerIcon`, `MenuBarGlyph`, `NotificationRingImage`, `SparkMark`, `DotBar`, `DotRing`, `DotIcon`, `DotMotion`, `DotoFont`, `Tooltip`)
- `Spark/Assets.xcassets/Icons/`: bundled Tabler outline SVG icon set
- `SparkTests/`: unit tests
- `project.yml`: XcodeGen project definition, the source of truth for project config
- `scripts/fetch-tabler-icons.sh`: downloads Tabler icons; `scripts/render-brand-assets.swift` (`make brand`): renders the app icon, README logo and site icons
- `site/`: landing page (`index.html`, `style.css`, `main.js`, self-hosted `Doto-Variable.ttf` with its licence; the product shots are inline SVG, so `index.html` is edited by hand), `docs/`: how-it-works, usage and release docs, `docs/design/`: design rules and screen designs
- `.githooks/pre-commit`: SwiftLint on staged Swift files

Data flow: timer-based polling, `UsageClient` fetches the API, `AppState` updates, SwiftUI re-renders. Backoff runs from 5 minutes (active) to 30 minutes (idle) and snaps back on usage change. Local stats come from `~/.claude/history.jsonl` and per-project JSONL files. Closed days are kept as `DailyRollup` in `history.json` with their split by model, project and top sessions (`DayDetail`, built by `DayDetailBuilder`), so the report keeps that split once Claude Code deletes the transcripts (`RolledUpBreakdown`). New rollup fields must be optional: a defaulted field fails to decode older files. Active sessions are sessions with a transcript write in the last 5 minutes.

Codex: `CodexState` reads `$CODEX_HOME/auth.json` (default `~/.codex`) before every poll and calls `chatgpt.com/backend-api/wham/usage` every 5 minutes. Never write `auth.json` or refresh the Codex token: Codex rotates refresh tokens and a refresh by Spark signs the CLI out. Classify Codex windows by `limit_window_seconds`, never by primary/secondary position. Local Codex stats come from `sessions/**/rollout-*.jsonl`.

Antigravity: `AntigravityState` reads `~/.gemini/antigravity-cli/brain/<conversation>/.system_generated/logs/transcript_full.jsonl` for its statistics. Spark itself never reads the CLI's sign-in or keyring and never contacts Google. The plan limits come from `AntigravityUsageClient`, which runs `agy usage --output-format json` (CLI 1.5.22 or later: older versions answer `/usage` as a billed model turn, so the version is checked first) with `AGY_CLI_DISABLE_AUTO_UPDATE=true`, a 30 s timeout and a 512 KB output cap, never from the main thread and at most once a minute while the popover is open. `AntigravityLimits` parses the reply and classifies windows by `window` (`5h`, `weekly`), never by position, skips `disabled` buckets (unmetered) and treats a 1970 `reset_time` as no reset; anything unreadable is a failure with a short reason, never a number. The Settings switch `antigravityLimitsEnabled` (default on) turns the CLI start off and leaves the statistics. There is no limit history, so `UsageProvider.hasLimits` stays false (the report has no Limits figures for it). Without a read the snapshot is `nil` and the menu bar falls back to Claude. Only `PLANNER_RESPONSE` steps carry `input_tokens`, `cache_read_tokens` and `output_tokens`, each the step's own count, with `input_tokens` excluding the cached part. A conversation without token fields is absent, not zero. A step is counted once per `step_index`. The format is undocumented and the CLI is closed source, so unknown lines are skipped. Projects are not read.

## Development commands

```bash
make setup    # brew install xcodegen swiftlint, set core.hooksPath to .githooks (first time only)
make xcode    # generate Spark.xcodeproj from project.yml
make build    # release build (runs xcodegen first)
make clean    # remove build artifacts and the generated .xcodeproj
make brand    # regenerate app icon, README logo and site icons from the dot mark
```

- `Spark.xcodeproj` is generated and git-ignored: run `make xcode` after cloning and after adding or removing files, never edit it by hand
- To add an icon: add the case to the `TablerIcon` enum, add the raw Tabler asset name (for example `adjustments-horizontal`, not the Swift case name) to the `ICONS` array in `scripts/fetch-tabler-icons.sh`, run the script, then `make xcode`. A missed step fails `TablerIconTests`

## Testing

```bash
xcodebuild -scheme Spark -configuration Debug test
```

CI (`build.yml`, macos-15) generates the project with XcodeGen, then runs a Release build and the Debug tests with `CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO`.

## Code style and linting

```bash
make lint     # swiftlint lint --strict
```

- SwiftLint config in `.swiftlint.yml`: line length 150 warning and 200 error, function bodies 50 lines warning, files 400 lines warning
- CI runs `swiftlint lint --strict` in `lint.yml`
- Swift 6 strict concurrency: `@MainActor` for UI, `Task.detached` for background network calls
- No external dependencies, only Apple frameworks (SwiftUI, Combine, AppKit, Security, UserNotifications)
- User preferences persist via `@AppStorage`

## Design

- Every change to the UI, the app icon, notifications or `site/` follows [`docs/design/rules.md`](docs/design/rules.md). The target screens are listed in [`docs/design/screens.md`](docs/design/screens.md)
- A change that needs to break a rule updates `rules.md` in the same pull request

## Git workflow

- Commit format: `<type>: <description>`, with type one of feat, fix, refactor, docs, test, chore, perf, ci
- Release notes are generated from commit prefixes between tags
- One commit per logical change, no co-author trailers
- Open an issue first for anything beyond a small fix. A pull request merges once lint and build/test are green
- Release: update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`, tag `v1.x.x`, push the tag. GitHub Actions builds the dual-arch DMGs and updates the Homebrew tap
