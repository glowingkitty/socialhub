// About me: the messenger circles (the same round buttons as the contact form). Signal,
// WhatsApp, Telegram, Instagram, other link, phone and email, only those with a value, each
// opening its deep link. What the person shared themselves has no badge; what you added has a
// small lock (only visible to you, kept in your own contact data). The plus circle adds one;
// "Edit" changes or removes your own entries.
//
// `PrivateMessengersView`: a SocialHub person (your additions live in your contact record
// linked to their profile, hidden from contact lists) or a saved contact (its own fields).
// Saved through the app's contact save path (AppModel.saveContact → backend.contacts).
// `OwnSharedMessengersView`: your own About me, "Ways to reach me": each circle opens its link,
// "+" adds one, stored end-to-end encrypted for people you've met (`profile_shared_set`, read via
// `profile`; the fixtures demo keeps a copy on the device). For accounts, About me's audience
// switch decides what shows: on "Everyone" only the entries also written to the public profile's
// `links`, which carry a small globe on "People you’ve met" (owner correction, 5 Dec 2026).
// Validation and order: SocialHubKit PrivateMessengers.swift / PrivateProfile.swift. The type
// choice uses custom chips, not a stock Picker.
//
// Web counterparts: frontend/src/lib/components/PrivateMessengers.tsx, PrivateMessengers.css,
// frontend/src/lib/components/OwnSharedProfile.tsx, AboutField.tsx (GlobeIcon, LockIcon),
// frontend/src/lib/own-profile.ts (publicLinkOf, isPublic), frontend/src/lib/private-messengers.ts,
// frontend/src/lib/components/PlatformIcon.tsx
import SwiftUI
import SocialHubKit

extension Notification.Name {
    /// Posted by a saved contact's profile header (object: the contact id) to open the Phone editor.
    static let reachAddPhone = Notification.Name("socialhub.reachAddPhone")
}

/// What the circle editor is changing: a new entry or (with `replacing`) one of yours.
struct MessengerEditing: Equatable {
    var field: PrivateMessengers.Field
    var value: String
    var replacing: String?
}

struct PrivateMessengersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// A SocialHub person: entries live in your private record linked to their profile.
    var person: Person? = nil
    /// A saved contact: entries are that contact's own (private) fields.
    var contact: SavedContact? = nil
    /// What the person shared themselves (shown without a lock).
    var shared: [PrivateMessengers.Entry] = []
    @State private var inviteOptions = false
    @State private var inviteBusy = false

    private var record: SavedContact? {
        if let contact { return model.state.contacts.first { $0.id == contact.id } ?? contact }
        guard let person else { return nil }
        return PrivateMessengers.record(for: person.id, in: model.state.contacts)
    }

    private var name: String {
        let full = contact.map(ContactBook.displayName) ?? person?.name ?? ""
        let first = ProfileInfo.firstName(full)
        return first
    }

    private var heading: String { name.isEmpty ? L10n.AddContact.waysToReachThem : L10n.AddContact.waysToReach(name: name) }

    var body: some View {
        VStack(spacing: 10) {
            MessengerCirclesView(
                entries: PrivateMessengers.ordered(PrivateMessengers.merged(shared: shared, own: PrivateMessengers.entries(record)),
                                                   by: record?.messengerOrder),
                locks: true,
                addLabel: name.isEmpty ? L10n.AddContact.a11yAddWayThem : L10n.AddContact.a11yAddWay(name: name),
                onSave: save,
                onRemove: remove,
                tiles: true,
                onReorder: reorder,
                phoneHint: record?.phone ?? "",
                reachRequestId: contact?.id
            )
            if let record, contact != nil, model.invitesAvailable, ContactInvite.canCopyInvite(for: record) {
                HStack(spacing: 8) {
                    Button { inviteOptions.toggle() } label: {
                        IconView(.more, width: 18, height: 4)
                            .foregroundStyle(theme.accent)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(L10n.Invites.options)
                    .accessibilityIdentifier("contact-invite-options")
                    if inviteOptions {
                        let key = CatchUp.contactKey(record.id)
                        let never = CatchUpScheduler.shared.isNever(key)
                        let first = ProfileInfo.firstName(ContactBook.displayName(record))
                        TextLink(title: never ? L10n.Notifications.catchUpResumeName(name: first) : L10n.Notifications.catchUpStopName(name: first),
                                 color: theme.accent, size: 14) {
                            CatchUpScheduler.shared.setNever(key, !never)
                            inviteOptions = false
                        }
                        .accessibilityIdentifier("contact-catch-up-never")
                        TextLink(title: L10n.Invites.revoke, color: theme.accent, size: 14) {
                            guard !inviteBusy else { return }
                            inviteBusy = true
                            inviteOptions = false
                            Task {
                                defer { inviteBusy = false }
                                await model.revokeImportedContactInvite(record.id)
                            }
                        }
                        .accessibilityIdentifier("contact-invite-revoke")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(heading)
        .accessibilityIdentifier("private-messengers")
    }

    private func baseDraft() -> ContactDraft {
        PrivateMessengers.draft(record: record, personId: person?.id ?? "", name: person?.name ?? "")
    }

    /// Saves the draft; an emptied private record (not a saved contact) is removed instead.
    private func store(_ draft: ContactDraft) {
        // The place where you met lives in the same record.
        if contact == nil, let record, PrivateMessengers.entries(draft).isEmpty, draft.meetingPlace == nil {
            model.deleteContact(record.id)
        } else {
            model.saveContact(draft, id: record?.id)
        }
    }

    private func save(_ current: MessengerEditing) async -> String? {
        switch PrivateMessengers.with(baseDraft(), current.field, current.value, replacing: current.replacing) {
        case .error(let message):
            return message
        case .draft(let next):
            store(next)
            let saved: String = switch current.field {
            case .phone: L10n.AddContact.savedPrivatePhone
            case .email: L10n.AddContact.savedPrivateEmail
            case .other: L10n.AddContact.savedPrivateOther
            default: L10n.AddContact.savedPrivateAccount(platform: current.field.label)
            }
            model.notify(saved)
            return nil
        }
    }

    /// The owner's new order: saved in the contact's encrypted data (first = used by Message).
    private func reorder(_ entries: [PrivateMessengers.Entry]) {
        store(PrivateMessengers.withOrder(baseDraft(), entries))
    }

    private func remove(_ entry: PrivateMessengers.Entry) async {
        store(PrivateMessengers.without(baseDraft(), entry.id))
        model.notify(L10n.AddContact.fieldRemoved(field: entry.field.label))
    }
}

/// Your own About me (accounts, guests and the fixtures demo): "Ways to reach me", end-to-end
/// encrypted in your private profile for people you've met. The audience switch at the top of
/// About me picks what shows: on "People you’ve met" every entry (the public ones with a small
/// globe) and + adds a private one; on "Everyone" only the public ones, + adds one and makes it
/// public, the add form offers the private ones as chips to show, and × only hides an entry from
/// everyone (web OwnSharedProfile.tsx).
///
/// A plain VStack that always exists (a `Group` with no children never ran its `.task`, so the
/// circles never appeared): before the load finishes and with no entries, the heading, the +
/// (disabled until loaded, so nothing is saved over an empty base) and a hint show.
struct OwnSharedMessengersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let store: OwnProfileStore
    var audience: OwnAboutAudience = .met
    @State private var shared: JSONValue?
    @State private var status = ""

    private var publicLinks: [PublicLink] { model.ownPublicProfile?.links ?? [] }
    private var tab: OwnAboutAudience { OwnAbout.audience(audience, account: store.account) }

    var body: some View {
        let all = shared.map(PrivateProfile.ownEntries) ?? []
        let entries = OwnAbout.entries(all, links: publicLinks, audience: tab)
        let hint = OwnAbout.messengersHint(tab, empty: entries.isEmpty)
        let publicIds: Set<String> = store.account && tab == .met
            ? Set(entries.filter { OwnAbout.isPublic($0, links: publicLinks) }.map(\.id)) : []
        let existing: [PrivateMessengers.Entry] = tab == .everyone ? OwnAbout.publishable(all, links: publicLinks) : []
        let showExisting: ((PrivateMessengers.Entry) async -> Void)? = tab == .everyone ? { entry in await show(entry) } : nil
        let removeLabel: ((PrivateMessengers.Entry) -> String)? = tab == .everyone ? { entry in OwnAbout.hideFromEveryone(entry) } : nil
        VStack(spacing: 10) {
            Text(OwnAbout.messengersHeading)
                .font(.lexend(18, .semibold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            MessengerCirclesView(entries: entries, locks: false,
                                 addLabel: L10n.AddContact.a11yAddWayYou,
                                 onSave: { await save($0) },
                                 onRemove: { await remove($0) },
                                 opensLinks: true,
                                 publicIds: publicIds,
                                 addEnabled: shared != nil,
                                 existing: existing,
                                 onShowExisting: showExisting,
                                 removeLabel: removeLabel)
            if !hint.isEmpty {
                Text(hint)
                    .font(.lexend(13))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("own-shared-hint")
            }
            if !status.isEmpty {
                Text(status)
                    .font(.lexend(13))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("own-shared-status")
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.AddContact.a11ySharedQr)
        .accessibilityIdentifier("own-shared-messengers")
        .task {
            shared = (try? await store.shared()) ?? [:]
            if store.account, let fields = try? await store.publicFields?() { model.ownPublicProfile = fields }
        }
        .onChange(of: audience) { _, _ in status = "" }
    }

    /// Saves the private list, then the public links that still exist (and the one added or
    /// changed; web OwnSharedProfile `store`).
    private func persist(_ change: @escaping @MainActor (ContactDraft) -> ContactDraft?,
                         replacing: String? = nil, publish: Bool? = nil) async throws {
        let before = shared.map(PrivateProfile.ownEntries) ?? []
        let saved = try await store.updateShared { current in
            guard let next = change(PrivateProfile.ownDraft(current)) else { return current }
            return PrivateProfile.sharedObject(current, with: next)
        }
        shared = saved
        guard store.account else { return }
        let links = OwnAbout.publicLinks(before: before, after: PrivateProfile.ownEntries(saved), replacing: replacing,
                                         publish: publish, current: publicLinks)
        if links != publicLinks { model.ownPublicProfile = try await store.updatePublic(.links(links)) }
    }

    private func save(_ current: MessengerEditing) async -> String? {
        guard shared != nil else { return "" }
        let replaced = current.replacing.flatMap { id in shared.map(PrivateProfile.ownEntries)?.first { $0.id == id } }
        let publish = store.account && OwnAbout.publishOnSave(tab, replacing: replaced, links: publicLinks)
        var problem: String?
        status = ""
        do {
            try await persist({ draft in
                switch PrivateMessengers.with(draft, current.field, current.value, replacing: current.replacing) {
                case .error(let message): problem = message; return nil
                case .draft(let next): return next
                }
            }, replacing: current.replacing, publish: publish)
        } catch {
            if CoreErrors.code(error) == CoreError.profileRequired.code { return "" }
            return OwnAbout.errorText(error)
        }
        if let problem { return problem }
        status = OwnAbout.messengerSaved(public: publish)
        AccessibilityNotification.Announcement(status).post()
        return nil
    }

    /// The met tab removes the entry (and its public link); the Everyone tab only hides it from
    /// everyone, it stays for people you've met.
    private func remove(_ entry: PrivateMessengers.Entry) async {
        do {
            if tab == .everyone {
                model.ownPublicProfile = try await store.updatePublic(.links(OwnAbout.linksHiding(entry, current: publicLinks)))
                status = L10n.AddContact.fieldHiddenEveryone(field: entry.field.label)
            } else {
                try await persist({ PrivateMessengers.without($0, entry.id) })
                status = L10n.AddContact.fieldRemoved(field: entry.field.label)
            }
        } catch {
            status = OwnAbout.errorText(error)
        }
    }

    /// Everyone tab: makes one of your private entries public too.
    private func show(_ entry: PrivateMessengers.Entry) async {
        do {
            model.ownPublicProfile = try await store.updatePublic(.links(OwnAbout.linksShowing(entry, current: publicLinks)))
            status = OwnAbout.messengerSaved(public: true)
            AccessibilityNotification.Announcement(status).post()
        } catch {
            status = OwnAbout.errorText(error)
        }
    }
}

/// The small outline globe (web AboutField `GlobeIcon`, 16pt viewBox).
struct GlobeGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: 1.8, y: 1.8, width: 12.4, height: 12.4))
        p.move(to: CGPoint(x: 1.8, y: 8)); p.addLine(to: CGPoint(x: 14.2, y: 8))
        p.move(to: CGPoint(x: 8, y: 1.8))
        p.addCurve(to: CGPoint(x: 8, y: 14.2), control1: CGPoint(x: 10, y: 3.8), control2: CGPoint(x: 10, y: 12.2))
        p.move(to: CGPoint(x: 8, y: 1.8))
        p.addCurve(to: CGPoint(x: 8, y: 14.2), control1: CGPoint(x: 6, y: 3.8), control2: CGPoint(x: 6, y: 12.2))
        let scale = min(rect.width, rect.height) / 16
        return p.applying(CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: rect.minX / scale, y: rect.minY / scale))
    }
}

/// The small closed padlock (web AboutField `LockIcon`, 16pt viewBox): a filled body and an
/// outlined shackle.
struct LockGlyph: View {
    var size: CGFloat = 12
    var body: some View {
        ZStack {
            LockShape(body: true).fill()
            LockShape(body: false).stroke(lineWidth: 1.6 * size / 16)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private struct LockShape: Shape {
        let body: Bool
        func path(in rect: CGRect) -> Path {
            var p = Path()
            if body {
                p.addRoundedRect(in: CGRect(x: 3, y: 7, width: 10, height: 7), cornerSize: CGSize(width: 1.5, height: 1.5))
            } else {
                p.move(to: CGPoint(x: 5, y: 7))
                p.addLine(to: CGPoint(x: 5, y: 5))
                p.addArc(center: CGPoint(x: 8, y: 5), radius: 3, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                p.addLine(to: CGPoint(x: 11, y: 7))
            }
            let scale = min(rect.width, rect.height) / 16
            return p.applying(CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: rect.minX / scale, y: rect.minY / scale))
        }
    }
}

/// The circles, the plus, the Edit toggle and the small add/change form.
struct MessengerCirclesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let entries: [PrivateMessengers.Entry]
    /// Your own additions get a lock (a person's or contact's About); on your own profile
    /// everything is what you share, so nothing is locked.
    let locks: Bool
    let addLabel: String
    /// nil when saved; an error to show otherwise ("" keeps the form open without a message).
    let onSave: (MessengerEditing) async -> String?
    let onRemove: (PrivateMessengers.Entry) async -> Void
    /// Circles open their links (a person's About; your own About me). Default: with locks.
    var opensLinks: Bool? = nil
    /// Your own About me: ids of the entries also on your public profile (a small globe).
    var publicIds: Set<String> = []
    /// The + works (own About me: only once the private profile has loaded).
    var addEnabled = true
    /// Own About me, Everyone tab: private entries the add form offers to make public.
    var existing: [PrivateMessengers.Entry] = []
    var onShowExisting: ((PrivateMessengers.Entry) async -> Void)? = nil
    /// The ×'s accessibility name (default "Remove <type> <value>").
    var removeLabel: ((PrivateMessengers.Entry) -> String)? = nil
    /// A contact's About: ONE horizontally scrolling row of tinted tiles like the Met button (the
    /// added ways, then the supported ones not added yet, greyed with a dotted outline and a "+"),
    /// long press to reorder and remove; tapping a greyed tile opens the inline editor below.
    var tiles = false
    var onReorder: (([PrivateMessengers.Entry]) -> Void)? = nil
    /// The contact's phone number: prefilled when adding WhatsApp, Signal or Telegram.
    var phoneHint = ""
    /// The Edit contact form: tapping an added tile opens its inline editor (it never opens a chat).
    var editOnTap = false
    /// The profile header's "No phone number – add one" posts `.reachAddPhone` with this contact id: the Phone editor opens.
    var reachRequestId: String? = nil

    @State private var dragging: (id: String, offset: CGSize)? = nil
    @State private var tileFrames: [String: CGRect] = [:]
    @State private var editing: MessengerEditing?
    @State private var editMode = false
    /// Refined design: every way is in sight, not only the first four.
    @State private var expanded = false
    @State private var error = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    private func mine(_ entry: PrivateMessengers.Entry) -> Bool { !entry.shared }

    var body: some View {
        VStack(spacing: 10) {
            if compact {
                circles
            } else if tiles {
                tileRow
            } else {
                ChipFlow(spacing: 16, lineSpacing: 14, centered: true) {
                    ForEach(entries) { entry in cell(entry) }
                    addCircle
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .contain)
            }
            if tiles && editMode {
                VStack(spacing: 6) {
                    Text(L10n.People.reachReorderHint)
                        .font(.lexend(13)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                    Button { editMode = false; editing = nil; error = "" } label: {
                        Text(L10n.Common.done).font(.lexend(15, .bold)).foregroundStyle(theme.inverse)
                            .padding(.horizontal, 22).frame(minHeight: 44)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityIdentifier("private-edit-toggle")
                }
            } else if !tiles && entries.contains(where: mine) {
                Button {
                    editMode.toggle()
                    editing = nil
                    error = ""
                } label: {
                    Text(editMode ? "Done" : "Edit")
                        .font(.lexend(14, .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(editMode ? [.isSelected] : [])
                .accessibilityIdentifier("private-edit-toggle")
            }
            if let editing { form(editing) }
        }
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { if tiles && editMode { editMode = false; editing = nil } })
        .onReceive(NotificationCenter.default.publisher(for: .reachAddPhone)) { note in
            guard let id = reachRequestId, note.object as? String == id else { return }
            error = ""
            start(MessengerEditing(field: .phone, value: ""))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
    }

    // MARK: The tile row (a contact's About)

    /// The supported ways with no entry yet, in the default order.
    private var suggestions: [PrivateMessengers.Field] {
        PrivateMessengers.reachOrder(nil).compactMap { PrivateMessengers.Field(rawValue: $0) }
            .filter { field in !entries.contains { $0.field == field } }
    }

    // MARK: Refined design: round buttons, the others and the ones to add behind "+4"

    private static let shownFirst = 4
    private var compact: Bool { tiles && !editOnTap && RefinedDesign.isOn }
    private var allShown: Bool { expanded || editMode || editing != nil }

    private var circles: some View {
        ChipFlow(spacing: 14, lineSpacing: 14, centered: true) {
            ForEach(entries.prefix(Self.shownFirst)) { tileCell($0) }
            toggle
            if allShown {
                ForEach(entries.dropFirst(Self.shownFirst)) { tileCell($0) }
                ForEach(suggestions) { suggestedTile($0) }
            }
        }
        .coordinateSpace(name: "reach-tiles")
        .onPreferenceChange(TileFramesKey.self) { tileFrames = $0 }
        .frame(maxWidth: 356)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reach-row")
    }

    private var toggle: some View {
        let more = entries.count - Self.shownFirst
        return Button {
            withAnimation(Motion.small) {
                expanded = !allShown
                editMode = false
                editing = nil
            }
        } label: {
            Group {
                if allShown {
                    RefinedIcon(.chevronUp, size: 26)
                } else if more > 0 {
                    Text(verbatim: "+\(more)").font(.lexend(18, .semibold))
                } else {
                    RefinedIcon(.plus, size: 26)
                }
            }
            .foregroundStyle(theme.accent)
            .frame(width: 60, height: 60)
            .background(Circle().fill(theme.accentSoft))
            .contentShape(Circle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(allShown ? L10n.People.reachLess : more > 0 ? L10n.People.reachMore(count: more) : L10n.People.reachEditLabel)
        .accessibilityIdentifier("reach-toggle")
    }

    private var tileRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(entries) { entry in tileCell(entry) }
                if !editMode {
                    ForEach(suggestions) { field in suggestedTile(field) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10).padding(.bottom, 4)
            .coordinateSpace(name: "reach-tiles")
            .onPreferenceChange(TileFramesKey.self) { tileFrames = $0 }
        }
        // Edit mode keeps the row where it is: only the tiles move (drag), the row does not scroll.
        .scrollDisabled(editMode)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reach-row")
    }

    private func suggestedTile(_ field: PrivateMessengers.Field) -> some View {
        var icon = glyph(field)
        icon.size = 24
        icon.tint = compact ? theme.accent : theme.muted
        return Button {
            error = ""
            let phone = phoneHint.trimmingCharacters(in: .whitespaces)
            let prefill = (field == .whatsapp || field == .signal || field == .telegram) ? phone : ""
            if editing?.field == field && editing?.replacing == nil { editing = nil } else { start(MessengerEditing(field: field, value: prefill)) }
        } label: {
            VStack(spacing: 3) {
                icon.frame(width: 24, height: 24)
                if !compact { Text(field.label).font(.lexend(12, .bold)).foregroundStyle(theme.muted).lineLimit(1) }
            }
            .frame(width: compact ? 60 : 76, height: 60)
            .contentShape(Rectangle())
            .overlay(RoundedRectangle(cornerRadius: compact ? 30 : 18, style: compact ? .circular : .continuous)
                .strokeBorder(compact ? theme.line : theme.muted.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            .overlay(alignment: .topTrailing) {
                Text("+").font(.lexend(13, .bold)).foregroundStyle(theme.muted)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(theme.page))
                    .offset(x: 4, y: -4)
            }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.People.reachAddLabel(platform: field.label))
        .accessibilityIdentifier("private-add-\(field.rawValue)")
    }

    // MARK: Circles

    private func icon(_ entry: PrivateMessengers.Entry) -> PlatformIconView {
        if let platform = entry.profilePlatform { return PlatformIconView(platform, size: 48) }
        return glyph(entry.field)
    }

    private func glyph(_ field: PrivateMessengers.Field) -> PlatformIconView {
        switch field {
        case .phone: PlatformIconView(phone: 48)
        case .email: PlatformIconView(email: 48)
        case .other: PlatformIconView(.link, size: 48)
        case .signal: PlatformIconView(.signal, size: 48)
        case .whatsapp: PlatformIconView(.whatsapp, size: 48)
        case .telegram: PlatformIconView(.telegram, size: 48)
        case .instagram: PlatformIconView(.instagram, size: 48)
        case .bluesky: PlatformIconView(.bluesky, size: 48)
        case .mastodon: PlatformIconView(.mastodon, size: 48)
        }
    }

    private func openLabel(_ entry: PrivateMessengers.Entry) -> String {
        if let platform = entry.profilePlatform { return L10n.AddContact.a11yOpenOn(platform: platform.displayName, value: entry.value) }
        return switch entry.field {
        case .phone: L10n.AddContact.a11yCall(value: entry.value)
        case .email: L10n.AddContact.a11yEmail(value: entry.value)
        case .other: L10n.AddContact.a11yOpen(value: entry.value)
        default: L10n.AddContact.a11yOpenOn(platform: entry.field.label, value: entry.value)
        }
    }

    private func cell(_ entry: PrivateMessengers.Entry) -> some View {
        let chatHref = entry.href
        let locked = locks && mine(entry)
        // VoiceOver: "<label>, only visible to you" for your own private entries.
        let privacy: (String) -> String = { label in locked ? L10n.AddContact.a11yOnlyYou(label: label) : label }
        return VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                Group {
                    if editMode && mine(entry) {
                        Button {
                            let value = entry.profilePlatform != nil || entry.field == .signal ? entry.href ?? entry.value : entry.value
                            start(MessengerEditing(field: entry.field, value: value, replacing: entry.id))
                        } label: {
                            icon(entry)
                        }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel(L10n.AddContact.a11yEditField(field: entry.field.label, value: entry.value))
                        .accessibilityIdentifier("private-edit-\(entry.field.rawValue)")
                    } else if opensLinks ?? locks, let href = chatHref, let url = URL(string: href) {
                        Button {
                            openURL(url)
                        } label: { icon(entry) }
                            .buttonStyle(.pressableFlat)
                            .accessibilityLabel(privacy(openLabel(entry)))
                            .accessibilityValue(locked ? L10n.AddContact.a11yPrivate : L10n.AddContact.a11yShared)
                            .accessibilityIdentifier("messenger-\(entry.field.rawValue)")
                    } else if (opensLinks ?? locks) && entry.field == .signal {
                        Button {
                            model.notify(Pasteboard.copy(entry.value) ? L10n.AddContact.signalUsernameCopied : L10n.AddContact.signalUsernameCopyFailed)
                        } label: { icon(entry) }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel(privacy(L10n.AddContact.a11yCopySignal(value: entry.value)))
                        .accessibilityValue(locked ? L10n.AddContact.a11yPrivate : L10n.AddContact.a11yShared)
                        .accessibilityIdentifier("messenger-signal")
                    } else {
                        icon(entry)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(privacy(L10n.AddContact.a11yFieldValue(field: entry.field.label, value: entry.value)))
                            .accessibilityValue(locked ? L10n.AddContact.a11yPrivate : L10n.AddContact.a11yShared)
                            .accessibilityAddTraits(.isImage)
                            .accessibilityIdentifier("messenger-\(entry.field.rawValue)")
                    }
                }
                .frame(width: 48, height: 48)
                .padding(.leading, 8)
                if editMode && mine(entry) {
                    Button { Task { await remove(entry) } } label: {
                        Text("×")
                            .font(.lexend(14, .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.hex(0xb3261e)))
                    }
                    .buttonStyle(.pressableFlat)
                    .disabled(busy)
                    .offset(x: 42, y: -4)
                    .accessibilityLabel(removeLabel?(entry) ?? L10n.AddContact.a11yRemoveField(field: entry.field.label, value: entry.value))
                    .accessibilityIdentifier("private-remove-\(entry.field.rawValue)")
                }
                if !editMode && publicIds.contains(entry.id) {
                    // Also on the public profile (web `.public-badge`).
                    GlobeGlyph()
                        .stroke(theme.accent, lineWidth: 1.1)
                        .frame(width: 11, height: 11)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(theme.surface))
                        .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
                        .offset(x: 42, y: 32)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .accessibilityIdentifier("messenger-public-\(entry.field.rawValue)")
                }
            }
            .frame(width: 64, height: 48, alignment: .topLeading)
            let host = entry.href.flatMap { URL(string: $0)?.host }
            let caption = entry.profilePlatform?.displayName
                ?? (entry.field == .other ? (host?.replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression) ?? entry.field.label)
                                          : entry.field.label)
            Text(caption)
                .font(.lexend(11))
                .foregroundStyle(theme.muted)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 64)
                .accessibilityHidden(true)

        }
        .frame(width: 64)
    }

    // MARK: Tiles (a contact's About)

    private func tileIcon(_ entry: PrivateMessengers.Entry) -> PlatformIconView {
        var icon = self.icon(entry)
        icon.size = 24
        icon.tint = theme.accent
        return icon
    }

    private func tileCaption(_ entry: PrivateMessengers.Entry) -> String {
        let host = entry.href.flatMap { URL(string: $0)?.host }
        return entry.profilePlatform?.displayName
            ?? (entry.field == .other ? (host?.replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression) ?? entry.field.label)
                                      : entry.field.label)
    }

    private func tileFace(_ entry: PrivateMessengers.Entry) -> some View {
        VStack(spacing: 3) {
            tileIcon(entry).frame(width: 24, height: 24)
            if !compact { Text(tileCaption(entry)).font(.lexend(12, .bold)).foregroundStyle(theme.ink).lineLimit(1) }
        }
        .frame(width: compact ? 60 : 76, height: 60)
        .background(RoundedRectangle(cornerRadius: compact ? 30 : 18, style: compact ? .circular : .continuous).fill(theme.accentSoft))
    }

    private func tileCell(_ entry: PrivateMessengers.Entry) -> some View {
        let chatHref = entry.href
        let locked = locks && mine(entry)
        let privacy: (String) -> String = { label in locked ? L10n.AddContact.a11yOnlyYou(label: label) : label }
        let isDragged = dragging?.id == entry.id
        return ZStack(alignment: .topTrailing) {
            tileFace(entry)
                .rotationEffect(.degrees(editMode && !isDragged ? 1.6 : 0))
                .animation(editMode ? .easeInOut(duration: 0.14).repeatForever(autoreverses: true) : .default, value: editMode)
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .onTapGesture {
                    if editMode || editOnTap {
                        guard mine(entry) else { return }
                        let value = entry.profilePlatform != nil || entry.field == .signal ? entry.href ?? entry.value : entry.value
                        start(MessengerEditing(field: entry.field, value: value, replacing: entry.id))
                    } else if let href = chatHref, let url = URL(string: href) {
                        openURL(url)
                    } else if entry.field == .signal {
                        model.notify(Pasteboard.copy(entry.value) ? L10n.AddContact.signalUsernameCopied : L10n.AddContact.signalUsernameCopyFailed)
                    }
                }
                .onLongPressGesture(minimumDuration: 0.45) {
                    guard !editMode else { return }
                    Haptics.tap()
                    editing = nil
                    editMode = true
                }
                .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .named("reach-tiles"))
                    .onChanged { dragging = (entry.id, $0.translation) }
                    .onEnded { value in
                        dragging = nil
                        move(entry, to: value.location)
                    }, including: editMode ? .all : .none)
                .offset(isDragged ? dragging?.offset ?? .zero : .zero)
                .zIndex(isDragged ? 1 : 0)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: TileFramesKey.self, value: [entry.id: proxy.frame(in: .named("reach-tiles"))])
                })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(editMode ? L10n.People.reachDragLabel(field: entry.field.label, value: entry.value)
                                    : privacy(chatHref != nil ? openLabel(entry) : L10n.AddContact.a11yFieldValue(field: entry.field.label, value: entry.value)))
                .accessibilityValue(locked ? L10n.AddContact.a11yPrivate : L10n.AddContact.a11yShared)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: L10n.People.reachMoveLeft) { shift(entry, by: -1) }
                .accessibilityAction(named: L10n.People.reachMoveRight) { shift(entry, by: 1) }
                .accessibilityIdentifier(editMode && mine(entry) ? "private-edit-\(entry.field.rawValue)" : "messenger-\(entry.field.rawValue)")
            if editMode && mine(entry) {
                Button { Task { await remove(entry) } } label: {
                    Text("×").font(.lexend(16, .bold)).foregroundStyle(Color.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.hex(0xb3261e)))
                        .overlay(Circle().strokeBorder(theme.page, lineWidth: 2))
                }
                .buttonStyle(.pressableFlat)
                .disabled(busy)
                .offset(x: 8, y: -8)
                .accessibilityLabel(removeLabel?(entry) ?? L10n.AddContact.a11yRemoveField(field: entry.field.label, value: entry.value))
                .accessibilityIdentifier("private-remove-\(entry.field.rawValue)")
            }
        }
        .frame(width: compact ? 60 : 76, height: 60)
    }

    private func move(_ entry: PrivateMessengers.Entry, to point: CGPoint) {
        guard let from = entries.firstIndex(where: { $0.id == entry.id }),
              let target = entries.indices.min(by: { distance(point, tileFrames[entries[$0].id]) < distance(point, tileFrames[entries[$1].id]) })
        else { return }
        reorderEntries(from, target)
    }

    private func shift(_ entry: PrivateMessengers.Entry, by step: Int) {
        guard let from = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        reorderEntries(from, from + step)
    }

    private func reorderEntries(_ from: Int, _ to: Int) {
        guard from != to, entries.indices.contains(to) else { return }
        var next = entries
        next.insert(next.remove(at: from), at: to)
        Haptics.tap()
        onReorder?(next)
    }

    private func distance(_ point: CGPoint, _ frame: CGRect?) -> CGFloat {
        guard let frame else { return .infinity }
        return hypot(point.x - frame.midX, point.y - frame.midY)
    }

    private var addCircle: some View {
        VStack(spacing: 4) {
            Button {
                error = ""
                editMode = false
                if editing != nil && editing?.replacing == nil { editing = nil } else { start(MessengerEditing(field: .signal, value: "")) }
            } label: {
                Text("+")
                    .font(.lexend(25.6))
                    .foregroundStyle(theme.accent)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(theme.surface))
                    .overlay(Circle().strokeBorder(theme.line, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            }
            .buttonStyle(.pressableFlat)
            .disabled(!addEnabled)
            .opacity(addEnabled ? 1 : 0.5)
            .accessibilityLabel(addLabel)
            .accessibilityValue(editing != nil && editing?.replacing == nil ? L10n.AddContact.a11yExpanded : L10n.AddContact.a11yCollapsed)
            .accessibilityIdentifier("private-add")
            Text(L10n.Common.add).font(.lexend(11)).foregroundStyle(theme.muted).accessibilityHidden(true)
        }
        .frame(width: 64)
    }

    // MARK: Form

    private func form(_ current: MessengerEditing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !tiles {
            Text(L10n.AddContact.fieldType).font(.lexend(13)).foregroundStyle(theme.muted)
            ChipFlow(spacing: 6, lineSpacing: 6) {
                ForEach(PrivateMessengers.Field.allCases) { field in
                    FilterChip(title: field.label, selected: current.field == field, identifier: "private-type-\(field.rawValue)") {
                        guard current.replacing == nil else { return }
                        error = ""
                        editing?.field = field
                    }
                    .disabled(current.replacing != nil && current.field != field)
                }
            }
            }
            Text(current.field.label).font(.lexend(13)).foregroundStyle(theme.muted)
            TextField(current.field.label, text: Binding(get: { editing?.value ?? "" }, set: { error = ""; editing?.value = $0 }),
                      prompt: fieldPrompt(current.field.placeholder, theme))
                .fieldBox()
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(current.field == .phone || current.field == .whatsapp ? .phonePad
                              : current.field == .email ? .emailAddress : current.field == .other ? .URL : .default)
                #endif
                .focused($focused)
                .onSubmit(save)
                .accessibilityIdentifier("private-input")
            if current.replacing == nil, !existing.isEmpty, let onShowExisting {
                // Everyone tab: one of your private entries made public with a tap.
                Text(OwnAbout.showExistingHeading).font(.lexend(13)).foregroundStyle(theme.muted)
                ChipFlow(spacing: 6, lineSpacing: 6) {
                    ForEach(existing) { entry in
                        Button {
                            guard !busy else { return }
                            busy = true
                            Task { @MainActor in
                                await onShowExisting(entry)
                                busy = false
                                editing = nil
                                error = ""
                            }
                        } label: {
                            HStack(spacing: 5) {
                                GlobeGlyph().stroke(lineWidth: 1.2).frame(width: 12, height: 12)
                                Text(L10n.AddContact.a11yFieldValue(field: entry.field.label, value: entry.value)).lineLimit(1)
                            }
                            .font(.lexend(13))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .background(Capsule().fill(theme.surface))
                            .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                        }
                        .buttonStyle(.pressable)
                        .disabled(busy)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(OwnAbout.showExistingLabel(entry))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("private-show-\(entry.field.rawValue)")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("private-show-existing")
            }
            if !error.isEmpty {
                Text(error)
                    .font(.lexend(13))
                    .foregroundStyle(Color.hex(0xb3261e))
                    .accessibilityIdentifier("private-error")
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button { editing = nil; error = "" } label: {
                    Text(L10n.Common.cancel).font(.lexend(13.6)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Capsule().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("private-cancel")
                Button(action: save) {
                    Text(L10n.Common.save).font(.lexend(13.6, .semibold)).foregroundStyle(theme.inverse)
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .disabled(busy)
                .accessibilityIdentifier("private-save")
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: tiles ? .infinity : 360, alignment: .leading)
        .padding(.horizontal, tiles ? 12 : 0)
        .onAppear { focused = true }
    }

    // MARK: Actions

    private func start(_ next: MessengerEditing) {
        error = ""
        editing = next
        focused = true
    }

    private func save() {
        guard let current = editing, !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            if let message = await onSave(current) {
                error = message
                if !message.isEmpty { AccessibilityNotification.Announcement(message).post() }
            } else {
                editing = nil
                error = ""
            }
        }
    }

    private func remove(_ entry: PrivateMessengers.Entry) async {
        guard !busy else { return }
        busy = true
        await onRemove(entry)
        busy = false
        if !entries.contains(where: mine) { editMode = false }
    }
}

private struct TileFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
