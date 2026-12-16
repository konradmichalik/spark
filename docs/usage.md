# Usage

## Menu bar icon

The icon is a ring of twelve dots. Each dot stands for a twelfth of the limit, and the last one fills partially, so 45% and 50% look different. It follows the menu bar's colors until a value crosses a threshold:

| State | Icon |
|-------|------|
| Below the warning threshold (default 75%) | Menu bar color |
| Warning (default 75% to 90%) | Ochre |
| Critical (default 90% and above) | Red |
| Disconnected, sign-in expired, last fetch failed, or no update for an hour | Dimmed |

Click the icon to open the detailed popover with usage stats, the history graph, and service status. **Settings → Menu Bar** sets the style (Ring, or With logo, which puts the provider logo in front of the ring) and the value next to it.

## Popover

The popover opens on an overview of the selected provider:

- **Session**: the current value, a dot bar with the forecast (hollow dots up to where the session lands at the reset, red when the limit comes first) and a marker for how much of the 5-hour window has passed. Hover the bar for the details.
- **Week**: the weekly value and its bar.
- **History**: the last six hours, session as dot columns and the week as a line. Available for Claude and Codex; each provider has its own recorded history. Click the card for the full history.
- **Rows** to Active sessions, Statistics and, when there is one, More limits.

A detail screen opens in place. The header stays, and the breadcrumb (`‹ Claude / History`) leads back. Switching the provider tab or closing the popover returns to the overview.

The detail screens:

- **History**: Limits (session as dot columns, week as a red line) or Volume (tokens per day), over 1 hour to 30 days. Hover the graph for the values at that point; in Volume a day clearly above or below the range's daily average also says by how much. Below it the peak session and the peak week of the range. Codex records limit history from its first successful usage update and token volume from local CLI rollouts only; plans without session or weekly limits have no Limits graph.
- **Active sessions**: sessions with a transcript write in the last 5 minutes, with how long ago and their context size. Hover a row for its session ID, start time and model. Click to reveal the project in Finder, right-click to open it in Terminal or copy its path.
- **Statistics**: messages, sessions, tokens and, with **API cost estimate** on under **Settings → Display**, the API cost for Today, 7 days, 30 days or all time and the plan value, the API cost as a multiple of what the plan costs for those days plus any extra usage spent in them (dollars only), plus the top projects as a list like the active sessions. Hover Messages, Sessions or Tokens for the averages per session and per active day (days without token use are not counted), and Tokens for what it counts. For Today, Tokens also shows how far today is toward a typical day, the median of the days you used Claude in the last 28 days (once there are five of them). Codex shows its own counts, top models and top projects, and with **API cost estimate** on the API cost of its models (cached input priced as cached, reasoning as part of the output) and the plan value against the ChatGPT plan (Plus $20, Pro 5x $100, Pro 20x $200, or the price you enter as Codex plan price). Its counts cover local Codex CLI sessions only, so use through the Claude Code plugin, Codex Cloud or another machine moves the limit bars but not these numbers.
- **More limits**: the limits the overview does not show, such as the Sonnet, Opus and Fable weeks you enabled, or Codex's extra windows and credits, each with its bar and time marker. Hover one for its reset time. Claude's extra usage appears under the week on the overview once something was spent.

Without a Claude sign-in the Claude tab shows how to connect: load it from the keychain, or add a long-lived token in Settings. Codex keeps working in its own tab. After an update macOS may lock Spark's own keychain entry. Spark then shows **Unlock keychain** and asks for your login password only after you click it, never at launch. While the entry is locked, Spark still connects through Claude Code when it is signed in, and a long-lived token waits for the unlock.

## Claude and Codex

With a Codex ChatGPT sign-in present, the popover gets a **Claude | Codex** switch. The menu bar shows the provider of the tab you opened last, so switching tabs is how you choose what it reports. If Codex is selected but has no data yet, the icon shows Claude's value, dimmed.

Each tab also shows that provider's session usage, colored from the warning threshold up, so both can be read without switching. Turn it off under **Settings → Display → Session usage in the tabs**.

If a plan lacks the window picked under **Displayed value** (a verified Claude Ultra account and Codex Pro have no 5-hour window, Codex Free only a 30-day one), Spark uses that plan's highest window instead of showing 0%. Without a 5-hour window the overview shows the week on its own, the history and the export leave the session out instead of recording 0%, and no session reset notice is sent.

The burn rate carries a small column of three dots: one lit for a normal rate, two for moderate, three for high, measured against your own last 14 days. Hover it for the full scale, where two strokes mark your usual rate (median) and your 90th percentile. Only a rate above your 90th percentile turns the dots to the warning colour.

With **Forecast** enabled, Codex shows where the current session is expected to land at reset. Its burn rate is the average fresh input and output tokens from local Codex CLI rollout files over the last 15 minutes; cached input is excluded. Codex Cloud, web and desktop activity is not included in this local rate. The forecast still works when no local rollout activity is available.

## Antigravity

Spark counts the tokens of local Antigravity CLI (`agy`) sessions on this Mac and adds an **Antigravity** tab once a transcript carries token counts. It shows the plan limits the CLI reports (a 5-hour session and a week where the plan has them, other groups under More limits), a seven-day graph of daily tokens (it opens the Volume graph with 7 and 30 days), and under Statistics the messages, sessions, tokens and top models for the chosen period. The limits come from the CLI's own `agy usage` command (version 1.5.22 or later), which Spark starts when the popover opens, at most once a minute. Spark never reads the CLI's sign-in or contacts Google itself, and there is no limits history or forecast. Turn the limits off with **Read plan limits** on the Antigravity card, the statistics stay. Fresh tokens are input plus output; cached input is not counted. Older CLI versions write no token counts, so their sessions do not appear. Turn the tab off on the Antigravity card under **Settings → Connections**. With the tab selected the menu bar shows its value once the limits are read, and Claude's until then.

## Settings

- **General**: refresh mode, launch at login and the data export.
- **Menu Bar**: the glyph style and the value next to it. The menu bar shows the selected tab's provider and falls back to Claude while that provider is off or has no value yet, such as Antigravity before its first limits read.
- **Display**: bars or ring in the popover, what the popover shows (history, forecast, active sessions, statistics, top projects, API cost estimate with the plan price it compares with: the list price for Pro, Max and Ultra, or what you enter, in dollars without tax) and the provider tab options.
- **Connections**: one card per provider with its status, plan, sign-in path, installed CLI version and the folder its data is read from (Codex's only while it is on). Claude's card also holds the update hint, the model weeks (Sonnet, Opus, Fable) listed under More limits, and the long-lived token, each behind a disclosure. Codex shows `codex login` and **Check again** when it has no valid sign-in. Antigravity shows whether it found local sessions with token counts.
- **Notifications**: thresholds, events and a test notification.
- **About**: the Spark version and update check, and the daily totals. Spark keeps the token totals of each day for Claude Code, split by model, project and top sessions, so reports reach back past the days Claude Code keeps its transcripts, Top Projects, Top sessions and the model split included. **Export daily totals** writes the daily totals without that split, since project names can name customers. **Clear daily totals** deletes all of it.

## Notifications

A notification's title names the provider and the window, then the value (`Claude · Session at 78%`). The body says the one thing to act on: when the limit comes at the current pace, or what is left until the reset. Usage notifications carry a twelve-dot ring with the value, ochre for warning and red for critical; a reset carries an empty ring. Each provider has its own thread in Notification Center, and a click opens the popover on that provider's tab.

## Usage report

With Codex signed in or Antigravity sessions present, a **Provider** filter (All, Claude, Codex, Antigravity) under the header scopes the whole report: All adds the providers' tokens, while Codex or Antigravity alone hides Claude-only pace, API cost, and sessions. Antigravity has no projects, and Spark does not read its plan limits. The calendar button in the popover header opens the report for the current week or month. The current period counts closed days only, so the week is the seven days up to yesterday, and today joins once it is over. It shows the tokens, the change against the period before and the API cost estimate (hover a number for the details) with the average per active day under them, the pace as each day's session peak in dot columns with the week as a red line, an activity calendar (one dot per day, weeks in rows, the dot's weight showing that day's tokens against the busiest day, a ring for today, hover a day for its tokens, with the active days, longest streak and busiest day beside it), for a month the average tokens per weekday, and each model's share. The report shows top projects for Claude and for Codex when that provider is selected; project tokens come from local Codex CLI rollouts. The current month is compared with the same days of the month before, never with a whole one, and the label says which (`VS 1–14 SEP`). A cache hit rate warning also names the rate before the drop. Lists show three entries and expand with **Show N more**. Right-click a project to reveal it in Finder.

## Smart refresh

| Tier | Interval | Trigger |
|------|----------|---------|
| Active | 5 min | Usage is changing |
| Idle | 10 min | No change for 3 cycles |
| Idle+ | 15 min | No change for 6 cycles |
| Sleep | 30 min | No change for 11+ cycles |

> [!TIP]
> Smart refresh drops back to **Active** instantly the moment it detects a change — either in your reported usage percentage, or in your local Claude Code transcripts, which Spark watches directly. Local activity is the faster signal in practice: it fires the moment you start a new message, not just when the next poll happens to notice a changed percentage.

## Data export

**Settings → General → Data export → Export data for other apps** (off by default) writes the current usage state to `~/Library/Application Support/Spark/data.json` on every refresh, for external consumers such as a Stream Deck plugin. Turning it off deletes the file.

## URL scheme

`open spark://show` opens the popover, for tools that cannot click the menu bar, such as a Stream Deck button. A popover that is already open stays open. `open "spark://show?view=<id>"` also picks the view, using the ids of `views[]` in the data export: `active` opens the active sessions, `session`, `week` and `today` open the overview. A missing or unknown id opens the overview when the popover was closed, while an open popover stays on its current screen. The Codex tab ignores the id. Any other `spark://` URL is ignored.

On macOS 27 the URL does not open a closed popover: the click Spark sends to its menu bar item no longer reaches it, and AppKit offers no call to open the popover from code. With the popover already open, `?view=<id>` still switches the view. Click the menu bar item first, then send the URL ([#139](https://github.com/konradmichalik/spark/issues/139)).
