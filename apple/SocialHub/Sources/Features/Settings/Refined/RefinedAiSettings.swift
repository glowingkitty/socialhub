// Settings → AI, refined: show summaries, and whether this device writes them itself. The state of the
// model's download stands below, as today.
//
// Web counterpart: frontend/src/lib/components/refined-settings/SummaryModelSettings.tsx
import SwiftUI
import SocialHubKit

struct RefinedSummaryModelSettingsView: View {
    @Environment(\.theme) private var theme
    @AppStorage(OnDeviceSummary.shownKey) private var shown = true
    private var store: SummaryModelStore { .shared }

    var body: some View {
        if store.engine != .none {
            RefinedSettingsBlock(title: L10n.Settings.psSummaries, identifier: "ai-summaries") {
                RefinedSettingsSwitch(.doc, L10n.Settings.showSummaries, isOn: shown, identifier: "show-summaries") { shown = $0 }
                RefinedSettingsSwitch(.chip, L10n.Settings.localSummaries, isOn: store.isOn, identifier: "local-summaries") { store.turn($0) }
            }
            VStack(alignment: .leading, spacing: 8) {
                if store.engine == .apple {
                    note(AppleAdvancedModel.available ? L10n.Settings.localSummariesApple : L10n.Settings.localSummariesNotReady)
                } else if let candidate = store.gemma {
                    model(candidate)
                }
            }
            .padding(.horizontal, 4)
            .foregroundStyle(theme.ink)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(RefinedText.value).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func model(_ candidate: SummaryModelStore.Candidate) -> some View {
        let id = candidate.id
        note("Gemma 4 E2B · \(candidate.size)") // i18n-ignore: model name
        note(L10n.Settings.summaryWifi)
        if let progress = store.progress[id] {
            HStack(spacing: 10) {
                ZStack {
                    Circle().strokeBorder(theme.line, lineWidth: 3)
                    Circle().trim(from: 0, to: max(0, min(1, progress.fraction)))
                        .stroke(theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
                note(progress.verifying ? L10n.Settings.downloadVerifying
                     : progress.waitingForWiFi ? L10n.Settings.summaryWaiting
                     : progress.fraction.formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale)))
                action(L10n.Common.cancel, "cancel", id) { store.turn(false) }
            }
        } else if store.installed.contains(id) {
            HStack(spacing: 16) {
                note(L10n.Settings.localSummariesUses(size: candidate.size))
                action(L10n.Common.delete, "delete", id) { store.remove(candidate) }
            }
        } else if store.isOn {
            HStack(spacing: 16) {
                action(store.failed.contains(id) ? L10n.Common.retry : L10n.Settings.summaryDownload, "download", id) {
                    store.turn(true)
                }
                if store.hasPartial(candidate) {
                    action(L10n.Common.delete, "delete", id) { store.remove(candidate) }
                }
            }
        }
        if store.failed.contains(id) {
            note(store.interrupted.contains(id) ? L10n.Settings.summaryCheckStopped : L10n.Settings.summaryTransferFailed)
        }
    }

    private func action(_ label: String, _ operation: String, _ id: String, perform: @escaping () -> Void) -> some View {
        RefinedSmallButton(title: label, identifier: "summary-model-\(operation)-\(id)", action: perform)
    }
}
