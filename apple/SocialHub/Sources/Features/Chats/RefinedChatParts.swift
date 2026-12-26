// Parts of an opened chat in the refined design: its header, the day above a run of messages and a
// mentioned project on top of a bubble. Views only; ChatScreen.swift owns what they do.
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx, ChatsRefined.css (`.chat-header`, `.chat-day`),
// frontend/src/lib/components/MessageBubble.css (`.bubble-project`)
import SocialHubKit
import SwiftUI

struct RefinedChatHeader<Call: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.inContextPane) private var beside
    let conversation: Conversation
    let partner: Person?
    let lastSeen: String?
    let backTitle: String
    let wide: Bool
    let back: () -> Void
    let viewProfile: () -> Void
    let showInfo: (() -> Void)?
    @ViewBuilder let call: () -> Call

    private var group: Bool { GroupChats.isGroup(conversation) }

    var body: some View {
        HStack(spacing: 8) {
            backButton
                .accessibilityLabel(backTitle == L10n.Common.chats || backTitle == "Chats" ? L10n.Chats.a11yBackToChats : L10n.Chats.a11yBackTo(name: backTitle)) // i18n-ignore: the default title of ChatHeader
                .accessibilityIdentifier("breadcrumb")
            person
            call()
            if let showInfo, conversation.request == nil {
                RefinedRoundButton(icon: .ellipsis, label: L10n.Chats.a11yChatInfo, iconSize: 20, lineWidth: 2.6,
                                   identifier: "chat-info-open", action: showInfo)
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 8)
        .padding(.leading, beside || wide ? 16 : 8)
        .padding(.trailing, 16)
    }

    @ViewBuilder private var backButton: some View {
        if beside || wide {
            RefinedBackPill(title: backTitle, action: back)
        } else {
            Button(action: back) {
                RefinedIcon(.chevronLeft, size: 24, lineWidth: 2.4)
                    .foregroundStyle(theme.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
        }
    }

    private var person: some View {
        Button(action: viewProfile) {
            HStack(spacing: 10) {
                portrait
                VStack(alignment: .leading, spacing: 0) {
                    Text(conversation.title).font(.lexend(17, .semibold)).foregroundStyle(theme.ink)
                    if let lastSeen {
                        Text(lastSeen).font(RefinedText.small).foregroundStyle(theme.muted)
                    }
                }
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(group ? L10n.Groups.a11yInfoFor(name: conversation.title) : conversation.title)
        .accessibilityValue(lastSeen ?? "")
        .accessibilityIdentifier(group ? "group-info-open" : "view-profile")
    }

    @ViewBuilder private var portrait: some View {
        if group {
            GroupAvatar(conversation: conversation, size: 44)
        } else if let partner {
            PersonPhoto(person: partner, size: 44)
        } else {
            Avatar(path: nil, size: 44)
        }
    }
}

struct RefinedChatDay: View {
    @Environment(\.theme) private var theme
    let day: String

    var body: some View {
        Text(day)
            .font(RefinedText.kicker)
            .foregroundStyle(theme.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("chat-day")
    }
}

struct RefinedBubbleProject: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let mention: ChatMention
    let onOpen: ((ChatMention) -> Void)?

    var body: some View {
        if let onOpen {
            Button { onOpen(mention) } label: { content }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(L10n.Chats.a11yOpenProject(name: mention.name))
                .accessibilityIdentifier("bubble-project-\(mention.id)")
        } else {
            content.accessibilityElement(children: .combine)
        }
    }

    private var pictures: GatheringPictures {
        model.project(mention.id).map { model.gatheringPictures($0) } ?? GatheringPictures(type: .of(category: "", interests: []))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            GatheringPicture(pictures: pictures)
                .frame(height: 92)
                .clipped()
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                RefinedIcon(.folderKanban, size: 18).foregroundStyle(theme.accent)
                Text(mention.name).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
