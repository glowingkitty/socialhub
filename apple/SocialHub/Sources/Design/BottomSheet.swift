// Web counterparts: frontend/src/lib/components/BottomSheet.tsx and BottomSheet.css.
import SwiftUI

struct OverlayBackdrop: View {
    var tint = Color.black.opacity(0.28)
    var focusedRect: CGRect? = nil
    let close: () -> Void

    var body: some View {
        Group {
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
            } else {
                material.ignoresSafeArea()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .accessibilityHidden(true)
    }

    private var material: some View {
        Rectangle().fill(.ultraThinMaterial).overlay(tint)
    }
}

struct BottomSheet<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @State private var visible = false

    var maxWidth: CGFloat = 560
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                OverlayBackdrop(close: close)
                content()
                    .frame(maxWidth: maxWidth, maxHeight: proxy.size.height * 0.92)
                    .background(theme.page)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
                    .shadow(color: theme.shadow, radius: 16, y: -4)
                    .offset(y: visible || reduced ? 0 : proxy.size.height)
                    .opacity(visible ? 1 : 0)
                    .accessibilityAddTraits(.isModal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .onAppear {
            withAnimation(reduced ? .easeOut(duration: 0.14) : .timingCurve(0.215, 0.61, 0.355, 1, duration: 0.26)) {
                visible = true
            }
        }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
        .accessibilityAction(.escape, close)
        .holdsShellControls()
    }
}
