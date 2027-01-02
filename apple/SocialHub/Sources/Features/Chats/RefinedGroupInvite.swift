// "Invite people" to a group in the refined design: a search, the people you've met as cards and one
// button. From the top of a group chat the QR button opens the invite link; in Group info it goes back.
//
// Web counterparts: frontend/src/lib/components/GroupInviteSheet.tsx, InvitePicture.tsx,
// NewGroupDialog.tsx (`GroupMemberPicker`, refined), NewGroupDialog.css
import SocialHubKit
import SwiftUI

struct RefinedGroupInviteSheet: View {
    @Environment(AppModel.self) private var model
    @State private var phase = RefinedSheetPhase()
    @State private var picked: [String] = []
    @State private var search = ""
    @State private var busy = false
    @State private var error = ""
    @State private var tooMany = false
    let conversationId: String
    let groupName: String
    /// Members now, you included.
    let members: Int
    var openLink: (() -> Void)? = nil
    var back: (() -> Void)? = nil
    /// After people were added; without it the sheet closes.
    var added: (() -> Void)? = nil
    let close: () -> Void

    private var group: GroupMeta? { model.conversation(conversationId)?.group }
    private var people: [Person] {
        model.groupCandidates(exclude: model.conversation(conversationId)?.personIds ?? [])
    }

    var body: some View {
        let people = people
        RefinedSheet(title: L10n.Groups.invitePeople, note: groupName, picture: AnyView(GroupInvitePicture(people: faces(people))),
                     pictureHeight: 180, tint: Color.hex(0x4b3d6b), back: backAction, footer: AnyView(footer), closeDisabled: busy,
                     closeLabel: L10n.Groups.a11yCloseInvite, closeIdentifier: "group-invite-close", identifier: "group-invite", close: leave) {
            VStack(spacing: 16) {
                searchField
                rows(people)
                RefinedFormHint(L10n.Groups.newMembersNote)
            }
        }
        .environment(phase)
        .modifier(GroupLimit(shown: $tooMany))
        .holdsSectionModal()
    }

    private var backAction: RefinedAction? {
        guard let back else { return nil }
        return RefinedAction(icon: .chevronLeft, label: L10n.Groups.a11yBackToInfo, identifier: "group-info-back") {
            if !busy { back() }
        }
    }

    /// The people chosen, or the first ones while nobody is.
    private func faces(_ people: [Person]) -> [Person] {
        let chosen = people.filter { picked.contains($0.id) }
        return Array((chosen.isEmpty ? people : chosen).prefix(4))
    }

    // MARK: Search and people

    private var searchField: some View {
        RefinedFormField(label: L10n.Groups.inviteSearchName, text: $search, icon: .search, trailing: linkButton, identifier: "group-search")
    }

    private var linkButton: AnyView? {
        guard let openLink else { return nil }
        return AnyView(RefinedRoundButton(icon: .qrCode, label: L10n.Groups.inviteViaLink, tone: .surface, size: 40, iconSize: 20,
                                          identifier: "group-invite-link", action: openLink))
    }

    private func shown(_ people: [Person]) -> [Person] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty { return people }
        return people.filter { "\($0.name) \($0.privateName ?? "") \($0.handle)".lowercased().contains(query) }
    }

    @ViewBuilder private func rows(_ people: [Person]) -> some View {
        let list = shown(people)
        if list.isEmpty {
            RefinedFormHint(search.isEmpty ? L10n.Groups.needConnection : L10n.Chats.noPeopleMatch)
        } else {
            LazyVStack(spacing: 8) {
                ForEach(list) { person in row(person) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Groups.a11yPeople)
        }
    }

    private func row(_ person: Person) -> some View {
        let on = picked.contains(person.id)
        let full = !on && picked.count >= GroupChats.max(group) - members
        let limited = model.groupIsLimited(group)
        return GroupInviteRow(person: person, on: on) {
            Haptics.tap()
            if full { tooMany = true; return }
            if on { picked.removeAll { $0 == person.id } } else { picked.append(person.id) }
        }
        .disabled(busy || (full && !limited))
    }

    // MARK: Adding

    private var footer: some View {
        VStack(spacing: 12) {
            if !error.isEmpty { RefinedFormNotice(text: error, identifier: "group-add-error") }
            RefinedMainButton(title: buttonTitle, icon: .userPlus, identifier: "group-add-confirm", action: add)
                .disabled(picked.isEmpty || busy)
        }
    }

    private var buttonTitle: String {
        if busy { return L10n.Groups.adding }
        return picked.isEmpty ? L10n.Groups.invitePeople : L10n.Groups.inviteCount(count: picked.count)
    }

    private func add() {
        guard !busy, !picked.isEmpty else { return }
        busy = true
        error = ""
        Task { @MainActor in
            do {
                try await model.addToGroup(conversationId, personIds: picked)
                busy = false
                if let added { added() } else { leave() }
            } catch {
                let message = GroupChats.message(for: error)
                self.error = message == CoreErrors.fallback ? L10n.Groups.addError : message
                busy = false
            }
        }
    }

    /// Slides away first.
    private func leave() {
        guard !phase.closing else { return }
        phase.closing = true
        Task {
            try? await Task.sleep(for: .seconds(RefinedSheetPhase.duration))
            close()
        }
    }
}

private struct GroupInviteRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @Environment(\.isEnabled) private var enabled
    let person: Person
    let on: Bool
    let toggle: () -> Void

    private var detail: String {
        let own = person.privateName ?? ""
        let relation = person.isCloseFriend ? L10n.Profile.relationClose : L10n.Profile.relationMet
        return own.isEmpty || own == person.name ? relation : "\(own) · \(relation)" // i18n-ignore: translated parts
    }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 13) {
                PersonPhotoFill(person: person)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(person.name).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
                    Text(detail).font(RefinedText.small).foregroundStyle(theme.ink.opacity(0.82))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                check
            }
            .padding(.vertical, 7)
            .padding(.leading, 7)
            .padding(.trailing, 14)
            .frame(minHeight: 70)
            .background(field ?? theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(person.name)
        .accessibilityValue(detail)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, toggle)
        .accessibilityIdentifier("group-person-\(person.id)")
    }

    private var check: some View {
        Circle()
            .fill(on ? theme.accent : .clear)
            .overlay { Circle().strokeBorder(on ? theme.accent : theme.ink, lineWidth: 2) }
            .overlay { if on { RefinedIcon(.check, size: 18, lineWidth: 3).foregroundStyle(theme.inverse) } }
            .frame(width: 28, height: 28)
    }
}

/// Up to four faces on a coloured ground. Decorative.
private struct GroupInvitePicture: View {
    let people: [Person]

    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .hex(0x4f6f9c), location: 0), .init(color: .hex(0x7a4f8f), location: 0.6),
                                   .init(color: .hex(0xa3495f), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: -10) {
                ForEach(people) { person in
                    PersonPhoto(person: person, size: 84)
                        .padding(4)
                        .background(.white, in: Circle())
                }
            }
        }
        .accessibilityHidden(true)
    }
}
