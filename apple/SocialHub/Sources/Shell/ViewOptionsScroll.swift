// Observes only the scroll view that owns a floating view-options stack, and reports every
// scroll movement (`scrollActivity`) so hidden bars and controls come back once it stops.
// Web counterparts: frontend/src/lib/components/ViewControls.tsx, frontend/src/lib/scroll-idle.ts.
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
    /// sits at the top and folds away with the tab bar while scrolling (web `.chat-pane-open`).
    var chatOwnsTop = false
    /// Phones: the tab bar is on screen under this page (lists and every detail screen but Share
    /// and Edit profile).
    var navShown = false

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

private struct ScrollActivityKey: EnvironmentKey {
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

    /// Called on every scroll movement of any scroller (restarts the bars' idle countdown;
    /// web scroll-idle.ts listens to every scroll on the document).
    var scrollActivity: (() -> Void)? {
        get { self[ScrollActivityKey.self] }
        set { self[ScrollActivityKey.self] = newValue }
    }
}

extension View {
    func collapsesViewOptions(onCollapse: (() -> Void)?) -> some View {
        modifier(ViewOptionsScroll(onCollapse: onCollapse))
    }

    /// A chat's history (web ChatsPage): scrolling back to older messages hides the bars, scrolling
    /// toward the newest brings them back (as does stopping, via the shell's idle timer).
    func collapsesChatChrome(onCollapse: (() -> Void)?, onRestore: (() -> Void)?) -> some View {
        modifier(ViewOptionsScroll(onCollapse: onCollapse, onRestore: onRestore, backHides: true))
    }

    func holdsShellControls(when active: Bool = true) -> some View {
        modifier(ShellControlsHold(active: active))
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
    @Environment(\.scrollActivity) private var scrollActivity
    let onCollapse: (() -> Void)?
    var onRestore: (() -> Void)? = nil
    /// Only scrolling back (up, to older content) hides; forward restores.
    var backHides = false
    @State private var start: CGFloat?
    private var tracks: Bool { onCollapse != nil || onRestore != nil }
    private static let distance: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .onScrollPhaseChange { _, phase, context in
                switch phase {
                case .tracking, .interacting:
                    if tracks, start == nil { start = offset(context.geometry) }
                case .decelerating:
                    break
                default:
                    start = nil
                }
            }
            .onScrollGeometryChange(for: CGFloat.self, of: offset) { old, position in
                if old != position { scrollActivity?() }
                guard let start, abs(position - start) >= Self.distance else { return }
                self.start = nil
                if !backHides { onCollapse?(); return }
                if position < start { onCollapse?() } else { onRestore?() }
            }
            .onChange(of: tracks) { _, _ in start = nil }
    }

    /// Bounce at the ends and content that fits on screen should not fold the controls.
    private func offset(_ geometry: ScrollGeometry) -> CGFloat {
        let insets = geometry.contentInsets
        let extent = max(0, geometry.contentSize.height + insets.top + insets.bottom - geometry.containerSize.height)
        return min(max(0, geometry.contentOffset.y + insets.top), extent)
    }
}
