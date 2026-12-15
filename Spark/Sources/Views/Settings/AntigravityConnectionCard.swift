import SwiftUI

/// The Antigravity card in Settings > Connections. There is nothing to sign in to: Spark only
/// reads the transcripts the Antigravity CLI keeps on this Mac, so the card says whether it found any.
struct AntigravityConnectionCard: View {
    @EnvironmentObject var antigravity: AntigravityState

    private var line: ConnectionLine {
        ConnectionSummary.antigravity(isEnabled: antigravity.isEnabled, isAvailable: antigravity.isAvailable)
    }

    var body: some View {
        SettingsCard {
            ConnectionHeader(name: "Antigravity", line: line) {
                AntigravityMark(size: 22)
            } trailing: {
                HStack(spacing: 10) {
                    if line.state == .notFound {
                        Button("Check again") { antigravity.applySettingsChange() }
                            .buttonStyle(.paper)
                    }
                    Toggle("Show Antigravity", isOn: $antigravity.isEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Theme.ink)
                }
            }
            SettingsDivider()
            SettingsToggle(
                title: "Read plan limits",
                subtitle: "Starts the Antigravity CLI (agy usage) now and then. Spark never reads its sign-in.",
                isOn: $antigravity.readsLimits
            )
            SettingsDivider()
            SettingsNote(text: note)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .onChange(of: antigravity.isEnabled) { antigravity.applySettingsChange() }
        .onChange(of: antigravity.readsLimits) { antigravity.applyLimitsSetting() }
    }

    private var note: String {
        let path = AntigravityHome.directory().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        return "Counts tokens of local CLI sessions in \(path). The plan limits come from the CLI's own usage command, "
            + "which needs version 1.5.22 or later. Spark never reads the sign-in and never contacts Google itself. "
            + "Older CLI versions write no token counts."
    }
}
