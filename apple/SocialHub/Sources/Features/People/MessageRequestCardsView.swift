// "Wants to message you" at the top of People (docs/specs/message-requests.md): message requests
// from people you haven't met, one card at a time, above and apart from "These people say you've
// met". The same card and gestures as RequestCardsView (accept right, decline left, buttons
// outside the card, arrow keys, VoiceOver actions), with their first message under the card and
// Report and Block below it. Accepting opens the normal end-to-end encrypted chat that starts with
// their message; it does not make you "met". Declining is silent; Settings lists it with Undo.
// Block asks first ("<name> can’t send you message requests or see you in People anymore. They
// aren’t told."). Haptics are native extras.
//
// Web counterparts: frontend/src/lib/components/MessageRequestCards.tsx, RequestCards.tsx,
// RequestCards.css (.message-request-*), frontend/src/lib/components/ReportDialog.tsx (kind message_request)
import SwiftUI
import SocialHubKit

struct MessageRequestCardsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    let requests: [MessageRequest]
    let availableWidth: CGFloat

    @State private var reporting: MessageRequest?
    @State private var blockAsk: (request: MessageRequest, hide: () -> Void)?
    @State private var status = ""

    var body: some View {
        // Always laid out (empty when nothing is pending), so the stack's own status line
        // ("Declined Jonas. …") stays after the last card left.
        VStack(spacing: 8) {
            RequestCardsView(requests: requests, availableWidth: availableWidth, copy: .message,
                             accept: { model, request, _ in
                                 let chat = try await model.acceptMessageRequest(request)
                                 acceptedChat = chat
                             },
                             afterAccept: { model, _, reduced in
                                 if let chat = acceptedChat { model.openAcceptedMessageRequest(chatId: chat, reduced: reduced) }
                                 acceptedChat = nil
                             },
                             reject: { model, request in try await model.declineMessageRequest(request) },
                             detail: { request in firstMessage(request) },
                             footer: { request, hide in tools(request, hide: hide) })
            if let ask = blockAsk { blockConfirm(ask.request, hide: ask.hide) }
            if !status.isEmpty {
                Text(status)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("message-request-tools-status")
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("message-requests")
        .coverPresentation(item: $reporting) { request in
            ReportPostDialog(kind: .messageRequest, encrypted: true, close: { reporting = nil }) { reason, note in
                try await model.reportMessageRequest(request, reason: reason, note: note)
                status = MessageRequestCopy.reported
                AccessibilityNotification.Announcement(status).post()
            }
            .environment(model)
            .environment(\.theme, theme)
            .environment(\.reducedMotion, reduced)
            .presentationBackground(.clear)
        }
    }

    /// The accepted chat, held between accept and opening it (after the card left).
    @State private var acceptedChat: String?

    /// Their first message under the card, as a chat bubble (web `.message-request-text`).
    private func firstMessage(_ request: MessageRequest) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // A reply to your profile picture (docs/specs/profile-picture-history.md).
            if let reply = request.pictureReply {
                PictureReplyQuote(reply: reply).padding(.top, 6)
            }
            firstMessageText(request)
        }
    }

    private func firstMessageText(_ request: MessageRequest) -> some View {
        Text(request.text ?? MessageRequestCopy.unreadable)
            .font(.lexend(15.2))
            .lineSpacing(3)
            .foregroundStyle(request.text == nil ? theme.muted : theme.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 10).padding(.horizontal, 14)
            .background(UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 4, bottomTrailingRadius: 14,
                                               topTrailingRadius: 14, style: .continuous).fill(theme.surfaceStrong))
            .frame(maxWidth: min(360, availableWidth))
            .padding(.top, 6)
            .accessibilityLabel(request.text.map { L10n.Requests.mrMessagePreview(message: $0) } ?? MessageRequestCopy.unreadable)
            .accessibilityIdentifier("message-request-text")
    }

    /// Report and Block (web `.message-request-tools`: muted, underlined).
    private func tools(_ request: MessageRequest, hide: @escaping () -> Void) -> some View {
        HStack(spacing: 18) {
            toolButton(MessageRequestCopy.report, identifier: "message-request-report") {
                status = ""
                reporting = request
            }
            toolButton(MessageRequestCopy.block, identifier: "message-request-block") {
                status = ""
                withAnimation(Motion.fade) { blockAsk = (request, hide) }
            }
        }
        .padding(.top, 4)
    }

    private func toolButton(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(13.6))
                .underline()
                .foregroundStyle(theme.muted)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier(identifier)
    }

    private func blockConfirm(_ request: MessageRequest, hide: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
        Text(MessageRequestCopy.blockConfirm(request.name))
            .font(.lexend(14.4))
            .foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 8) {
            ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "message-request-block-cancel") {
                withAnimation(Motion.fade) { blockAsk = nil }
            }
            ProfileButton(title: MessageRequestCopy.block, kind: .primary, identifier: "message-request-block-confirm") {
                block(request, hide: hide)
            }
        }
        }
        .frame(maxWidth: 360)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(MessageRequestCopy.blockQuestion(request.name))
        .accessibilityIdentifier("message-request-block-dialog")
    }

    private func block(_ request: MessageRequest, hide: @escaping () -> Void) {
        Task { @MainActor in
            do {
                try await model.blockMessageRequester(request)
                hide()
                Haptics.tap()
                status = MessageRequestCopy.blocked(request.name)
            } catch {
                status = CoreErrors.message(error, fallback: L10n.Chats.tryAgainError)
            }
            withAnimation(Motion.fade) { blockAsk = nil }
            AccessibilityNotification.Announcement(status).post()
        }
    }
}
