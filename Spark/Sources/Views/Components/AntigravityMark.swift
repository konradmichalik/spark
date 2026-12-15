import SwiftUI

/// Antigravity's own full-colour mark, as Claude's logo keeps its colour in tabs and cards. The menu
/// bar draws the one-colour `brand-antigravity` template instead.
struct AntigravityMark: View {
    var size: CGFloat = 13

    var body: some View {
        Image("AntigravityMark")
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
