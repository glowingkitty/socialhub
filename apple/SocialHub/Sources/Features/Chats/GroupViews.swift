// Group chats (docs/specs/group-chats.md): the group avatar, "New group" (the name first, then
// "Invite people": the 4 most recent chats and a search, or Skip; owner, 5 Dec 2026) and group info (members, admins, rename, photo, mute, add,
// remove, leave, and for admins "Invite via link", GroupInviteLinkView.swift). Custom SocialHub dialogs like the "Say hello to someone" chooser.
//
// Web counterparts: frontend/src/lib/components/NewGroupDialog.tsx (+ .css, GroupMemberPicker),
// frontend/src/lib/components/GroupInfo.tsx (+ .css), frontend/src/lib/group-chats.ts
// (groupAvatar); tests: frontend/tests/flows/group-chats.spec.ts
import SwiftUI
import SocialHubKit

// MARK: - Avatar

/// The group's photo, else a generated avatar from its name (web `groupAvatar`).
struct GroupAvatar: View {
    let conversation: Conversation
    var size: CGFloat
    var body: some View {
        Group {
            if let image = PlatformImage.image(conversation.group?.photo) {
                image.resizable().aspectRatio(contentMode: .fill)
            } else {
                DemoAvatar(id: "group/\(conversation.id)", name: conversation.title)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

// MARK: - Dialog chrome

/// Scrim plus a rounded card, like `NewChatChooser`.
struct GroupDialog<Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    var back: (() -> Void)? = nil
    var backLabel = L10n.Groups.a11yBackToInfo
    let close: () -> Void
    let identifier: String
    var closeLabel = L10n.Groups.a11yCloseInfo
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            OverlayBackdrop(tint: theme.scrim, close: close)
            card.padding(.horizontal, 16).padding(.vertical, 60)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let back {
                    Button(action: back) { circle("‹") }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(backLabel)
                        .accessibilityIdentifier("\(identifier)-back")
                }
                Text(title).font(.lexend(19.2, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: close) { circle("×") }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(closeLabel)
                    .accessibilityIdentifier("\(identifier)-close")
            }
            .padding(.bottom, 16)
            content()
        }
        .padding(20)
        .frame(maxWidth: 448, maxHeight: 700)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(theme.page))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private func circle(_ glyph: String) -> some View {
        Text(glyph).font(.lexend(24)).foregroundStyle(theme.ink)
            .frame(width: 36, height: 36)
            .background(Circle().fill(theme.surfaceSoft))
    }
}

struct GroupButtonLabel: View {
    @Environment(\.theme) private var theme
    let title: String
    var primary = false
    var danger = false
    var upload = false
    var body: some View {
        HStack(spacing: 8) {
            if upload { UploadGlyph() }
            Text(title)
        }
            .font(.lexend(14.4, .medium))
            .foregroundStyle(primary || danger ? theme.inverse : theme.ink)
            .padding(.horizontal, 18).frame(minHeight: 42)
            .background(Capsule().fill(danger ? Color.hex(0xa52a2a) : primary ? theme.accent : theme.page))
            .overlay(Capsule().strokeBorder(primary || danger ? Color.clear : theme.line, lineWidth: 1))
    }
}

// MARK: - Member picker (shared by New group and Add people)

struct GroupMemberPicker: View {
    @Environment(\.theme) private var theme
    let people: [Person]
    @Binding var selected: [String]
    @Binding var search: String
    var max = GroupChats.memberMax - 1
    /// Somebody more is chosen although `max` is reached; without it the others can't be chosen.
    var onFull: (() -> Void)? = nil
    /// Shown while the search is empty ("Recent chats"); without it, everyone is listed.
    var recent: [Person]? = nil

    private var browsing: Bool { recent != nil && search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var shown: [Person] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let recent, browsing {
            // People chosen through a search stay listed with the recent ones.
            return recent + people.filter { person in selected.contains(person.id) && !recent.contains { $0.id == person.id } }
        }
        return people.filter { query.isEmpty || "\($0.name) \($0.privateName ?? "") \($0.handle)".lowercased().contains(query) }
    }
    private var searchTitle: String { recent == nil ? L10n.Chats.searchPeople : L10n.Groups.searchMorePeople }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Text(searchTitle).font(.lexend(12)).foregroundStyle(theme.ink)
                TextField("", text: $search, prompt: Text(L10n.Chats.searchPlaceholder).foregroundStyle(theme.muted))
                    .font(.lexend(16))
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    .accessibilityLabel(searchTitle)
                    .accessibilityIdentifier("group-search")
            }
            Text(!selected.isEmpty ? L10n.Chats.selectedCount(count: selected.count) : browsing ? L10n.Groups.recentChats : recent != nil ? L10n.Groups.yourPeople : L10n.Groups.metAndClose)
                .font(.lexend(12)).foregroundStyle(theme.muted)
                .accessibilityIdentifier("group-count")
            ScrollView {
                LazyVStack(spacing: 8) {
                    if shown.isEmpty {
                        Text(!search.isEmpty ? L10n.Chats.noPeopleMatch : recent != nil ? GroupChats.noRecent : L10n.Groups.needConnection)
                            .font(.lexend(13.6)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity).padding(.vertical, 24)
                    }
                    ForEach(shown) { person in row(person) }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func row(_ person: Person) -> some View {
        let on = selected.contains(person.id)
        let full = selected.count >= max
        // The private name and @handle only, no relationship label (owner, 5 Dec 2026).
        let detail = GroupChats.pickerDetail(person)
        return Button {
            Haptics.tap()
            if !on, full { onFull?(); return }
            if on { selected.removeAll { $0 == person.id } } else { selected.append(person.id) }
        } label: {
            HStack(spacing: 12) {
                PersonPhoto(person: person, size: 41.6)
                VStack(alignment: .leading, spacing: 2.4) {
                    Text(person.name).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink)
                    if !detail.isEmpty {
                        Text(detail).font(.lexend(11.2)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Text(on ? "✓" : "").font(.lexend(12.8, .bold)).foregroundStyle(theme.inverse)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(on ? theme.accent : Color.clear))
                    .overlay(Circle().strokeBorder(on ? theme.accent : theme.line, lineWidth: 2))
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? theme.accent : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.pressable)
        .disabled(!on && full && onFull == nil)
        .accessibilityLabel(person.name)
        .accessibilityValue(on ? "selected" : "")
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityIdentifier("group-person-\(person.id)")
    }
}

// MARK: - New group

/// "New group" (web `NewGroupDialog`; owner correction, 5 Dec 2026): the name (required) and an
/// optional photo, then "Invite people": the 4 people you most recently chatted with and a search
/// for more. That step can be skipped: the group starts with only you and people join by link.
struct NewGroupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let close: () -> Void
    /// Screenshot and UI-test states: 0 the name, 1 "Invite people".
    var initialStep = 0
    var initialName = ""
    @State private var step = 0
    @State private var selected: [String] = []
    @State private var search = ""
    @State private var name = ""
    @State private var nameMissing = false
    @State private var photo: PreparedProfilePhoto?
    @State private var choosingPhoto = false
    @State private var busy = false
    @State private var error = ""

    @State private var tooMany = false
    /// Most people in the group, you included.
    private var most: Int { model.planLimits.groupMembers ?? GroupChats.memberMax }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        BottomSheet(maxWidth: 448, title: step == 0 ? L10n.Groups.newGroup : L10n.Groups.invitePeople,
                    closeIdentifier: "new-group-close", closeLabel: L10n.Groups.a11yCloseNewGroup,
                    back: backAction, backLabel: L10n.Groups.a11yBackToName, backIdentifier: "new-group-back",
                    identifier: "new-group", scrolls: step == 0, footer: AnyView(actions), close: close) {
            if step == 0 { details } else { invite }
        }
        .onAppear {
            step = initialStep
            if name.isEmpty { name = initialName }
        }
        .task { await model.guest.live?.refreshPlanLimits() }
        .modifier(GroupLimit(shown: $tooMany))
        .holdsSectionModal()
        .modifier(ImageCropUpload(choosing: $choosingPhoto, cropLabel: L10n.Groups.cropPhoto) { cropped in
            photo = try await ProfileImageProcessing.prepare(cropped)
            error = ""
        })
    }

    private var backAction: (() -> Void)? {
        guard step == 1, !busy else { return nil }
        return { step = 0 }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Groups.nameLabel).font(.lexend(14.4)).foregroundStyle(theme.ink)
                TextField("", text: $name, prompt: Text(L10n.Groups.namePlaceholder).foregroundStyle(theme.muted))
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(nameMissing && trimmed.isEmpty ? theme.accent : theme.line, lineWidth: 1))
                    .onChange(of: name) { _, value in
                        if value.count > GroupChats.nameMax { name = String(value.prefix(GroupChats.nameMax)) }
                        nameMissing = false
                    }
                    .onSubmit(next)
                    .submitLabel(.next)
                    .accessibilityLabel(L10n.Groups.nameLabel)
                    .accessibilityIdentifier("new-group-name")
                if nameMissing && trimmed.isEmpty {
                    Text(GroupChats.nameMissing).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                        .accessibilityIdentifier("new-group-name-missing")
                }
            }
            // Guests can't send files yet, so their groups have no photo.
            if model.canCreateGroups {
                HStack(spacing: 12) {
                    Group {
                        if let image = PlatformImage.image(photo?.thumb) {
                            image.resizable().aspectRatio(contentMode: .fill)
                        } else {
                            IconView(.people, width: 28, height: 28).foregroundStyle(theme.muted)
                                .frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.surfaceSoft)
                        }
                    }
                    .frame(width: 72, height: 72).clipShape(Circle())
                    Button { choosingPhoto = true } label: {
                        GroupButtonLabel(title: photo == nil ? L10n.Groups.addAPhoto : L10n.Groups.changePhoto, upload: true)
                    }
                    .buttonStyle(.pressable)
                    .disabled(busy)
                    .accessibilityLabel(L10n.Groups.choosePhoto)
                    .accessibilityIdentifier("new-group-photo")
                    if photo != nil {
                        Button(L10n.Common.remove) { photo = nil }.font(.lexend(13)).foregroundStyle(theme.muted).buttonStyle(.pressableFlat)
                    }
                }
            }
            Text(GroupChats.detailsNote).font(.lexend(12)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            errorLine
        }
    }

    private var invite: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(GroupChats.inviteNote(max: most)).font(.lexend(12)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
            GroupMemberPicker(people: model.groupCandidates(), selected: $selected, search: $search,
                              max: most - 1, onFull: model.planLimits.free ? { tooMany = true } : nil,
                              recent: model.recentGroupCandidates())
            errorLine
        }
    }

    @ViewBuilder private var actions: some View {
        if step == 0 {
            Button(action: next) { GroupButtonLabel(title: L10n.Common.next, primary: true) }
                .buttonStyle(.pressable)
                .opacity(trimmed.isEmpty ? 0.6 : 1)
                .accessibilityIdentifier("new-group-next")
        } else {
            HStack(spacing: 8) {
                Button { create([]) } label: { GroupButtonLabel(title: L10n.Groups.skip) }
                    .buttonStyle(.pressable)
                    .disabled(busy)
                    .accessibilityIdentifier("new-group-skip")
                Button { create(selected) } label: { GroupButtonLabel(title: busy ? L10n.Groups.creating : L10n.Groups.createGroup, primary: true) }
                    .buttonStyle(.pressable)
                    .disabled(busy)
                    .accessibilityIdentifier("new-group-create")
            }
        }
    }

    @ViewBuilder private var errorLine: some View {
        if !error.isEmpty {
            Text(error).font(.lexend(13.6)).foregroundStyle(theme.accent).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("new-group-error")
        }
    }

    private func next() {
        guard !busy else { return }
        guard !trimmed.isEmpty else { nameMissing = true; return }
        error = ""
        step = 1
    }

    private func create(_ ids: [String]) {
        guard !busy, !trimmed.isEmpty else { return }
        busy = true
        error = ""
        Task { @MainActor in
            do {
                let id = try await model.createGroup(name: name, personIds: ids, photo: photo)
                close()
                animate(reduced, Motion.page(reduced:)) { model.openNewGroup(id) }
            } catch {
                self.error = GroupChats.message(for: error)
                busy = false
                // The name or photo was refused: back to where they can be changed.
                let raw = (error as? CoreError)?.raw ?? String(describing: error)
                if raw.contains("group_name") || raw.contains("image_") || raw.contains("photo") { step = 0 }
            }
        }
    }
}

// MARK: - Group info

/// Group info (web `GroupInfo`): photo, name, members and roles, mute and leave; admins also
/// rename, change the photo, add and remove people and make others admins.
struct GroupInfoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let conversationId: String
    let close: () -> Void
    /// Previews and screenshot states: open on this view ("link") with this link (web `initial`).
    var initialView = "info"
    var initialLink: GroupInviteLink?? = nil
    @State private var view = "info"
    @State private var renaming = false
    @State private var name = ""
    @State private var picked: [String] = []
    @State private var search = ""
    @State private var busy = ""
    @State private var error = ""
    @State private var menu = ""
    @State private var choosingPhoto = false

    private var chat: Conversation? { model.conversation(conversationId) }

    var body: some View {
        Group {
            if view == "link", let chat {
                BottomSheet(maxWidth: 520, title: title, closeIdentifier: "group-info-close", closeLabel: L10n.Groups.a11yCloseInfo,
                            back: backAction, backLabel: L10n.Groups.a11yBackToInfo, backIdentifier: "group-info-back",
                            identifier: "group-info", scrolls: false, close: close) {
                    GroupInviteLinkView(conversationId: chat.id, groupName: chat.title, members: chat.personIds.count + 1,
                                        initial: initialLink)
                }
            } else if view == "add", RefinedDesign.isOn, let chat {
                RefinedGroupInviteSheet(conversationId: chat.id, groupName: chat.title, members: chat.personIds.count + 1,
                                        back: { view = "info" }, added: { view = "info" }, close: close)
            } else {
                GroupDialog(title: title, back: backAction, close: close, identifier: "group-info") {
                    if let chat {
                        switch view {
                        case "add": add(chat)
                        case "leave": leave(chat)
                        case "mute": mute(chat)
                        default: info(chat)
                        }
                    }
                }
            }
        }
        .onAppear { view = initialView }
        .holdsSectionModal()
        .modifier(ImageCropUpload(choosing: $choosingPhoto, cropLabel: L10n.Groups.cropPhoto) { cropped in
            guard let chat else { return }
            let prepared = try await ProfileImageProcessing.prepare(cropped)
            try await model.setGroupPhoto(chat.id, photo: prepared)
        })
    }

    private var backAction: (() -> Void)? {
        guard view != "info", busy.isEmpty else { return nil }
        return { view = "info" }
    }

    private var title: String {
        switch view {
        case "add": L10n.Groups.addPeople
        case "leave": L10n.Groups.leaveTitle
        case "mute": L10n.Groups.muteNotifications
        case "link": L10n.Groups.inviteViaLink
        default: L10n.Groups.info
        }
    }

    private var meta: GroupMeta {
        chat?.group ?? GroupMeta(name: chat?.title ?? "", admins: [], creatorId: chat?.personIds.first ?? "")
    }
    private var admin: Bool { meta.admins.contains("me") }

    private func run(_ label: String, fallback: String, _ action: @escaping () async throws -> Void, then: @escaping () -> Void = {}) {
        guard busy.isEmpty else { return }
        busy = label
        error = ""
        Task { @MainActor in
            do {
                try await action()
                then()
            } catch {
                let message = GroupChats.message(for: error)
                self.error = message == CoreErrors.fallback ? fallback : message
            }
            busy = ""
        }
    }

    @ViewBuilder private func info(_ chat: Conversation) -> some View {
        let members = ["me"] + chat.personIds
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 8) {
                    GroupAvatar(conversation: chat, size: 96)
                    if renaming {
                        TextField("", text: $name)
                            .font(.lexend(16)).padding(12)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                            .accessibilityLabel(L10n.Groups.nameLabel)
                            .accessibilityIdentifier("group-rename-field")
                        HStack(spacing: 8) {
                            Button { renaming = false } label: { GroupButtonLabel(title: L10n.Common.cancel) }.buttonStyle(.pressable)
                            Button {
                                run("rename", fallback: L10n.Groups.renameError) { try await model.renameGroup(chat.id, name: name) } then: { renaming = false }
                            } label: { GroupButtonLabel(title: busy == "rename" ? L10n.Groups.checking : L10n.Common.save, primary: true) }
                                .buttonStyle(.pressable)
                                .disabled(!busy.isEmpty || name.trimmingCharacters(in: .whitespaces).isEmpty)
                                .accessibilityIdentifier("group-rename-save")
                        }
                    } else {
                        Text(chat.title).font(.lexend(18.4, .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader).accessibilityIdentifier("group-info-name")
                        if chat.community?.moderation?.tier == .cloudReview {
                            Text("\(members.count) \(members.count == 1 ? "member" : "members")")
                                .font(.lexend(12)).foregroundStyle(theme.muted)
                        } else {
                            Text("\(members.count) \(members.count == 1 ? "member" : "members") · \(EncryptionLabel.phrase(postQuantum: chat.postQuantum == true))")
                                .font(.lexend(12)).foregroundStyle(theme.muted)
                                .accessibilityIdentifier("group-info-encryption")
                                .accessibilityValue(EncryptionLabel.state(postQuantum: chat.postQuantum == true))
                        }
                    }
                    if admin && !renaming {
                        HStack(spacing: 8) {
                            Button { name = chat.title; renaming = true } label: { GroupButtonLabel(title: L10n.Groups.rename) }
                                .buttonStyle(.pressable).accessibilityIdentifier("group-rename")
                            Button { choosingPhoto = true } label: {
                                GroupButtonLabel(title: chat.group?.photo == nil ? L10n.Groups.addPhoto : L10n.Groups.changePhoto, upload: true)
                            }
                            .buttonStyle(.pressable).disabled(!busy.isEmpty)
                            .accessibilityLabel(L10n.Groups.choosePhoto).accessibilityIdentifier("group-photo")
                            if chat.group?.photo != nil {
                                Button {
                                    run("photo", fallback: L10n.Groups.photoRemoveError) { try await model.setGroupPhoto(chat.id, photo: nil) }
                                } label: { GroupButtonLabel(title: L10n.Groups.removePhoto) }
                                    .buttonStyle(.pressable).accessibilityIdentifier("group-photo-remove")
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                if !error.isEmpty {
                    Text(error).font(.lexend(13.6)).foregroundStyle(Color.hex(0xa52a2a)).accessibilityIdentifier("group-info-error")
                }
                let muted = ChatActions.isMuted(chat, now: Date())
                option(muted ? "Unmute" : L10n.Groups.muteNotifications, glyph: ChatActionStyle.mute, id: "group-mute") {
                    if muted { model.setGroupMuted(chat.id, nil) } else { view = "mute" }
                }
                if admin {
                    option(L10n.Groups.inviteViaLink, glyph: "M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1",
                           id: "group-invite-link") { view = "link" }
                }
                HStack {
                    Text(GroupChats.membersHeading(members.count, max: GroupChats.max(chat.group))).font(.lexend(14.4, .bold)).foregroundStyle(theme.ink)
                        .accessibilityIdentifier("group-members-heading")
                    Spacer()
                    if admin {
                        Button { picked = []; view = "add" } label: { GroupButtonLabel(title: L10n.Groups.addPeople) }
                            .buttonStyle(.pressable)
                            .disabled(members.count >= GroupChats.max(chat.group))
                            .accessibilityIdentifier("group-add")
                    }
                }
                .padding(.top, 6)
                ForEach(members, id: \.self) { id in member(id, chat: chat) }
                option(L10n.Groups.leaveGroup, glyph: "M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10", danger: true, id: "group-leave") { view = "leave" }
                if let review = chat.community?.moderation, review.tier == .cloudReview {
                    CommunityReviewNotice(tier: review.tier, scope: review.scope)
                } else {
                    Text(L10n.Groups.privacyNote(encryption: EncryptionLabel.phrase(postQuantum: chat.postQuantum == true)))
                        .font(.lexend(11.2)).foregroundStyle(theme.muted)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func option(_ title: String, glyph: String, danger: Bool = false, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                StrokeGlyph(path: glyph, size: 20, lineWidth: 2)
                Text(title).font(.lexend(14.4))
                Spacer(minLength: 0)
            }
            .foregroundStyle(danger ? Color.hex(0xa52a2a) : theme.ink)
            .padding(.horizontal, 16).padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .disabled(!busy.isEmpty)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func member(_ id: String, chat: Conversation) -> some View {
        let person: Person? = id == "me" ? model.state.me : model.person(id)
        let isAdmin = meta.admins.contains(id)
        let creator = id == meta.creatorId
        let manageable = admin && id != "me"
        let displayName = id == "me" ? "You" : person?.name ?? L10n.Chats.someone
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    guard id != "me" else { return }
                    close()
                    animate(reduced, Motion.page(reduced:)) { model.push(.person(id)) }
                } label: {
                    HStack(spacing: 10) {
                        if let person { PersonPhoto(person: person, size: 38.4) } else { Avatar(path: nil, size: 38.4) }
                        VStack(alignment: .leading, spacing: 1.6) {
                            Text(displayName).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink).lineLimit(1)
                            if isAdmin {
                                Text(creator ? L10n.Groups.creatorAdmin : L10n.Groups.adminRole).font(.lexend(11.2)).foregroundStyle(theme.accent)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.pressableFlat)
                .disabled(id == "me")
                .accessibilityIdentifier("group-member-\(id)")
                if manageable {
                    Button { menu = menu == id ? "" : id } label: {
                        Text("⋯").font(.lexend(17.6)).foregroundStyle(theme.ink)
                            .frame(width: 36, height: 36).background(Circle().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .disabled(!busy.isEmpty)
                    .accessibilityLabel(L10n.Groups.a11yOptionsFor(name: displayName))
                    .accessibilityIdentifier("group-member-options-\(id)")
                }
            }
            if manageable && menu == id {
                HStack(spacing: 6) {
                    if creator {
                        Text(L10n.Groups.creatorStaysAdmin).font(.lexend(12)).foregroundStyle(theme.muted)
                    } else {
                        Button {
                            run("role", fallback: L10n.Chats.tryAgainError) { try await model.setGroupAdmin(chat.id, personId: id, admin: !isAdmin) } then: { menu = "" }
                        } label: { GroupButtonLabel(title: isAdmin ? L10n.Groups.removeAdmin : L10n.Groups.makeAdmin) }
                            .buttonStyle(.pressable).accessibilityIdentifier("group-member-role-\(id)")
                        Button {
                            run("remove", fallback: L10n.Groups.removeError) { try await model.removeFromGroup(chat.id, personId: id) } then: { menu = "" }
                        } label: { GroupButtonLabel(title: L10n.Groups.removeFromGroup, danger: true) }
                            .buttonStyle(.pressable).accessibilityIdentifier("group-member-remove-\(id)")
                    }
                }
                .padding(.leading, 48)
            }
        }
    }

    @ViewBuilder private func add(_ chat: Conversation) -> some View {
        let members = 1 + chat.personIds.count
        GroupMemberPicker(people: model.groupCandidates(exclude: chat.personIds), selected: $picked, search: $search,
                          max: GroupChats.max(chat.group) - members)
        Text(L10n.Groups.newMembersNote).font(.lexend(12)).foregroundStyle(theme.muted)
            .padding(.top, 6)
        if !error.isEmpty { Text(error).font(.lexend(13.6)).foregroundStyle(Color.hex(0xa52a2a)) }
        HStack {
            Spacer()
            Button {
                run("add", fallback: L10n.Groups.addError) { try await model.addToGroup(chat.id, personIds: picked) } then: { view = "info" }
            } label: { GroupButtonLabel(title: busy == "add" ? L10n.Groups.adding : picked.count > 1 ? L10n.Groups.addCount(count: L10nFormat.number(picked.count)) : "Add", primary: true) }
                .buttonStyle(.pressable)
                .disabled(picked.isEmpty || !busy.isEmpty)
                .accessibilityIdentifier("group-add-confirm")
        }
        .padding(.top, 12)
    }

    @ViewBuilder private func leave(_ chat: Conversation) -> some View {
        Text(L10n.Groups.leaveBody(name: chat.title))
            .font(.lexend(14.4)).foregroundStyle(theme.ink)
        if !error.isEmpty { Text(error).font(.lexend(13.6)).foregroundStyle(Color.hex(0xa52a2a)).padding(.top, 8) }
        HStack(spacing: 8) {
            Spacer()
            Button { view = "info" } label: { GroupButtonLabel(title: L10n.Common.cancel) }.buttonStyle(.pressable)
            Button {
                run("leave", fallback: L10n.Groups.leaveError) { try await model.leaveGroup(chat.id) } then: { close() }
            } label: { GroupButtonLabel(title: busy == "leave" ? L10n.Groups.leaving : L10n.Groups.leaveGroup, danger: true) }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("group-leave-confirm")
        }
        .padding(.top, 16)
    }

    @ViewBuilder private func mute(_ chat: Conversation) -> some View {
        VStack(spacing: 6) {
            ForEach(MuteChoice.allCases, id: \.self) { choice in
                option(choice.label, glyph: ChatActionStyle.mute, id: "group-mute-\(choice.rawValue)") {
                    model.setGroupMuted(chat.id, choice)
                    view = "info"
                }
            }
        }
    }
}
