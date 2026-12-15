// A message part's AI summary (Marco, 14 Dec 2026): one paragraph with the sparkle, the model note and
// "Show full message". Automatic for long voice messages; for text messages and PDFs only through
// "Summarize" in the message menu. A summary shared by anyone in the chat shows on every device; one
// made here replaces it for everyone ("Summarize again"). MessageSummaryStore.swift does the work.
// Web counterparts: frontend/src/lib/components/MessageSummary.tsx, ChatFiles.tsx and MessageBubble.tsx.
import SocialHubKit
import SwiftUI

/// The open chat's shared summaries by "messageId/part" (MessageSummaries.shared).
extension EnvironmentValues {
    @Entry var sharedSummaries: [String: MessageSummaryRecord] = [:]
    @Entry var summaryChatId: String? = nil
}

struct VoiceSummaryView<FullText: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.sharedSummaries) private var sharedSummaries
    @Environment(\.summaryChatId) private var chatId
    @Environment(AppModel.self) private var model
    let messageId: String
    let part: String
    let text: String
    var kind: VoiceSummary.Kind = .voice
    /// Long voice messages: made without asking when nobody in the chat has shared one yet.
    var automatic = false
    var followingPlayback = false
    @ViewBuilder let fullText: () -> FullText

    @State private var fullPreference: Bool?
    private var store: MessageSummaryStore { .shared }

    private var key: String { MessageSummaryStore.key(chatId ?? "", messageId, part) }
    private var shared: MessageSummaryRecord? { sharedSummaries["\(messageId)/\(part)"] }

    private struct Automatic: Equatable {
        let key: String
        let text: String
        let ready: Bool
    }

    var body: some View {
        let state = store.state(key)
        let summary: String? = { if case .done(let local) = state { return local.text }; return shared?.text }()
        let note: String? = { if case .done(let local) = state { return MessageSummaries.note(local.model) }; return shared?.note }()
        let showFull = fullPreference ?? followingPlayback
        VStack(alignment: .leading, spacing: 4) {
            if case .working(let progress) = state {
                SummaryProgressView(progress: progress) { store.cancel(key) }
            }
            if let summary, !showFull {
                SummaryParagraph(text: summary, note: note)
                    .accessibilityIdentifier(kind == .voice ? "voice-summary" : "message-summary")
            } else {
                fullText()
            }
            if state == .failed, store.requestCount(key) > 0 {
                Text(L10n.Voice.summaryTooShort).font(.lexend(11.5)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("summary-failed")
            }
            if summary != nil {
                Button {
                    fullPreference = !showFull
                } label: {
                    Text(showFull ? L10n.Voice.showSummary : part.hasPrefix("voice-") ? L10n.Calls.cardShowTranscript : L10n.Voice.summaryShowFull)
                        .underline().font(.lexend(12.8, .semibold)).foregroundStyle(theme.accent)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("summary-full-message")
            }
        }
        .task(id: "\(key)|\(text)") {
            guard chatId != nil, text.contains(where: { !$0.isWhitespace }) else { return }
            await store.load(key, context: text, share: share(again: false), sharedExists: shared != nil)
        }
        .task(id: Automatic(key: key, text: text, ready: automatic && scenePhase == .active && OnDeviceSummary.model != nil)) {
            // Automatic only when nobody in the chat has shared one yet; checked again before sharing.
            guard chatId != nil, automatic, scenePhase == .active, OnDeviceSummary.model != nil, shared == nil,
                  store.state(key) == .idle, VoiceSummary.isEligible(text: text) else { return }
            let messageId = messageId, part = part
            store.run(key, kind: kind, source: { [text] _ in text }, share: share(again: false), stillWanted: { [model] in
                guard let chat = model.conversation(chatId ?? "") else { return true }
                return MessageSummaries.shared(chat.messages)["\(messageId)/\(part)"] == nil
            })
        }
        .onChange(of: store.requestCount(key)) {
            guard chatId != nil, text.contains(where: { !$0.isWhitespace }) else { return }
            fullPreference = nil
            // "Summarize again" replaces the shown summary for everyone.
            let again = shared != nil || summary != nil
            store.run(key, kind: kind, source: { [text] _ in text }, share: share(again: again))
        }
    }

    private func share(again: Bool) -> MessageSummaryStore.Share? {
        guard let chatId else { return nil }
        return model.summaryShare(chatId: chatId, target: messageId, part: part, again: again)
    }
}

/// The sparkle heading, the paragraph and who made it.
struct SummaryParagraph: View {
    @Environment(\.theme) private var theme
    var title = L10n.Voice.summaryTitle
    let text: String
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12.8, weight: .semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.lexend(12.8, .bold))
                    .accessibilityAddTraits(.isHeader)
            }
            Text(verbatim: text)
                .font(.lexend(DesignTokens.fontBody))
                .lineSpacing(2.4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("summary-text")
            if let note {
                Text(note).font(.lexend(11.5)).foregroundStyle(theme.muted)
            }
        }
        .foregroundStyle(theme.ink)
        .accessibilityElement(children: .contain)
    }
}

/// "Summarising…" with a bar (real progress for long sources) and Cancel (web `SummaryProgress`).
struct SummaryProgressView: View {
    @Environment(\.theme) private var theme
    let progress: Double?
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").font(.system(size: 12.8, weight: .semibold)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(progress.map { L10n.Voice.summaryProgress(percent: $0.formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale))) }
                     ?? L10n.Voice.summarising)
                    .font(.lexend(12, .semibold))
                if let progress {
                    ProgressView(value: progress)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            Button(L10n.Common.cancel, action: cancel)
                .font(.lexend(12.8, .semibold))
                .buttonStyle(.pressableFlat)
                .foregroundStyle(theme.accent)
                .accessibilityIdentifier("summary-cancel")
        }
        .foregroundStyle(theme.ink)
        .tint(theme.accent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary-progress")
    }
}
