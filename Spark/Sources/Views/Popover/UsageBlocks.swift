import SwiftUI

/// The uppercase micro label above a value (docs/design/rules.md, "Typography").
struct MicroLabel: View {
    let text: String
    var size: CGFloat = 10

    var body: some View {
        Text(text)
            .font(.system(size: size, design: .monospaced))
            .tracking(1.5)
            .foregroundStyle(Theme.inkSecondary)
            // A label is one line: it truncates rather than wrap and push its value down.
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

extension EnvironmentValues {
    /// The usage blocks stand in for values that are still loading: muted dashes instead of the
    /// numbers and empty bars, at the height the loaded blocks take (docs/design/rules.md, "States").
    @Entry var usageIsPlaceholder = false
}

private extension UsageTone {
    func color(isPlaceholder: Bool) -> Color { isPlaceholder ? Theme.inkSecondary : color }
}

/// A whole percentage in Doto that rolls to a new value (docs/design/rules.md, "Motion").
private struct HeroNumber: View {
    let value: Double
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.usageIsPlaceholder) private var isPlaceholder

    var body: some View {
        let rounded = Int(value.rounded())
        Text(isPlaceholder ? UsageFormat.loadingDigits : String(rounded))
            .font(.doto(size: size))
            .contentTransition(.numericText(value: Double(rounded)))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: rounded)
    }
}

/// Everything the session block and the ring show, gathered once by the overview.
struct SessionReading {
    let value: Double
    let resetIn: String?
    let resetDate: Date?
    let forecast: SessionForecast
    var sessionWindow: TimeInterval = SessionProjection.defaultSessionLength
    let elapsed: Double?
    let tone: UsageTone
    var fact: ForecastFact?
    var tokensPerMinute: Int?
    var burnRateBaseline = BurnRateBaseline.fallback
    var burnRateExplanation = BurnRateFact.explanation

    var burnRate: BurnRate? { tokensPerMinute.map { BurnRate(tokensPerMinute: $0) } }

    var accessibilityValue: String {
        let burn = burnRate.map { BurnRateFact.accessibilityValue($0, baseline: burnRateBaseline) }
        let facts = [fact?.text, burn].compactMap { $0 }
        return HeadlineLimit.accessibilityValue(value, detail: facts.isEmpty ? nil : facts.joined(separator: ". "))
    }

    func barTooltip(reset: String?) -> String {
        let window: String
        if sessionWindow.truncatingRemainder(dividingBy: 3600) == 0 {
            window = "\(Int(sessionWindow / 3600))-hour"
        } else {
            window = "\(Int(sessionWindow / 60))-minute"
        }
        return BarTooltip.text(window: window, showsForecast: forecast.projected != nil, elapsed: elapsed, reset: reset)
    }
}

/// Session on the overview: the one Doto number with forecast and burn rate beside it, and the
/// dot bar with projection and time marker below. Each part explains itself in a tooltip.
struct SessionBlock: View {
    let reading: SessionReading

    @Environment(\.usageIsPlaceholder) private var isPlaceholder

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                MicroLabel(text: "SESSION")
                Spacer()
                if let resetIn = reading.resetIn {
                    HStack(spacing: 4) {
                        TablerIconView(.hourglass, size: 11)
                        Text("Reset in \(resetIn)")
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }
            }
            HStack(alignment: .bottom) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    HeroNumber(value: reading.value, size: 60)
                    Text("%")
                        .font(.system(size: 20, weight: .semibold))
                }
                .foregroundStyle(reading.tone.color(isPlaceholder: isPlaceholder))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 8) {
                    if let fact = reading.fact {
                        SessionFact(
                            icon: .trendingUp, label: "FORECAST", value: fact.text, tone: fact.tone, explanation: fact.explanation
                        )
                    }
                    if let burnRate = reading.burnRate {
                        SessionFact(
                            icon: .flame, label: "BURN RATE", value: BurnRateFact.text(burnRate.tokensPerMinute), tone: .normal,
                            explanation: BurnRateFact.tooltip(burnRate, baseline: reading.burnRateBaseline, explanation: reading.burnRateExplanation),
                            gauge: BurnRateGaugeLayout(tokensPerMinute: burnRate.tokensPerMinute, baseline: reading.burnRateBaseline)
                        )
                    }
                }
                .padding(.bottom, 8)
            }
            DotBar(
                value: reading.value, projected: reading.forecast.projected, marker: reading.elapsed.map { $0 * 100 },
                tone: reading.tone, projectionTone: reading.forecast.tone,
                animatesFill: true, breathes: reading.forecast.reachesLimit
            )
            .frame(height: 10)
            // A taller hover target than the dots themselves.
            .tooltipTarget(
                isPlaceholder ? nil : reading.barTooltip(reset: reading.resetDate?.resetDescription),
                title: isPlaceholder ? nil : "Session", reach: 6
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Session")
        .accessibilityValue(isPlaceholder ? "Loading" : reading.accessibilityValue)
        .accessibilityHint(reading.resetIn.map { "Reset in \($0)" } ?? "")
    }
}

/// A micro label over a short value, with the sentence that explains it in a tooltip. Grey
/// while normal, otherwise in its tone.
private struct SessionFact: View {
    var alignment: HorizontalAlignment = .trailing
    var icon: TablerIcon?
    let label: String
    let value: String
    let tone: UsageTone
    let explanation: String
    var gauge: BurnRateGaugeLayout?

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            HStack(spacing: 3) {
                if let icon {
                    TablerIconView(icon, size: 10, color: tone.color)
                }
                MicroLabel(text: label, size: 9)
            }
            HStack(spacing: 5) {
                if let gauge {
                    BurnRateGauge(layout: gauge)
                }
                Text(value)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(tone.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .contentShape(Rectangle())
        .tooltip(explanation, title: label.capitalized, scale: gauge, delay: .quick)
    }
}

/// Week on the overview: label and value on one line, a thin dot bar with the time marker below.
struct WeekBlock: View {
    var label = "WEEK"
    var window = "weekly"
    let value: Double
    let resetIn: String?
    let resetDate: Date?
    var elapsed: Double?
    let tone: UsageTone

    @Environment(\.usageIsPlaceholder) private var isPlaceholder

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                MicroLabel(text: label)
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    HeroNumber(value: value, size: 24)
                    Text("%")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(tone.color(isPlaceholder: isPlaceholder))
            }
            DotBar(value: value, marker: elapsed.map { $0 * 100 }, tone: tone, pitch: 4, dotSize: 2.6, animatesFill: true)
                .frame(height: 8)
        }
        .contentShape(Rectangle())
        .tooltip(
            isPlaceholder ? nil : BarTooltip.text(window: window, showsForecast: false, elapsed: elapsed, reset: resetDescription),
            title: isPlaceholder ? nil : label.capitalized, delay: .quick
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.capitalized)
        .accessibilityValue(isPlaceholder ? "Loading" : UsageFormat.percent(value))
        .accessibilityHint(resetDescription ?? "")
    }

    private var resetDescription: String? {
        resetDate?.resetDescription ?? resetIn.map { "in \($0)" }
    }
}

/// Pay-as-you-go spend under the week, shown once something was spent: the amount against its
/// cap, with a thin dot bar for the share of the cap. The same shape as the week block.
struct ExtraUsageBlock: View {
    let line: LimitLine

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                MicroLabel(text: "EXTRA USAGE")
                Spacer()
                if let detail = line.detail {
                    Text(detail)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(line.tone.color)
                }
            }
            if let value = line.value {
                DotBar(value: value, tone: line.tone, pitch: 4, dotSize: 2.6, animatesFill: true)
                    .frame(height: 8)
            }
        }
        // A taller hover target than the text and dots themselves.
        .tooltipTarget(line.tooltip, title: "Extra usage", reach: 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Extra usage")
        .accessibilityValue(line.detail ?? "")
        .accessibilityHint(line.tooltip ?? "")
    }
}

/// The "Ring" display style: the session as one dot ring with the number inside, the reset and
/// forecast beside it, and the week as the same block the bars style uses. The burn rate sits in
/// the ring's tooltip, there is no room for a third fact.
struct RingsBlock: View {
    let reading: SessionReading
    let week: WeekBlock?

    @Environment(\.usageIsPlaceholder) private var isPlaceholder

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ring
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    MicroLabel(text: "SESSION")
                    if let resetIn = reading.resetIn {
                        HStack(spacing: 4) {
                            TablerIconView(.hourglass, size: 11)
                            Text("Reset in \(resetIn)")
                                .font(.system(size: 10.5))
                                .monospacedDigit()
                        }
                        .foregroundStyle(Theme.inkSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                if let fact = reading.fact {
                    SessionFact(alignment: .leading, label: "FORECAST", value: fact.text, tone: fact.tone, explanation: fact.explanation)
                }
                week
            }
        }
    }

    private var ring: some View {
        ZStack {
            DotRing(
                value: reading.value, projected: reading.forecast.projected, marker: reading.elapsed.map { $0 * 100 },
                tone: reading.tone, projectionTone: reading.forecast.tone,
                animatesFill: true, breathes: reading.forecast.reachesLimit
            )
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                HeroNumber(value: reading.value, size: 38)
                Text("%")
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(reading.tone.color(isPlaceholder: isPlaceholder))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(24)
        }
        .frame(width: 132, height: 132)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Session")
        .accessibilityValue(isPlaceholder ? "Loading" : reading.accessibilityValue)
        .tooltip(isPlaceholder ? nil : ringTooltip, title: isPlaceholder ? nil : "Session", delay: .quick)
    }

    private var ringTooltip: String {
        let tooltip = reading.barTooltip(reset: reading.resetIn.map { "in \($0)" })
        guard let burnRate = reading.burnRate else { return tooltip }
        return tooltip + "\nBurn rate: \(BurnRateFact.text(burnRate.tokensPerMinute)), \(burnRate.tier(in: reading.burnRateBaseline).label)"
    }
}

private let previewReading = SessionReading(
    value: 16, resetIn: "4h 15m", resetDate: nil, forecast: SessionForecast(.limitReached(11_460)), elapsed: 0.15,
    tone: .normal,
    fact: ForecastFact(text: "Limit 1h 4m early", tone: .critical, explanation: "At ~26%/h the limit is reached in ~3h 11m."),
    tokensPerMinute: 25_500
)

#Preview("Session and week") {
    VStack(spacing: 16) {
        SessionBlock(reading: previewReading)
        WeekBlock(value: 70, resetIn: "3d 18h", resetDate: nil, elapsed: 0.5, tone: .warning)
    }
    .padding(14)
    .frame(width: 320)
    .background(Theme.paper)
}

#Preview("Ring") {
    RingsBlock(
        reading: previewReading,
        week: WeekBlock(value: 65, resetIn: "3d 12h", resetDate: nil, elapsed: 0.5, tone: .normal)
    )
    .padding(14)
    .frame(width: 320)
    .background(Theme.paper)
}
