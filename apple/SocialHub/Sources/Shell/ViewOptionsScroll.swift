// Watches the scroll view that owns the floating controls, including deceleration.
// Web counterparts: frontend/src/lib/components/ViewControls.tsx, AppShell.tsx.
import SocialHubKit
import SwiftUI

struct ScrollChrome {
    var hidden = false
    var locked = false
    var collapse: (() -> Void)?
    var restore: () -> Void = {}
    /// Phones, a detail screen (not a chat or Share): the ••• menu gives way to the back button,
    /// which sits top left level with Share (web `phoneDetail`, `--crumb-top: 20px`).
    var backAtTop = false
    /// Phones, an open chat: no global top bar (•••, share, profile photo); the chat's own header
    /// sits at the top and stays there while scrolling (web `.chat-pane-open`).
    var chatOwnsTop = false
    /// Phones: the tab bar is on screen under this page (lists and every detail screen but Share
    /// and Edit profile).
    var navShown = false
    var keyboardOpen = false
    var keyboardTop: CGFloat?

    /// One shared offset for the floating buttons (owner request, 29 Nov 2026; web
    /// `--bars-drop`, components/bars-offset.css): above the tab bar while the bars show, at the
    /// bottom edge (10 pt inside the safe area, where the tab bar sits) while they are hidden.
    /// Animate with `Motion.chrome`.
    var floatingBottom: CGFloat {
        navShown && !hidden ? BottomNav.height + 22 : Self.edgeBottom
    }
    static let edgeBottom: CGFloat = 10

    func breadcrumbTop(_ regular: CGFloat) -> CGFloat {
        if hidden { return min(regular, 12) }
        return backAtTop ? min(regular, 20) : regular
    }
}

private struct ScrollChromeKey: EnvironmentKey {
    static let defaultValue = ScrollChrome()
}

private struct SectionViewOptionsScrollKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct ScrollReachedTopKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var scrollChrome: ScrollChrome {
        get { self[ScrollChromeKey.self] }
        set { self[ScrollChromeKey.self] = newValue }
    }

    var sectionViewOptionsScroll: (() -> Void)? {
        get { self[SectionViewOptionsScrollKey.self] }
        set { self[SectionViewOptionsScrollKey.self] = newValue }
    }

    var scrollReachedTop: (() -> Void)? {
        get { self[ScrollReachedTopKey.self] }
        set { self[ScrollReachedTopKey.self] = newValue }
    }
}

extension View {
    func collapsesViewOptions(onCollapse: (() -> Void)?, onTop: (() -> Void)? = nil) -> some View {
        modifier(ViewOptionsScroll(onCollapse: onCollapse, onTop: onTop))
    }


    func holdsShellControls(when active: Bool = true) -> some View {
        modifier(ShellControlsHold(active: active))
    }

    /// This dialog covers the top bar, tab bar and floating buttons while it is on screen.
    func holdsSectionModal() -> some View { modifier(SectionModalHold()) }
}

private struct SectionModalHold: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { model.sectionModals.insert(id) }
            .onDisappear { model.sectionModals.remove(id) }
    }
}

private struct ShellControlsHold: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var id = UUID()
    let active: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: active, initial: true) { _, hold in
                if hold { model.chromeHolds.insert(id) }
                else { model.chromeHolds.remove(id) }
            }
            .onDisappear { model.chromeHolds.remove(id) }
    }
}

private struct ViewOptionsScroll: ViewModifier {
    @Environment(\.scrollReachedTop) private var scrollReachedTop
    let onCollapse: (() -> Void)?
    let onTop: (() -> Void)?
    @State private var start: CGFloat?
    @State private var collapsed = false

    func body(content: Content) -> some View {
        content
            .onScrollPhaseChange { _, phase, context in
                switch phase {
                case .tracking, .interacting:
                    if onCollapse != nil, start == nil { start = offset(context.geometry) }
                case .decelerating:
                    break
                default:
                    start = nil
                    if collapsed {
                        collapsed = false
                        onTop?()
                        scrollReachedTop?()
                    }
                }
            }
            .onScrollGeometryChange(for: CGFloat.self, of: offset) { _, position in
                guard !collapsed, let start, abs(position - start) > 1, let onCollapse else { return }
                collapsed = true
                onCollapse()
            }
    }

    /// Bounce at the ends and content that fits on screen should not fold the controls.
    private func offset(_ geometry: ScrollGeometry) -> CGFloat {
        let insets = geometry.contentInsets
        let extent = max(0, geometry.contentSize.height + insets.top + insets.bottom - geometry.containerSize.height)
        return min(max(0, geometry.contentOffset.y + insets.top), extent)
    }
}
