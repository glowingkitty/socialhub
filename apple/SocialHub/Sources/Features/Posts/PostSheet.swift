// A post (or the posts at one map spot) over the map on iPhone (owner request, 29 Nov 2026): a
// bottom sheet always fully in view, with a grabber, Close in the top right and swipe down to
// close; the map stays where it was behind it. Nothing inside scrolls on its own: only when the
// posts are taller than the screen does the whole sheet scroll as one. iPad and Mac keep the
// centred card (PostsDialog).
//
// Web counterparts: frontend/src/lib/components/PostSheet.tsx, PostSheet.css,
// frontend/tests/flows/post-sheet.spec.ts
import SwiftUI
import SocialHubKit

struct PostSheet<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    var label: String
    var closeLabel: String
    var identifier: String
    let close: () -> Void
    var next: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content
    @State private var shown = false
    @State private var drag: CGFloat = 0
    @AccessibilityFocusState private var closeFocused: Bool

    /// Distance (pt) or speed (pt/s) past which a downward swipe closes the sheet (web values).
    private static var closeDistance: CGFloat { 90 }
    private static var closeSpeed: CGFloat { 600 }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(Color.hex(0x17231f, alpha: 0x66))
                    .ignoresSafeArea()
                    .opacity(shown ? 1 : 0)
                    .onTapGesture(perform: dismiss)
                    .accessibilityHidden(true)
                sheet(maxHeight: proxy.size.height + proxy.safeAreaInsets.bottom - max(16, proxy.safeAreaInsets.top))
                    .offset(y: shown ? drag : proxy.size.height)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .presentationBackground(.clear)
        .modifier(PostActionsHost())
        .onAppear {
            withAnimation(reduced ? nil : .timingCurve(0.215, 0.61, 0.355, 1, duration: 0.2)) { shown = true }
            closeFocused = true
        }
    }

    private func sheet(maxHeight: CGFloat) -> some View {
        ViewThatFits(in: .vertical) {
            sheetContent()
            ScrollView { sheetContent() }.scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: maxHeight, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background(theme.page)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .overlay(alignment: .top) {
            ZStack(alignment: .topTrailing) {
                Capsule().fill(theme.line).frame(width: 40, height: 5).padding(.top, 8)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                if let next {
                    Button(action: next) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .padding(.trailing, 54).padding(.top, 8)
                    .accessibilityLabel(L10n.Posts.a11yNextMedia)
                    .accessibilityIdentifier("latest-next")
                }
                Button(action: dismiss) {
                    Text("×").font(.lexend(22)).foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .padding(.trailing, 10).padding(.top, 8)
                .accessibilityLabel(closeLabel)
                .accessibilityIdentifier("\(identifier)-close")
                .accessibilityFocused($closeFocused)
            }
        }
        .shadow(color: Color.black.opacity(0.2), radius: 30, x: 0, y: -12)
        .gesture(swipeDown)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, dismiss)
    }

    private func sheetContent() -> some View {
        content()
            .padding(.horizontal, 14)
            .padding(.top, 46)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .safeAreaPadding(.bottom)
    }

    private var swipeDown: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in drag = max(0, value.translation.height) }
            .onEnded { value in
                let speed = value.predictedEndTranslation.height - value.translation.height
                if value.translation.height > Self.closeDistance || (value.translation.height > 24 && speed * 4 > Self.closeSpeed) {
                    dismiss()
                } else if let next, value.translation.height < -Self.closeDistance,
                          -value.translation.height > 2 * abs(value.translation.width) {
                    next()
                } else {
                    withAnimation(reduced ? nil : Motion.chrome) { drag = 0 }
                }
            }
    }

    private func dismiss() {
        withAnimation(reduced ? nil : .easeIn(duration: 0.16)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduced ? 0.05 : 0.18)) { close() }
    }
}
