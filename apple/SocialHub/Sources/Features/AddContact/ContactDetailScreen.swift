// A saved contact's profile (`.contact(id)`): the same unified profile as SocialHub people.
// Curved header with the contact photo (or initials), name, "Lives in …" (home cities),
// "You met at …" (switches to About me and scrolls to the We met here card), then
// Message | Met ▾ (Message opens their preferred messenger; the About icons copy the SocialHub
// invite, the menu switches Met ↔ Close friend), then the tab bar with About me first
// (the contact cards, Edit / Delete) and the invite state on the other tabs. Opened from
// People cards, map pins and search, and right after saving a new contact. Works full screen
// under the top bar and in the wide-screen context pane. Contacts never have mutual
// connections, so "We both have met" is left out (web ProfilePage `mutuals = contact ? [] …`).
//
// Web counterparts: frontend/src/lib/components/SocialContactDetail.tsx,
// frontend/src/lib/pages/ProfilePage.tsx (contact profile), frontend/src/lib/components/ProfileHeader.tsx,
// ProfileHeader.css, frontend/src/lib/components/ProfileCards.tsx, frontend/src/lib/invite.ts,
// frontend/src/lib/components/AppShell.tsx (contact panel, missing contact), frontend/src/lib/mutual.ts
import SwiftUI
import SocialHubKit

struct ContactDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.scrollChrome) private var chrome
    let contactId: String

    @State private var tab: ProfileTab = .aboutMe
    @State private var choosingPhoto = false
    @State private var menuOpen = false
    @State private var metRequest = 0
    @State private var pendingMet = false

    var body: some View {
        GeometryReader { proxy in
            let inPane = proxy.frame(in: .global).minX > 200
            let wide = inPane || proxy.size.width >= AppShell.wideBreakpoint
            let topOffset: CGFloat = inPane ? 0 : TopBar.height
            if let contact = model.savedContact(contactId) {
                page(contact, width: proxy.size.width, wide: wide, inPane: inPane, topOffset: topOffset)
            } else {
                missing(top: inPane ? 20 : 70)
            }
        }
        .modifier(ImageCropUpload(choosing: $choosingPhoto) { photo in
            guard let contact = model.savedContact(contactId) else { return }
            try await model.saveContactMedia(contact, kind: .picture, photo: photo)
        })
        .background(theme.page)
        .holdsShellControls(when: menuOpen)
        .animation(Motion.small(reduced: reduced), value: menuOpen)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("contact-detail")
    }

    private func back() {
        animate(reduced, Motion.page(reduced:)) { model.pop() }
    }

    // MARK: Page

    private func page(_ contact: SavedContact, width: CGFloat, wide: Bool, inPane: Bool, topOffset: CGFloat) -> some View {
        let tabs = ProfileTab.order(contact: true, wide: wide)
        let contentWidth = max(0, min(width - 28, 700))
        return ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    header(contact, wide: wide, topOffset: topOffset)
                    ProfileSections(tabs: tabs, selected: tab, barWidth: contentWidth, width: width,
                                        title: { $0.label }, identifier: { "profile-tab-" + $0.rawValue },
                                    select: { next in
                                        Haptics.tap()
                                        tab = next
                                    }) { section, _ in
                        content(contact, tab: section, width: contentWidth)
                            .frame(width: contentWidth)
                    }
                }
                .frame(width: width)
                .padding(.bottom, inPane ? 30 : metrics.bottomInset)
            }
            .collapsesViewOptions(onCollapse: chrome.collapse)
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("contact-profile")
            .onChange(of: tab) { _, _ in revealMetHere(reader) }
            .onChange(of: metRequest) { _, _ in revealMetHere(reader) }
        }
        .overlay(alignment: .topLeading) {
            Breadcrumb(title: model.breadcrumbTitle, action: back)
                .padding(.leading, 12)
                .padding(.top, chrome.breadcrumbTop(topOffset > 0 ? 70 : 20))
                .animation(reduced ? nil : Motion.chrome, value: chrome.hidden)
        }
        .overlayPreferenceValue(ProfileRelationAnchorKey.self) { anchor in
            GeometryReader { proxy in
                if menuOpen, let anchor {
                    relationMenu(contact, trigger: proxy[anchor], size: proxy.size)
                }
            }
        }
    }

    private func header(_ contact: SavedContact, wide: Bool, topOffset: CGFloat) -> some View {
        _ = model.contactPhotoRevision
        let name = ContactBook.displayName(contact)
        let photo = ContactPhotoStore.shared.data(contact.photoId)
        let lives = (contact.homeCities ?? []).joined(separator: " · ")
        let metAt = contact.meetingPlace.flatMap { $0.name.isEmpty ? nil : MeetingDate.summary($0) }
        return ProfileHeaderView(name: name, photo: nil, personId: ContactBook.person(contact).id, photoData: photo,
                                 portraitLabel: photo == nil ? name : L10n.People.photoOf(name: name),
                                 lives: lives, metAt: metAt, topOffset: topOffset, wide: wide,
                                 onMetAt: { openMet(contact.meetingPlace) },
                                 backgroundContactPhotoId: contact.backgroundId,
                                 onEditPicture: { origin in
                                     if contact.photoId == nil { choosingPhoto = true }
                                     else { model.contactMedia = .init(contactId: contact.id, kind: .picture, origin: origin) }
                                 },
                                 onEditBackground: { model.contactMedia = .init(contactId: contact.id, kind: .background) }, badges: true) {
            actions(contact, name: name)
        }
    }

    private func actions(_ contact: SavedContact, name: String) -> some View {
        let first = ProfileInfo.firstName(name)
        let messenger = ContactInvite.messageTarget(contact)
        let hint = messenger.map { L10n.People.messageOn(name: first, platform: $0.label) } ?? L10n.People.noMessenger
        let phone = contact.phone.trimmingCharacters(in: .whitespaces)
        let dial = phone.filter { $0.isNumber || $0 == "+" }
        return VStack(spacing: 8) {
        HStack(alignment: .center, spacing: 10) {
            // Call · Message · Invite (icon only) · the relation menu (web ProfileHeader).
            ProfileSideAction(label: L10n.Profile.callPerson, glyph: .call, identifier: "profile-call", width: 64) {
                Haptics.tap()
                if let url = URL(string: "tel:" + dial) { openURL(url) }
            }
            .disabled(dial.isEmpty)
            .opacity(dial.isEmpty ? 0.45 : 1)
            ProfilePrimaryAction(accessibility: "Message") {
                Haptics.tap()
                model.contactMessage(contact.id, reduced: reduced)
            }
            .accessibilityHint(hint)
            if model.canInviteContact(contact) {
                ProfileInviteAction(label: L10n.People.invite, hint: L10n.People.a11yInviteName(name: first)) {
                    Haptics.tap()
                    Task { await model.inviteContact(contact) }
                }
            }
            if !ContactBook.importedWithoutMeeting(contact) {
                ProfileRelationTrigger(relation: relation(contact), open: menuOpen) {
                    menuOpen.toggle()
                }
            }
        }
        if dial.isEmpty {
            Button {
                Haptics.tap()
                if tab != .aboutMe { tab = .aboutMe }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    NotificationCenter.default.post(name: .reachAddPhone, object: contact.id)
                }
            } label: {
                Text(L10n.Profile.noPhoneAdd).font(.lexend(13)).underline().foregroundStyle(theme.accent)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("profile-call-add-phone")
        }
        }
        .frame(maxWidth: 360)
    }

    private func relation(_ contact: SavedContact) -> ProfileRelation {
        contact.closeFriend == true ? .closeFriend : .met
    }

    @ViewBuilder
    private func content(_ contact: SavedContact, tab: ProfileTab, width: CGFloat) -> some View {
        if tab == .aboutMe {
            ContactProfileCards(contact: contact)
                .frame(width: max(0, min(width - 30, 400)))
                .frame(maxWidth: .infinity)
        } else {
            ContactInviteState(contact: contact, firstName: ProfileInfo.firstName(ContactBook.displayName(contact)), tab: tab)
        }
    }

    // MARK: "You met at …"

    /// Open About me (if needed), then scroll to the We met here card.
    /// "Met at X": the event or space page when it is one on SocialHub, else the place below.
    private func openMet(_ place: MeetingPlace?) {
        if let target = model.metTarget(place) { model.openMetTarget(target) } else { showMetHere() }
    }

    private func showMetHere() {
        pendingMet = true
        if tab != .aboutMe { tab = .aboutMe } else { metRequest += 1 }
    }

    private func revealMetHere(_ reader: ScrollViewProxy) {
        guard pendingMet, tab == .aboutMe else { return }
        pendingMet = false
        DispatchQueue.main.async {
            animate(reduced, Motion.page(reduced:)) { reader.scrollTo(ProfileCardsView.metHereId, anchor: .top) }
        }
    }

    // MARK: Connection menu

    private func relationMenu(_ contact: SavedContact, trigger: CGRect, size: CGSize) -> some View {
        let current = relation(contact)
        let first = ProfileInfo.firstName(ContactBook.displayName(contact))
        return ZStack(alignment: .topLeading) {
            OverlayBackdrop { menuOpen = false }
            ProfileRelationMenu(relation: current, canRemove: false, choose: { value in
                menuOpen = false
                guard value != current else { return }
                Haptics.tap()
                model.contactSetRelation(contact.id, value)
                let note = value == .closeFriend ? L10n.People.nowCloseFriend(name: first) : L10n.People.nowMet(name: first)
                AccessibilityNotification.Announcement(note).post()
            }, remove: {
                menuOpen = false
            }, catchUp: (key: CatchUp.contactKey(contact.id), name: first))
            .alignmentGuide(.leading) { menu in -(min(trigger.maxX, size.width - 8) - menu.width) }
            .alignmentGuide(.top) { _ in -(trigger.maxY + 6) }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    // MARK: Missing

    private func missing(top: CGFloat) -> some View {
        // One navigation control: the back button labelled with its destination (no Close).
        Text(L10n.People.contactMissingDevice)
            .font(.lexend(16))
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.top, top + 60)
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .topLeading) {
                Breadcrumb(title: model.breadcrumbTitle, action: back)
                    .padding(.leading, 12)
                    .padding(.top, top)
            }
    }
}
