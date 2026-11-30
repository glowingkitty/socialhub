// "These people say you've met" at the top of People (docs/specs/invite-links.md): one square
// card at a time in the People card style, with the private name and photo they sent with the
// request (else their generated avatar) and how they asked. Reject (X, left) and "We've met"
// (green check, right) sit outside the card; the card can also be dragged right (accept) or left
// (reject) with a slight tilt (at most 14°) and a "We've met" / "Reject" stamp, springing back
// otherwise. With the card focused (keyboard on iPad and Mac) ← rejects and → accepts; VoiceOver
// has both as actions. "N more requests" below. Accept opens "where you met"; reject is silent
// ("Rejected <name>. You can undo this in Settings."). Haptics on accept and reject are native
// extras. Reduce Motion: no fly-out, the card just changes.
//
// Web counterparts: frontend/src/lib/components/RequestCards.tsx, RequestCards.css,
// frontend/src/lib/pages/PeoplePage.tsx (acceptRequest, rejectRequest)
import SwiftUI
import SocialHubKit

struct RequestCardsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    let requests: [PendingRequest]
    /// The column width the stage can use (the card shrinks on narrow phones).
    let availableWidth: CGFloat

    @State private var hidden: [String] = []
    @State private var busy = false
    @State private var status = ""
    @State private var dx: CGFloat = 0
    @State private var dragging = false
    @State private var leaving: RequestSwipe.Decision?
    @FocusState private var cardFocused: Bool

    static let buttonSize: CGFloat = 56
    static let gap: CGFloat = 14
    private static let shade = Color.hex(0x171717, alpha: 0xb3)
    private static let rejectRed = Color.hex(0xa52a2a)
    private static let leave = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.22)

    private var visible: [PendingRequest] { requests.filter { !hidden.contains($0.id) } }

    var body: some View {
        Group {
            if let current = visible.first {
                VStack(spacing: 10) {
                    Text(RequestCopy.title)
                        .font(.lexend(16, .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("request-cards-title")
                    HStack(spacing: Self.gap) {
                        rejectButton(current)
                        card(current)
                        acceptButton(current)
                    }
                    if let more = RequestCopy.more(visible.count - 1) {
                        Text(more)
                            .font(.lexend(13.6))
                            .foregroundStyle(theme.muted)
                            .padding(.top, 4)
                            .accessibilityIdentifier("request-more")
                    }
                    statusLine
                }
                .padding(.top, 16)
                .padding(.bottom, 26)
                .onChange(of: current.id) { _, _ in
                    dx = 0
                    leaving = nil
                }
            } else if !status.isEmpty {
                statusLine.padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity)
        .onChange(of: requests.map(\.id)) { _, ids in
            hidden.removeAll { !ids.contains($0) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("request-cards")
    }

    @ViewBuilder private var statusLine: some View {
        if !status.isEmpty {
            Text(status)
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("request-status")
        }
    }

    // MARK: Card

    private var side: CGFloat {
        min(260, max(168, availableWidth - 2 * Self.buttonSize - 2 * Self.gap - 40))
    }

    private func card(_ request: PendingRequest) -> some View {
        let offset: CGFloat = leaving == .accept ? RequestSwipe.exitOffset : leaving == .reject ? -RequestSwipe.exitOffset : dx
        let lean = leaving ?? RequestSwipe.lean(offset: Double(dx))
        return ZStack(alignment: .bottomLeading) {
            photo(request)
                .frame(width: side, height: side)
                .clipped()
            LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: Self.shade, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(request.name)
                    .font(.lexend(18.4, .bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(RequestCopy.via(request.via))
                    .font(.lexend(12))
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            .foregroundStyle(Color.white)
            .shadow(color: .black.opacity(0.53), radius: 1.5, x: 0, y: 1)
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .overlay(alignment: .topLeading) {
            stamp("We’ve met", color: theme.success, angle: -10)
                .padding(.leading, 12).padding(.top, 14)
                .opacity(lean == .accept ? 1 : 0)
        }
        .overlay(alignment: .topTrailing) {
            stamp("Reject", color: Self.rejectRed, angle: 10)
                .padding(.trailing, 12).padding(.top, 14)
                .opacity(lean == .reject ? 1 : 0)
        }
        .frame(width: side, height: side)
        .background(theme.surfaceStrong)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .rotationEffect(.degrees(reduced && leaving != nil ? 0 : RequestSwipe.tilt(offset: Double(offset))))
        .offset(x: reduced && leaving != nil ? 0 : offset)
        .opacity(reduced && leaving != nil ? 0 : 1)
        .animation(dragging ? nil : (reduced ? Motion.fade : Self.leave), value: offset)
        .animation(Motion.fade, value: lean)
        .simultaneousGesture(drag(request))
        .focusable()
        .focused($cardFocused)
        .onKeyPress(.rightArrow) {
            decide(.accept, request)
            return .handled
        }
        .onKeyPress(.leftArrow) {
            decide(.reject, request)
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RequestCopy.cardLabel(request))
        .accessibilityHint("Swipe right if you’ve met, left to reject.")
        .accessibilityAction(named: Text("We’ve met")) { decide(.accept, request) }
        .accessibilityAction(named: Text("Reject")) { decide(.reject, request) }
        .accessibilityIdentifier("request-card")
    }

    @ViewBuilder private func photo(_ request: PendingRequest) -> some View {
        if let image = PlatformImage.image(request.photo) {
            image.resizable().aspectRatio(contentMode: .fill)
        } else {
            PersonPhotoFill(id: request.personId, name: request.name, avatar: request.avatar)
        }
    }

    private func stamp(_ text: String, color: Color, angle: Double) -> some View {
        Text(text)
            .font(.lexend(13.6, .bold))
            .foregroundStyle(color)
            .padding(.vertical, 4).padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(color, lineWidth: 2))
            .rotationEffect(.degrees(angle))
            .accessibilityHidden(true)
    }

    /// Horizontal drags move the card (vertical ones keep scrolling People).
    private func drag(_ request: PendingRequest) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard !busy, leaving == nil else { return }
                if !dragging {
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    dragging = true
                    Haptics.prepareSwipe()
                }
                dx = value.translation.width
            }
            .onEnded { value in
                guard dragging else { return }
                dragging = false
                let decision = RequestSwipe.decide(distance: Double(value.translation.width),
                                                   velocity: Double(value.velocity.width) / 1000)
                if let decision {
                    decide(decision, request)
                } else {
                    withAnimation(reduced ? Motion.fade : .spring(response: 0.3, dampingFraction: 0.75)) { dx = 0 }
                }
            }
    }

    // MARK: Buttons

    private func rejectButton(_ request: PendingRequest) -> some View {
        Button { decide(.reject, request) } label: {
            StrokeGlyph(path: "M6 6l12 12M18 6 6 18", size: 26, lineWidth: 2.4)
                .foregroundStyle(theme.ink)
                .frame(width: Self.buttonSize, height: Self.buttonSize)
                .background(Circle().fill(theme.surface))
                .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: theme.buttonShadow, radius: 4, x: 0, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .accessibilityLabel(RequestCopy.rejectLabel(request.name))
        .accessibilityHint("They aren’t told.")
        .accessibilityIdentifier("request-reject")
    }

    private func acceptButton(_ request: PendingRequest) -> some View {
        Button { decide(.accept, request) } label: {
            StrokeGlyph(path: "M5 12.5l4.5 4.5L19 7.5", size: 26, lineWidth: 2.6)
                .foregroundStyle(Color.white)
                .frame(width: Self.buttonSize, height: Self.buttonSize)
                .background(Circle().fill(theme.success))
                .shadow(color: theme.buttonShadow, radius: 4, x: 0, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        // "We've met" under the check, outside the row's layout so both buttons stay level
        // with the card's middle.
        .overlay(alignment: .bottom) {
            Text("We’ve met")
                .font(.lexend(12, .semibold))
                .foregroundStyle(theme.success)
                .fixedSize()
                .alignmentGuide(.bottom) { $0[.top] - 6 }
                .accessibilityHidden(true)
        }
        .accessibilityLabel(RequestCopy.acceptLabel(request.name))
        .accessibilityIdentifier("request-accept")
    }

    // MARK: Decide

    private func decide(_ kind: RequestSwipe.Decision, _ request: PendingRequest) {
        guard !busy else { return }
        busy = true
        status = ""
        dragging = false
        leaving = kind
        if kind == .accept { Haptics.success() } else { Haptics.tap() }
        let wait: Duration = reduced ? .zero : .milliseconds(220)
        Task { @MainActor in
            defer { busy = false }
            do {
                if kind == .reject {
                    try? await Task.sleep(for: wait)
                    hidden.append(request.id)
                    try await model.rejectRequest(request)
                    status = RequestCopy.rejected(request.name)
                } else {
                    try await model.acceptRequest(request)
                    try? await Task.sleep(for: wait)
                    hidden.append(request.id)
                    status = RequestCopy.connected(request.name)
                    model.openAccepted(request, reduced: reduced)
                }
                AccessibilityNotification.Announcement(status).post()
            } catch {
                hidden.removeAll { $0 == request.id }
                leaving = nil
                dx = 0
                status = CoreErrors.message(error, fallback: "That didn’t work. Try again.")
            }
        }
    }
}
