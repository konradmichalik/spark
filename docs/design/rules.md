# Design rules

These rules are binding for every change to Spark's UI, the app icon, notifications and the website. When a change needs to break one, change the rule here first, in the same pull request, and say why.

The screens these rules produce are listed in [screens.md](screens.md).

## Principles

1. **Neutral, not branded by a provider.** Spark tracks several providers. No provider's colour, mark or naming carries the brand.
2. **The important part first.** Level 1 answers "how much is left and will it last". Everything else is one click away.
3. **Ink for data, colour for meaning.** Colour appears only where it tells the user something: the brand dot, the weekly line, warning, critical.
4. **Dots, sparingly.** The dot language is the identity. Use it for marks and big numbers, never as decoration.
5. **Calm by default.** Nothing moves unless it reports a change.

## Colour

All colours come from `Theme` tokens with a light and a dark value. No literal colours in views.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| `paper` | `#F2F2EF` | `#1C1C1B` | Popover and window background |
| `card` | `#FAFAF8` | `#262625` | Cards and row groups |
| `shadow` | black at 22 % | black at 22 % | The tooltip's drop shadow |
| `ink` | `#111111` | `#EDEDE8` | Text, filled dots, primary marks |
| `inkSecondary` | `#5C5C58` | `#A3A39D` | Secondary text, labels |
| `inkTertiary` | `#6E6E69` | `#8F8F8A` | Axis labels, chevrons |
| `hairline` | `#E4E4DF` | `#333331` | Card outlines, separators |
| `dotTrack` | ink at 15 % | ink at 16 % | Unfilled dots |
| `accent` | `#D71921` | `#FF5A5F` | Brand red |
| `warning` | `#B07800` | `#F0B429` | Warning ochre |
| `claudeLogo` | `#C96442` | `#C96442` | Claude's logo, nothing else |

- **Red is the brand colour and is not configurable.** It marks the logo's centre dot, the weekly line in graphs, and any value at or above the critical threshold.
- **Ochre marks values between the warning and the critical threshold.** Nothing else is ochre.
- **No provider colour in data.** Bars, rings, graphs and numbers are ink, ochre or red, whichever provider they belong to. A provider's colour appears only in its logo. The selected tab is always the plain card.
- Status colours must differ from ink in lightness, not only in hue.
- `warning` reaches 3:1 on `card`, so it colours large numbers and graphics only; small warning text also needs an icon or the word.

```swift
// Colour state is derived in one place, never per view.
let tone = UsageTone(value: 78, warning: state.warningThreshold, critical: state.criticalThreshold)
tone.color // Theme.warning
```

`UsageTone` and the tokens live in `Spark/Sources/Models/DesignTokens.swift`. The old orange values in `Theme` are removed as the screens move over.

## Typography

| Role | Font | Size and weight |
| --- | --- | --- |
| Hero value (session) | Doto | 60pt, weight 900 |
| Stat tiles, report totals | Doto | 24 to 48pt, weight 900 |
| Wordmark `spark` | Doto | weight 800 |
| Body and labels | SF Pro | 11 to 13pt |
| Micro labels (`SESSION`, `WEEK`) | SF Mono, uppercase, tracking 1.5 | 10pt |
| Axis labels | SF Mono | 10pt |

- **Doto only for large numbers and the wordmark.** If a number is smaller than about 20pt, it is SF Pro with tabular digits.
- **Units are never set in Doto.** `%`, `K`, `M`, `B` and `$` follow the number in SF Pro, smaller and semibold. Prefixes such as `~` and `≈` are treated the same way.
- **10pt is the minimum** for text. The one exception is the 9pt micro label over the forecast and burn rate facts in the session block; the 8pt `%` inside the Settings style thumbnail is part of an illustration, not text.
- Doto is bundled with its OFL licence. Do not use `xeji01/nothingfont`: it redistributes Nothing's proprietary NDot files under a licence restricted to Nothing brand material.

```swift
HStack(alignment: .firstTextBaseline, spacing: 3) {
    Text(value).font(.doto(size: 60))
    Text("%").font(.system(size: 20, weight: .semibold))
}
.lineLimit(1)
.minimumScaleFactor(0.6)
```

`Font.doto(size:weight:)` lives in `Spark/Sources/Views/Components/DotoFont.swift`.
- Micro labels are one line. They truncate instead of wrapping, so the value under them never moves; keep them short ("VS LAST WEEK", not "VS PREVIOUS WEEK").

## Numbers and units

- Percent goes through the locale formatter. Never build `"\(value)%"` by hand.
- Tokens are compact: `536.9K`, `6.8M`, `2.7B`.
- API cost depends on its size, so a tile never holds more than five characters:

| Value | Shown as |
| --- | --- |
| below 100 | `84.20` |
| 100 to 9,999 | `117`, `7,015` |
| 10,000 and above | `48.2K` |

- Durations are short: `1h 49m`, `3d 18h`. An absolute time goes in a tooltip.
- API cost is always marked as an estimate (`≈`) and its tooltip says it is priced at API list prices, not the subscription.
- Plan value is the API cost as a multiple of what the user paid for the period: the plan share, the monthly plan price spread over the days of the period, plus the extra usage spent in it when that is billed in dollars and the history reaches back to the period's start (`5.4×`, `12×`, `1,234×`, never more than five characters). Its tooltip names the plan share and says only Claude Code on this Mac counts. In the report it is a line in the API cost tooltip, not a fourth total.
- "Tokens" always means fresh tokens: input, output and cache writes for Claude, input and output for Codex. Cache reads and cached input are never part of a headline figure, a graph or a tile, and the tooltip says so (`TokenWording`).

## Dot language

| Element | Shape | Used for |
| --- | --- | --- |
| Dot bar | One row of dots, 6pt pitch (session) or 4pt (week and limits) | Usage on level 1 and in More Limits |
| Dot ring | 40 dots for the session with a two-dot gap at twelve o'clock, so start and end stay visible | Display style "Ring". The week stays a dot bar beside it |
| Menu bar ring | 12 dots, the last partial dot at proportional opacity | Menu bar glyph |
| Hollow dots | Outline only, from current value to projected value | Session projection |
| Time marker | 2pt vertical stroke, or a short radial tick outside a ring | Share of the window already elapsed, on the session and the week |
| Day columns | One dot column per day, 6pt pitch, scaled to the busiest day of the period. In All, Claude's dots are ink and Codex's ink at 50 % stacked on top; a day without use is one 4pt `dotTrack` dot | Usage report, Activity |
| Burn rate gauge | In the popover, a column of three 3.2pt dots at 4pt pitch left of the burn rate value, filled from the bottom: one dot for the normal tier, two for moderate, three for high. Unlit dots are `dotTrack`. The tooltip carries the scale: twenty 4.4pt dots at 9pt pitch, 180pt wide, filled to the rate on a scale that ends a third past the 90th percentile, at least one dot. Two 2pt strokes, paper at 60 % and 14pt tall, mark the median and the 90th percentile of the active 15-minute windows of the last 14 days, named below in 10pt mono ("Median 20.0K", "P90 60.0K"). The median label ends at its stroke and the P90 label starts at its own, both kept inside the scale. When the median lies past 60 % of the scale, the P90 label drops to a second row. Fill is `ink` (`paper` on the tooltip), `warning` only in the high tier, never the forecast colour. The tier name and the share of windows below the rate are tooltip text and the VoiceOver value, never text on screen | Burn rate beside the session number, bars style |
| Dot columns | Vertical stacks of dots | Session history in graphs. Three or more empty columns in a row collapse into one `dotTrack` band at most 6pt wide, and the week line breaks there. A week point alone between two gaps is drawn as a dot |

- Filled dots are `ink`, or `warning` or `accent` by threshold. Unfilled dots are `dotTrack`.
- The fill takes its colour from the user's thresholds. Projection dots, the time marker and the forecast line take theirs from the forecast: ink while the session lands below 90 %, `warning` from 90 %, `accent` when it reaches the limit before the reset. Hollow dots always draw at 55 % of that colour, the marker and the line at full strength, the line in regular weight. Beside the session number, two short facts (9pt micro label, 11pt value) say where the session lands ("FORECAST": "~79% at reset" or "Limit 1h 4m early", in the forecast's tone) and how fast it goes ("BURN RATE": "25.5K/min"). Each explains itself in its own tooltip, so the bar tooltip only explains the marks. Each fact leads with a 10pt Tabler icon in its tone (trending-up for the forecast, flame for the burn rate), and "Reset in" leads with an 11pt hourglass; these are the only Tabler icons inside the dot language, because dot icons at this size read poorly. The ring style shows only the forecast and puts the burn rate in the ring tooltip. The forecast uses only the current session and waits for 15 minutes of data ("Forecast after 15 min").
- The weekly series in graphs is always a solid `accent` line over grey dot columns. The two series are told apart by shape, not by a second colour.

## Layout

| Element | Value |
| --- | --- |
| Popover width | 320pt, content 292pt |
| Popover padding | 14pt |
| Gap between blocks | 16pt |
| Card radius and padding | 10pt, 10 to 12pt |
| List row height | at least 34pt |
| Tab height | 30pt |
| Icon button | 26pt square |

- Group with cards and whitespace, not with dividers. A hairline only inside a card, between rows.
- One header for every popover screen (`PopoverHeader`). Row 1 never changes: mark, wordmark, report, settings.

## Navigation

- **Two levels, never three.** Level 1 is the overview of the selected provider. Level 2 screens are pushed inside the popover: History, Active Sessions, Statistics, More Limits.
- On level 2 the tab row becomes a breadcrumb at the same height: `‹ [logo] Claude / History`. Plain text, hairline below, no pill.
- The usage report follows the same two levels: its overview is level 1, Activity, Limits and Breakdown are level 2, pushed inside the window. The provider filter becomes the breadcrumb (`‹ [logo] All / Activity`); the period controls in the window header keep working on both levels.
- Anything clickable on level 1 that leads deeper is a card or a row with a chevron. The whole card is the hit target.
- Each row leads with a 13pt icon in the dot language: a pulsing `accent` dot for active sessions (still when none is active or under Reduce Motion), three dot bars for statistics, a partly filled dot octagon for more limits. The statistics row shows the token count, never the API cost; the cost lives on the statistics screen.
- Settings tabs keep the system symbols; dot icons at tab size read poorly.
- The service status (overview status row, Settings > Status) is one status dot: a plain dot while operational, a dot with the live halo in `warning` for a degraded service or partial outage and in `accent` for a major outage, and a hollow ring while the status cannot be read.
- Long lists show the first entries and a "Show N more" row that expands in place.
- Provider tabs show logo, name and session value and are never truncated. From three providers on, only the selected tab shows its name: the others keep logo and value, and the name sits in their tooltip and spoken label. A fifth provider goes into a "More" tab.
- The selected tab is persisted and is the provider the menu bar shows.

## Detail screens

- Switches use `PaperSegments`: a trough with the selected segment raised as a card for modes and periods, small mono chips with the selected one in ink for graph ranges.
- History shows the peak session and the peak week of the range under the graph, both in percent. A weekly reset does not lower the peak.
- Stat tiles go two to a row. With the API cost estimate switched off in Settings, Tokens takes the whole second row. With it on and a plan price known, Plan value takes the whole third row.
- "Show N more" appears only when at least two entries are hidden; a single extra entry is shown right away. An expanded list of more than ten entries scrolls.
- More Limits lists only what the overview does not show: the model weeks the user enabled (Claude) and extra windows (Codex). Session and week are never repeated, Claude's extra usage sits under the week on the overview once something was spent, and the plan is in the tab tooltip. The row only exists when there is at least one such limit. Codex credits are set apart with a hairline outside a card, the one exception to "hairlines only inside a card". A warning or critical percentage there carries an alert icon, because 13pt ochre text alone does not reach 4.5:1.
- Without a Claude sign-in the popover still opens. The Claude tab shows the not-connected state and other providers stay usable in their tabs.

## Tooltips

- One component, one style: ink background, paper text, uppercase SF Mono title, one to three lines.
- No actions inside a tooltip.
- At most one tooltip visible.
- Averages and comparisons follow "Averages" below.
- The Statistics tiles carry their averages in tooltips (per session, and per active day once more than one day had tokens; idle days never count), and the Tokens tooltip explains fresh tokens against cache reads. Top projects and top models are a card of rows like the active sessions, without bars.
- A tooltip may carry one small dot graphic below its text, the burn rate scale. It is never interactive.
- Tooltips carry the secondary facts so the screen does not have to: plan and sign-in path on a tab, projection and burn rate on the session bar, reset times on limits, session ID and model on a session row, the meaning of API cost.

## Averages

A figure is set against the usual one in the same words everywhere (`AverageComparison`). The comparison is neutral: more use is neither good nor bad, so it has no colour and no verdict, only the size of the difference. The words carry it, never colour alone.

- **Like for like.** A period still running is never compared with a finished one. The current month is compared with the same number of days from the first of the month before, never past that month's last day, and the label says so (`VS 1–14 SEP`). A finished month and a week compare whole periods.
- **Enough data.** An average needs five days of use (`minimumActiveDays`). With fewer, nothing is compared.
- **Typical day is the median**, of the closed days with use in the last 28 days, so one huge day does not make every other day look small. Idle days are not typical days.
- **Today is a share, not above or below.** Today is not over, so Statistics shows it under the Tokens value as "38% of a typical day", with the typical day in the tooltip. Early in the day a plain "below average" would always be true.
- **A finished day is a multiple or a share of the range's daily average,** only when it is a fifth or more away from it (`1.4× the daily average`, `60% of the daily average`), in the hover of the Volume graph and of the report's Activity graph. Closer days carry no note, or every day would.
- **The average per active day** sits as a note under the report totals once there are two active days. The weekday profile (the "By weekday" view of the report's Activity screen, months only, from 14 days on) counts idle days as zero.

## States

| State | Treatment |
| --- | --- |
| Normal | Ink |
| Warning (≥ warning threshold) | Value, bar and menu bar glyph in `warning` |
| Critical (≥ critical threshold) | Value, bar and menu bar glyph in `accent` |
| Stale or error | Menu bar label at 35 % opacity when the connection is lost, Codex needs a new sign-in, the shown provider reports an error, or the last update is older than an hour; existing status row in the popover |
| Not connected | Empty dot ring with a link icon, one sentence, one primary action, one secondary link |
| Loading, no value yet | `––` in `inkSecondary` where the number goes (`––%` on a provider tab, spaced as the locale formats a percent), empty dot bars, at the size the loaded value takes, so nothing moves when it arrives. Still, no shimmer. VoiceOver reads "loading". A later refresh keeps showing the last value |

Other providers stay usable when one is disconnected.

## Menu bar

- Template image, 16pt, so the system can tint it on the transparent macOS 26 menu bar.
- Shows the value of the selected popover tab.
- Styles (Settings > Menu Bar): ring, or ring with the provider logo in front. "Displayed Value: None" hides the number and leaves the ring alone.
- Only warning and critical break out of the template colour.

## Notifications

- Title: provider and window, then the value: `Claude · Session at 78%`.
- Body: the one thing to act on, usually the projection or the time to reset.
- Usage notifications attach a generated twelve-dot ring with the value, coloured by state. Resets attach an empty ink ring. System messages have no attachment.
- One `threadIdentifier` per provider (`claude`, `codex`), and `spark` for messages about Spark itself. A click opens the popover on that provider's tab.
- The ring attachment is a 64pt tile on `card`, rendered in the app's current appearance. The value in its centre is SF Pro bold, not Doto: at that size Doto stops reading.
- Wording lives in `NoticeWording` (`Spark/Sources/Models/SparkNotice.swift`), never inline at the trigger.

## Windows

- Settings and the usage report use the popover's tokens: `paper` background, `card` with a hairline outline, sentence-case section titles in `inkSecondary`. Rows inside a settings card are separated by hairlines.
- Switches are ink. Segmented choices use `PaperSegments`, buttons `PaperButtonStyle`: a hairline fill, or ink for the one main action.
- A choice between looks (bars or ring, menu bar style) is a pair of preview cards; the selected one is outlined in ink.
- A connection card leads with the provider's logo, its name and a status line (state, plan, sign-in path). The status dot is ink when connected, `accent` when the sign-in expired, `warning` when none was found and `dotTrack` when switched off; the words always say the same, so the dot is never the only signal. There is no green.
- Claude has no show switch on its card: Claude cannot be hidden.
- Everything that belongs to one provider lives on its card: installed CLI version, data folder and provider-only switches (Claude's model weeks, behind a disclosure). The one exception are the plan prices: they sit together under API cost estimate in Display, next to the setting they depend on, named "Claude plan price" and "Codex plan price" while Codex is active. Appearance and About hold nothing provider-specific.
- The report window takes the height of its content, so the whole report shows without scrolling, keeping its top edge and never growing past the visible screen; only then does it scroll. It refits when the period, the provider or the screen changes.
- Every report section sits on its own card (`ReportCard`: `card` with a hairline outline, 14 pt inside, 12 pt between cards). The lists inside a card space their rows instead of ruling them.
- **Level 1 answers how much and where it went,** in this order: the totals card, Activity, Limits, then Models and Projects side by side and as tall as the taller one. Every card but the totals is a button with a chevron that opens its level 2 screen; Models and Projects open Breakdown on their tab. Level 1 fits a 13-inch screen without scrolling.
- A provider filter sits directly under the report header, only while more than one provider counts: Codex is active, or signed out with local data in the period, or Antigravity has sessions. With one provider there is no filter and the report is Claude's. Like the popover's provider tabs, each segment shows logo, name and the period's fresh tokens. From three providers on, only the selected segment shows its name, like the popover's tabs, and from four on All drops its logos. It defaults to All and is not remembered.
- **Every scope keeps the same cards in the same places.** All adds the providers, each other scope shows its own. A figure a provider cannot supply keeps its slot and shows a short reason in SF Pro instead of a value ("Not calculated for Codex" under API cost, "Spark keeps no limit history for Antigravity." in Limits); sections never disappear or move when the scope changes. No title carries "CLAUDE"; a figure that covers only Claude in All says so in its note ("Claude only") and its tooltip.
- **Totals card.** Tokens is the one large number (Doto, 52 pt, smaller only when the value is too long). Under it in SF Pro: the change against the comparison period ("+9% vs. September", "+4% vs. 1–14 Oct", tooltip with the earlier tokens) and the average per active day. Beside it, behind a hairline, Sessions and API cost in 28 pt Doto; with the API cost estimate off, Sessions stands alone. In All a dot bar under a hairline splits the tokens into Claude (ink) and the other providers (ink at 50 %), with name, tokens and share under it, so a name is never told by shade alone. The cache hit rate warning and the price note stay in this card.
- **Activity.** Level 1: day columns 60 pt high, then one line with the active days and the busiest day with its tokens, and in All the provider legend, so the split is not told by shade alone. Level 2: day columns 156 pt high with a tooltip per day (date, fresh tokens or "No use", the Claude and Codex split in All, the comparison from "Averages"), chips "By day" and "By weekday" (months only, from 14 days on), and three tiles under the card: active days ("21 of 31 days", days up to today), longest streak, busiest day (the latest on a tie). For VoiceOver the graph names the active days and the busiest day; on level 2 each day is also its own element with the tooltip's words.
- **Limits.** One row per provider in the scope, Claude first. Level 1: logo and name, the weekly line as a 24 pt `accent` sparkline, and a summary ("up to 100% · 4× at limit": the highest week value and the days whose session peak reached 100 %). Level 2: per provider the session peak of each day as grey dot columns (96 pt for 100 %) under the solid `accent` weekly line, the providers on one shared day axis with one legend, and the long summary ("Week up to 100% · 4 days at the session limit"). Limit history reaches back about 30 days; an older period says "No limit history for that period." in the provider's row, the current period without a snapshot yet "Not enough data yet."
- **Breakdown.** Segments Models, Projects and Top sessions. A row holds the name, its share (start and duration for a session), its tokens and a 4 pt dot bar scaled to the top row; five rows, then "Show N more" as on the detail screens. In All each row leads with the 11 pt logo of every provider it contains, and a project both providers worked in is one row. Level 1 shows the top three of Models and of Projects, without logos and shares.

## Motion

Motion is added only when `accessibilityReduceMotion` is off. Start from no motion and opt in.

| Where | What | Duration |
| --- | --- | --- |
| Dot bar and ring | Filled dots appear in sequence, 25 ms apart and closer when more must fit, on appear and when the value rises; a falling value shows at once. Session bar, ring, week bar, More Limits bars | 300 ms total |
| Hero value | `.contentTransition(.numericText())` on the session number (bars and ring) and the week value, when the whole percent changes | 250 ms |
| Projection | Hollow dots breathe between full and 35 % opacity, only when the forecast reaches the limit before the reset, bar and ring. The hollow dots sit on their own layer, so only that layer's opacity changes and the filled dots are not redrawn | 2 s loop |
| Level 2 | Push from the right, header fixed; back pushes from the left. Popover and usage report alike | 220 ms |
| Report columns | Day and limit columns grow from the bottom, left to right with the dot bar's spacing, on appear and when a value rises; a falling value shows at once | 300 ms total |
| Report total | `.contentTransition(.numericText())` on Tokens when the provider or period changes | 250 ms |
| Report week line | The weekly line in Limits draws from left to right when the screen appears | 450 ms, after 150 ms |
| Report share bars | Provider split and Breakdown rows fill from the left on appear, rows 25 ms apart | 300 ms |
| Live dot | Soft halo grows from 40 % to 95 % of the icon and fades, then restarts, only while the session is active. Overview row and Active Sessions rows alike, never in the menu bar | 2.4 s loop |
| Tooltip | Fades in with a 4 pt rise after the 400 ms delay, 150 ms on usage blocks (the whole block is the hover target); hides at once | 120 ms |
| Tabs | Selected background slides, the report's provider filter and Breakdown segments included | 200 ms |
| Spark mark | While the app loads, the ring dots light up in turn, one step every 110 ms; it stands still when loading ends and under Reduce Motion | 110 ms per step, loop |
| Menu bar | When the value rises, the new dots fade in over two in-between images and the final one, started by the value change only. No loop, no `TimelineView` in the label | 3 × 84 ms |

Loops (live dot, projection) run as their own phase loops on layers that only scale or fade, so re-renders and animations around them cannot re-target them, and each starts from the same state. A loop starts 300 ms after its view appears, and no transaction from the popover (screen change, window resize) reaches the live dot, so a halo can only scale and fade in place. Under Reduce Motion everything shows its end state at once.

Nothing else moves. No looping animation without a reason the user cares about.

## Accessibility

- Text contrast at least 4.5:1, large numbers and graphics at least 3:1, in light and dark.
- Every icon-only button has an accessibility label. Decorative marks are hidden from VoiceOver.
- Graphs and rings have an accessibility value that states the numbers in words.
- Check every screen with Increase Contrast and Reduce Transparency on.

## Copy

- The app is English. Sentence case for labels and buttons.
- Name things the same way everywhere: Session, Week, History, Active Sessions, Statistics, More Limits, API cost. In the usage report: Activity, Limits, Breakdown.
- Provider and window in that order, separated by ` · `.

## Brand

- Mark: twelve dots on a circle, nine filled, three at low opacity, one red dot in the centre.
- Wordmark: `spark` in lowercase Doto, weight 800.
- The centre dot is always red. The mark itself is ink on paper, or paper on ink.
- The Claude asterisk and Claude orange are not part of Spark's brand. Provider logos appear only to identify a provider.

## Landing page

- `site/` is plain HTML, CSS and one small script, no build step, no framework. Tokens are the colour table above as CSS custom properties, light and dark through `prefers-color-scheme`.
- Doto is self-hosted from `site/` (`Doto-Variable.ttf` with `Doto-OFL.txt`, linked in the footer). No Google Fonts, CDN, analytics or other third-party request: the only outbound links are the ones a visitor clicks. Body text uses the system stack.
- The product shots are inline SVG and CSS built from the same tokens and dots as the app (popover, menu bar ring, report day columns), never screenshots. They use example values and stay marked as an image for assistive technology.
- Numbers on the page are facts a reader can check in the repository (providers, minimum macOS, poll interval, dependencies), not usage figures. The install band stays dark in both schemes.
- Layout is fluid down to 320 px with a 16 px gutter and no horizontal scroll. Motion only inside `prefers-reduced-motion: no-preference`.

## Pull request checklist

- [ ] Colours come from `Theme` tokens, no literals
- [ ] Doto only for large numbers and the wordmark, units in SF Pro
- [ ] Numbers go through the shared formatters
- [ ] No new third navigation level, no new dividers between cards
- [ ] Secondary facts in a tooltip, not on the screen
- [ ] Light, dark, Increase Contrast and Reduce Motion checked, screenshot in the PR
- [ ] A rule that changed is updated in this file
