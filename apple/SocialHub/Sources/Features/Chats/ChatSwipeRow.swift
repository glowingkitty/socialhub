// A chat row that follows the finger (Signal / Telegram / iOS Mail feel): swipe right
// reveals Unread → Pin → Remind, swipe left Archive → Delete → Mute. Everything is driven by
// the live drag offset: the row moves 1:1 (rubber band past 90% of the row), each button's
// icon scales and fades in as its slot is uncovered, and past the open width the buttons
// stretch to fill. Past the lock-in point the lead action (Unread / Archive) springs out to
// the full revealed width with a rigid haptic ("release to trigger"); dragging back collapses
// it with a soft one. Release uses the finger's velocity: a flick opens or closes, a row past
// the lock-in point runs the lead action, otherwise it springs open (selection haptic) with
// tappable buttons. A touch during that spring catches the row where it is (interruptible).
// Vertical drags stay with the list (axis lock); one row is open at a time
// (the screen owns `isOpen`). Pointer devices also get a hover "⋯" (iPad pointer, Mac).
// Reduce Motion: no springs or icon scaling; the row settles at once, haptics stay.
//
// Web counterparts: frontend/src/lib/components/ChatSwipeRow.tsx, ChatSwipeRow.css,
// frontend/src/lib/chat-actions.ts (thresholds, via SocialHubKit ChatSwipe)
import SwiftUI
import SocialHubKit
#if canImport(UIKit)
import UIKit
#endif

/// Colours and icons per action (web ChatSwipeRow.css / ChatActionsMenu.css), the same in
/// light and dark.
enum ChatActionStyle {
    static func color(_ action: ChatAction) -> Color {
        switch action {
        case .unread: .hex(0x2f6fd6)
        case .pin: .hex(0xe07b1a)
        case .remind: .hex(0x7a4fd1)
        case .archive: .hex(0x5b7890)
        case .delete: .hex(0xd23b3b)
        case .mute: .hex(0x6b6b6b)
        }
    }

    /// 24×24 SVG paths (stroked, 1.8 wide) from the web component.
    static func path(_ action: ChatAction) -> String {
        switch action {
        case .unread: "M4 6h16v12H4zM4 7l8 6 8-6"
        case .pin: pin
        case .remind: bell
        case .archive: archive
        case .delete: "M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6"
        case .mute: mute
        }
    }

    static let pin = "M14 3l7 7-3 1-4 4 1 5-2 1-4-5-5 5-1-1 5-5-5-4 1-2 5 1 4-4z"
    static let bell = "M12 21a2 2 0 0 0 2-2h-4a2 2 0 0 0 2 2zM18 16V11a6 6 0 0 0-12 0v5l-2 2h16z"
    static let archive = "M3 4h18v4H3zM5 8v12h14V8M10 12h4"
    static let mute = "M11 5 6 9H3v6h3l5 4zM16 9l6 6M22 9l-6 6"
    /// Waiting for your reply (web ChatListItem `.row-flag.waiting`, the Unanswered filter).
    static let reply = "M9 14 4 9l5-5M4 9h10.5a5.5 5.5 0 0 1 0 11H11"
}

/// A 24×24 web glyph, stroked like the web's `fill="none" stroke="currentColor"` icons.
struct StrokeGlyph: View {
    let path: String
    var size: CGFloat = 22
    var lineWidth: CGFloat = 1.8
    var body: some View {
        SVGShape(path, viewBox: CGSize(width: 24, height: 24))
            .stroke(style: StrokeStyle(lineWidth: lineWidth * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct ChatSwipeRow<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    let chat: Conversation
    let now: Date
    /// This row is the open one (the screen keeps one open at a time).
    let isOpen: Bool
    var cornerRadius: CGFloat = 23
    let onOpenChange: (Bool) -> Void
    /// A drag started on this row (the screen closes any other open row).
    let onDragBegan: () -> Void
    let onAction: (ChatAction) -> Void
    /// The "⋯" / long-press menu.
    let onMenu: () -> Void
    var menuShown = false
    @ViewBuilder let content: () -> Content

    /// Live row offset (pt): + swiped right (start actions), − swiped left (end actions).
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 0
    /// Offset when the current drag began; nil when no drag is running.
    @State private var dragBase: CGFloat?
    /// Past the lock-in point (drives the haptics and `expansion`).
    @State private var armed = false
    /// 0 → 1: the lead action growing to the full revealed width (spring-animated).
    @State private var expansion: CGFloat = 0
    @State private var hovering = false
    /// The running settle spring, so a new touch can catch the row where it is drawn.
    @State private var flight: Flight?

    private static var expandSpring: Animation { .spring(response: 0.3, dampingFraction: 0.8) }

    private struct Flight {
        let from: CGFloat
        let target: CGFloat
        /// Initial velocity in pt/s.
        let velocity: CGFloat
        let spring: Spring
        let start: Date
    }

    /// Where the row is drawn right now (mid-spring included), from the spring's own curve.
    private var drawnOffset: CGFloat {
        guard let flight else { return offset }
        let elapsed = Date().timeIntervalSince(flight.start)
        if elapsed >= flight.spring.settlingDuration { return flight.target }
        let moved = flight.spring.value(target: Double(flight.target - flight.from),
                                        initialVelocity: Double(flight.velocity), time: elapsed)
        return flight.from + CGFloat(moved)
    }

    var body: some View {
        content()
            // VoiceOver: the same six actions as custom actions on the row.
            .accessibilityActions {
                ForEach(ChatActions.menuOrder, id: \.self) { action in
                    Button(ChatActions.menuTitle(action, chat, now: now)) { onAction(action) }
                }
            }
            .offset(x: offset)
            .overlay(alignment: .trailing) { moreButton }
            // The buttons sit behind the row, sized to it; the sliding row uncovers them.
            // `SwipeActionsLayer` and `RowClip` are Animatable on the offset, so during a settle
            // spring the buttons shrink and fade with the drawn row, not with the target.
            .background {
                SwipeActionsLayer(offset: offset, expansion: expansion, chat: chat, now: now, isOpen: isOpen,
                                  cornerRadius: cornerRadius, reduced: reduced, tap: tapAction)
            }
            // While swiped the row is clipped to its rounded bounds (web overflow: hidden); at
            // rest the clip grows so the card's shadow stays visible.
            .clipShape(RowClip(offset: offset, cornerRadius: cornerRadius))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onHover { hovering = $0 }
            .modifier(SwipeGesture(changed: dragChanged, ended: dragEnded))
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                guard dragBase == nil, offset == 0 else { return }
                Haptics.tap()
                onMenu()
            })
            .onChange(of: isOpen) { _, open in
                // Another row opened, or this one was closed from outside: spring back.
                if !open, dragBase == nil, offset != 0 { settle(to: 0, velocity: 0) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("chat-row-\(chat.id)")
    }

    // MARK: Revealed actions

    private func tapAction(_ action: ChatAction) {
        Haptics.tap()
        onOpenChange(false)
        settle(to: 0, velocity: 0)
        onAction(action)
    }

    // MARK: Pointer "⋯"

    @ViewBuilder
    private var moreButton: some View {
        let shown = (hovering || menuShown) && offset == 0
        Button {
            onMenu()
        } label: {
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 3.4, height: 3.4) }
            }
                .foregroundStyle(theme.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(theme.surfaceStrong))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressableFlat)
        .padding(.trailing, 8)
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(shown)
        .animation(reduced ? nil : .easeOut(duration: 0.15), value: shown)
        .accessibilityHidden(!shown)
        .accessibilityLabel(L10n.Chats.a11yMoreActions(name: chat.title))
        .accessibilityIdentifier("chat-more-\(chat.id)")
    }

    // MARK: Drag

    private func dragChanged(_ translation: CGFloat) {
        if dragBase == nil {
            // Interruptible: a touch during a settle catches the row where it is drawn.
            dragBase = drawnOffset
            flight = nil
            Haptics.prepareSwipe()
            onDragBegan()
        }
        let limit = max(1, width * 0.9)
        let next = CGFloat(ChatSwipe.rubberBand(Double((dragBase ?? 0) + translation), limit: Double(limit)))
        // 1:1 with the finger: no animation, and none inherited from a settle still running.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { offset = next }

        let nowArmed = abs(next) >= CGFloat(ChatSwipe.lockInPoint(Double(width)))
        if nowArmed != armed {
            armed = nowArmed
            if nowArmed { Haptics.threshold() } else { Haptics.unlock() }
            withAnimation(reduced ? nil : Self.expandSpring) { expansion = nowArmed ? 1 : 0 }
        }
    }

    private func dragEnded(_ translation: CGFloat, _ velocity: CGFloat) {
        guard dragBase != nil else { return }
        dragBase = nil
        let value = offset
        switch ChatSwipe.releaseTarget(Double(value), velocity: Double(velocity), rowWidth: Double(width)) {
        case .full:
            let action = ChatSwipe.actions(ChatSwipe.side(of: Double(value)))[0]
            if isOpen { onOpenChange(false) }
            if action == .archive {
                // The row leaves the list (fade): reset it at once instead of springing back, so
                // its removal never waits on a running settle.
                armed = false
                flight = nil
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { offset = 0; expansion = 0 }
            } else {
                settle(to: 0, velocity: velocity)
            }
            onAction(action)
        case .open:
            let target = CGFloat(ChatSwipe.openWidth) * (value > 0 ? 1 : -1)
            if !isOpen { Haptics.snapOpen() }
            settle(to: target, velocity: velocity)
            onOpenChange(true)
        case .closed:
            settle(to: 0, velocity: velocity)
            if isOpen { onOpenChange(false) }
        }
    }

    /// Springs the row to a resting offset, continuing the finger's speed (a slight overshoot
    /// when snapping open, none when closing); instant with Reduce Motion (like the web).
    private func settle(to target: CGFloat, velocity: CGFloat) {
        armed = false
        let from = drawnOffset
        guard !reduced else {
            flight = nil
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { offset = target; expansion = 0 }
            return
        }
        let spring = Spring(duration: target == 0 ? 0.3 : 0.36, bounce: target == 0 ? 0 : 0.12)
        let distance = target - from
        // interpolatingSpring's initial velocity is in units of the distance per second.
        let relative = abs(distance) > 1 ? min(30, max(-30, Double(velocity / distance))) : 0
        flight = Flight(from: from, target: target, velocity: CGFloat(relative) * distance, spring: spring, start: Date())
        withAnimation(.interpolatingSpring(spring, initialVelocity: relative)) {
            offset = target
            expansion = 0
        }
    }
}

/// The buttons behind a row: drawn from the (animated) offset, so every value follows the
/// row frame by frame, during the drag and during a settle.
private struct SwipeActionsLayer: View, Animatable {
    var offset: CGFloat
    let expansion: CGFloat
    let chat: Conversation
    let now: Date
    let isOpen: Bool
    let cornerRadius: CGFloat
    let reduced: Bool
    let tap: (ChatAction) -> Void

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    var body: some View {
        if abs(offset) >= 0.5 {
            let side = ChatSwipe.side(of: Double(offset))
            let reveal = abs(offset)
            // Up to the open width each button is 76pt; beyond it they stretch to share the space.
            let slot = max(CGFloat(ChatSwipe.actionWidth), reveal / 3)
            let list = ChatSwipe.actions(side)
            ZStack(alignment: side == .start ? .leading : .trailing) {
                // Drawn far → near so the lead button (slot 0, at the edge) is on top.
                ForEach([2, 1, 0], id: \.self) { index in
                    button(list[index], slot: index)
                        .modifier(SlotWidth(expansion: index == 0 ? expansion : 0, slot: slot, reveal: reveal))
                        .offset(x: CGFloat(index) * slot * (side == .start ? 1 : -1))
                        .zIndex(Double(3 - index))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side == .start ? .leading : .trailing)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(!isOpen)
        }
    }

    private func button(_ action: ChatAction, slot: Int) -> some View {
        // 0…1 from the live offset: how far this button's slot is uncovered (the lead one is
        // fully shown while it is expanded).
        let progress = CGFloat(ChatSwipe.slotProgress(Double(offset), slot: slot))
        let visible = max(progress, slot == 0 ? expansion : 0)
        return Button {
            tap(action)
        } label: {
            VStack(spacing: 4) {
                StrokeGlyph(path: ChatActionStyle.path(action))
                Text(ChatActions.label(action, chat, now: now))
                    .font(.lexend(12, .bold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(.white)
            // Reduce Motion: fades only, no growing icons.
            .scaleEffect(reduced ? 1 : 0.6 + 0.4 * visible)
            .opacity(Double(0.25 + 0.75 * visible))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ChatActionStyle.color(action))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(isOpen)
        .accessibilityLabel(ChatActions.accessibleName(action, chat, now: now))
        .accessibilityIdentifier("swipe-\(action.rawValue)-\(chat.id)")
    }
}

/// The row's clip: its rounded bounds while swiped, grown at rest so the card shadow shows.
private struct RowClip: Shape {
    var offset: CGFloat
    let cornerRadius: CGFloat
    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let resting = abs(offset) < 0.5
        return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .path(in: resting ? rect.insetBy(dx: -24, dy: -24) : rect)
    }
}

/// Width of one revealed button; the lead button (slot 0) grows from its slot to the whole
/// revealed width as `expansion` springs 0 → 1, while `reveal` follows the finger unanimated.
private struct SlotWidth: ViewModifier, Animatable {
    var expansion: CGFloat
    var slot: CGFloat
    var reveal: CGFloat
    var animatableData: CGFloat {
        get { expansion }
        set { expansion = newValue }
    }
    func body(content: Content) -> some View {
        content.frame(width: max(0, slot + max(0, reveal - slot) * expansion))
    }
}

/// Horizontal-only drag: on iOS a UIKit pan that only begins when the movement is mostly
/// horizontal, so vertical drags keep scrolling the list; on macOS a mouse drag with the
/// same axis lock.
private struct SwipeGesture: ViewModifier {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(HorizontalPan(changed: changed, ended: ended))
        #else
        content.gesture(MacSwipe(changed: changed, ended: ended).gesture)
        #endif
    }
}

#if os(iOS)
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed:
            changed(translation)
        case .ended:
            ended(translation, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed:
            ended(translation, 0)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Axis lock: begin only for mostly horizontal movement.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            if velocity != .zero { return abs(velocity.x) > abs(velocity.y) }
            let translation = pan.translation(in: pan.view)
            return abs(translation.x) > abs(translation.y)
        }

        /// The list's scroll pan waits for this one to fail (it fails at once for vertical
        /// drags), like swipe actions in UIKit lists.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView && other is UIPanGestureRecognizer
        }
    }
}
#else
private struct MacSwipe {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    var gesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                // Axis lock on the first movement: vertical drags are not swipes.
                guard abs(value.translation.width) > abs(value.translation.height) || abs(value.translation.width) > 24 else { return }
                changed(value.translation.width)
            }
            .onEnded { value in
                ended(value.translation.width, value.velocity.width)
            }
    }
}
#endif
