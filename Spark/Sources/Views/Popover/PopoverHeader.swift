import SwiftUI

/// One provider tab: its logo and name, the session value next to them, and a tooltip with the
/// plan and sign-in path.
struct ProviderTab: Identifiable {
    let provider: UsageProvider
    let value: Double?
    let tone: UsageTone
    let tooltip: String?
    var id: UsageProvider { provider }
}

/// The header of every popover screen (docs/design/rules.md, "Navigation"). Row 1 never
/// changes; row 2 holds the provider tabs on the overview and a breadcrumb on detail screens,
/// at the same height so navigating does not shift the layout.
struct PopoverHeader: View {
    let provider: UsageProvider
    @Binding var screen: PopoverScreen
    let showTabs: Bool
    let tabs: [ProviderTab]
    let isLoading: Bool
    let onSelect: (UsageProvider) -> Void
    let onReport: () -> Void

    /// Settings > Display can switch off the faint provider colour on the selected tab.
    static let providerTintKey = "showProviderTint"

    @AppStorage(providerTintKey) private var showProviderTint = true
    @Namespace private var tabSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            brandRow
            if screen != .overview {
                breadcrumb
            } else if showTabs {
                tabRow
            }
        }
    }

    private var brandRow: some View {
        HStack(spacing: 8) {
            SparkMark(size: 18, isLoading: isLoading)
            Text("spark")
                .font(.doto(size: 19, weight: 800))
                .foregroundStyle(Theme.ink)
            Spacer()
            Button(action: onReport) {
                headerIcon(.calendarMonth)
            }
            .buttonStyle(.borderless)
            .tooltip("Usage report")
            .accessibilityLabel("Usage report")
            SettingsLink {
                headerIcon(.settings)
            }
            .buttonStyle(.borderless)
            .tooltip("Settings")
            .accessibilityLabel("Settings")
        }
    }

    private func headerIcon(_ icon: TablerIcon) -> some View {
        TablerIconView(icon, size: 15, color: Theme.inkSecondary, isDecorative: false)
            .frame(width: 26, height: 26)
            .contentShape(Rectangle())
    }

    /// From three providers on, only the selected tab has room for its name. The others keep logo
    /// and value, and their name stays in the tooltip and the spoken label.
    private var showsNameOnlyWhenSelected: Bool { tabs.count > 2 }

    private var tabRow: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                tabButton(tab)
                    .layoutPriority(showsNameOnlyWhenSelected && tab.provider == provider ? 1 : 0)
            }
        }
        .padding(2)
        .background(Theme.hairline, in: RoundedRectangle(cornerRadius: 9))
    }

    private func tabButton(_ tab: ProviderTab) -> some View {
        let isSelected = tab.provider == provider
        let percent = tab.value.map { UsageFormat.percent($0) }
        return Button {
            onSelect(tab.provider)
        } label: {
            HStack(spacing: 4) {
                Self.logo(for: tab.provider)
                if isSelected || !showsNameOnlyWhenSelected {
                    Text(tab.provider.segmentLabel)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(Theme.ink)
                }
                if let percent {
                    // Small coloured text needs a second signal and ink for its contrast
                    // (docs/design/rules.md, "Colour"): past a threshold the value is ink with an alert icon.
                    if tab.tone != .normal {
                        TablerIconView(.alertTriangle, size: 9, color: tab.tone.color)
                    }
                    Text(percent)
                        .font(.system(size: 10, weight: tab.tone == .normal ? .regular : .semibold, design: .monospaced))
                        .foregroundStyle(tab.tone == .normal ? Theme.inkSecondary : Theme.ink)
                }
            }
            .fixedSize()
            // The popover height change runs in the same transaction and must not move the label.
            .transaction { $0.animation = nil }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background {
                // Only the selected background slides (docs/design/rules.md, "Motion").
                if isSelected {
                    selectedBackground(for: tab.provider).matchedGeometryEffect(id: "selectedTab", in: tabSelection)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isSelected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(tooltip(for: tab, isSelected: isSelected))
        .accessibilityLabel(ProviderTabSummary.spokenLabel(name: tab.provider.segmentLabel, percent: percent, tone: tab.tone))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(tab.tooltip ?? "")
    }

    private func tooltip(for tab: ProviderTab, isSelected: Bool) -> String? {
        guard showsNameOnlyWhenSelected, !isSelected else { return tab.tooltip }
        return [tab.provider.segmentLabel, tab.tooltip].compactMap { $0 }.joined(separator: "\n")
    }

    private func selectedBackground(for provider: UsageProvider) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        return shape.fill(Theme.card)
            .overlay(shape.fill(provider == .claude && showProviderTint ? Theme.claudeLogo.opacity(0.12) : .clear))
            .overlay(shape.strokeBorder(Theme.hairline))
    }

    private var breadcrumb: some View {
        HStack(spacing: 6) {
            Button {
                screen = .overview
            } label: {
                HStack(spacing: 5) {
                    TablerIconView(.chevronLeft, size: 12, color: Theme.inkSecondary)
                    Self.logo(for: provider)
                    Text(provider.segmentLabel)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.inkSecondary)
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to \(provider.segmentLabel)")
            Text("/")
                .font(.system(size: 12))
                .foregroundStyle(Theme.inkTertiary)
                .accessibilityHidden(true)
            Text(screen.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Spacer()
        }
        .frame(height: 34)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }

    static func logo(for provider: UsageProvider, size: CGFloat = 13) -> some View {
        Group {
            switch provider {
            case .claude:
                ClaudeLogoShape().fill(Theme.claudeLogo)
            case .codex:
                if let icon = provider.brandIcon { TablerIconView(icon, size: size, color: Theme.ink) }
            case .antigravity:
                AntigravityMark(size: size)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension UsageProvider {
    /// The Tabler brand mark of providers without a drawn logo shape. Claude has its own shape.
    var brandIcon: TablerIcon? {
        switch self {
        case .claude: nil
        case .codex: .brandOpenai
        case .antigravity: .brandAntigravity
        }
    }
}
