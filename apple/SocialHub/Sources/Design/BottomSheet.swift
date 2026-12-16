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

struct BottomSheet<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @State private var visible = false
    @State private var large = false

    var maxWidth: CGFloat = 560
    var title: String? = nil
    var detents = false
    var dragToDismiss = false
    var closeDisabled = false
    var closeIdentifier = "bottom-sheet-close"
    var closeLabel = L10n.Common.close
    /// Multi-step sheets: a back button before the title.
    var back: (() -> Void)? = nil
    var backLabel = ""
    var backIdentifier = "bottom-sheet-back"
    /// Accessibility identifier of the titled sheet itself.
    var identifier: String? = nil
    /// False when the content brings its own scrolling list.
    var scrolls = true
    var titleIdentifier = "bottom-sheet-title"
    var footer: AnyView? = nil
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                OverlayBackdrop(close: dismiss)
                sheet(height: proxy.size.height)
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
            dismiss()
            return .handled
        }
        .accessibilityAction(.escape, dismiss)
        .holdsShellControls()
    }

    @ViewBuilder private func sheet(height: CGFloat) -> some View {
        if let title {
            VStack(spacing: 0) {
                if detents || dragToDismiss {
                    Button {
                        if detents { resize(large: !large) }
                        else { dismiss() }
                    } label: {
                        Capsule().fill(theme.muted).frame(width: 44, height: 4)
                            .frame(width: 80, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(detents ? (large ? L10n.A11y.collapseSheet : L10n.A11y.expandSheet) : L10n.Common.close)
                    .accessibilityIdentifier("bottom-sheet-detent")
                    .accessibilityHidden(!detents)
                    .simultaneousGesture(DragGesture(minimumDistance: 28).onEnded { value in
                        if dragToDismiss && !large && value.translation.height > 40 { dismiss() }
                        else if detents && abs(value.translation.height) >= 28 { resize(large: value.translation.height < 0) }
                    })
                }
                HStack {
                    if let back {
                        Button(action: back) {
                            Image(systemName: "chevron.left").font(.system(size: 18, weight: .medium))
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(theme.surfaceStrong))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(backLabel)
                        .accessibilityIdentifier(backIdentifier)
                    }
                    Text(title).font(.lexend(20, .bold)).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier(titleIdentifier)
                    Spacer(minLength: 8)
                    Button(action: dismiss) {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .medium))
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(theme.surfaceStrong))
                    }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(closeLabel)
                        .accessibilityIdentifier(closeIdentifier)
                        .disabled(closeDisabled)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                Divider()
                if scrolls {
                    ScrollView { content().frame(maxWidth: .infinity, alignment: .leading).padding(16) }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollDismissesKeyboard(.interactively)
                } else {
                    content().frame(maxWidth: .infinity, alignment: .leading).padding(16)
                        .scrollDismissesKeyboard(.interactively)
                }
                if let footer {
                    Divider()
                    footer.frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 16).padding(.vertical, 8)
                }
            }
            .frame(height: detents ? (large ? height * 0.9 : min(height * 0.55, 512)) : nil)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier ?? "")
        } else {
            content()
        }
    }

    private func resize(large: Bool) {
        withAnimation(Motion.small(reduced: reduced)) { self.large = large }
    }

    private func dismiss() {
        if !closeDisabled { close() }
    }
}
