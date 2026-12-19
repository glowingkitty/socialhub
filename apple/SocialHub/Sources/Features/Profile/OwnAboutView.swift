// Your own About me, edited in place (owner request, 5 Dec 2026; replaces the Edit profile
// sheets): ways to reach you, a little about you, your home city, your story, your names and
// your interests. Accounts (and the fixtures demo profile) get ONE audience switch at the top
// (owner correction, 5 Dec 2026): "People you’ve met" (the end-to-end encrypted private profile)
// or "Everyone" (the public profile; the public text is checked against the community
// guidelines), with one muted line saying who reads it. Everything below shows and edits only
// the chosen version; fields have no per-field caption or hint. Guests have no switch, only the
// private version. Saves go through one queue (`OwnProfileStore`, SocialHubKit OwnAbout.swift),
// so two fields saved at once never overwrite each other. The fixtures demo also keeps its
// optional home address for close friends here.
//
// Web counterparts: frontend/src/lib/components/OwnAbout.tsx, AboutField.tsx, AboutField.css,
// OwnSharedProfile.tsx, OwnStory.tsx, InterestsEditor.tsx, InterestChips.tsx,
// frontend/src/lib/own-profile.ts, frontend/src/lib/pages/ProfilePage.css (.own-about-group)
import SwiftUI
import SocialHubKit

struct OwnAboutView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    /// Scroll target of "Your name" (the header's name tap).
    static let nameAnchor = "own-about-name"

    @State private var shared: JSONValue?
    @State private var publicFields: OwnPublicProfile?
    @State private var editingInterests = false
    @State private var nameRequest = 0
    @State private var selected = OwnAboutAudience.met

    private var store: OwnProfileStore { model.ownProfileStore }
    private var account: Bool { store.account }
    /// The tab in effect (guests: always people you've met).
    private var audience: OwnAboutAudience { OwnAbout.audience(selected, account: account) }

    var body: some View {
        let me = model.ownPerson
        VStack(spacing: 18) {
            audienceSwitch
            OwnSharedMessengersView(store: store, audience: audience)
                .frame(maxWidth: 400)
                .frame(maxWidth: .infinity)
            aboutGroup(me)
            cityGroup(me)
            // Story (StoryViews.swift): prompt cards, linked project, highlighted photos.
            OwnStoryView(store: store, audience: audience)
            nameGroup(me)
            // Birthday (OwnBirthdayView.swift): end-to-end encrypted, only the chosen audience gets it.
            if audience == .met, !model.guest.isLive || account { OwnBirthdayView() }
            if audience == .met, !model.guest.isLive || account { EventVisibilityView() }
            // Accounts keep it in its own encrypted record; guests have none (web OwnAbout).
            if !model.guest.isLive || (account && model.guest.live?.isSignedIn == true) { OwnHomeAddressView() }
            interestsGroup(me)
        }
        .foregroundStyle(theme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("own-about")
        .task { await load() }
        .onAppear(perform: takeNameRequest)
        .onChange(of: model.ownNameEditPending) { _, _ in takeNameRequest() }
    }

    // MARK: Audience switch

    /// Two tabs in one track (accounts), then one muted line saying who reads what's below.
    private var audienceSwitch: some View {
        VStack(spacing: 8) {
            if account {
                HStack(spacing: 4) {
                    ForEach(OwnAboutAudience.allCases, id: \.self) { option in
                        audienceTab(option)
                    }
                }
                .padding(4)
                .background(Capsule().fill(theme.surfaceSoft))
                .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                .frame(maxWidth: 400)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Story.a11yWhoSeesIt)
                .accessibilityIdentifier("about-audience")
            }
            Text(OwnAbout.audienceNote(audience, account: account))
                .font(.lexend(13))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("about-audience-note")
        }
        .frame(maxWidth: .infinity)
    }

    private func audienceTab(_ option: OwnAboutAudience) -> some View {
        let on = selected == option
        return Button {
            guard selected != option else { return }
            Haptics.tap()
            editingInterests = false
            animate(reduced, Motion.small(reduced:)) { selected = option }
        } label: {
            HStack(spacing: 5) {
                if option == .everyone {
                    GlobeGlyph().stroke(lineWidth: 1.2).frame(width: 12, height: 12)
                } else {
                    LockGlyph(size: 12)
                }
                Text(option.label).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.lexend(13.6, on ? .semibold : .regular))
            .foregroundStyle(on ? theme.inverse : theme.ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(Capsule().fill(on ? theme.accent : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(option.label)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(option.identifier)
    }

    // MARK: Groups

    private func group<Content: View>(_ title: String, accented: Bool = false, @ViewBuilder content: @escaping () -> Content) -> some View {
        ProfilePanel(spacing: 14, accented: accented) {
            Text(title).font(.lexend(20, .bold)).accessibilityAddTraits(.isHeader)
            content()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func aboutGroup(_ me: Person) -> some View {
        group(OwnAbout.aboutHeading) {
            if audience == .met {
                AboutFieldView(label: OwnAbout.met,
                               value: shared.map(OwnAbout.note) ?? me.privateAbout ?? "",
                               placeholder: OwnAbout.aboutPrivatePlaceholder, maxLength: OwnAbout.privateAboutMax,
                               multiline: true, identifier: "about-private") { text, _ in
                    shared = try await store.updateShared { OwnAbout.withNote($0, text) }
                }
            } else {
                AboutFieldView(label: OwnAbout.everyone, value: publicValue(\.about),
                               placeholder: OwnAbout.aboutPublicPlaceholder, maxLength: OwnAbout.publicAboutMax,
                               multiline: true, identifier: "about-public") { text, _ in
                    try await savePublic(.about(text))
                }
            }
        }
    }

    private func cityGroup(_ me: Person) -> some View {
        group(OwnAbout.cityHeading) {
            if audience == .met {
                AboutFieldView(label: OwnAbout.met,
                               value: shared.map(OwnAbout.homeCity) ?? me.privateHomeCity ?? "",
                               placeholder: OwnAbout.cityPrivatePlaceholder, maxLength: OwnAbout.cityMax,
                               city: true, identifier: "city-private") { label, picked in
                    let point = await pointOf(label, picked: picked)
                    shared = try await store.updateShared { OwnAbout.withHomeCity($0, label, point: point) }
                }
            } else {
                AboutFieldView(label: OwnAbout.everyone, value: publicValue(\.city),
                               placeholder: OwnAbout.cityPublicPlaceholder, maxLength: OwnAbout.cityMax,
                               city: true, identifier: "city-public") { label, picked in
                    let point = await pointOf(label, picked: picked)
                    try await savePublic(.city(label, point: point))
                    // People re-sorts around the new city.
                    model.directoryKey = ""
                }
            }
        }
    }

    private func nameGroup(_ me: Person) -> some View {
        let username = model.guest.live?.isSignedIn == true ? model.guest.username : ""
        return group(OwnAbout.nameHeading, accented: true) {
            if audience == .met {
                AboutFieldView(label: OwnAbout.met,
                               value: shared?["name"].text ?? me.privateName ?? (model.guest.isLive ? "" : me.name),
                               placeholder: OwnAbout.namePrivatePlaceholder, maxLength: OwnAbout.privateNameMax,
                               identifier: "name-private", startRequest: nameRequest) { name, _ in
                    let problem = PrivateName.problem(name, required: !account)
                    if !problem.isEmpty { throw OwnAbout.Problem(problem) }
                    try await store.savePrivateName(name)
                    shared = try? await store.shared()
                }
            } else {
                AboutFieldView(label: OwnAbout.everyone, value: publicValue(\.name),
                               placeholder: OwnAbout.namePublicPlaceholder, maxLength: OwnAbout.publicNameMax,
                               identifier: "name-public") { name, _ in
                    try await savePublic(.name(name))
                }
            }
            if !username.isEmpty {
                Text(OwnAbout.usernameLine(username))
                    .font(.lexend(13))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("own-about-username")
            }
        }
        .id(Self.nameAnchor)
    }

    @ViewBuilder private func interestsGroup(_ me: Person) -> some View {
        ProfilePanel(spacing: 14) {
            if editingInterests {
                // The same editor as signup: curated list, custom tags, public or private each,
                // the guidelines check for public tags (web InterestsEditor with Done).
                InterestsEditorView {
                    ProfileButton(title: L10n.Common.done, kind: .outline, identifier: "interests-done") { editingInterests = false }
                }
            } else {
                Text(L10n.Interests.title).font(.lexend(20, .bold)).accessibilityAddTraits(.isHeader)
                // Public first, then private ones with a lock.
                // Everyone: only the public ones (web visibleInterests(me, {own, publicView})).
                InterestChipsView(items: audience == .met ? Interests.visible(me, own: true, met: true)
                                                          : Interests.visible(me, own: true, publicView: true),
                                  mine: model.myInterestKeys, own: true)
                let any = !me.interests.isEmpty || !(me.privateInterests ?? []).isEmpty
                ProfileButton(title: any ? L10n.Story.editInterests : L10n.Story.addInterests, kind: .outline,
                              identifier: "own-about-edit-interests") { editingInterests = true }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("own-about-interests")
    }

    // MARK: Data

    private func publicValue(_ key: KeyPath<OwnPublicProfile, String?>) -> String {
        (publicFields ?? model.ownPublicProfile)?[keyPath: key] ?? ""
    }

    private func load() async {
        if let value = try? await store.shared() { shared = value }
        if account, let fields = try? await store.publicFields?() {
            publicFields = fields
            model.ownPublicProfile = fields
        }
    }

    private func savePublic(_ change: PublicProfileChange) async throws {
        let saved = try await store.updatePublic(change)
        publicFields = saved
        model.ownPublicProfile = saved
    }

    /// A picked suggestion's centre, else the typed city looked up once (nil: none found).
    private func pointOf(_ label: String, picked: CityOption?) async -> GeoPoint? {
        guard !label.isEmpty else { return nil }
        if let picked, picked.label == label { return picked.point }
        return (try? await PlaceLookup.cities(label))?.first?.point
    }

    /// The header's name tap edits the private name, so the switch goes to People you've met.
    private func takeNameRequest() {
        guard model.ownNameEditPending else { return }
        model.ownNameEditPending = false
        selected = .met
        nameRequest += 1
    }
}

/// Your optional home address and who sees it: close friends only (the default) or everyone
/// you've met. Never public, never in a share link or the QR profile (docs/specs/people-map.md,
/// web OwnAbout `HomeAddressSection`).
struct OwnHomeAddressView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var draft: HomeAddress?
    @State private var visibility: HomeVisibility = .closeFriends
    @State private var loaded = false
    @State private var saved = false
    @State private var failed = false
    @State private var busy = false

    var body: some View {
        ProfilePanel(spacing: 14) {
            Text(L10n.Story.addressHeading).font(.lexend(20, .bold)).accessibilityAddTraits(.isHeader)
            ProfileHomeAddressField(value: Binding(get: { draft }, set: { draft = $0; saved = false; failed = false }),
                                    hint: visibility == .met ? L10n.Story.addressHintMet : L10n.Story.addressHintClose)
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Story.addressWhoSees).font(.lexend(15, .bold)).accessibilityAddTraits(.isHeader)
                ItemRadio(label: L10n.Story.addressCloseFriends, selected: visibility == .closeFriends, identifier: "own-address-close") {
                    visibility = .closeFriends; saved = false; failed = false
                }
                ItemRadio(label: L10n.Story.addressEveryoneMet, selected: visibility == .met, identifier: "own-address-met") {
                    visibility = .met; saved = false; failed = false
                }
                Text(L10n.Story.addressNote)
                    .font(.lexend(13.6)).foregroundStyle(theme.muted)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Story.addressWhoSees)
            HStack(spacing: 10) {
                ProfileButton(title: L10n.Story.addressSave, kind: .outline, identifier: "own-address-save") {
                    guard !busy else { return }
                    Task { await save() }
                }
                if failed {
                    Text(L10n.Story.saveFailed)
                        .font(.lexend(12)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("own-address-failed")
                }
                if saved {
                    HStack(spacing: 4) {
                        ProfileGlyph(kind: .check, size: 12)
                        Text(OwnAbout.saved)
                    }
                    .font(.lexend(12)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("own-address-saved")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("own-about-address")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = model.ownPerson.homeAddress
            visibility = model.ownPerson.homeAddressVisibility ?? .closeFriends
        }
        .task {
            // Accounts: the record may have changed on another own device.
            guard model.guest.isLive, let live = model.guest.live,
                  let view = try? await live.homeAddress() else { return }
            draft = view.address
            visibility = view.visibility
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        if model.guest.isLive, let live = model.guest.live {
            do {
                try await live.setHomeAddress(draft, visibility: visibility)
            } catch {
                failed = true
                return
            }
        } else {
            model.updatePerson("me") {
                $0.homeAddress = draft
                $0.homeAddressVisibility = draft == nil ? nil : visibility
            }
        }
        saved = true
    }
}
