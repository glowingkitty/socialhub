// SocialHub on Apple Watch: the Figma WATCH frames (docs/design/watch-wireframes/) on the iOS
// data path (WatchModel). No login needed: a guest browses People, Posts, Events and Spaces and
// chats with the guest identity on this watch; "Login" pairs the watch with an account.
import SocialHubKit
import SwiftUI

@main
struct SocialHubWatchApp: App {
    @State private var model: WatchModel
    init() {
        // Private files are sealed from the first write (Core/PrivateFileSealer.swift).
        KeychainFileSealer.install()
        PrivateTemporaryFiles.sweep()
        _model = State(initialValue: WatchModel())
    }
    var body: some Scene {
        WindowGroup {
            // The UI language (docs/i18n.md): the iPhone app's choice, else this watch's own;
            // everything is built again in a new language, with dates and numbers in it.
            WatchRoot()
                .id(model.language)
                .environment(\.locale, L10n.locale)
                .environment(model)
                .preferredColorScheme(.dark)
                .task { await model.start() }
        }
    }
}

struct WatchRoot: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        ZStack {
            if model.ready {
                NavigationStack(path: $model.path) {
                    SectionScreen(tab: model.tab)
                        .navigationDestination(for: WatchRoute.self) { RouteScreen(route: $0) }
                }
                .id(model.tab)
                .opacity(model.switcherOpen || model.viewer != nil ? 0 : 1)
                .disabled(model.switcherOpen || model.viewer != nil)
                if model.switcherOpen {
                    SectionSwitcher().transition(.opacity).zIndex(1)
                }
                if let viewer = model.viewer {
                    PostViewer(start: viewer.start).transition(.opacity).zIndex(2)
                }
            } else {
                ProgressView().tint(WatchColor.accent)
            }
        }
        .background(WatchColor.page.ignoresSafeArea())
        .animation(.easeOut(duration: 0.2), value: model.switcherOpen)
        .animation(.easeOut(duration: 0.2), value: model.viewer)
        .sheet(isPresented: profilePrompt) { ProfilePromptSheet() }
        .overlay(alignment: .bottom) { NoticeToast() }
        .onChange(of: scenePhase) { _, phase in
            model.live?.setAppActive(phase == .active)
            if phase == .active { Task { await model.flushVoiceOutbox() } }
        }
    }

    private var profilePrompt: Binding<Bool> {
        Binding(get: { model.live?.prompt != nil || model.fixturePrompt != nil },
                set: { if !$0 { model.dismissProfilePrompt() } })
    }
}

/// A section's main screen with the section pill at the top left.
struct SectionScreen: View {
    @Environment(WatchModel.self) private var model
    let tab: WatchTab

    var body: some View {
        Group {
            switch tab {
            case .people: PeopleScreen()
            case .posts: PostsScreen()
            case .events: EventsScreen()
            case .spaces: SpacesScreen()
            case .chats: ChatsScreen()
            case .search: SearchScreen()
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                SectionPill(tab: tab) { model.switcherOpen = true }
            }
        }
        .background(WatchColor.page)
    }
}

struct RouteScreen: View {
    let route: WatchRoute
    var body: some View {
        switch route {
        case .person(let id): PersonScreen(id: id)
        case .contact(let id): ContactScreen(id: id)
        case .share: ShareScreen()
        case .shareItem(let item): ShareItemScreen(item: item)
        case .addContact: AddContactScreen()
        case .contactForm: ContactFormScreen()
        case .requests: RequestsScreen()
        case .filter(let tab): FilterScreen(tab: tab)
        case .compose(let tab): ComposeScreen(tab: tab)
        case .comments(let id): CommentsScreen(id: id)
        case .event(let id): EventDetailScreen(id: id)
        case .space(let id): SpaceDetailScreen(id: id)
        case .chat(let id): ChatScreen(id: id)
        case .menu: MenuScreen()
        case .profile: OwnProfileScreen()
        case .newGroup: NewGroupScreen()
        case .postPlace(let id): PostPlaceScreen(id: id)
        case .login: LoginScreen()
        case .legal(let name): LegalScreen(name: name)
        }
    }
}

// MARK: Section switcher

/// Frames 01, 07, 09, 11: ••• and Login (or share and your picture), the highlighted section's
/// actions, and the sections carousel. Digital Crown or swipe moves through it; a tap opens a
/// section, and releasing on one opens it after `WatchNavigation.autoOpenDelay`.
struct SectionSwitcher: View {
    @Environment(WatchModel.self) private var model
    @State private var selection = 0
    @State private var crown = 0.0
    @State private var drag: CGFloat = 0
    @State private var dragging = false
    @State private var moved = false
    @FocusState private var focused: Bool
    private let tabs = WatchTab.allCases

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            // Figma WATCH frames: the round buttons are about a quarter of the screen wide.
            let button = width * 0.27
            VStack(spacing: 0) {
                topRow(button: button)
                    .padding(.top, 2)
                Spacer(minLength: 10)
                actionRow(button: button)
                    .padding(.horizontal, 2)
                Spacer(minLength: 10)
                carousel(width: width)
            }
            .padding(.horizontal, 4)
        }
        .background(WatchColor.page.ignoresSafeArea())
        .focusable(true)
        .focused($focused)
        .digitalCrownRotation($crown, from: 0, through: Double(tabs.count - 1), by: 1, sensitivity: .low,
                              isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, value in
            let next = WatchNavigation.index(crown: value, count: tabs.count)
            if next != selection { selection = next; moved = true }
        }
        .onAppear {
            selection = tabs.firstIndex(of: model.tab) ?? 0
            crown = Double(selection)
            focused = true
        }
        .task(id: AutoOpen(selection: selection, dragging: dragging, moved: moved)) {
            guard moved, !dragging else { return }
            try? await Task.sleep(for: .seconds(WatchNavigation.autoOpenDelay))
            guard !Task.isCancelled else { return }
            model.open(tabs[selection])
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-switcher")
        .accessibilityValue(tabs[selection].title)
    }

    private struct AutoOpen: Hashable { var selection: Int; var dragging: Bool; var moved: Bool }

    private var highlighted: WatchTab { tabs[selection] }

    /// Frame 01/07/11 top row: ••• on the left; Login, or Share and your picture, on the right.
    /// The share pill and the picture are separate buttons: the picture opens your profile.
    private func topRow(button: CGFloat) -> some View {
        let height = button * 0.86
        return HStack(spacing: 10) {
            RoundButton(size: height, label: L10n.Watch.menu, identifier: "watch-menu", action: { model.show(.menu) }) {
                Image(systemName: "ellipsis").font(.system(size: height * 0.38, weight: .bold))
            }
            Spacer(minLength: 0)
            if model.signedIn {
                HStack(spacing: 0) {
                    Button { model.show(.share) } label: {
                        WatchIconView(.share, size: height * 0.42)
                            .foregroundStyle(WatchColor.ink)
                            .frame(width: height * 1.05, height: height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Watch.a11yShareProfile)
                    .accessibilityIdentifier("watch-share")
                    Button { model.show(.profile) } label: {
                        WatchAvatar(person: model.me, size: height - 6)
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Watch.a11yYourProfile)
                    .accessibilityIdentifier("watch-own-profile")
                }
                .background(Capsule().fill(WatchColor.surfaceStrong))
            } else {
                Button { model.show(.login) } label: {
                    Text(L10n.Watch.login)
                        .font(WatchFont.lexend(height * 0.4, .bold))
                        .foregroundStyle(WatchColor.ink)
                        .frame(maxWidth: .infinity, minHeight: height)
                        .background(Capsule().fill(WatchColor.surfaceStrong))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch-login")
            }
        }
    }

    @ViewBuilder private func actionRow(button: CGFloat) -> some View {
        let actions = highlighted.actions
        HStack {
            ForEach(Array(actions.enumerated()), id: \.element) { index, action in
                if index > 0 { Spacer() }
                RoundButton(size: button, label: action.label(for: highlighted), identifier: "watch-action-\(action.rawValue)",
                            action: { perform(action) }) {
                    switch action {
                    case .filter: WatchIconView(.filter, size: button * 0.5)
                    case .cards:
                        Image(systemName: "rectangle.on.rectangle.angled").font(.system(size: button * 0.38, weight: .semibold))
                            .overlay(alignment: .topTrailing) {
                                if !model.requests.isEmpty {
                                    Text(PendingRequest.badge(model.requests.count) ?? "")
                                        .font(WatchFont.lexend(9, .bold)).foregroundStyle(WatchColor.inverse)
                                        .padding(3).background(Circle().fill(WatchColor.accent)).offset(x: 8, y: -8)
                                }
                            }
                    case .add: Image(systemName: "plus").font(.system(size: button * 0.45, weight: .semibold))
                    }
                }
            }
        }
        .frame(height: button)
        .opacity(actions.isEmpty ? 0 : 1)
    }

    private func perform(_ action: WatchAction) {
        let tab = highlighted
        switch action {
        case .filter: model.show(.filter(tab), in: tab)
        case .cards: model.show(.requests, in: tab)
        case .add: model.show(tab == .people ? .addContact : .compose(tab), in: tab)
        }
    }

    private func carousel(width: CGFloat) -> some View {
        let slot = width / 3
        return ZStack {
            ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                let offset = CGFloat(index - selection) * slot + drag
                let current = index == selection
                Button { model.open(tab) } label: {
                    VStack(spacing: 3) {
                        WatchIconView(.of(tab), size: current ? 34 : 28)
                        Text(tab.title)
                            .font(WatchFont.lexend(current ? 14 : 12, current ? .bold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(current ? WatchColor.ink : WatchColor.muted.opacity(0.55))
                    .frame(width: slot, height: 62)
                }
                .buttonStyle(.plain)
                .offset(x: offset)
                .opacity(abs(offset) > slot * 1.6 ? 0 : 1)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(current ? .isSelected : [])
                .accessibilityIdentifier("watch-switch-\(tab.rawValue)")
            }
        }
        .frame(width: width, height: 62)
        .clipped()
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.18), value: selection)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in dragging = true; drag = value.translation.width }
                .onEnded { value in
                    let next = WatchNavigation.index(after: value.translation.width, from: selection, count: tabs.count)
                    drag = 0
                    if next != selection { selection = next; crown = Double(next) }
                    moved = true
                    dragging = false
                }
        )
    }
}

// MARK: Menu, login, name and terms

struct MenuScreen: View {
    @Environment(WatchModel.self) private var model
    @State private var confirmSignOut = false

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(spacing: 8) {
                if model.hasProfile {
                    VStack(spacing: 2) {
                        WatchAvatar(person: model.me, size: 44)
                        Text(model.me.name).font(WatchFont.name).foregroundStyle(WatchColor.ink)
                    }
                    if let live = model.live, !live.isSignedIn {
                        TextFieldLink(prompt: Text(L10n.Watch.yourName)) { row(L10n.Watch.changeName, "pencil") } onSubmit: { name in
                            Task { try? await live.rename(name) }
                        }
                    }
                    NavigationLink(value: WatchRoute.share) { row(L10n.Watch.yourQrCode, "qrcode") }
                }
                if model.signedIn {
                    Button { confirmSignOut = true } label: { row(L10n.Watch.signOut, "rectangle.portrait.and.arrow.right") }
                } else {
                    NavigationLink(value: WatchRoute.login) { row(L10n.Watch.login, "person.crop.circle.badge.checkmark") }
                }
                Toggle(isOn: $model.hideAiMedia) { Text(L10n.Watch.hideAiImages).font(WatchFont.body) }
                    .onChange(of: model.hideAiMedia) { _, hide in UserDefaults.standard.set(hide, forKey: AiMediaFilter.storageKey) }
                    .padding(.horizontal, 10).frame(minHeight: 40).watchCard()
                NavigationLink(value: WatchRoute.legal("terms-of-use")) { row(L10n.Watch.termsOfUse, "doc.text") }
                NavigationLink(value: WatchRoute.legal("privacy-policy")) { row(L10n.Watch.privacyPolicy, "hand.raised") }
                NavigationLink(value: WatchRoute.legal("community-guidelines")) { row(L10n.Watch.communityGuidelines, "person.3") }
            }
            .buttonStyle(.plain)
        }
        .backHeader(model.tab.title)
        .confirmationDialog(L10n.Watch.signOutConfirm, isPresented: $confirmSignOut) {
            Button(L10n.Watch.signOut, role: .destructive) { Task { await model.signOut() } }
        }
    }

    private func row(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 20)
            Text(title).font(WatchFont.body).lineLimit(2)
            Spacer(minLength: 0)
        }
        .foregroundStyle(WatchColor.ink)
        .padding(.horizontal, 10)
        .frame(minHeight: 40)
        .watchCard()
    }
}

/// "Login": pair this watch with your account on the iPhone (or another signed-in device).
struct LoginScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if model.live == nil {
                    Text(L10n.Watch.loginNeedsLive).font(WatchFont.body)
                } else if model.signedIn {
                    Text(L10n.Watch.signedIn).font(WatchFont.body)
                } else if let pair = model.pairing {
                    Text(L10n.Watch.pairOpen).font(WatchFont.meta)
                    Text(pair.shortURL.absoluteString.replacingOccurrences(of: "https://", with: ""))
                        .font(WatchFont.small).foregroundStyle(WatchColor.muted)
                    Text(DevicePairing.formatted(pair.code))
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .foregroundStyle(WatchColor.accent)
                        .accessibilityLabel(L10n.Watch.a11yPairingCode(code: pair.code))
                    Text(L10n.Watch.pairCheck).font(WatchFont.meta)
                    if model.phoneReachable {
                        PrimaryButton(title: L10n.Watch.reviewOnPhone) { Task { await model.openApprovalOnPhone(pair) } }
                    }
                    ProgressView().frame(maxWidth: .infinity).accessibilityLabel(L10n.Watch.waitingApproval)
                        .task(id: pair.code) { await model.awaitApproval(pair) }
                    PrimaryButton(title: L10n.Watch.newCode, filled: false) { Task { await model.beginPairing() } }
                } else {
                    Text(L10n.Watch.loginIntro)
                        .font(WatchFont.meta)
                    PrimaryButton(title: L10n.Watch.pairWithPhone, identifier: "watch-link-device") { Task { await model.beginPairing() } }
                        .disabled(model.busy)
                }
            }
            .foregroundStyle(WatchColor.ink)
            .padding(.horizontal, 4)
        }
        .backHeader(model.tab.title) { model.cancelPairing(); model.path.removeAll() }
    }
}

/// Name and terms on first use (iOS LocalProfileSheet): asked before chatting, sharing your
/// code or saving a contact; the name goes end-to-end encrypted to the people you connect with.
struct ProfilePromptSheet: View {
    @Environment(WatchModel.self) private var model
    @State private var name = ""
    @State private var reading: String?

    var body: some View {
        let reason = model.live?.prompt?.reason ?? model.fixturePrompt ?? .profile
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.Watch.yourName).font(WatchFont.title)
                    Text(reason.note).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                    TextField(L10n.Watch.namePlaceholder, text: $name)
                        .textContentType(.name)
                        .accessibilityIdentifier("watch-profile-name")
                    Text(ConsentCopy.watch)
                        .font(WatchFont.small).foregroundStyle(WatchColor.muted)
                    HStack {
                        NavigationLink(L10n.Watch.terms, value: "terms-of-use")
                        NavigationLink(L10n.Watch.privacy, value: "privacy-policy")
                    }
                    .font(WatchFont.small)
                    PrimaryButton(title: L10n.Common.continue, identifier: "watch-profile-continue") { model.acceptProfile(name: name) }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .foregroundStyle(WatchColor.ink)
            }
            .navigationDestination(for: String.self) { LegalScreen(name: $0) }
        }
    }
}

struct LegalScreen: View {
    let name: String
    var body: some View {
        ScrollView {
            Text(text).font(WatchFont.meta).foregroundStyle(WatchColor.ink).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(title)
    }

    /// The document's title (the menu's wording); the documents themselves stay English (docs/i18n.md "Legal texts").
    private var title: String {
        switch name {
        case "terms-of-use": L10n.Watch.termsOfUse
        case "privacy-policy": L10n.Watch.privacyPolicy
        case "community-guidelines": L10n.Watch.communityGuidelines
        default: name.replacingOccurrences(of: "-", with: " ").capitalized
        }
    }

    private var text: AttributedString {
        guard let url = Bundle.main.url(forResource: name, withExtension: "md", subdirectory: "Legal"),
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return AttributedString(L10n.Watch.legalUnavailable) }
        let cleaned = raw.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
        return (try? AttributedString(markdown: cleaned, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(cleaned)
    }
}

/// A short note at the bottom (sent, failed, needs an account), like the iOS toast.
struct NoticeToast: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        if let notice = model.notice {
            Text(notice)
                .font(WatchFont.small)
                .foregroundStyle(WatchColor.ink)
                .multilineTextAlignment(.center)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 12).fill(WatchColor.surfaceStrong))
                .padding(.horizontal, 6)
                .onTapGesture { model.notice = nil }
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(4))
                    if model.notice == notice { model.notice = nil }
                }
                .accessibilityIdentifier("watch-notice")
        }
    }
}
