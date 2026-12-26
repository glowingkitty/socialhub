// Web counterparts: frontend/src/lib/components/ProfileSections.{tsx,css}.
import SwiftUI
import SocialHubKit
#if os(iOS)
import OSLog
import UIKit
#endif

struct ProfileSections<Tab: Hashable, Content: View>: View {
    private enum Surface { case bar, content }

    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let tabs: [Tab]
    let selected: Tab
    let barWidth: CGFloat
    let width: CGFloat
    var fitTabs = false
    /// The refined design's icon above each title.
    var icon: ((Tab) -> LucideIcon)? = nil
    let title: (Tab) -> String
    let identifier: (Tab) -> String
    let select: (Tab) -> Void
    @ViewBuilder let content: (Tab, Bool) -> Content

    @State private var labelWidths: [Tab: CGFloat] = [:]
    @State private var position: CGFloat?
    @State private var start: Int?
    @State private var settlingFrom: CGFloat?
    @State private var contentHeight: CGFloat = 0
    @State private var heldHeight: CGFloat?
    @State private var snapID = UUID()

    /// Refined titles bring their own space with them, and the open one always stands in the middle.
    private var gap: CGFloat { RefinedDesign.isOn ? 0 : 32 }
    private var fits: Bool { fitTabs && !RefinedDesign.isOn }
    private var active: Int { tabs.firstIndex(of: selected) ?? 0 }
    private var page: CGFloat { position ?? CGFloat(active) }
    private var snap: Animation? { reduced ? nil : .timingCurve(1.0 / 3, 0, 2.0 / 3, 1, duration: 0.3) }
    private var centres: [CGFloat] {
        var offset: CGFloat = 0
        return tabs.map { tab in
            let labelWidth = labelWidths[tab] ?? 1
            let centre = offset + labelWidth / 2
            offset += labelWidth + gap
            return centre
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
                .padding(.bottom, RefinedDesign.isOn ? 12 : 9)
            ProfilePageLayout(page: reduced ? CGFloat(active) : page, active: active) {
                ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                    if isRendered(index) {
                        content(tab, index == active)
                            .frame(width: width)
                            .accessibilityHidden(index != active)
                            .allowsHitTesting(index == active)
                            .opacity(reduced && index != active ? 0 : 1)
                            .layoutValue(key: ProfilePageIndex.self, value: index)
                    }
                }
            }
            .frame(width: width)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .frame(minHeight: heldHeight, alignment: .top)
            .clipped()
            .contentShape(Rectangle())
            // A container: without it the name replaced those of the buttons inside.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile-section-content")
#if os(iOS)
            .gesture(pan(.content))
#endif
        }
        .onChange(of: tabs) { _, _ in
            start = nil
            position = nil
            settlingFrom = nil
            heldHeight = nil
        }
    }

    private var totalLabelWidth: CGFloat {
        tabs.reduce(0) { $0 + (labelWidths[$1] ?? 0) } + gap * CGFloat(max(0, tabs.count - 1))
    }
    private var barFits: Bool { fits && labelWidths.count == tabs.count && totalLabelWidth <= barWidth }

    private let tabEdgeInset: CGFloat = 16
    private var trailingOffset: CGFloat { min(tabEdgeInset, barWidth - totalLabelWidth - tabEdgeInset) }

    private var barOffset: CGFloat {
        if barFits { return (barWidth - totalLabelWidth) / 2 }
        let centered = barWidth / 2 - ProfilePaging.centre(at: page, centres: centres)
        return fits ? max(trailingOffset, min(tabEdgeInset, centered)) : centered
    }

    private var bar: some View {
        HStack(spacing: gap) {
            ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                let emphasis = max(0, 1 - abs(CGFloat(index) - page))
                Button {
                    if index != active {
                        withAnimation(snap) { select(tab) }
                    }
                } label: {
                    if RefinedDesign.isOn {
                        RefinedTabLabel(title: title(tab), icon: icon?(tab), distance: page - CGFloat(index))
                    } else {
                        Text(title(tab))
                            .foregroundStyle(theme.ink)
                            .overlay {
                                Text(title(tab)).foregroundStyle(theme.accent)
                                    .opacity(Double(emphasis))
                                    .accessibilityHidden(true)
                            }
                            .font(.lexend(16, .bold))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.vertical, 4)
                            .frame(minHeight: 28)
                    }
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(index == active ? .isSelected : [])
                .accessibilityIdentifier(identifier(tab))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidths[tab] = $0 }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.bottom, RefinedDesign.isOn ? 4 : 0)
        .overlay(alignment: .bottomLeading) {
            if RefinedDesign.isOn {
                RefinedTabLine(page: page, widths: tabs.map { labelWidths[$0] ?? 0 }, centre: ProfilePaging.centre(at: page, centres: centres))
            }
        }
        .offset(x: barOffset)
        .frame(width: barWidth, alignment: .leading)
        .padding(.top, 6)
        .clipped()
        .mask {
            if barFits {
                Rectangle()
            } else {
                let edge = min(0.5, (RefinedDesign.isOn ? 32 : 20) / max(1, barWidth))
                let atStart = fits && barOffset >= tabEdgeInset - 1
                let atEnd = fits && barOffset <= trailingOffset + 1
                LinearGradient(stops: [.init(color: atStart ? .black : .clear, location: 0), .init(color: .black, location: edge),
                                       .init(color: .black, location: 1 - edge), .init(color: atEnd ? .black : .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Profile.a11yTabs)
        .accessibilityIdentifier("profile-tabs")
#if os(iOS)
        .gesture(pan(.bar))
#else
        .gesture(DragGesture(minimumDistance: 10)
            .onChanged { value in
                if start != nil || abs(value.translation.width) > abs(value.translation.height) * 1.35 {
                    move(.bar, travel: value.translation.width)
                }
            }
            .onEnded { _ in finish(.bar, travel: 0, velocity: 0, cancelled: false) })
#endif
    }

    private func isRendered(_ index: Int) -> Bool {
        if index == active { return true }
        return [position, settlingFrom].compactMap { $0 }.contains {
            index == Int($0.rounded(.down)) || index == Int($0.rounded(.up))
        }
    }

    private func move(_ surface: Surface, travel: CGFloat) {
        let origin = start ?? active
        if start == nil {
            start = origin
            snapID = UUID()
            settlingFrom = nil
            heldHeight = contentHeight
        }
        switch surface {
        case .bar:
            let originCentre = ProfilePaging.centre(at: CGFloat(origin), centres: centres)
            let next = ProfilePaging.page(at: originCentre - travel, centres: centres)
            position = next
            let index = Int(next.rounded())
            if index != active { select(tabs[index]) }
        case .content:
            position = ProfilePaging.page(start: origin, travel: travel, width: width, count: tabs.count)
        }
    }

    private func finish(_ surface: Surface, travel: CGFloat, velocity: CGFloat, cancelled: Bool) {
        guard let origin = start else {
#if os(iOS)
            ProfilePanTrace.record("\(surface) finished without a start") // i18n-ignore: debug trace
#endif
            return
        }
        start = nil
        let destination: Int
        switch surface {
        case .bar:
            destination = Int(page.rounded())
        case .content:
            destination = cancelled ? active
                : ProfilePaging.destination(start: origin, travel: travel, velocity: velocity, width: width, count: tabs.count)
        }
#if os(iOS)
        ProfilePanTrace.record("\(surface) finished: origin=\(origin) active=\(active) destination=\(destination) travel=\(travel) velocity=\(velocity) cancelled=\(cancelled)") // i18n-ignore: debug trace
#endif
        let token = UUID()
        snapID = token
        settlingFrom = position
        withAnimation(snap) {
            position = CGFloat(destination)
            if destination != active { select(tabs[destination]) }
        } completion: {
            guard snapID == token else { return }
            position = nil
            settlingFrom = nil
            heldHeight = nil
        }
    }

#if os(iOS)
    private func pan(_ surface: Surface) -> ProfilePan {
        ProfilePan(surface: String(describing: surface), changed: { move(surface, travel: $0) },
                   ended: { finish(surface, travel: $0, velocity: $1, cancelled: $2) })
    }
#endif
}

private struct ProfilePageIndex: LayoutValueKey {
    static let defaultValue = 0
}

private struct ProfilePageLayout: Layout {
    var page: CGFloat
    let active: Int

    var animatableData: CGFloat {
        get { page }
        set { page = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let activePage = subviews.first(where: { $0[ProfilePageIndex.self] == active })
        return activePage?.sizeThatFits(.init(width: proposal.width, height: nil)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let index = CGFloat(subview[ProfilePageIndex.self])
            subview.place(at: CGPoint(x: bounds.minX + (index - page) * bounds.width, y: bounds.minY),
                          anchor: .topLeading, proposal: .init(width: bounds.width, height: nil))
        }
    }
}

#if os(iOS)
enum ProfilePanTrace {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-SHProfilePanTrace")
    private static let logger = Logger(subsystem: "dev.socialhub.app", category: "profile-pan")

    static func record(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        let text = message()
        logger.notice("\(text, privacy: .public)")
    }
}

private struct ProfilePan: UIGestureRecognizerRepresentable {
    let surface: String
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.actions = self
        return pan
    }

    // The closures capture the selected section, so the recognizer must always call the latest ones.
    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.actions = self
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let actions = context.coordinator.actions ?? self
        let travel = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began:
            ProfilePanTrace.record("\(surface) began: travel=\(travel)") // i18n-ignore: debug trace
            actions.changed(travel)
        case .changed: actions.changed(travel)
        case .ended: actions.ended(travel, recognizer.velocity(in: recognizer.view).x, false)
        case .cancelled, .failed: actions.ended(travel, 0, true)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var actions: ProfilePan?

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if ProfilePanTrace.enabled {
                var ancestor = touch.view
                while let view = ancestor, !(view is UIScrollView) {
                    ancestor = view.superview
                }
                let scroll = ancestor as? UIScrollView
                let point = touch.location(in: touch.window)
                ProfilePanTrace.record("\(actions?.surface ?? "unknown") received touch: x=\(point.x) y=\(point.y) decelerating=\(scroll?.isDecelerating ?? false)")
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer, let window = pan.view?.window else { return false }
            let travel = pan.translation(in: window)
            let startX = pan.location(in: window).x - travel.x
            let direction = travel == .zero ? pan.velocity(in: window) : travel
            let accepted = ProfilePaging.acceptsPan(startX: startX, dx: direction.x, dy: direction.y)
            ProfilePanTrace.record("\(actions?.surface ?? "unknown") should begin: startX=\(startX) dx=\(direction.x) dy=\(direction.y) accepted=\(accepted)")
            return accepted
        }

        // Axis rejection lets the enclosing vertical scroll view take over immediately.
        // Nested pans (such as the map) keep their own gesture handling.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard other is UIPanGestureRecognizer, let scroll = other.view as? UIScrollView,
                  let view = recognizer.view else { return false }
            return view === scroll || view.isDescendant(of: scroll)
        }
    }
}
#endif
