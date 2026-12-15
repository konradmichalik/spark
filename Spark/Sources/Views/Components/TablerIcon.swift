import SwiftUI

/// Tabler Icons v3.46.0 (MIT), bundled as template image sets in `Assets.xcassets/Icons`.
/// Regenerate with `scripts/fetch-tabler-icons.sh`. `brand-antigravity` is Google's mark, drawn from its
/// official outline in one colour and added by hand: the script leaves it alone.
///
/// The raw value is the asset name. Adding a case without running the script fails
/// `TablerIconTests.testEveryIconResolvesToABundledAsset` rather than rendering an empty frame.
enum TablerIcon: String, CaseIterable {
    case activity
    case alertTriangle = "alert-triangle"
    case brandAntigravity = "brand-antigravity"
    case brandOpenai = "brand-openai"
    case calendarMonth = "calendar-month"
    case chevronLeft = "chevron-left"
    case chevronRight = "chevron-right"
    case circleArrowUp = "circle-arrow-up"
    case circleCheck = "circle-check"
    case externalLink = "external-link"
    case flame
    case helpCircle = "help-circle"
    case history
    case hourglass
    case key
    case link
    case power
    case refresh
    case refreshAlert = "refresh-alert"
    case settings
    case trendingUp = "trending-up"
    case world

    var assetName: String { rawValue }
}

/// Renders a bundled Tabler icon at an explicit point size.
///
/// Tabler draws on a 24pt grid with a 2pt stroke, so a 13pt render lands at a ~1.08pt stroke,
/// which sits close to SF Symbols at regular weight. Size is explicit rather than derived from
/// the font, because `.imageScale` on a bitmap-backed template gives inconsistent optical
/// weights across the popover's mix of caption and body text.
struct TablerIconView: View {
    let icon: TablerIcon
    var size: CGFloat = 13
    var color: Color = Theme.inkSecondary
    /// `true` (the default) hides the icon from the accessibility tree, which is right when it
    /// sits beside text that already carries the label — VoiceOver would otherwise announce the
    /// icon and its neighbor as two elements. Pass `false` when the icon *is* the control (an
    /// icon-only button with no adjacent text), so it isn't excluded from the enclosing control's
    /// accessibility element; pair that with an explicit `.accessibilityLabel` on the control.
    var isDecorative: Bool = true

    init(_ icon: TablerIcon, size: CGFloat = 13, color: Color = Theme.inkSecondary, isDecorative: Bool = true) {
        self.icon = icon
        self.size = size
        self.color = color
        self.isDecorative = isDecorative
    }

    var body: some View {
        Image(icon.assetName)
            .renderingMode(.template)
            .resizable()
            .frame(width: size, height: size)
            .foregroundStyle(color)
            .accessibilityHidden(isDecorative)
    }
}

/// A `Label` equivalent for bundled icons.
///
/// SwiftUI's `Label(_:systemImage:)` only takes SF Symbol names, so every button and link that
/// used one needs an icon-plus-text pair instead. Thirteen call sites need it, which is well past
/// the point where repeating the `HStack` at each one stops being cheaper than naming it.
struct TablerLabel: View {
    let title: String
    let icon: TablerIcon
    var size: CGFloat = 13
    var tint: Color = Theme.inkSecondary

    init(_ title: String, icon: TablerIcon, size: CGFloat = 13, tint: Color = Theme.inkSecondary) {
        self.title = title
        self.icon = icon
        self.size = size
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 4) {
            TablerIconView(icon, size: size, color: tint)
            Text(title)
        }
    }
}
