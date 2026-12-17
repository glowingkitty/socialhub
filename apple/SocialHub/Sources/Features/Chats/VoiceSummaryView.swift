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
    var sentAt: Date? = nil
    var received = false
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
        // Hidden by the setting, unless asked for on this message.
        let wanted = OnDeviceSummary.visible || store.requestCount(key) > 0
        let summary: String? = { guard wanted else { return nil }; if case .done(let local) = state { return local.text }; return shared?.text }()
        let note: String? = { if case .done(let local) = state { return MessageSummaries.note(local.model) }; return shared?.note }()
        let showFull = fullPreference ?? followingPlayback
        VStack(alignment: .leading, spacing: 4) {
            if case .working(let phase) = state {
                SummaryProgressView(phase: phase) { store.cancel(key) }
            }
            if let summary, !showFull {
                SummaryParagraph(text: summary, note: note)
                    .accessibilityIdentifier(kind == .voice ? "voice-summary" : "message-summary")
            } else {
                fullText()
            }
            if case .failed(let reason) = state {
                SummaryFailureNote(reason: reason)
            }
            if summary == nil, wanted, SummaryModelStore.shared.offers(key, received: received, text: text) {
                SummaryOfferCard().onAppear { SummaryModelStore.shared.offered(key) }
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
            await store.load(key, context: text, share: share(), sharedExists: shared != nil)
        }
        .task(id: Automatic(key: key, text: text, ready: automatic && scenePhase == .active && OnDeviceSummary.model != nil)) {
            // Automatic only when nobody in the chat has shared one yet; checked again before sharing.
            guard chatId != nil, automatic, scenePhase == .active, OnDeviceSummary.model != nil, shared == nil,
                  store.state(key) == .idle, VoiceSummary.isEligible(text: text) else { return }
            let messageId = messageId, part = part
            store.run(key, kind: kind, source: { [text] _ in text }, share: share(), manual: false,
                      sentAt: sentAt ?? .distantPast, stillWanted: { [model] in
                guard let chat = model.conversation(chatId ?? "") else { return true }
                return MessageSummaries.shared(chat.messages)["\(messageId)/\(part)"] == nil
            })
        }
        .onChange(of: store.requestCount(key)) {
            guard chatId != nil, text.contains(where: { !$0.isWhitespace }) else { return }
            fullPreference = nil
            // "Summarize again" replaces the shown summary for everyone.
            let again = shared != nil || summary != nil
            store.run(key, kind: kind, source: { [text] _ in text }, share: share(), again: again)
        }
    }

    private func share() -> MessageSummaryStore.Share? {
        guard let chatId else { return nil }
        return model.summaryShare(chatId: chatId, target: messageId, part: part)
    }
}

/// The sparkle heading, the paragraph and who made it.
/// "Turn on local AI summaries?" (Marco, 16 Dec 2026): asked once; "Not now" hides it for good.
struct SummaryOfferCard: View {
    @Environment(\.theme) private var theme
    private var store: SummaryModelStore { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Voice.summaryOfferTitle).font(.lexend(13, .bold))
            Text(L10n.Voice.summaryOfferDetail(size: store.gemma?.size ?? ""))
                .font(.lexend(12)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                button(L10n.Voice.summaryOfferOn, "summary-offer-on") { store.turn(true) }
                button(L10n.Voice.summaryOfferLater, "summary-offer-later") { store.turn(false) }
            }
        }
        .foregroundStyle(theme.ink)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme.surfaceStrong))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary-offer")
    }

    private func button(_ label: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.lexend(13, .semibold)).foregroundStyle(theme.accent)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier(id)
    }
}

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

/// A genuine loading phase followed by progress through the transcript.
struct SummaryProgressView: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reducedMotion
    let phase: OnDeviceSummary.Phase
    let cancel: () -> Void

    private var label: String {
        switch phase {
        case .reading: L10n.Voice.summaryReading
        case .loading: L10n.Voice.summaryLoading
        case .generating(nil): L10n.Voice.summarising
        case .generating(let progress?):
            L10n.Voice.summaryProgress(percent: progress.formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale)))
        }
    }

    private var fraction: Double? {
        switch phase {
        case .loading: nil
        case .reading(let fraction), .generating(let fraction): fraction
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles").font(.system(size: 12.8, weight: .semibold)).accessibilityHidden(true)
                Text(label)
                    .font(.lexend(12, .semibold))
                    .accessibilityIdentifier("summary-phase")
                Spacer(minLength: 8)
                Button(action: cancel) {
                    Text(L10n.Common.cancel).font(.lexend(12.8, .semibold)).underline()
                }
                .buttonStyle(.pressableFlat)
                .foregroundStyle(theme.accent)
                .accessibilityIdentifier("summary-cancel")
            }
            if let fraction {
                ProgressView(value: fraction).accessibilityLabel(label)
            } else {
                indeterminateBar
            }
        }
        .foregroundStyle(theme.ink)
        .tint(theme.accent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary-progress")
    }

    private var indeterminateBar: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: reducedMotion)) { timeline in
            GeometryReader { geometry in
                let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                let position = reducedMotion ? 0.5 : 1 - abs(2 * phase - 1)
                let segment = geometry.size.width * 0.3
                Capsule()
                    .fill(theme.accent.opacity(0.2))
                    .overlay(alignment: .leading) {
                        Capsule().fill(theme.accent).frame(width: segment)
                            .offset(x: (geometry.size.width - segment) * position)
                    }
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

}

struct SummaryFailureNote: View {
    @Environment(\.theme) private var theme
    let reason: VoiceSummary.Failure

    private var label: String {
        switch reason {
        case .short: L10n.Voice.summaryShort
        case .unavailable, .noMetal: L10n.Voice.summaryUnavailable
        case .modelLoad: L10n.Voice.summaryLoadFailed
        case .missingModel: L10n.Voice.summaryModelMissing
        case .memory: L10n.Voice.summaryMemory
        case .contextAllocation: L10n.Voice.summaryContextAllocation
        case .context, .tokenization: L10n.Voice.summaryContext
        case .outputLimit: L10n.Voice.summaryOutputLimit
        case .empty: L10n.Voice.summaryEmpty
        case .format, .grounding: L10n.Voice.summaryRejected
        case .source: L10n.Voice.summarySourceFailed
        case .interrupted: L10n.Voice.summaryInterrupted
        case .decode: L10n.Voice.summaryRuntimeFailed
        }
    }

    var body: some View {
        Text(label).font(.lexend(12)).foregroundStyle(theme.muted)
            .accessibilityIdentifier("summary-failed")
    }
}
