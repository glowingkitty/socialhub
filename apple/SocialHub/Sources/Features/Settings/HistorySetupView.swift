// "Bring your chat history" (docs/specs/chat-history.md "New device"): from one of your signed-in
// devices (it shows the same code and you approve there), from a backup file or the cloud backup,
// or continue without history. Opened from the chat list banner after signing in on a new device
// and from Settings → Storage & data → Chat history. While waiting it looks for the approval every
// 3 s; the core imports the history, the journal commits it, and only then is the transfer
// completed (CoreClient `afterCommit`).
//
// Web counterparts: frontend/src/lib/components/HistorySetup.tsx (+ ChatHistorySettings.css)
import SwiftUI
import SocialHubKit

struct HistorySetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let history: any HistoryService
    let close: () -> Void
    @State private var step: Step = .choose
    @State private var transfer: OwnHistoryTransfer = .none
    @State private var error = ""

    enum Step: Equatable { case choose, transfer, file, cloud }

    var body: some View {
        switch step {
        case .file: RestoreHistorySheet(history: history, from: .file, close: close)
        case .cloud: RestoreHistorySheet(history: history, from: .cloud, close: close)
        case .choose, .transfer:
            CompactSheet(label: step == .choose ? HistoryCopy.setupTitle : HistoryCopy.waitingTitle, maxWidth: 480, onClose: close) {
                if step == .choose { choose } else { waiting }
            }
            .accessibilityIdentifier("history-setup")
        }
    }

    @ViewBuilder private var choose: some View {
        Text(HistoryCopy.setupTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
        Text(HistoryCopy.setupNote).font(.lexend(14.4)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
        VStack(spacing: 8) {
            choice(HistoryCopy.setupTransfer, HistoryCopy.setupTransferNote, identifier: "history-setup-transfer") { Task { await ask() } }
            choice(HistoryCopy.setupFile, HistoryCopy.fileNote, identifier: "history-setup-file") { step = .file }
            choice(HistoryCopy.setupCloud, HistoryCopy.cloudNote, identifier: "history-setup-cloud") { step = .cloud }
            choice(HistoryCopy.setupSkip, HistoryCopy.setupSkipNote, quiet: true, identifier: "history-setup-skip", action: close)
        }
        if !error.isEmpty {
            Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("history-setup-error")
        }
    }

    /// One source (web `.history-choice`): a title and its note; "Continue without history" is quiet.
    private func choice(_ title: String, _ note: String, quiet: Bool = false, identifier: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink)
                Text(note).font(.lexend(12.5)).foregroundStyle(theme.muted).lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(quiet ? theme.surfaceSoft : theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(quiet ? .clear : theme.line, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var waiting: some View {
        Text(HistoryCopy.waitingTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
        if case .requested(let code) = transfer {
            Text(HistoryCopy.waitingNote).font(.lexend(14.4)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
            Text(code).font(.lexend(32, .bold)).foregroundStyle(theme.ink).monospacedDigit().tracking(2)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .accessibilityLabel("Code \(code)")
                .accessibilityIdentifier("history-setup-code")
            Text(HistoryCopy.waitingOffline).font(.lexend(12.8)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("history-setup-waiting")
        } else {
            Text(transfer.isDeclined ? HistoryCopy.waitingDeclined : HistoryCopy.waitingExpired)
                .font(.lexend(14.4)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("history-setup-ended")
        }
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            ProfileButton(title: HistoryCopy.cancel, kind: .outline, identifier: "history-setup-cancel") {
                Task { try? await history.cancelTransfer() }
                close()
            }
            if !transfer.isWaiting {
                ProfileButton(title: HistoryCopy.askAgain, kind: .primary, identifier: "history-setup-again") { Task { await ask() } }
            }
        }
        .padding(.top, 4)
        .task(id: transfer.isWaiting) { await poll() }
    }

    private func ask() async {
        error = ""
        do {
            transfer = try await history.requestTransfer()
            step = .transfer
        } catch {
            self.error = HistoryCopy.error(error)
        }
    }

    /// Looks for the approval every 3 s while waiting (web `pollEvery`).
    private func poll() async {
        while transfer.isWaiting, !Task.isCancelled {
            try? await Task.sleep(for: HistoryLogic.setupPoll)
            guard !Task.isCancelled, let next = try? await history.transferStatus() else { continue }
            transfer = next
            if case .complete(let count) = next {
                if count > 0 { model.mirrorLive() }
                Haptics.success()
                model.notify(HistoryCopy.moved(count))
                close()
                return
            }
        }
    }
}

private extension OwnHistoryTransfer {
    var isWaiting: Bool { if case .requested = self { true } else { false } }
    var isDeclined: Bool { if case .declined = self { true } else { false } }
}
