// The refined bottom sheet: full width with rounded top corners on a phone, a floating card on iPad and
// Mac. A drawn picture can sit on top; its colour runs down into the sheet. The screen behind is
// darkened, not blurred. The header stays in place while the content scrolls, except with very large text
// or on a low screen, where everything scrolls together and only the round buttons stay.
//
// Open it with `.refinedSheet(isPresented:)` or `.refinedSheet(item:)`, so it also slides away when closed:
//     .refinedSheet(isPresented: $open) {
//         RefinedSheet(title: title, art: .bars, close: { open = false }) { … }
//     }
// On a Mac the content is taken once, when the sheet opens. What changes while it is open belongs into a
// view of its own, a binding or an observable model.
//
// Web counterparts: frontend/src/lib/components/BottomSheet.tsx, BottomSheet.css (refined), SheetArt.tsx
import SwiftUI
import SocialHubKit

struct RefinedSheet<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(RefinedSheetPhase.self) private var phase: RefinedSheetPhase?
    @State private var visible = false
    @State private var drag: CGFloat = 0
    @State private var contentHeight: CGFloat?
    /// The window without the keyboard, so opening the keyboard never rebuilds the sheet.
    @State private var windowHeight: CGFloat = 0
    @AccessibilityFocusState private var titleFocused: Bool

    let title: String
    var note: String? = nil
    var art: RefinedSheetArt? = nil
    /// A picture of the content's own (an event's photo), instead of `art`.
    var picture: AnyView? = nil
    var pictureHeight: CGFloat = 170
    /// The picture's lower edge runs into the sheet's colour. Off for one that has no background.
    var pictureFades = true
    /// A round portrait that stands half above the sheet's upper edge, 104 points wide.
    var portrait: AnyView? = nil
    /// Colours the sheet. Without one it follows `art`, else it is plain.
    var tint: Color? = nil
    var back: RefinedAction? = nil
    /// Buttons that stay at the bottom, usually one `RefinedMainButton`.
    var footer: AnyView? = nil
    var closeDisabled = false
    /// A tap beside the sheet doesn't close it, so changes to something that exists aren't lost by accident.
    var staysOnOutsideTap = false
    /// A sheet with pages: closing one of them only goes back, and says so.
    var closeLabel: String? = nil
    /// A control on the picture, in the corner opposite the close button.
    var pictureControl: AnyView? = nil
    /// The floating card's width on iPad and Mac.
    var width: CGFloat = 480
    var closeIdentifier = "bottom-sheet-close"
    var identifier = ""
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    private var colour: Color? { tint ?? art?.tint }
    /// The sheet's colour at its top.
    private var top: Color {
        guard let colour else { return theme.surface }
        return theme.isDark ? colour : theme.surface.mix(with: colour, by: 0.28)
    }
    private var field: Color {
        guard colour != nil else { return theme.surfaceStrong.opacity(0.7) }
        return theme.isDark ? Color.hex(0x100e0e).opacity(0.45) : theme.surface.opacity(0.72)
    }
    private var scrollsAsOne: Bool { textSize.isAccessibilitySize || (windowHeight > 0 && windowHeight < 500) }

    var body: some View {
        GeometryReader { proxy in
            let floating = proxy.size.width >= 700
            let limit = proxy.size.height - (floating ? 48 : 12)
            ZStack(alignment: .bottom) {
                scrim
                sheet(limit: limit, floating: floating, safeBottom: proxy.safeAreaInsets.bottom)
                    .frame(maxWidth: floating ? width : .infinity)
                    .background { background(floating: floating) }
                    .frame(maxHeight: max(0, limit), alignment: .bottom)
                    .padding(.bottom, floating ? 24 : 0)
                    .offset(y: visible || reduced ? drag : proxy.size.height + 60)
                    .opacity(visible ? 1 : 0)
                    .accessibilityAddTraits(.isModal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { windowHeight = $0 }
                .ignoresSafeArea(.keyboard)
        }
        .onAppear {
            show(true)
            titleFocused = true
        }
        // Another page of the same sheet.
        .onChange(of: title) { titleFocused = true }
        .onChange(of: phase?.closing) { _, closing in
            if closing == true { show(false) }
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
        .accessibilityAction(.escape, dismiss)
    }

    private var scrim: some View {
        Rectangle().fill(theme.scrim)
            .opacity(visible ? 1 : 0)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { if !staysOnOutsideTap { dismiss() } }
            .accessibilityHidden(true)
    }

    private func sheet(limit: CGFloat, floating: Bool, safeBottom: CGFloat) -> some View {
        let radius: CGFloat = RefinedTokens.sheetRadius
        let edge: CGFloat = floating ? 26 : max(8, 26 - safeBottom)
        let art = min(pictureSize, max(0, limit) * 0.4)
        return VStack(spacing: 0) {
            if scrollsAsOne {
                scroll {
                    header(pictureHeight: art)
                    padded(bottom: footer == nil ? edge : 0)
                }
            } else {
                header(pictureHeight: art)
                    .contentShape(Rectangle())
                    .gesture(swipe)
                scroll { padded(bottom: footer == nil ? edge : 0) }
            }
            if let footer {
                footer.frame(maxWidth: .infinity)
                    .padding(.top, 18).padding(.horizontal, 24).padding(.bottom, edge)
            }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: floating ? radius : 0,
                                          bottomTrailingRadius: floating ? radius : 0, topTrailingRadius: radius, style: .continuous))
        .overlay(alignment: .top) {
            if let portrait {
                portrait
                    .frame(width: 104, height: 104)
                    .clipShape(Circle())
                    .background { Circle().fill(top).padding(-3) }
                    .offset(y: -52)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) { backButton }
        .overlay(alignment: .topTrailing) { closeButton }
        .environment(\.refinedField, field)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }

    private func scroll<Inner: View>(@ViewBuilder _ inner: () -> Inner) -> some View {
        ScrollView {
            VStack(spacing: 0) { inner() }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        // Another page starts at its top.
        .id(title)
        .frame(maxHeight: contentHeight)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }

    private func padded(bottom: CGFloat) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.bottom, bottom)
    }

    // MARK: Header

    private var hasPicture: Bool { art != nil || picture != nil }
    private var pictureSize: CGFloat { art?.height ?? pictureHeight }

    private func header(pictureHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            if hasPicture {
                pictureView
                    .frame(maxWidth: .infinity)
                    .frame(height: pictureHeight)
                    .clipped()
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [top.opacity(0), top], startPoint: .top, endPoint: .bottom).frame(height: pictureFades ? 70 : 0)
                    }
                    .padding(.bottom, -4)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 6) {
                Text(title).font(RefinedText.title).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                if let note {
                    Text(note).font(.lexend(15)).foregroundStyle(theme.ink.opacity(0.82))
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.top, hasPicture ? 0 : portrait == nil ? 22 : 66)
            .padding(.horizontal, hasPicture ? 24 : 64)
            .padding(.bottom, 18)
        }
    }

    @ViewBuilder private var pictureView: some View {
        if let art {
            RefinedSheetArtView(art: art)
        } else if let picture {
            picture
        }
    }

    @ViewBuilder private var backButton: some View {
        if let back {
            RefinedRoundButton(icon: back.icon, label: back.label, iconSize: 22, lineWidth: 2.6, identifier: back.identifier, action: back.action)
                .padding(14)
        } else if let pictureControl {
            pictureControl.padding(14).padding(.trailing, 60)
        }
    }

    private var closeButton: some View {
        RefinedRoundButton(icon: .x, label: closeLabel ?? L10n.Common.close, iconSize: 20, identifier: closeIdentifier, action: dismiss)
            .keyboardShortcut(.cancelAction)
            .disabled(closeDisabled)
            .padding(14)
    }

    // MARK: Surface

    private func background(floating: Bool) -> some View {
        let radius: CGFloat = RefinedTokens.sheetRadius
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: floating ? radius : 0,
                                           bottomTrailingRadius: floating ? radius : 0, topTrailingRadius: radius, style: .continuous)
        return GeometryReader { proxy in
            Rectangle().fill(theme.surface)
                .overlay(alignment: .top) {
                    if colour != nil { gradient(height: proxy.size.height) }
                }
        }
        .clipShape(shape)
        .refinedFloat(RefinedTokens.panelShadow)
        .ignoresSafeArea(.container, edges: floating ? [] : .bottom)
    }

    private func gradient(height: CGFloat) -> some View {
        let end = max(height, 420)
        let middle = max(height * 0.62, 260)
        return LinearGradient(stops: [
            .init(color: top, location: 0),
            .init(color: top, location: 150 / end),
            .init(color: theme.surface.mix(with: top, by: 0.42), location: middle / end),
            .init(color: theme.surface, location: 1),
        ], startPoint: .top, endPoint: .bottom)
            .frame(height: end)
    }

    // MARK: Opening and closing

    private func show(_ shown: Bool) {
        withAnimation(reduced ? .easeOut(duration: 0.14) : .timingCurve(0.215, 0.61, 0.355, 1, duration: RefinedSheetPhase.duration)) {
            visible = shown
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { drag = closeDisabled ? 0 : max(0, $0.translation.height) }
            .onEnded { value in
                if value.translation.height > 80 || value.predictedEndTranslation.height > 220 { dismiss() }
                withAnimation(Motion.small(reduced: reduced)) { drag = 0 }
            }
    }

    private func dismiss() {
        if !closeDisabled { close() }
    }
}

/// Tells an open sheet to slide away before its presentation ends.
@MainActor @Observable
final class RefinedSheetPhase {
    static let duration = 0.26
    var closing = false
}

extension View {
    /// Presents a `RefinedSheet` over the whole window.
    func refinedSheet<Item: Identifiable, Sheet: View>(item: Binding<Item?>, @ViewBuilder sheet: @escaping (Item) -> Sheet) -> some View {
        modifier(RefinedSheetPresenter(item: item, sheet: sheet))
    }

    func refinedSheet<Sheet: View>(isPresented: Binding<Bool>, @ViewBuilder sheet: @escaping () -> Sheet) -> some View {
        let item = Binding<RefinedSheetOpen?>(get: { isPresented.wrappedValue ? RefinedSheetOpen() : nil },
                                              set: { isPresented.wrappedValue = $0 != nil })
        return modifier(RefinedSheetPresenter(item: item) { _ in sheet() })
    }
}

/// Sheets over the Events and Spaces lists are presented over the window on iPhone and iPad: drawn in the
/// page they lost taps to the list behind them (Features/Common/MapPicture.swift).
enum RefinedMapPage {
    static var presentsSheets: Bool {
        #if os(iOS)
        RefinedDesign.isOn
        #else
        false
        #endif
    }
}

private struct RefinedSheetOpen: Identifiable {
    let id = 0
}

private struct RefinedSheetPresenter<Item: Identifiable, Sheet: View>: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Binding var item: Item?
    @ViewBuilder let sheet: (Item) -> Sheet
    /// Stays until the sheet has slid away.
    @State private var mounted: Item?
    @State private var phase = RefinedSheetPhase()

    func body(content: Content) -> some View {
        present(content)
            .onChange(of: item?.id, initial: true) { change() }
    }

    @ViewBuilder private func present(_ content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(item: presented) { value in
            hosted(value).holdsShellControls().presentationBackground(.clear)
        }
        #else
        content.postViewerPresentation(item: presented) { hosted($0) }
        #endif
    }

    private func hosted(_ value: Item) -> some View {
        sheet(value)
            .environment(phase)
            .environment(\.theme, theme)
            .environment(\.reducedMotion, reduced)
    }

    /// The system can end a presentation as well (`SystemSheets.dismissAll`).
    private var presented: Binding<Item?> {
        Binding(get: { mounted }, set: { value in
            mounted = value
            if value == nil { item = nil }
        })
    }

    private func change() {
        if let item {
            phase = RefinedSheetPhase()
            mount(item)
        } else if mounted != nil {
            let closing = phase
            closing.closing = true
            Task {
                try? await Task.sleep(for: .seconds(RefinedSheetPhase.duration))
                // Opened again meanwhile: that sheet has its own phase.
                if phase === closing { mount(nil) }
            }
        }
    }

    /// The sheet brings its own motion, so the system's full-screen slide stays off.
    private func mount(_ value: Item?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { mounted = value }
    }
}
