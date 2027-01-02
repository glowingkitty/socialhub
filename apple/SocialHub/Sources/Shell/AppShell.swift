// The app frame: section content, top bar, bottom bar, floating buttons, detail pages and
// overlays, for phones and large screens.
//
// Layout (measured from the rendered web app):
// - Narrow (< 900pt: iPhone, iPad portrait): the section scrolls under the top bar; detail
//   pages slide in from the right over it (under the top bar and bottom bar).
// - Wide (≥ 900pt screen width, insets included: iPad landscape, Mac, Pro Max iPhone landscape): without a detail the list is centred (max 954pt);
//   with one, the list narrows to a 430pt column and the detail opens in a rounded 35pt
//   context pane beside it (x 430, 20pt from the top, 14pt from the right and bottom).
//
// Guests see the same profile and share screens; the consent sheet, requests sheet, legal pages
// and in-app banners are shell overlays (Features/Guest, InAppBanner.swift), like the post
// options menu and the report/delete dialogs (Features/Posts/PostActions.swift).
//
// Bars hidden by scrolling restore when the active scroll view reaches the top.
//
// Web counterparts: frontend/src/lib/components/AppShell.tsx, AppShell.css,
// LocalProfileSheet.tsx, NotificationBanner.tsx, InviteSheet.tsx, ProfileLinkSheet.tsx, frontend/src/lib/legal/LegalDocument.tsx,
// ActionsMenu.tsx, ReportDialog.tsx, frontend/src/lib/backend/AccountGate.tsx (SignupPhotos),
// frontend/src/lib/pages/ProfilePage.tsx (own profile edited in place, no Edit profile sheet),
// frontend/src/App.tsx (AnimatedSections), frontend/src/lib/panels.ts
import SwiftUI
import SocialHubKit
import os
#if os(iOS)
import UIKit
#endif

struct ShellMetrics: Equatable {
    var wide: Bool
    var split: Bool = false
    /// Width available to section content (the list column when a pane is open).
    var contentWidth: CGFloat
    /// Space the section content keeps free at the top (top bar) and bottom (nav + FABs).
    var topInset: CGFloat
    var bottomInset: CGFloat
    static let fallback = ShellMetrics(wide: false, contentWidth: 402, topInset: 80, bottomInset: 150)
}

private struct PostViewportHeightKey: EnvironmentKey { static let defaultValue: CGFloat = 844 }

extension EnvironmentValues {
    var postViewportHeight: CGFloat {
        get { self[PostViewportHeightKey.self] }
        set { self[PostViewportHeightKey.self] = newValue }
    }
}

private struct InContextPaneKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True for detail pages shown in the wide layout's rounded pane (no top bar above them).
    var inContextPane: Bool {
        get { self[InContextPaneKey.self] }
        set { self[InContextPaneKey.self] = newValue }
    }
}

/// The whole screen as the web would measure it (safe-area insets included) and the landscape
/// rules derived from it (SocialHubKit LandscapeLayout; web landscape.css).
struct ScreenLayout: Equatable {
    var width: CGFloat
    var height: CGFloat
    /// Side by side from a 900pt screen width (web ≥ 900px), insets included.
    var wide: Bool
    /// A phone on its side (landscape, ≤ 500pt tall): compact headers, covers and share screen.
    var shortLandscape: Bool
    static let fallback = ScreenLayout(width: 402, height: 874, wide: false, shortLandscape: false)

    init(width: CGFloat, height: CGFloat, wide: Bool, shortLandscape: Bool) {
        self.width = width
        self.height = height
        self.wide = wide
        self.shortLandscape = shortLandscape
    }

    init(_ proxy: GeometryProxy) {
        let insets = proxy.safeAreaInsets
        let width = LandscapeLayout.screenWidth(safeWidth: Double(proxy.size.width), leading: Double(insets.leading),
                                                trailing: Double(insets.trailing))
        let height = Double(proxy.size.height + insets.top + insets.bottom)
        self.init(width: CGFloat(width), height: CGFloat(height),
                  wide: width >= LandscapeLayout.wideBreakpoint,
                  shortLandscape: LandscapeLayout.isShortLandscape(width: width, height: height))
    }
}

private struct ScreenLayoutKey: EnvironmentKey { static let defaultValue = ScreenLayout.fallback }
extension EnvironmentValues {
    var screenLayout: ScreenLayout {
        get { self[ScreenLayoutKey.self] }
        set { self[ScreenLayoutKey.self] = newValue }
    }
}

private struct ShellMetricsKey: EnvironmentKey { static let defaultValue = ShellMetrics.fallback }
extension EnvironmentValues {
    var shellMetrics: ShellMetrics {
        get { self[ShellMetricsKey.self] }
        set { self[ShellMetricsKey.self] = newValue }
    }
}

private let tabBarLog = Logger(subsystem: "dev.socialhub.app", category: "tab-bar")

struct AppShell: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @State private var collapsedControls: AppSection?
    @State private var postsComposerExpanded = false
    @State private var chromeHidden = false
    @State private var keyboardOpen = false
    @State private var dockedKeyboardTop: CGFloat?
    @State private var activeSearch: AppModel.SearchScope?
    @State private var pointerAtEdge = false
    @State private var hoveredControls: Set<String> = []
    @FocusState private var focusedControl: String?
    /// The shell is at least `wideBreakpoint` wide (the recording pill floats instead of insetting).
    @State private var shellWide = false
    /// The interactive back swipe (InteractivePop.swift): how far the page in front follows the finger.
    @State private var popDrag: CGFloat = 0

    static let wideBreakpoint: CGFloat = 900
    static let listColumn: CGFloat = 430
    /// The detail pane's gap to the window's top, right and bottom edges (web `--pane-gap`).
    static let paneGap: CGFloat = 14

    /// The call view or the incoming call sheet is up: the tab bar hides (web `html.call-open`).
    private var callScreenOpen: Bool { model.calls?.current != nil && model.calls?.minimized == false }

    private var keepControlsVisible: Bool {
        keyboardOpen || activeSearch != nil || model.section == .addContact || model.overlay != .none
            || model.sectionModalOpen || !model.chromeHolds.isEmpty
            || model.topRoute?.allowsScrollChrome == false
    }

    private var desktopInteracting: Bool {
        pointerAtEdge || !hoveredControls.isEmpty || focusedControl != nil
    }

    var body: some View {
        GeometryReader { proxy in
            // The web's viewport is the whole screen (viewport-fit=cover): a 932pt landscape phone
            // splits like a ≥ 900px window although its safe area is narrower (LandscapeLayout).
            let screen = ScreenLayout(proxy)
            let wide = screen.wide
            let addContactOpen = model.section == .addContact
            // The refined share page covers the whole window on a Mac and iPad too.
            let shareFull = (!wide || RefinedDesign.isOn) && model.topRoute == .shareProfile
            let paneOpen = wide && model.topRoute != nil && !addContactOpen && !shareFull
            let ownPane = model.topRoute?.isOwnProfile == true
            let hidden = chromeHidden && !paneOpen && !keepControlsVisible
            // Phones: the menu, share and profile buttons sit over the page and covered the first line
            // while writing (owner, 23 Dec 2026). They go with the other Posts buttons (`showFabs`).
            let writingPost = !wide && model.section == .posts && model.topRoute == nil && postsComposerExpanded
            // Phones, a detail screen other than a chat or Share: only the back button top left.
            let backAtTop: Bool = {
                guard !wide, let route = model.topRoute else { return false }
                switch route {
                case .chat, .shareProfile: return false
                default: return true
                }
            }()
            let chatOwnsTop: Bool = {
                if !wide, case .chat = model.topRoute { return true }
                return false
            }()
            // The People tab stays behind the Add contact sheet.
            #if os(iOS)
            let phoneKeyboard = keyboardOpen && UIDevice.current.userInterfaceIdiom == .phone
            let keyboardInset = keyboardWindow.map { proxy.safeAreaInsets.bottom > $0.safeAreaInsets.bottom + 1 } ?? false
            let keyboardOccupiesBottom = phoneKeyboard || dockedKeyboardTop != nil || keyboardInset
            let keyboardTop = dockedKeyboardTop
            #else
            let keyboardOccupiesBottom = false
            let keyboardTop: CGFloat? = nil
            #endif
            let hideNavForKeyboard = chatOwnsTop && keyboardOccupiesBottom
            let navShown = !wide && !shareFull && !hideNavForKeyboard
            let chrome = ScrollChrome(hidden: hidden, locked: keepControlsVisible,
                                      collapse: !paneOpen && !hidden && !keepControlsVisible ? {
                                          if !desktopInteracting { chromeHidden = true }
                                      } : nil,
                                      restore: revealControls, backAtTop: backAtTop, chatOwnsTop: chatOwnsTop,
                                      navShown: navShown, keyboardOpen: keyboardOccupiesBottom, keyboardTop: keyboardTop)
            // Web: bottom = max(10px, safe-area inset); this view already sits inside the safe area.
            let navBottom = max(0, (RefinedDesign.isOn ? (wide ? 20 : 16) : (wide ? 14 : 10)) - proxy.safeAreaInsets.bottom)
            // Bound the concrete layout value carried through the long chain of shell modifiers.
            AnyView(ZStack(alignment: .topLeading) {
                theme.page.ignoresSafeArea()

                if let schedule = model.schedulePanel {
                    SchedulePanel(presentation: schedule, close: { model.schedulePanel = nil })
                        .id(schedule.id)
                        .zIndex(34)
                }

                if addContactOpen {
                    sectionHost(width: proxy.size.width, wide: wide, paneOpen: false, showing: .people)
                        .accessibilityHidden(true)
                } else if paneOpen {
                    HStack(alignment: .top, spacing: 0) {
                        sectionHost(width: Self.listColumn, wide: true, paneOpen: true)
                            .frame(width: Self.listColumn)
                        ContextPane()
                            // The recording pill floats over the top edge: the pane moves down (web margin-top).
                            .padding(.top, Self.paneGap + (model.voice.pillVisible ? 30 : 0)).padding(.trailing, Self.paneGap).padding(.bottom, Self.paneGap)
                            .transition(chatInsertion(.move(edge: .trailing).combined(with: .opacity), route: model.topRoute))
                    }
                    .zIndex(model.sectionModalOpen ? 4 : 0)
                } else {
                    // A section's dialog (New group, add event …) covers the top and bottom bars and
                    // the floating buttons, like the web modal (they sit at z-index 2–3).
                    let routes = model.currentRoutes
                    let width = proxy.size.width
                    // The interactive back swipe: the page behind (the previous page, or the
                    // section list) slides in from -30% and brightens as the page in front leaves.
                    let behind = CGFloat(InteractivePop.behindOffset(drag: popDrag, width: width))
                    let shade = InteractivePop.dim * (1 - InteractivePop.progress(drag: popDrag, width: width))
                    sectionHost(width: width, wide: wide, paneOpen: false)
                        .offset(x: !wide && popDrag > 0 && routes.count == 1 ? behind : 0)
                        .overlay { if !wide && popDrag > 0 && routes.count == 1 { Color.black.opacity(shade).ignoresSafeArea().allowsHitTesting(false) } }
                        .accessibilityHidden((!wide || shareFull) && model.topRoute != nil)
                        .zIndex(model.sectionModalOpen && (wide || model.topRoute == nil) ? 4 : 0)
                    if let route = model.topRoute, !wide || shareFull {
                        // The last page, and while swiping back the one behind it too (keyed by its
                        // place in the history, so it stays the same view once the top one goes).
                        let shown = routes.indices.suffix(popDrag > 0 && routes.count > 1 ? 2 : 1)
                        ZStack {
                            ForEach(shown, id: \.self) { index in
                                let top = index == routes.count - 1
                                RouteView(route: routes[index])
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    // The page owns every touch in its area, safe-area strips included:
                                    // nothing reaches the section list underneath.
                                    .background(theme.page.contentShape(Rectangle()).onTapGesture {}.ignoresSafeArea())
                                    .overlay { if !top { Color.black.opacity(shade).ignoresSafeArea().allowsHitTesting(false) } }
                                    .shadow(color: .black.opacity(top && popDrag > 0 ? 0.18 : 0), radius: 10, x: -2)
                                    .offset(x: top ? popDrag : behind)
                                    .allowsHitTesting(top)
                                    .accessibilityHidden(!top)
                                    .id(RouteKey(index: index, route: routes[index]))
                                    .transition(chatInsertion(reduced ? .opacity : .move(edge: .trailing), route: routes[index]))
                            }
                        }
                        // A dialog on the page (group info, Invite people) covers the bars too.
                        .zIndex(model.sectionModalOpen ? 4 : 1)
                        .interactivePop(enabled: !model.sectionModalOpen && model.overlay == .none,
                                        changed: { popDrag = min($0, width) },
                                        ended: { finishPop(translation: $0, velocity: $1, width: width) })
                        .onPinchClose(enabled: route.supportsPinchClose, back)
                        .onChange(of: routes.count) { popDrag = 0 }
                    }
                }

                // Removed while writing, not only transparent: the buttons stayed reachable for VoiceOver.
                if !chatOwnsTop && !writingPost && (model.section != .profile || model.topRoute?.keepsTopBarFromOwnProfile == true) && !shareFull && (wide || !ownPane) {
                    VStack(spacing: 0) {
                        TopBar(openMenu: { toggle(.menu) },
                               // A guest first chooses a username and accepts the terms (web `openOwn`).
                               openShare: { model.guest.require(.share) { model.push(.shareProfile) } },
                               openProfile: {
                                   model.guest.require(.profile) {
                                       animate(reduced, Motion.page(reduced:)) { model.openOwnProfile() }
                                   }
                               },
                               showsProfileUtilities: !ownPane,
                               showsMenu: !backAtTop,
                               back: HomeSwitch.isOn && model.section == .posts && model.topRoute == nil ? { model.openHomeSection(.home) } : nil)
                            .environment(\.shellControlInteraction, controlInteraction)
                            .disabled(hidden)
                            .background(alignment: .top) {
                                if !model.mapMode.contains(model.section) || model.topRoute != nil {
                                    if localizedChromeFade(wide: wide) {
                                        ShellEdgeFade(edge: .top, split: paneOpen)
                                            .ignoresSafeArea(edges: .top)
                                    } else {
                                        EdgeFade(edge: .top, height: 136).ignoresSafeArea(edges: .top)
                                    }
                                }
                            }
                            .offset(y: hidden && !reduced ? -TopBar.height - proxy.safeAreaInsets.top : 0)
                            .opacity(hidden || model.sectionModalOpen ? 0 : 1)
                            .allowsHitTesting(!hidden)
                            .accessibilityHidden(hidden || addContactOpen)
                            .animation(Motion.chrome(reduced: reduced), value: hidden)
                        Spacer(minLength: 0)
                    }
                    .frame(width: paneOpen ? Self.listColumn : nil)
                    .zIndex(2)
                }

                // Phone-width detail pages cover the bottom bar like the web's context pane; a chat
                // keeps it (web `.chat-pane-open .nav-position`).
                // Every detail screen keeps the tab bar (owner request, 29 Nov 2026; web
                // `.detail-pane-open .nav-position`).
                if !shareFull {
                    bottomChrome(paneOpen: paneOpen, wide: wide, besideNav: wide || (!paneOpen && BottomNav.fitsButtonsBeside(proxy.size)),
                                 navBottom: navBottom,
                                 safeBottom: proxy.safeAreaInsets.bottom, hidden: hidden || callScreenOpen || hideNavForKeyboard)
                        .frame(width: paneOpen ? Self.listColumn : proxy.size.width)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        // Dialogs and sheets hide the tab bar and floating buttons.
                        .opacity(model.sectionModalOpen ? 0 : 1)
                        // The bar stays at the bottom when the keyboard opens (screens that type,
                        // like chats, place their own field above the keyboard).
                        .ignoresSafeArea(.keyboard, edges: .bottom)
                        .zIndex(3)
                }
                if model.showsOwnPostComposer && !addContactOpen {
                    FloatingAddButton(label: L10n.Shell.writePost, identifier: "profile-post-add") {
                        model.requestAdd(in: .profile)
                    }
                    .padding(.trailing, wide ? 24 : RefinedDesign.isOn ? RefinedTokens.gutter : 12)
                    // Above the tab bar while it shows, at the edge while the bars are hidden.
                    .padding(.bottom, wide || BottomNav.fitsButtonsBeside(proxy.size) ? navBottom + (RefinedDesign.isOn ? 4 : -4) : max(0, chrome.floatingBottom - proxy.safeAreaInsets.bottom))
                    .animation(reduced ? nil : Motion.chrome, value: chrome.hidden)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .ignoresSafeArea(.keyboard, edges: .bottom)
                    .zIndex(3)
                }
                if hidden, let route = model.topRoute, !route.hasProfileControls {
                    ShowControlsButton(action: revealControls)
                        .padding(.leading, 10)
                        .padding(.bottom, max(0, ScrollChrome.edgeBottom - proxy.safeAreaInsets.bottom))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .transition(.opacity)
                        .zIndex(3)
                }

                ShellLinkLayers(wide: wide, activeSearch: activeSearch, closeSearch: closeSearch,
                                closeMenu: { toggle(.none) })
                ShellProfileLayers()
                ShellDialogLayers(keyboardTop: keyboardTop)
            })
            .onPreferenceChange(PostsComposerExpanded.self) { postsComposerExpanded = $0 }
            .environment(\.postViewportHeight, proxy.size.height)
            .environment(\.screenLayout, screen)
            .environment(\.scrollChrome, chrome)
            .environment(\.scrollReachedTop, { if !wide { revealControls() } })
            // The open post menu sits over everything under its card's options button.
            .blur(radius: model.postMenu != nil || model.commentMenu != nil || model.peopleSetupField != nil ? 7 : 0)
            .animation(Motion.small(reduced: reduced), value: model.postMenu != nil || model.commentMenu != nil)
            .allowsHitTesting(!addContactOpen && model.communitySheet == nil)
            .accessibilityHidden(addContactOpen || model.peopleSetupField != nil || model.peopleWhereOpen || model.communitySheet != nil)
            .overlay {
                if addContactOpen {
                    AddContactScreen(inSheet: true)
                        .environment(\.screenLayout, screen)
                        .transition(.identity)
                }
            }
            .overlay {
                if let field = model.peopleSetupField {
                    PeopleFilterSetupSheet(field: field)
                        .id(field)
                        .transition(.opacity)
                }
            }
            .overlay {
                if model.peopleWhereOpen { PeopleWhereView() }
            }
            .overlay {
                switch model.communitySheet {
                case .create(let space):
                    CommunityCreateView(initialSpace: space, close: { model.communitySheet = nil }, created: { id in
                        model.communityRevision += 1
                        model.communitySheet = .detail(id)
                    })
                case .detail(let id):
                    CommunityDetailView(id: id, close: { model.communitySheet = nil }, joined: { model.communityRevision += 1 })
                        .id(id)
                case nil:
                    EmptyView()
                }
            }
            .animation(Motion.small(reduced: reduced), value: model.peopleSetupField != nil)
            .overlay {
                if let id = model.groupInviteSheet, let chat = model.conversation(id) {
                    GroupInviteSheet(conversationId: id, groupName: chat.title, members: chat.personIds.count + 1,
                                     close: { model.groupInviteSheet = nil })
                }
            }
            .overlayPreferenceValue(PostMenuAnchorKey.self) { anchor in PostMenuLayer(anchor: anchor) }
            .background(alignment: .topLeading) {
                if let scope = model.searchScope, model.overlay == .none, !model.sectionModalOpen, model.chromeHolds.isEmpty {
                    Button(L10n.Common.search) {
                        revealControls()
                        activeSearch = scope
                    }
                    .keyboardShortcut("f", modifiers: .command)
                    .frame(width: 1, height: 1)
                    .opacity(0.001)
                    .accessibilityHidden(true)
                }
            }
            .onChange(of: model.searchScope) { _, _ in
                // The details reached from a result still need the query for highlighting.
                switch model.topRoute {
                case .event?, .space?, .post?: activeSearch = nil
                default: closeSearch()
                }
            }
            #if os(macOS)
            .background {
                ShellPointerEvents(
                        edgeChanged: { atEdge in
                            pointerAtEdge = atEdge
                        },
                        tabPressed: {
                            if !keepControlsVisible { revealControls() }
                        }
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onChange(of: focusedControl) { _, control in
                if control != nil && !keepControlsVisible { revealControls() }
            }
            #else
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    pointerAtEdge = point.y < 90 || point.y > proxy.size.height - 90
                case .ended:
                    pointerAtEdge = false
                }
            }
            #endif
            .animation(Motion.page(reduced: reduced), value: model.topRoute)
            .animation(Motion.small(reduced: reduced), value: model.overlay)
            .animation(Motion.fade, value: model.toast)
            .animation(Motion.fade, value: model.guest.prompt)
            .animation(Motion.fade, value: model.guest.legalDoc)
            .animation(Motion.fade, value: model.inviteLink)
            .animation(Motion.page(reduced: reduced), value: model.profileLinkSheet)
            .animation(Motion.fade, value: model.groupInvite)
            .animation(Motion.fade, value: model.postDialog)
            .animation(Motion.fade, value: model.itemSheet)
            .holdsShellControls(when: model.guest.prompt != nil || model.inviteLink != nil || model.contactInvitePreview != nil || model.profileLinkSheet != nil || model.groupInvite != nil
                                || model.guest.live?.signupPhotoStep != nil
                                || model.contactMedia != nil || model.visibleProfileMedia != nil || model.connectionScan != nil || model.guest.profileMediaSheet != nil || model.guest.live?.signupBackgroundStep == true
                                || model.guest.live?.signupInterestsStep == true || model.signupInterestsOpen
                                || model.signupImportOpen || model.guest.live?.signupPeopleStep == true
                                || model.guest.legalDoc != nil || model.postDialog != nil || model.postMenu != nil
                                || model.commentMenu != nil || model.itemSheet != nil)
            .onChange(of: model.topRoute) { _, _ in model.postMenu = nil; model.commentMenu = nil }
            .onChange(of: model.section) { _, _ in model.postMenu = nil; model.commentMenu = nil }
            .onChange(of: model.guest.signupOpen) { _, open in
                if !open { model.guest.signupTab = "Sign up" } // i18n-ignore: tab id
            }
            // Private settings synced from the account's other devices (hide posts with AI media).
            .task(id: model.guest.live?.isSignedIn) { await model.syncAiFilter() }
            // The Buffer connection for cross-posting, and sending what waited (web syncBuffer).
            .task(id: model.guest.live?.isSignedIn) {
                await model.syncBuffer()
                await model.syncConnectCard()
            }
            // Blocked people from the account's other devices join this device's list (web syncBlocks).
            .task(id: model.guest.live?.isSignedIn) { await model.syncBlocks() }
            // The public events are often here before a guest's session is back; they carry no answers.
            .task(id: model.guest.live?.status?.guestOnline) { await model.showGuestJoins() }
            .task {
                if let seed = model.guest.pendingBannerSeed {
                    model.guest.pendingBannerSeed = nil
                    try? await Task.sleep(for: .milliseconds(400))
                    model.guest.seedBanners(seed)
                }
            }
            .animation(Motion.chrome(reduced: reduced), value: hidden)
            .onChange(of: model.section) { _, _ in revealControls() }
            .onChange(of: model.topRoute) { _, _ in revealControls() }
            .onChange(of: paneOpen) { _, _ in revealControls() }
            .onChange(of: keepControlsVisible) { _, locked in
                if locked { revealControls() }
            }
            .onChange(of: wide, initial: true) { _, isWide in shellWide = isWide }
            // Observe only (Marco saw the tab bar missing in a chat once, not reproducible): say
            // which flag hid it.
            .onChange(of: !wide && chatOwnsTop && (model.sectionModalOpen || hideNavForKeyboard)) { _, gone in
                if gone {
                    tabBarLog.notice("tab bar hidden in chat: dialog=\(model.sectionModalOpen) keyboard=\(keyboardOpen)") // i18n-ignore: diagnostics log
                }
            }
        }
        // Phones: the recording pill sits above the screen, which moves down to make room
        // (docs/specs/chat-files.md "Recording while you move around"; web body padding).
        .safeAreaInset(edge: .top, spacing: 0) {
            if !shellWide { VoiceRecordingPill() }
        }
        .modifier(VoiceBlockAlert())
        .animation(Motion.small(reduced: reduced), value: model.voice.pillVisible)
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            keyboardOpen = true
            updateKeyboardDock(note)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification), perform: updateKeyboardDock)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardOpen = false
            dockedKeyboardTop = nil
        }
        #endif
    }

    #if os(iOS)
    private var keyboardWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }

    private func updateKeyboardDock(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let window = keyboardWindow else { return }
        let source = (note.object as? UIScreen) ?? window.screen
        guard source === window.screen else { return }
        let keyboard = window.convert(frame, from: source.coordinateSpace)
        // Floating keyboards leave the window's bottom safe area available.
        let overlap = window.bounds.intersection(keyboard)
        let coversBottom = UIDevice.current.userInterfaceIdiom == .phone || overlap.maxY >= window.bounds.maxY - 1
        let docked = !overlap.isNull && overlap.height > 0 && coversBottom
            && overlap.width >= window.bounds.width - 1
        dockedKeyboardTop = docked ? overlap.minY : nil
    }
    #endif

    // MARK: Pieces

    private func sectionHost(width: CGFloat, wide: Bool, paneOpen: Bool, showing: AppSection? = nil) -> some View {
        let section = showing ?? model.section
        let controls: CGFloat = RefinedDesign.isOn && !paneOpen ? RefinedTokens.addButton
            : [.posts, .people].contains(section) ? SectionViewButtons.threeButtons
            : [.events, .spaces].contains(section) ? SectionViewButtons.twoButtons : 67
        let bottomInset = wide && !paneOpen ? BottomNav.height + 30
            : BottomNav.height + 10 + 12 + controls + 12
        let metrics = ShellMetrics(wide: wide && !paneOpen, split: paneOpen, contentWidth: width,
                                   topInset: section == .profile ? 0 : TopBar.height,
                                   bottomInset: bottomInset)
        let canCollapse = (paneOpen || model.topRoute == nil) && collapsedControls != section
            && !keepControlsVisible && !model.mapMode.contains(section)
            && (paneOpen || !chromeHidden) && section.isOverview
        return SectionHost(section: section, direction: model.sectionDirection)
            .environment(\.shellMetrics, metrics)
            .environment(\.searchHighlight, model.searches[section] ?? "")
            .environment(\.scrollReachedTop, {
                if model.section == section && (paneOpen || model.topRoute == nil) { revealControls() }
            })
            .environment(\.sectionViewOptionsScroll, canCollapse ? {
                guard model.section == section, !desktopInteracting else { return }
                if paneOpen { collapsedControls = section }
                else { chromeHidden = true }
            } : nil)
            .zIndex(model.sectionModalOpen ? 4 : 0)
    }

    private func bottomChrome(paneOpen: Bool, wide: Bool, besideNav: Bool, navBottom: CGFloat, safeBottom: CGFloat,
                              hidden: Bool) -> some View {
        let section = model.section == .addContact ? .people : model.section
        let phoneDetail = !wide && model.topRoute != nil
        let showFabs = !phoneDetail && model.section != .profile && !(section == .posts && postsComposerExpanded)
        let peopleProfileOpen = switch model.topRoute {
        case .person, .contact: section == .people
        default: false
        }
        let collapsed = hidden || collapsedControls == model.section
        // Voice messages and read-aloud playing outside their chat (Marco, 15 Dec 2026).
        let mini = VoiceMiniPlayer.visible()
        let slide = hidden && !reduced ? BottomNav.height + navBottom + safeBottom + 12
            + (mini ? VoiceMiniPlayer.height + VoiceMiniPlayer.gap : 0) : 0
        return ZStack(alignment: .bottom) {
            // A view of its own behind the bar, with the bar's size and place. As the bar's background
            // its height counted as part of the bar for accessibility, which then lay over a chat's
            // message field (Tier 1 runs 51814747566 and 51846880013).
            if !localizedChromeFade(wide: wide) {
                Color.clear
                    .frame(maxWidth: BottomNav.maxWidth)
                    .frame(height: BottomNav.height)
                    .padding(.horizontal, 8)
                    .background(alignment: .bottom) {
                        EdgeFade(edge: .bottom, height: RefinedDesign.isOn ? 176 : 136).ignoresSafeArea(edges: .bottom)
                            .offset(y: slide)
                            .opacity(hidden ? 0 : 1)
                    }
                    .padding(.bottom, besideNav ? 4 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            VStack(spacing: VoiceMiniPlayer.gap) {
                VoiceMiniPlayer(widthLimit: paneOpen ? BottomNav.splitWidth : BottomNav.maxWidth)
                BottomNav(active: section, widthLimit: paneOpen ? BottomNav.splitWidth : BottomNav.maxWidth, select: go)
            }
                .offset(x: paneOpen ? -7 : 0)
                .disabled(hidden)
                .padding(.horizontal, 8)
                .offset(y: slide)
                .opacity(hidden ? 0 : 1)
                .allowsHitTesting(!hidden)
                .accessibilityHidden(hidden)
                .padding(.bottom, besideNav ? 4 : 0)
            if showFabs {
                FloatingButtons(section: section, visible: true, collapsed: collapsed,
                                wide: wide, besideNav: besideNav, split: paneOpen,
                                expand: revealControls, addVisible: model.section != .posts || model.topRoute?.hasProfileControls != true,
                                sectionControlsVisible: !peopleProfileOpen,
                                onAdd: add)
                    .accessibilityHidden(model.sectionModalOpen || model.section == .addContact || model.communitySheet != nil)
                    .padding(.bottom, besideNav || hidden ? 0 : BottomNav.height + 12
                             + (mini ? VoiceMiniPlayer.height + VoiceMiniPlayer.gap : 0))
                    .animation(reduced ? nil : Motion.chrome(reduced: false), value: hidden)
            }
        }
        .environment(\.shellControlInteraction, controlInteraction)
        .padding(.bottom, navBottom - (besideNav ? 4 : 0))
        .background(alignment: .bottom) {
            if localizedChromeFade(wide: wide) {
                ShellEdgeFade(edge: .bottom, split: paneOpen)
                    .opacity(hidden ? 0 : 1)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    private func localizedChromeFade(wide: Bool) -> Bool {
        #if os(macOS)
        return true
        #else
        return wide
        #endif
    }

    private var controlInteraction: ShellControlInteraction? {
        return ShellControlInteraction(focus: $focusedControl, hover: { control, inside in
            if inside {
                hoveredControls.insert(control)
            } else {
                hoveredControls.remove(control)
            }
        })
    }

    private func closeSearch() {
        if let scope = activeSearch { model.searchBinding(scope).wrappedValue = "" }
        activeSearch = nil
    }

    private func revealControls() {
        chromeHidden = false
        collapsedControls = nil
    }

    /// Released: back with the page sliding the rest of the way out, or snapped back in place.
    private func finishPop(translation: CGFloat, velocity: CGFloat, width: CGFloat) {
        guard InteractivePop.commits(translation: translation, velocity: velocity, width: width) else {
            withAnimation(reduced ? Motion.fade : .interactiveSpring(response: 0.3, dampingFraction: 0.9)) { popDrag = 0 }
            return
        }
        withAnimation(reduced ? Motion.fade : .easeOut(duration: 0.22)) {
            popDrag = width
        } completion: {
            // Already off screen: no second slide-out.
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                model.pop()
                popDrag = 0
            }
        }
    }

    // MARK: Actions

    /// Switch section: set the slide direction first, then animate the change.
    private func go(_ next: AppSection) {
        Haptics.tap()
        let retainPane = shellWide && model.section.isOverview && next.isOverview
        model.prepareSwitch(to: next)
        DispatchQueue.main.async {
            if next == model.section {
                revealControls()
                animate(reduced, Motion.page(reduced:)) { model.reselectTab() }
            } else {
                animate(reduced, Motion.section(reduced:)) { model.select(next, retainPane: retainPane) }
            }
        }
    }

    private func chatInsertion(_ transition: AnyTransition, route: Route?) -> AnyTransition {
        guard case .chat? = route, !reduced else { return transition }
        return .asymmetric(insertion: transition.animation(Motion.chatOpening), removal: transition)
    }

    private func back() {
        animate(reduced, Motion.page(reduced:)) { model.pop() }
    }

    private func toggle(_ overlay: ShellOverlay) {
        animate(reduced, Motion.small(reduced:)) { model.overlay = model.overlay == overlay ? .none : overlay }
    }

    private func add() {
        switch model.section {
        case .people, .home: go(.addContact)
        default: model.requestAdd(in: model.section)
        }
    }
}

/// Switches section roots with the web's slide: 28pt towards the travel direction plus fade
/// (300 ms ease-in-out); a crossfade with Reduce Motion.
struct SectionHost: View {
    @Environment(\.reducedMotion) private var reduced
    @Environment(AppModel.self) private var model
    let section: AppSection
    let direction: Int
    /// Full-screen maps run edge to edge, under the status bar and home indicator.
    private var mapMode: Bool { model.mapMode.contains(section) }
    /// Maps and the add-contact camera curve may draw beyond the safe area (no clip); the
    /// add-contact content itself stays inside it and moves above the keyboard.
    private var unclipped: Bool { mapMode || section == .addContact }

    var body: some View {
        ZStack {
            SectionRoot(section: section)
                .environment(\.sectionTopRequest, model.sectionTopRequests[section, default: 0])
                .id(section)
                .transition(transition)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Maps run edge to edge (under the status bar and home indicator) like the web.
        .clipShape(Rectangle().inset(by: unclipped ? -400 : 0))
        .ignoresSafeArea(.container, edges: mapMode ? .all : [])
    }

    private var transition: AnyTransition {
        if reduced { return .opacity }
        if section == .addContact { return .move(edge: .trailing) }
        let shift = Motion.sectionShift * CGFloat(direction)
        return .asymmetric(insertion: .offset(x: shift).combined(with: .opacity),
                           removal: .offset(x: -shift).combined(with: .opacity))
    }
}

/// Wide layouts: the detail page in a rounded pane beside the list.
private extension Route {
    var supportsPinchClose: Bool {
        switch self {
        case .person, .contact: true
        default: false
        }
    }
}

struct ContextPane: View {
    @Environment(\.reducedMotion) private var reduced
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    /// Refined design: a person's page stands out by its own colour.
    private var borderless: Bool {
        guard RefinedDesign.isOn else { return false }
        switch model.topRoute {
        case .person, .contact: return true
        default: return false
        }
    }

    var body: some View {
        ZStack {
            if let route = model.topRoute {
                RouteView(route: route).id(route)
                    .environment(\.inContextPane, true)
                    .onPinchClose(enabled: route.supportsPinchClose) {
                        animate(reduced, Motion.page(reduced:)) { model.pop() }
                    }
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.page)
        .clipShape(RoundedRectangle(cornerRadius: 35, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 35, style: .continuous).strokeBorder(theme.line, lineWidth: borderless ? 0 : 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        // Its own element, so the open screen inside keeps its identifier (chat-screen).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("context-pane")
    }
}

struct ToastView: View {
    @Environment(\.theme) private var theme
    let text: String
    /// Optional action button ("Undo", "Open"), web `.toast-action`.
    var actionTitle: String? = nil
    var runAction: @MainActor () -> Void = {}
    var body: some View {
        if let actionTitle {
            HStack(spacing: 10) {
                Text(text)
                    .font(.lexend(14, .semibold))
                    .accessibilityIdentifier("toast")
                Button(action: runAction) {
                    Text(actionTitle)
                        .font(.lexend(12.8, .bold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(theme.inverse.opacity(0.18)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(actionTitle)
                .accessibilityIdentifier("toast-action")
            }
            .foregroundStyle(theme.inverse)
            .padding(.leading, 20).padding(.trailing, 20).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.ink))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            .accessibilityElement(children: .contain)
        } else {
            Text(text)
                .font(.lexend(14, .semibold))
                .foregroundStyle(theme.inverse)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(Capsule().fill(theme.ink))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier("toast")
        }
    }
}

/// A page in the shell's history: its place and route (the same route can be open twice).
private struct RouteKey: Hashable {
    let index: Int
    let route: Route
}

// Independent view bodies keep the GeometryReader's Release stack frame small. Groups
// keep each layer in the enclosing ZStack so its existing stacking order still applies.
private struct ShellLinkLayers: View {
    @Environment(AppModel.self) private var model
    var wide: Bool
    var activeSearch: AppModel.SearchScope?
    var closeSearch: () -> Void
    var closeMenu: () -> Void

    var body: some View {
        Group {
            if let scope = activeSearch {
                SectionSearch(scope: scope, query: model.searchBinding(scope), close: closeSearch)
                    .id(scope)
                    .zIndex(9)
            }

            if model.overlay == .menu {
                if RefinedDesign.isOn {
                    RefinedSettingsScreen(close: closeMenu)
                        .zIndex(10)
                        .transition(.opacity)
                } else {
                    DemoMenu(close: closeMenu)
                        .zIndex(10)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
                }
            }
            if model.section == .home && model.overlay == .filter {
                HomeFilterSheet()
                    .zIndex(11)
            }
            if model.section == .people && model.overlay == .filter {
                if RefinedDesign.isOn {
                    RefinedPeopleFilterSheet()
                        .zIndex(11)
                } else {
                    PeopleFilterPanel()
                        .zIndex(11)
                }
            }
            InAppBannerStack()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .zIndex(25)
            // Wide screens: the recording pill floats in the free middle of the top edge.
            if wide {
                VoiceRecordingPill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .zIndex(26)
            }
            // The current call: full screen, the incoming sheet or the floating tile (Features/Calls).
            CallLayer()
                .onChange(of: model.calls?.current?.phase, initial: true) { _, phase in
                    ReadAloudPlayer.shared.setCallActive(phase != nil && phase != .ended)
                }
                .zIndex(model.calls?.current != nil && model.calls?.minimized == false ? 40 : 24)
            // Message on a profile opened through its link, without an identity on this device:
            // the name sheet slides up over the blurred profile (docs/specs/profile-links.md).
            if let personId = model.profileLinkSheet {
                ProfileLinkSheet(personId: personId, close: { withAnimation(Motion.fade) { model.profileLinkSheet = nil } })
                    .zIndex(28)
            }
            if let variant = model.contactInvitePreview {
                InvitePromptPreviewState(variant: variant).zIndex(28)
            }
            // A contact invite opened in the app (docs/specs/invite-links.md).
            if let link = model.inviteLink {
                InviteSheet(link: link, close: { withAnimation(Motion.fade) { model.inviteLink = nil } })
                    .id(link).zIndex(28)
            }
            // A group invite link opened in the app (docs/specs/group-invite-links.md).
            if let variant = model.groupJoinPreview {
                GroupJoinPreviewState(variant: variant).zIndex(28)
            }
            if let invite = model.groupInvite {
                GroupJoinSheet(invite: invite, close: { withAnimation(Motion.fade) { model.groupInvite = nil } })
                    .id(invite)
                    .zIndex(28)
            }
        }
    }
}

private struct ShellProfileLayers: View {
    @Environment(AppModel.self) private var model
    /// The photo steps wait until the sign-up for Plus is through.
    private var signingUpForPlus: Bool { PlanStore.shared.signup != nil }

    var body: some View {
        Group {
            if let media = model.contactMedia {
                ContactMediaViewer(selection: media, close: { model.contactMedia = nil })
                    .id(media.contactId + media.kind.rawValue)
                    .zIndex(29)
            }
            if let media = model.visibleProfileMedia {
                ReadOnlyProfileMediaViewer(selection: media) { model.visibleProfileMedia = nil }
                    .id(media.path).zIndex(29)
            }
            if let kind = model.guest.profileMediaSheet, let live = model.guest.live, live.isSignedIn {
                ProfileMediaSheet(kind: kind, live: live, origin: model.profilePictureOrigin,
                                  close: {
                                      model.guest.profileMediaSheet = nil
                                      model.profilePictureOrigin = nil
                                  })
                    .id(kind)
                    .zIndex(29)
            }
            if let live = model.guest.live, let step = live.signupPhotoStep, !model.guest.signupOpen, !signingUpForPlus {
                SignupPhotosSheet(live: live, step: step)
                    .zIndex(31)
            }
            // After the photo steps: the optional backgrounds.
            if let live = model.guest.live, live.signupBackgroundStep, live.signupPhotoStep == nil, !model.guest.signupOpen, !signingUpForPlus {
                SignupBackgroundSheet(live: live)
                    .zIndex(31)
            }
            // After the backgrounds: optional interests and local contacts.
            if let live = model.guest.live, live.signupInterestsStep, live.signupPhotoStep == nil, !live.signupBackgroundStep, !model.guest.signupOpen, !signingUpForPlus {
                SignupInterestsSheet(step: SignupSteps.progress(.interests), close: { withAnimation(Motion.fade) { live.signupInterestsStep = false; live.signupPeopleStep = true } })
                    .zIndex(31)
            }
            if model.signupInterestsOpen {
                SignupInterestsSheet(close: { withAnimation(Motion.fade) { model.signupInterestsOpen = false; model.signupImportOpen = true } })
                    .zIndex(31)
            }
            if model.signupImportOpen || model.guest.live?.signupPeopleStep == true {
                SignalImportView(onboarding: true) {
                    model.signupImportOpen = false
                    model.guest.live?.signupPeopleStep = false
                }
                .zIndex(32)
            }
            if let variant = ProfileMediaSheetPreview.launch {
                ProfileMediaSheetPreviewLayer(variant: variant)
                    .zIndex(35)
            }
            if let preview = ProfileBackgroundPreviews.launch {
                ProfileBackgroundPreviewLayer(component: preview.component, variant: preview.variant)
                    .zIndex(35)
            }
            if let preview = ProfileImagePreviews.launch {
                ProfileImagePreviewLayer(component: preview.component, variant: preview.variant)
                    .zIndex(35)
            }
            if let variant = PhotoConfirmationPreview.launch {
                PhotoConfirmationPreview.view(variant).zIndex(35)
            }
            if let preview = LockdownPreviews.launch {
                LockdownPreviewLayer(component: preview.component, variant: preview.variant)
                    .zIndex(35)
            }
            if let variant = ProfileNamesPreviews.launch {
                ProfileNamesPreviewLayer(variant: variant)
                    .zIndex(35)
            }
        }
    }
}

private struct ShellDialogLayers: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    var keyboardTop: CGFloat?

    /// The forms presented over the window; the report dialog stays a layer (its legal texts lie above it).
    private var itemForm: Binding<ItemSheet?> {
        Binding(get: {
            guard RefinedMapPage.presentsSheets, let sheet = model.itemSheet else { return nil }
            if case .report = sheet { return nil }
            return sheet
        }, set: { if $0 == nil { model.itemSheet = nil } })
    }

    /// "Introduce yourself", before the first message or call to someone just scanned.
    private var introduction: Binding<ProfileAction?> {
        Binding(get: { model.guest.prompt?.to }, set: { if $0 == nil, model.guest.prompt?.to != nil { model.guest.dismissPrompt() } })
    }

    var body: some View {
        Group {
            if let scan = model.connectionScan {
                ConnectionScanSheet(code: scan)
                    .id(scan.token)
                    .zIndex(29)
            }
            // The check-in sheet from the People banner or a notification (Features/Checkins).
            if let target = model.checkins.sheet {
                CheckinSheetView(target: target)
                    .id(target.id)
                    .transition(.opacity)
                    .zIndex(19)
            }
            Color.clear.frame(width: 0, height: 0)
                .refinedSheet(item: introduction) { IntroduceYourselfSheet(action: $0) }
            if let prompt = model.guest.prompt, prompt.to == nil {
                LocalProfileSheet(prompt: prompt, keyboardTop: keyboardTop)
                    .id(prompt)
                    .zIndex(33)
            }
            if let dialog = model.postDialog, model.postActionCovers == 0 {
                PostDialogLayer(dialog: dialog)
                    .id(dialog.id)
                    .transition(.opacity)
                    .zIndex(19)
            }
            // Event and project composers and their report dialog (Features/Events).
            if RefinedMapPage.presentsSheets {
                Color.clear.frame(width: 0, height: 0)
                    .refinedSheet(item: itemForm) { ItemSheetLayer(sheet: $0) }
            }
            if let sheet = model.itemSheet, itemForm.wrappedValue == nil {
                ItemSheetLayer(sheet: sheet)
                    .id(sheet.id)
                    .transition(.opacity)
                    .zIndex(19)
            }
            if let sheet = model.guest.privacySheet {
                Group {
                    switch sheet {
                    case .export(let auto):
                        ExportSheet(auto: auto, close: { withAnimation(Motion.fade) { model.guest.privacySheet = nil } })
                    case .delete(let confirmed):
                        DeleteAccountSheet(confirmed: confirmed, close: { withAnimation(Motion.fade) { model.guest.privacySheet = nil } },
                                           exportFirst: { model.guest.privacySheet = .export(auto: true) })
                    }
                }
                .zIndex(35)
            }
            // Settings → Security dialogs, over the open settings menu (Features/Security).
            if let sheet = model.securitySheet {
                SecuritySheetLayer(sheet: sheet)
                    .id(sheet.id)
                    .zIndex(35)
            }
            // A routine photo question opened from its notification (PhotoQuestionView.swift).
            if let question = PhotoQuestionScheduler.shared.presented {
                PhotoQuestionSheet(question: question, close: {
                    animate(reduced, Motion.small(reduced:)) { PhotoQuestionScheduler.shared.presented = nil }
                })
                .id(question.id)
                .zIndex(36)
            }
            if let doc = model.guest.legalDoc, model.postActionCovers == 0 {
                LegalDocumentView(doc: doc, section: model.guest.legalSection, open: { model.guest.openLegal($0) }, close: {
                    animate(reduced, Motion.small(reduced:)) { model.guest.closeLegal() }
                })
                .id(doc)
                .zIndex(40)
            }
            if CalendarSync.shared.choosing {
                CalendarChoiceSheet { CalendarSync.shared.answer($0) }.zIndex(45)
            }
            if let toast = model.toast {
                ToastView(text: toast, actionTitle: model.toastAction?.title, runAction: model.runToastAction)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 105)
                    .zIndex(20)
                    .transition(.opacity)
            }
            // Asking for notification permission in context (NotificationAskCard.swift): at
            // the top like the web's card, clear of toasts at the bottom.
            NotificationAskLayer()
                .padding(.top, 8)
                .zIndex(21)

        }
    }
}
