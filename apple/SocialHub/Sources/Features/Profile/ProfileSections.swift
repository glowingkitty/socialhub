// Web counterparts: frontend/src/lib/components/ProfileSections.{tsx,css}.
import SwiftUI
import SocialHubKit
#if os(iOS)
import UIKit
#endif

struct ProfileSections<Content: View>: View {
    private enum Surface { case bar, content }

    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let tabs: [ProfileTab]
    let selected: ProfileTab
    let barWidth: CGFloat
    let width: CGFloat
    let select: (ProfileTab) -> Void
    @ViewBuilder let content: (ProfileTab, Bool) -> Content

    @State private var labelWidths: [ProfileTab: CGFloat] = [:]
    @State private var position: CGFloat?
    @State private var start: Int?
    @State private var settlingFrom: CGFloat?
    @State private var contentHeight: CGFloat = 0
    @State private var heldHeight: CGFloat?
    @State private var snapID = UUID()
    /// What the pan recognizers saw, readable by UI tests only.
    @State private var trace: [String] = []
    private static var traced: Bool { ProcessInfo.processInfo.arguments.contains("-SHUITest") }

    private let gap: CGFloat = 32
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
                .padding(.bottom, 9)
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
            .accessibilityIdentifier("profile-section-content")
#if os(iOS)
            .gesture(pan(.content))
#endif
        }
        .background(alignment: .topLeading) {
            if Self.traced {
                Color.clear.frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityIdentifier("profile-pan-trace")
                    .accessibilityValue(trace.suffix(8).joined(separator: " | "))
            }
        }
        .onChange(of: tabs) { _, _ in
            start = nil
            position = nil
            settlingFrom = nil
            heldHeight = nil
        }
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
                    Text(tab.label)
                        .foregroundStyle(theme.ink)
                        .overlay {
                            Text(tab.label).foregroundStyle(theme.accent)
                                .opacity(Double(emphasis))
                                .accessibilityHidden(true)
                        }
                        .font(.lexend(16, .bold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.vertical, 4)
                        .frame(minHeight: 28)
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(index == active ? .isSelected : [])
                .accessibilityIdentifier("profile-tab-\(tab.rawValue)")
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidths[tab] = $0 }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .offset(x: barWidth / 2 - ProfilePaging.centre(at: page, centres: centres))
        .frame(width: barWidth, alignment: .leading)
        .padding(.top, 6)
        .clipped()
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
        guard let origin = start else { return note("\(surface) end without start") }
        start = nil
        let destination: Int
        switch surface {
        case .bar:
            destination = Int(page.rounded())
        case .content:
            destination = cancelled ? active
                : ProfilePaging.destination(start: origin, travel: travel, velocity: velocity, width: width, count: tabs.count)
        }
        note("\(surface) end origin=\(origin) active=\(active) dx=\(Int(travel)) v=\(Int(velocity)) cancelled=\(cancelled) to=\(destination)")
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

    private func note(_ line: String) {
        if Self.traced { trace.append(line) }
    }

#if os(iOS)
    private func pan(_ surface: Surface) -> ProfilePan {
        ProfilePan(changed: { move(surface, travel: $0) },
                   ended: { finish(surface, travel: $0, velocity: $1, cancelled: $2) },
                   note: { note("\(surface) \($0)") })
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
private struct ProfilePan: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat, Bool) -> Void
    let note: (String) -> Void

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
        case .began, .changed: actions.changed(travel)
        case .ended: actions.ended(travel, recognizer.velocity(in: recognizer.view).x, false)
        case .cancelled, .failed: actions.ended(travel, 0, true)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var actions: ProfilePan?

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer, let window = pan.view?.window else { return false }
            let travel = pan.translation(in: window)
            let startX = pan.location(in: window).x - travel.x
            let direction = travel == .zero ? pan.velocity(in: window) : travel
            let accepted = ProfilePaging.acceptsPan(startX: startX, dx: direction.x, dy: direction.y)
            actions?.note("begin x=\(Int(startX)) dx=\(Int(direction.x)) dy=\(Int(direction.y)) accepted=\(accepted)")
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
