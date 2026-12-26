// The chat actions' menu ("⋯" on hover, long press on touch) and dialogs (delete
// confirmation, mute durations, reminder picker), as custom SocialHub UI.
//
// Web counterparts: frontend/src/lib/components/ChatActionsMenu.tsx, ChatActionsMenu.css,
// frontend/src/lib/pages/ChatsPage.tsx (delete/mute/remind dialogs), ChatsPage.css
// (.chat-action-dialog, .row-reminder, .archived-entry, .archived-header)
import SwiftUI
import SocialHubKit

/// A dialog a chat action opened.
struct ChatActionDialog: Identifiable, Equatable {
    enum Kind: Equatable { case delete, mute, remind }
    let kind: Kind
    let chatId: String
    var id: String { "\(kind)-\(chatId)" }
}

/// Anchor of the row whose menu is open (the screen positions the menu under it).
struct ChatMenuAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// The six chat actions as a popover menu card; a tap outside closes it.
struct ChatActionsMenu: View {
    @Environment(\.theme) private var theme
    let chat: Conversation
    let now: Date
    let onAction: (ChatAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ChatActions.menuOrder, id: \.self) { action in
                Button {
                    Haptics.tap()
                    onAction(action)
                } label: {
                    HStack(spacing: 10) {
                        StrokeGlyph(path: ChatActionStyle.path(action), size: 20)
                            .foregroundStyle(ChatActionStyle.color(action))
                        Text(ChatActions.menuTitle(action, chat, now: now))
                            .font(.lexend(14.4, .semibold))
                            .foregroundStyle(action == .delete ? Color.hex(0xc62f2f) : theme.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(minHeight: 44)
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(MenuItemStyle())
                .accessibilityLabel(ChatActions.menuTitle(action, chat, now: now))
                .accessibilityIdentifier("chat-menu-\(action.rawValue)")
            }
        }
        .padding(6)
        .frame(width: 220)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.ink.opacity(0.22), radius: 20, x: 0, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Chats.a11yActionsFor(name: chat.title))
        .accessibilityIdentifier("chat-actions-menu")
    }

    static let height: CGFloat = 6 * 44 + 12
}

/// Menu rows highlight on press and pointer hover (web :hover / :focus-visible).
private struct MenuItemStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MenuItem(configuration: configuration)
    }
    private struct MenuItem: View {
        @Environment(\.theme) private var theme
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(configuration.isPressed || hovering ? theme.surfaceSoft : Color.clear))
                .onHover { hovering = $0 }
        }
    }
}

/// Dimmed backdrop plus a centred card, like the web `Modal` with `.chat-action-dialog`.
struct ChatDialogCard<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let label: String
    let close: () -> Void
    var maxWidth: CGFloat = 360
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
                .overlay(theme.scrim)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 14) {
                content()
            }
            .padding(22)
            .frame(maxWidth: maxWidth, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.surface))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
            .accessibilityIdentifier("chat-dialog")
            .accessibilityAddTraits(.isModal)
        }
        .holdsSectionModal()
    }
}

/// Dialog buttons: outline (Cancel/Close), danger (Delete), primary (Set reminder), choice rows.
struct ChatDialogButton: View {
    enum Kind { case outline, danger, primary, choice }
    @Environment(\.theme) private var theme
    let title: String
    var kind: Kind = .outline
    var identifier: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(kind == .choice ? 16 : 15, kind == .choice ? .regular : .bold))
                .foregroundStyle(foreground)
                .padding(.horizontal, kind == .choice ? 14 : 18)
                .frame(maxWidth: kind == .choice ? .infinity : nil, minHeight: 44,
                       alignment: kind == .choice ? .leading : .center)
                .background(background)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier ?? "dialog-\(title.lowercased().replacingOccurrences(of: " ", with: "-"))") // i18n-ignore: automation identifier
    }

    private var foreground: Color {
        switch kind {
        case .outline, .choice: theme.ink
        case .danger: .white
        case .primary: theme.inverse
        }
    }

    @ViewBuilder
    private var background: some View {
        switch kind {
        case .outline: Capsule().strokeBorder(theme.line, lineWidth: 1.5)
        case .danger: Capsule().fill(Color.hex(0xd23b3b))
        case .primary: Capsule().fill(theme.accent)
        case .choice: RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surfaceSoft)
        }
    }
}

struct ChatDialogTitle: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        Text(text).font(.lexend(17.6, .bold)).foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

struct DeleteChatDialog: View {
    @Environment(\.theme) private var theme
    let chat: Conversation
    /// A live chat: deleted on all the account's devices (web ChatsPage dialog copy).
    var everywhere = false
    let close: () -> Void
    let confirm: () -> Void

    var body: some View {
        ChatDialogCard(label: L10n.Chats.deleteTitle(name: chat.title), close: close) {
            ChatDialogTitle(text: L10n.Chats.deleteTitle(name: chat.title))
            Text(everywhere
                 ? L10n.Chats.deleteBodyAccount
                 : L10n.Chats.deleteBodyDevice)
                .font(.lexend(14)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ChatDialogButton(title: L10n.Common.cancel, action: close)
                ChatDialogButton(title: L10n.Common.delete, kind: .danger, identifier: "dialog-confirm-delete", action: confirm)
            }
        }
    }
}

struct MuteChatDialog: View {
    let chat: Conversation
    let close: () -> Void
    let choose: (MuteChoice) -> Void

    var body: some View {
        ChatDialogCard(label: L10n.Chats.muteTitle(name: chat.title), close: close) {
            ChatDialogTitle(text: L10n.Chats.muteTitle(name: chat.title))
            VStack(spacing: 8) {
                ForEach(MuteChoice.allCases, id: \.self) { choice in
                    ChatDialogButton(title: choice.label, kind: .choice, identifier: "mute-\(choice.rawValue)") { choose(choice) }
                }
            }
            ChatDialogButton(title: L10n.Common.cancel, action: close)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

struct RemindChatDialog: View {
    @Environment(\.theme) private var theme
    let chat: Conversation
    let now: Date
    let close: () -> Void
    let apply: (Date?) -> Void
    let invalid: () -> Void
    @State private var custom: Date

    init(chat: Conversation, now: Date, close: @escaping () -> Void, apply: @escaping (Date?) -> Void,
         invalid: @escaping () -> Void) {
        self.chat = chat; self.now = now; self.close = close; self.apply = apply; self.invalid = invalid
        let existing = chat.reminder.flatMap(ChatActions.date)
        _custom = State(initialValue: existing ?? now.addingTimeInterval(3600))
    }

    var body: some View {
        ChatDialogCard(label: L10n.Chats.remindTitle(name: chat.title), close: close) {
            ChatDialogTitle(text: L10n.Chats.remindTitle(name: chat.title))
            if let reminder = chat.reminder {
                Text(L10n.Chats.reminderSetFor(when: ChatActions.reminderLabel(reminder, now: now)))
                    .font(.lexend(14)).foregroundStyle(theme.muted)
            }
            VStack(spacing: 8) {
                ForEach(RemindChoice.allCases, id: \.self) { choice in
                    ChatDialogButton(title: choice.label, kind: .choice, identifier: "remind-\(choice.rawValue)") {
                        apply(ChatActions.remindAt(choice, now: Date()))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.Chats.reminderCustom).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                // OS date/time picker inside the custom card (an OS-owned input, like the web's
                // datetime-local field).
                DatePicker(L10n.Chats.reminderCustom, selection: $custom, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .font(.lexend(14))
                    .accessibilityIdentifier("remind-custom-date")
                ChatDialogButton(title: L10n.Chats.reminderSetButton, kind: .primary, identifier: "remind-custom-set") {
                    if custom <= Date() { invalid() } else { apply(custom) }
                }
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if chat.reminder != nil {
                    ChatDialogButton(title: L10n.Chats.reminderCancel) { apply(nil) }
                }
                ChatDialogButton(title: L10n.Common.close, action: close)
            }
        }
    }
}

/// The reminder chip on a row (bottom left): "🔔 Today 16:00"; tap to edit or cancel.
struct ReminderChip: View {
    @Environment(\.theme) private var theme
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                StrokeGlyph(path: ChatActionStyle.bell, size: 14, lineWidth: 2)
                Text(label).font(.lexend(11.2, .bold))
            }
            .foregroundStyle(RefinedDesign.isOn ? theme.accent : .white)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .frame(minHeight: 24)
            .background(Capsule().fill(RefinedDesign.isOn ? theme.accentSoft : Color.hex(0x7a4fd1)))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Chats.a11yReminderChip(when: label))
        .accessibilityIdentifier("chat-reminder")
    }
}
