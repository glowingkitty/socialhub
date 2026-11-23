// The unified profile page for you and for everyone else: curved header, actions, the
// horizontally scrolling tab bar (Posts, About me, We both have met, Events, Projects; on
// wide screens Posts, Events, Projects, About me, We both have met) and the tab content.
// Your own profile is the `.profile` section (no top bar, plain "‹ People" back link);
// other people open as the `.person(id)` detail page with the breadcrumb pill.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx, ProfilePage.css,
// frontend/src/lib/components/ProfileHeader.tsx
import SwiftUI
import SocialHubKit

enum ProfilePageSheet: Equatable {
    case meet, remove
}

struct ProfilePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    let personId: String

    @State private var tab: ProfileTab = .posts
    @State private var menuOpen = false
    @State private var sheet: ProfilePageSheet?
    @State private var projectId: String?
    @State private var metRequest = 0
    @State private var pendingMet = false

    private var own: Bool { personId == "me" }

    var body: some View {
        GeometryReader { proxy in
            let inPane = proxy.frame(in: .global).minX > 200
            let wide = inPane || proxy.size.width >= AppShell.wideBreakpoint
            // The shell hides the top bar in the profile section.
            let topOffset: CGFloat = (own || inPane || model.section == .profile) ? 0 : TopBar.height
            if let person = model.person(personId) {
                page(person, width: proxy.size.width, wide: wide, inPane: inPane, topOffset: topOffset)
            } else {
                missing(topOffset: topOffset)
            }
        }
        .background(theme.page)
        .animation(Motion.small(reduced: reduced), value: menuOpen)
        .animation(Motion.fade, value: sheet)
        .animation(Motion.fade, value: projectId)
    }

    // MARK: Page

    private func page(_ person: Person, width: CGFloat, wide: Bool, inPane: Bool, topOffset: CGFloat) -> some View {
        let tabs = ProfileTab.order(contact: false, wide: wide)
        let contentWidth = min(width - 28, 700)
        return ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    header(person, wide: wide, topOffset: topOffset)
                        .overlay(alignment: .topLeading) {
                            if own { ownBack.padding(.leading, 20).padding(.top, 19) }
                        }
                    ProfileTabBar(tabs: tabs, selected: tab, width: contentWidth, wide: wide) { next in
                        select(next)
                    }
                    .frame(width: contentWidth)
                    .padding(.bottom, 9)
                    ProfileTabContent(person: person, own: own, tab: tab, wide: wide,
                                      openProject: { id in projectId = id })
                        .frame(width: contentWidth)
                }
                .padding(.bottom, inPane ? 30 : metrics.bottomInset)
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier(own ? "own-profile" : "person-profile")
            .onChange(of: tab) { _, _ in revealMetHere(reader) }
            .onChange(of: metRequest) { _, _ in revealMetHere(reader) }
        }
        .overlay(alignment: .topLeading) {
            if !own {
                Breadcrumb(title: model.breadcrumbTitle) {
                    animate(reduced, Motion.page(reduced:)) { model.pop() }
                }
                .padding(.leading, 12)
                .padding(.top, topOffset > 0 ? 70 : 20)
            }
        }
        .overlayPreferenceValue(ProfileRelationAnchorKey.self) { anchor in
            GeometryReader { proxy in
                if menuOpen, let anchor {
                    relationMenu(person, trigger: proxy[anchor], size: proxy.size)
                }
            }
        }
        .overlay { dialogs(person) }
    }

    private func header(_ person: Person, wide: Bool, topOffset: CGFloat) -> some View {
        ProfileHeaderView(name: person.name, photo: person.avatar, personId: person.id, verified: person.connected,
                          lives: ProfileInfo.livesIn(person), metAt: ProfileInfo.metAt(person),
                          bio: person.tagline, topOffset: topOffset, wide: wide,
                          onMetAt: showMetHere) {
            actions(person)
        }
    }

    @ViewBuilder
    private func actions(_ person: Person) -> some View {
        if own {
            ProfileEditButton {
                animate(reduced, Motion.page(reduced:)) { model.push(.editProfile) }
            }
        } else {
            HStack(alignment: .center, spacing: 10) {
                ProfileSideAction(label: person.following ? "Following" : "Follow",
                                  glyph: person.following ? .following : .follow,
                                  pressed: person.following, identifier: "profile-follow") {
                    Haptics.tap()
                    model.profileToggleFollow(person.id)
                }
                ProfilePrimaryAction(accessibility: "Message \(ProfileInfo.firstName(person.name))") {
                    Haptics.tap()
                    animate(reduced, Motion.page(reduced:)) { model.profileMessage(person.id) }
                }
                connection(person)
            }
            .frame(maxWidth: 360)
        }
    }

    @ViewBuilder
    private func connection(_ person: Person) -> some View {
        let first = ProfileInfo.firstName(person.name)
        if person.connected {
            ProfileRelationTrigger(relation: ProfileInfo.relation(person), open: menuOpen) {
                menuOpen.toggle()
            }
        } else if model.profileRequestPending(person.id) {
            ProfileSideAction(label: "Request sent", glyph: .pending, identifier: "profile-request-sent",
                              accessibility: "Request sent. Tap to withdraw your request to \(first)") {
                model.profileWithdrawMeetingRequest(person.id)
            }
        } else {
            ProfileSideAction(label: "We’ve met", glyph: .met, identifier: "profile-we-met") {
                sheet = .meet
            }
        }
    }

    private var ownBack: some View {
        Button {
            Haptics.tap()
            model.prepareSwitch(to: .people)
            animate(reduced, Motion.section(reduced:)) { model.select(.people) }
        } label: {
            HStack(spacing: 10) {
                IconView(.back, width: 13.5, height: 24)
                Text("People").font(.lexend(14, .bold))
            }
            .foregroundStyle(theme.accent)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel("Back to people")
        .accessibilityIdentifier("profile-back")
    }

    private func missing(topOffset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Breadcrumb(title: model.breadcrumbTitle) {
                animate(reduced, Motion.page(reduced:)) { model.pop() }
            }
            Text("This profile isn’t available.").font(.lexend(20, .bold))
        }
        .padding(.horizontal, 12)
        .padding(.top, topOffset + 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Tabs and "You met at …"

    private func select(_ next: ProfileTab) {
        Haptics.tap()
        tab = next
    }

    /// "You met at …": open About me (if needed), then scroll to the We met here card.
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

    // MARK: Connection menu and dialogs

    private func relationMenu(_ person: Person, trigger: CGRect, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { menuOpen = false }
                .accessibilityHidden(true)
            ProfileRelationMenu(relation: ProfileInfo.relation(person), canRemove: true, choose: { value in
                menuOpen = false
                guard value != ProfileInfo.relation(person) else { return }
                Haptics.tap()
                model.profileSetRelation(person.id, value)
                let note = ProfileInfo.relationNote(person, relation: value)
                AccessibilityNotification.Announcement(note).post()
            }, remove: {
                menuOpen = false
                sheet = .remove
            })
            .alignmentGuide(.leading) { menu in -(min(trigger.maxX, size.width - 8) - menu.width) }
            .alignmentGuide(.top) { _ in -(trigger.maxY + 6) }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func dialogs(_ person: Person) -> some View {
        let first = ProfileInfo.firstName(person.name)
        if sheet == .meet {
            ProfileConfirmDialog(title: "Tell \(first) you’ve met?", message: "They’ll be asked to confirm.",
                                 confirm: "Send", onConfirm: {
                                     sheet = nil
                                     model.profileSendMeetingRequest(person.id)
                                 }, onCancel: { sheet = nil })
        } else if sheet == .remove {
            ProfileConfirmDialog(title: "Remove your connection with \(first)?",
                                 message: "You’ll no longer be connected as people who’ve met. You can send a new request later.",
                                 confirm: "Remove connection", danger: true, onConfirm: {
                                     sheet = nil
                                     model.profileRemoveConnection(person.id)
                                     AccessibilityNotification.Announcement("You’re no longer connected with \(first).").post()
                                 }, onCancel: { sheet = nil })
        } else if let projectId, let project = model.state.projects.first(where: { $0.id == projectId }) {
            ProfileProjectDialog(project: project, close: { self.projectId = nil })
        }
    }
}

/// Horizontally scrolling tab labels; the first starts just left of the centre (web padding
/// `calc(50% - 25px)`, wide `calc(50% - 123px)`), the active one in the accent colour.
struct ProfileTabBar: View {
    @Environment(\.theme) private var theme
    let tabs: [ProfileTab]
    let selected: ProfileTab
    let width: CGFloat
    let wide: Bool
    let select: (ProfileTab) -> Void

    var body: some View {
        let inset = max(0, width / 2 - (wide ? 123 : 25))
        ScrollView(.horizontal) {
            HStack(spacing: 32) {
                ForEach(tabs) { item in
                    Button { select(item) } label: {
                        Text(item.rawValue)
                            .font(.lexend(16, .bold))
                            .foregroundStyle(item == selected ? theme.accent : theme.ink)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.vertical, 4)
                            .frame(minHeight: 28)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(item == selected ? [.isSelected, .isButton] : .isButton)
                    .accessibilityIdentifier("profile-tab-\(item.rawValue)")
                }
            }
            .padding(.horizontal, inset)
            .padding(.top, 6)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Profile sections")
    }
}
