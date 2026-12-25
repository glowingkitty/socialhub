// The one request stack at the top of People (docs/specs/message-requests.md "One request stack",
// docs/specs/invite-links.md): message requests ("Wants to message you" + their first message)
// and connection requests ("Says you've met" + where and when) share one stack, one card at a time
// with "1 of N" (RequestCardsView: accept right, decline left, ✓/✕ outside the card, arrow keys,
// VoiceOver actions). Report and Block sit in the card's "…" menu; right after a decline the
// stack offers Block and Report once more for that person. Accepting a message request opens the
// normal end-to-end encrypted chat that starts with their message (it does not make you "met");
// accepting "we've met" connects and opens "where you met". Declines are silent; Settings lists
// them with Undo. Block asks first ("<name> can’t send you message requests or see you in People
// anymore. They aren’t told."). Haptics are native extras.
//
// Web counterparts: frontend/src/lib/components/PeopleRequests.tsx, RequestCards.tsx,
// RequestCards.css, frontend/src/lib/components/ReportDialog.tsx (kinds message_request, profile)
import SwiftUI
import SocialHubKit

struct PeopleRequestsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    let messages: [MessageRequest]
    let meet: [PendingRequest]
    let availableWidth: CGFloat

    @State private var reporting: PeopleRequestItem?
    @State private var blockAsk: (request: PeopleRequestItem, hide: () -> Void, declined: Bool)?
    @State private var status = ""
    @State private var acceptedChat: String?

    var body: some View {
        // Always laid out (empty when nothing is pending), so the stack's own status line and the
        // follow-up after the last decline stay.
        VStack(spacing: 8) {
            RequestCardsView(requests: PeopleRequestStack.items(messages: messages, meet: meet), availableWidth: availableWidth,
                             copy: { RequestCardsCopy<PeopleRequestItem>.of($0) }, label: PeopleRequestStack.label,
                             accept: { model, item, _ in
                                 status = ""
                                 switch item {
                                 case .message(let request): acceptedChat = try await model.acceptMessageRequest(request)
                                 case .meet(let request): try await model.acceptRequest(request)
                                 }
                             },
                             afterAccept: { model, item, reduced in
                                 switch item {
                                 case .message:
                                     if let chat = acceptedChat { model.openAcceptedMessageRequest(chatId: chat, reduced: reduced) }
                                     acceptedChat = nil
                                 case .meet(let request): model.openAccepted(request, reduced: reduced)
                                 }
                             },
                             reject: { model, item in
                                 status = ""
                                 withAnimation(Motion.fade) { blockAsk = nil }
                                 try await decline(model, item)
                             },
                             menu: { item, hide in
                                 [RequestMenuItem(id: "report", title: MessageRequestCopy.report, icon: .report) { status = ""; reporting = item },
                                  RequestMenuItem(id: "block", title: MessageRequestCopy.block, icon: .block, danger: true) {
                                      status = ""
                                      withAnimation(Motion.fade) { blockAsk = (item, hide, false) }
                                  }]
                             },
                             detail: { item in detail(item) },
                             followUp: { item, done in followUp(item, done: done) })
            if let ask = blockAsk { blockConfirm(ask.request, hide: ask.hide, declined: ask.declined) }
            if !status.isEmpty {
                Text(status)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("people-requests-status")
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("people-requests")
        .coverPresentation(item: $reporting) { item in
            ReportPostDialog(kind: item.kind == .message ? .messageRequest : .profile, encrypted: item.kind == .message,
                             close: { reporting = nil }) { reason, note in
                switch item {
                case .message(let request): try await model.reportMessageRequest(request, reason: reason, note: note)
                case .meet(let request): try await model.reportProfile(request.personId, reason: reason, note: note)
                }
                status = MessageRequestCopy.reported
                AccessibilityNotification.Announcement(status).post()
            }
            .environment(model)
            .environment(\.theme, theme)
            .environment(\.reducedMotion, reduced)
            .presentationBackground(.clear)
        }
    }

    @MainActor private func decline(_ model: AppModel, _ item: PeopleRequestItem) async throws {
        switch item {
        case .message(let request): try await model.declineMessageRequest(request)
        case .meet(let request): try await model.rejectRequest(request)
        }
    }

    // MARK: Under the card

    @ViewBuilder private func detail(_ item: PeopleRequestItem) -> some View {
        switch item {
        case .message(let request):
            VStack(alignment: .leading, spacing: 0) {
                if let reply = request.pictureReply {
                    PictureReplyQuote(reply: reply).padding(.top, 6)
                }
                firstMessageText(request)
            }
        case .meet(let request):
            if let text = PeopleRequestStack.metWhereWhen(request) {
                Text(text)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.top, RefinedDesign.isOn ? 0 : 4)
                    .accessibilityIdentifier("request-met-where")
            }
        }
    }

    private func firstMessageText(_ request: MessageRequest) -> some View {
        Text(request.text ?? MessageRequestCopy.unreadable)
            .font(RefinedDesign.isOn ? RefinedText.body : .lexend(15.2))
            .lineSpacing(3)
            .foregroundStyle(request.text == nil ? theme.muted : theme.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(FirstMessageSurface(availableWidth: availableWidth))
            .accessibilityLabel(request.text.map { L10n.Requests.mrMessagePreview(message: $0) } ?? MessageRequestCopy.unreadable)
            .accessibilityIdentifier("message-request-text")
    }

    // MARK: After a decline: Block or Report them too (web .request-follow-up)

    private func followUp(_ item: PeopleRequestItem, done: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Text(PeopleRequestStack.followUp(item))
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("request-status")
            HStack(spacing: 8) {
                ProfileButton(title: MessageRequestCopy.report, kind: .outline, identifier: "request-follow-up-report") {
                    done()
                    reporting = item
                }
                ProfileButton(title: MessageRequestCopy.block, kind: .outline, identifier: "request-follow-up-block") {
                    done()
                    withAnimation(Motion.fade) { blockAsk = (item, {}, true) }
                }
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 16)
        .frame(maxWidth: RefinedDesign.isOn ? 390 : 360)
        .background(RefinedDesign.isOn ? theme.surface : theme.surfaceSoft,
                    in: RoundedRectangle(cornerRadius: RefinedDesign.isOn ? 20 : 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(PeopleRequestStack.followUpLabel(item.name))
        .accessibilityIdentifier("request-follow-up")
        .onAppear { AccessibilityNotification.Announcement(PeopleRequestStack.followUp(item)).post() }
    }

    // MARK: Block

    private func blockConfirm(_ item: PeopleRequestItem, hide: @escaping () -> Void, declined: Bool) -> some View {
        VStack(spacing: 8) {
            Text(MessageRequestCopy.blockConfirm(item.name))
                .font(.lexend(14.4))
                .foregroundStyle(theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "request-block-cancel") {
                    withAnimation(Motion.fade) { blockAsk = nil }
                }
                ProfileButton(title: MessageRequestCopy.block, kind: .primary, identifier: "request-block-confirm") {
                    block(item, hide: hide, declined: declined)
                }
            }
        }
        .frame(maxWidth: 360)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(MessageRequestCopy.blockQuestion(item.name))
        .accessibilityIdentifier("request-block-dialog")
    }

    /// Block: the server-side block and this device's list; a request still on the stack is also
    /// declined (silently, like a decline) and leaves the stack.
    private func block(_ item: PeopleRequestItem, hide: @escaping () -> Void, declined: Bool) {
        Task { @MainActor in
            do {
                switch item {
                case .message(let request): try await model.blockMessageRequester(request)
                case .meet(let request):
                    try await model.blockFromChat(request.personId)
                    if !declined { try? await model.rejectRequest(request) }
                }
                hide()
                Haptics.tap()
                status = MessageRequestCopy.blocked(item.name)
            } catch {
                status = CoreErrors.message(error, fallback: L10n.Chats.tryAgainError)
            }
            withAnimation(Motion.fade) { blockAsk = nil }
            AccessibilityNotification.Announcement(status).post()
        }
    }
}

/// The first message under its card: a bubble today, a full-width field in the refined design.
private struct FirstMessageSurface: ViewModifier {
    @Environment(\.theme) private var theme
    let availableWidth: CGFloat

    func body(content: Content) -> some View {
        if RefinedDesign.isOn {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12).padding(.horizontal, 16)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .frame(maxWidth: 390)
        } else {
            content
                .padding(.vertical, 10).padding(.horizontal, 14)
                .background(UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 4, bottomTrailingRadius: 14,
                                                   topTrailingRadius: 14, style: .continuous).fill(theme.surfaceStrong))
                .frame(maxWidth: min(360, availableWidth))
                .padding(.top, 6)
        }
    }
}
