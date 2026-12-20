// Web counterparts: frontend/src/lib/components/BottomSheet.tsx and BottomSheet.css.
import SwiftUI
import SocialHubKit

struct OverlayBackdrop: View {
    var tint = Color.black.opacity(0.28)
    var focusedRect: CGRect? = nil
    let close: () -> Void

    var body: some View {
        ZStack {
            if let focusedRect {
                material.mask {
                    GeometryReader { proxy in
                        Path { path in
                            path.addRect(CGRect(origin: .zero, size: proxy.size))
                            path.addRoundedRect(in: focusedRect, cornerSize: CGSize(width: 16, height: 16))
                        }
                        .fill(style: FillStyle(eoFill: true))
                    }
                }
                .allowsHitTesting(false)
            } else {
                material.ignoresSafeArea().allowsHitTesting(false)
            }
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
        }
        .accessibilityHidden(true)
    }

    private var material: some View {
        Rectangle().fill(.ultraThinMaterial).overlay(tint)
    }
}

/// The one sheet that slides up from the bottom. Every menu, chooser, filter and form uses it:
/// blurred backdrop, drag handle, close button, a height that fits the content (scrolling only when
/// the content is taller than the screen) and the primary buttons pinned at the bottom.
struct BottomSheet<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @State private var visible = false
    @State private var drag: CGFloat = 0
    @State private var contentHeight: CGFloat?
    @AccessibilityFocusState private var closeFocused: Bool

    var maxWidth: CGFloat = 560
    var title: String? = nil
    var closeDisabled = false
    var closeIdentifier = "bottom-sheet-close"
    var closeLabel = L10n.Common.close
    var back: (() -> Void)? = nil
    var backLabel = ""
    var backIdentifier = "bottom-sheet-back"
    var identifier: String? = nil
    /// An SF Symbol before the title (the share sheet's glyph, like the web heading).
    var titleIcon: String? = nil
    var scrolls = true
    var scrollIdentifier: String? = nil
    var titleIdentifier = "bottom-sheet-title"
    /// An extra control beside Close.
    var accessory: AnyView? = nil
    var swipeUp: (() -> Void)? = nil
    /// The global y of the keyboard, for hosts that ignore the keyboard safe area.
    var keyboardTop: CGFloat? = nil
    var footer: AnyView? = nil
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)
    }

    var body: some View {
        GeometryReader { proxy in
            let keyboard = keyboardTop.map { max(0, proxy.frame(in: .global).maxY - $0) } ?? 0
            ZStack(alignment: .bottom) {
                OverlayBackdrop(close: dismiss)
                sheet
                    .frame(maxWidth: maxWidth)
                    .background(shape.fill(theme.page).shadow(color: theme.shadow, radius: 16, y: -4)
                        .ignoresSafeArea(.container, edges: .bottom))
                    .offset(y: visible || reduced ? drag : proxy.size.height)
                    .opacity(visible ? 1 : 0)
                    .accessibilityAddTraits(.isModal)
                    // Only limits the height: no background here, or short sheets would fill it.
                    .frame(maxHeight: max(0, proxy.size.height - keyboard - 12), alignment: .bottom)
                    .padding(.bottom, keyboard)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .onAppear {
            withAnimation(reduced ? .easeOut(duration: 0.14) : .timingCurve(0.215, 0.61, 0.355, 1, duration: 0.26)) {
                visible = true
            }
            closeFocused = true
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
        .accessibilityAction(.escape, dismiss)
        .holdsShellControls()
    }

    @ViewBuilder private var sheet: some View {
        if let title {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    handle
                    header(title)
                }
                .contentShape(Rectangle())
                .gesture(swipe)
                Divider()
                if scrolls {
                    // One scroll view whatever the height, so a focused field is never rebuilt
                    // when the keyboard shrinks the sheet.
                    ScrollView {
                        padded.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                    }
                    .frame(maxHeight: contentHeight)
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.interactively)
                    .accessibilityIdentifier(scrollIdentifier ?? "")
                } else {
                    padded.scrollDismissesKeyboard(.interactively)
                }
                if let footer {
                    Divider()
                    footer.frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier ?? "")
        } else {
            content()
                .clipShape(shape)
                .overlay(alignment: .top) { handle.gesture(swipe) }
        }
    }

    private var padded: some View {
        content().frame(maxWidth: .infinity, alignment: .leading).padding(16)
    }

    private var handle: some View {
        Capsule().fill(theme.muted.opacity(0.6)).frame(width: 44, height: 4)
            .frame(width: 80, height: 20)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityIdentifier("bottom-sheet-handle")
    }

    private func header(_ title: String) -> some View {
        HStack(spacing: 10) {
            if let back {
                round("chevron.left", action: back)
                    .accessibilityLabel(backLabel)
                    .accessibilityIdentifier(backIdentifier)
            }
            if let titleIcon {
                Image(systemName: titleIcon).font(.system(size: 20, weight: .medium)).foregroundStyle(theme.ink)
                    .accessibilityHidden(true)
            }
            Text(title).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(titleIdentifier)
            Spacer(minLength: 8)
            accessory
            round("xmark", action: dismiss)
                .accessibilityLabel(closeLabel)
                .accessibilityIdentifier(closeIdentifier)
                .accessibilityFocused($closeFocused)
                .disabled(closeDisabled)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func round(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(theme.ink)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.surfaceStrong))
        }
        .buttonStyle(.pressable)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { drag = closeDisabled ? 0 : max(0, $0.translation.height) }
            .onEnded { value in
                if value.translation.height > 80 || value.predictedEndTranslation.height > 220 { dismiss() }
                else if let swipeUp, value.translation.height < -80 { swipeUp() }
                withAnimation(Motion.small(reduced: reduced)) { drag = 0 }
            }
    }

    private func dismiss() {
        if !closeDisabled { close() }
    }
}
