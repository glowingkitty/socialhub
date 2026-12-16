// Web counterpart: frontend/src/lib/components/SummaryModelSettings.tsx.
import SocialHubKit
import SwiftUI

struct SummaryModelSettingsView: View {
    @Environment(\.theme) private var theme
    @State private var confirmation: SummaryModelStore.Candidate?
    private var store: SummaryModelStore { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Settings.summaryModel)
                .font(.lexend(16, .bold))
                .accessibilityAddTraits(.isHeader)
            Button { store.select(nil) } label: {
                HStack {
                    Text(L10n.Common.off)
                    Spacer()
                    if store.selected == nil { selectedMark }
                }
                .font(.lexend(14, .semibold))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityAddTraits(store.selected == nil ? .isSelected : [])
            .accessibilityIdentifier("summary-model-off")
            Text(store.supported ? L10n.Settings.summaryWifi : L10n.Settings.summaryUnavailable)
                .font(.lexend(12))
                .foregroundStyle(theme.muted)
            ForEach(store.candidates) { candidate in
                Divider().overlay(theme.line)
                row(candidate)
            }
        }
        .foregroundStyle(theme.ink)
        .coverPresentation(item: $confirmation) { candidate in
            ProfileConfirmDialog(title: L10n.Settings.summaryDownloadTitle,
                                 message: L10n.Settings.summaryDownloadConfirm(model: candidate.name, size: candidate.size),
                                 confirm: L10n.Settings.summaryDownload,
                                 onConfirm: {
                                     confirmation = nil
                                     store.download(candidate, confirmed: true)
                                 },
                                 onCancel: { confirmation = nil })
        }
    }

    private var selectedMark: some View {
        Image(systemName: "checkmark")
            .foregroundStyle(theme.accent)
            .accessibilityHidden(true)
    }

    private func row(_ candidate: SummaryModelStore.Candidate) -> some View {
        let id = candidate.id
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: candidate.name).font(.lexend(14, .semibold))
                Text(verbatim: candidate.size).font(.lexend(12)).foregroundStyle(theme.muted)
                Spacer(minLength: 0)
                if store.selected == id { selectedMark }
            }
            Text(description(id))
                .font(.lexend(12))
                .foregroundStyle(theme.muted)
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
                    Text(progress.verifying ? L10n.Settings.downloadVerifying
                         : progress.waitingForWiFi ? L10n.Settings.summaryWaiting
                         : progress.fraction.formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale)))
                        .font(.lexend(12)).foregroundStyle(theme.muted)
                    action(L10n.Common.cancel, "cancel", id) { store.cancel(candidate) }
                }
            } else if store.installed.contains(id) {
                HStack(spacing: 16) {
                    if store.selected != id { action(L10n.Settings.summaryUse, "use", id) { store.select(id) } }
                    action(L10n.Common.delete, "delete", id) { store.remove(candidate) }
                }
            } else if store.supported {
                HStack(spacing: 16) {
                    action(store.failed.contains(id) ? L10n.Common.retry : L10n.Settings.summaryDownload, "download", id) {
                        if store.hasConsent(candidate) { store.download(candidate) }
                        else { confirmation = candidate }
                    }
                    .disabled(!store.progress.isEmpty)
                    if store.hasPartial(candidate) {
                        action(L10n.Common.delete, "delete", id) { store.remove(candidate) }
                    }
                }
            }
            if store.failed.contains(id) {
                Text(store.interrupted.contains(id) ? L10n.Settings.summaryCheckStopped : L10n.Settings.summaryTransferFailed).font(.lexend(12)).foregroundStyle(theme.muted)
            }
        }
    }

    private func action(_ label: String, _ operation: String, _ id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(label).font(.lexend(13, .semibold)).foregroundStyle(theme.accent)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier("summary-model-\(operation)-\(id)")
    }

    private func description(_ id: String) -> String {
        switch id {
        case "qwen3.5-0.8b": L10n.Settings.summaryCompact
        case "qwen3.5-2b": L10n.Settings.summaryBalanced
        default: L10n.Settings.summaryLarge
        }
    }
}
