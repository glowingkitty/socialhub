// Observes only the scroll view that owns a floating view-options stack.
// Web counterpart: frontend/src/lib/components/ViewControls.tsx.
import SwiftUI

struct ScrollChrome {
    var hidden = false
    var locked = false
    var collapse: (() -> Void)?
    var restore: () -> Void = {}

    func breadcrumbTop(_ regular: CGFloat) -> CGFloat {
        hidden ? min(regular, 12) : regular
    }
}

private struct ScrollChromeKey: EnvironmentKey {
    static let defaultValue = ScrollChrome()
}

private struct SectionViewOptionsScrollKey: EnvironmentKey {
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
}

extension View {
    func collapsesViewOptions(onCollapse: (() -> Void)?) -> some View {
        modifier(ViewOptionsScroll(onCollapse: onCollapse))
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
    let onCollapse: (() -> Void)?
    @State private var start: CGFloat?
    private static let distance: CGFloat = 16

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
                }
            }
            .onScrollGeometryChange(for: CGFloat.self, of: offset) { _, position in
                guard let start, abs(position - start) >= Self.distance else { return }
                self.start = nil
                onCollapse?()
            }
            .onChange(of: onCollapse != nil) { _, _ in start = nil }
    }

    /// Bounce at the ends and content that fits on screen should not fold the controls.
    private func offset(_ geometry: ScrollGeometry) -> CGFloat {
        let insets = geometry.contentInsets
        let extent = max(0, geometry.contentSize.height + insets.top + insets.bottom - geometry.containerSize.height)
        return min(max(0, geometry.contentOffset.y + insets.top), extent)
    }
}
