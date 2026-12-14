// Web counterparts: ChatMessageActions.tsx, MessageBubble.tsx and ChatFiles.tsx.
import SocialHubKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension EnvironmentValues {
    @Entry var chatTextSelection: String? = nil
    /// The message whose long-press menu is open: its lifted copy replaces it until the menu closes.
    @Entry var chatMenuMessage: String? = nil
}

/// The system's selectable text view supplies word handles and the Copy edit menu on touch.
struct ChatSelectableText: View {
    @Environment(\.theme) private var theme
    let text: String
    let identifier: String

    var body: some View {
        #if os(iOS)
        TouchSelectableText(text: text, color: UIColor(theme.ink), tint: UIColor(theme.accent), identifier: identifier)
        #else
        Text(text)
            .font(.lexend(DesignTokens.fontBody))
            .foregroundStyle(theme.ink)
            .lineSpacing(2.4)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .accessibilityIdentifier(identifier)
        #endif
    }
}

/// Keep ordinary desktop drag selection while the explicit mode is inactive.
struct ChatMouseTextSelection: ViewModifier {
    @Environment(\.chatTextSelection) private var selected

    @ViewBuilder func body(content: Content) -> some View {
        #if os(macOS)
        if selected == nil { content.textSelection(.enabled) }
        else { content }
        #else
        content
        #endif
    }
}

/// A tap outside the selected bubble ends text selection without intercepting the system handles.
struct OutsideChatSelection: Shape {
    let bubble: CGRect?

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        if let bubble {
            let visible = bubble.intersection(rect)
            if !visible.isNull && !visible.isEmpty { path.addRect(visible) }
        }
        return path
    }
}

#if os(iOS)
private struct TouchSelectableText: UIViewRepresentable {
    @ScaledMetric(relativeTo: .body) private var fontSize = DesignTokens.fontBody
    let text: String
    let color: UIColor
    let tint: UIColor
    let identifier: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.accessibilityIdentifier = identifier
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let font = UIFont(name: LexendWeight.regular.postScriptName, size: fontSize) ?? .systemFont(ofSize: fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2.4
        let formatted = NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: paragraph
        ])
        if view.attributedText != formatted { view.attributedText = formatted }
        view.tintColor = tint
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let maxWidth = proposal.width ?? 560
        guard maxWidth > 0 else { return .zero }
        let maxHeight = CGFloat.greatestFiniteMagnitude
        let natural = uiView.attributedText.boundingRect(with: CGSize(width: maxWidth, height: maxHeight),
                                                        options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let width = min(maxWidth, ceil(natural.width) + 1)
        return CGSize(width: width, height: uiView.sizeThatFits(CGSize(width: width, height: maxHeight)).height)
    }
}

struct ChatTouchHold: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let open: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.44
        recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        recognizer.isEnabled = enabled
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    /// Lets the hold run alongside the row's swipe, tap and scroll gestures, so none of them swallows it.
    /// Once the hold opens the menu, the same touch is taken from the others (not from scrolling), so
    /// lifting the finger can't also press a control under it, such as the bubble's read-aloud button.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private var others: [WeakRecognizer] = []

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            others.removeAll { $0.recognizer == nil || $0.recognizer === other }
            others.append(WeakRecognizer(recognizer: other))
            return true
        }

        func cancelOthers() {
            for other in others.compactMap(\.recognizer) where !(other is UIPanGestureRecognizer) && other.isEnabled {
                other.isEnabled = false
                other.isEnabled = true
            }
            others.removeAll()
        }
    }

    struct WeakRecognizer {
        weak var recognizer: UIGestureRecognizer?
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        guard recognizer.state == .began else { return }
        context.coordinator.cancelOthers()
        open()
    }
}
#elseif os(macOS)
struct ChatMessageHoverMenu: ViewModifier {
    @Environment(\.theme) private var theme
    @State private var hovered = false
    let enabled: Bool
    let own: Bool
    let open: () -> Void

    func body(content: Content) -> some View {
        content
            .onHover { hovered = $0 }
            .overlay(alignment: own ? .leading : .trailing) {
                if hovered && enabled {
                    Button(action: open) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .frame(width: 32, height: 32)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 9))
                            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(theme.line) }
                            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(L10n.Chats.messageActions)
                    .accessibilityIdentifier("chat-message-hover-menu")
                }
            }
    }
}
#endif
