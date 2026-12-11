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
// The same stack serves message requests ("Wants to message you", MessageRequestCardsView.swift):
// the words come from a `RequestCardsCopy` (web `RequestCardsCopy`, MEET_COPY / MESSAGE_COPY),
// and a message request adds its first message under the card and Report / Block below.
//
// Web counterparts: frontend/src/lib/components/RequestCards.tsx, RequestCards.css,
// frontend/src/lib/pages/PeoplePage.tsx (acceptRequest, rejectRequest)
import SwiftUI
import SocialHubKit

/// Sizes and colours of the request stage (a generic view can't hold static stored properties).
enum RequestCardsStyle {
    static let buttonSize: CGFloat = 56
    static let gap: CGFloat = 14
    static let shade = Color.hex(0x171717, alpha: 0xb3)
    static let rejectRed = Color.hex(0xa52a2a)
    static let leave = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.22)
}

/// What a stack of request cards needs of each request (web `RequestCardItem`).
protocol RequestCardItem: Identifiable where ID == String {
    var id: String { get }
    var personId: String { get }
    var name: String { get }
    var avatar: String { get }
    /// The private photo sent with a connection request; nil shows `avatar`.
    var photo: Data? { get }
}

extension PendingRequest: RequestCardItem {}
extension MessageRequest: RequestCardItem {
    var photo: Data? { nil }
}

/// The words and accessibility identifiers of one kind of request stack (web `RequestCardsCopy`).
struct RequestCardsCopy<Item: RequestCardItem> {
    /// Identifier prefix: `<id>-cards`, `<id>-card`, `<id>-accept`, `<id>-reject`, `<id>-more`, `<id>-status`.
    var id: String
    var title: String
    /// The line under the name on the card.
    var detail: (Item) -> String
    var label: (Item) -> String
    var hint: String
    /// The accept stamp and the caption under the check.
    var accept: String
    var acceptLabel: (Item) -> String
    var rejectLabel: (Item) -> String
    var rejectStamp: String
    var rejectHint: String
    var accepted: (Item) -> String
    var rejected: (Item) -> String
}

extension RequestCardsCopy where Item == PendingRequest {
    /// "These people say you've met" (web MEET_COPY).
    static var meet: RequestCardsCopy<PendingRequest> {
        RequestCardsCopy(id: "request", title: RequestCopy.title, detail: { RequestCopy.via($0.via) },
                         label: { RequestCopy.cardLabel($0) }, hint: L10n.Requests.meetSwipeHint,
                         accept: L10n.Requests.meetAccept, acceptLabel: { RequestCopy.acceptLabel($0.name) },
                         rejectLabel: { RequestCopy.rejectLabel($0.name) }, rejectStamp: L10n.Requests.rejectStamp,
                         rejectHint: L10n.Requests.mrDeclineHint,
                         accepted: { RequestCopy.connected($0.name) }, rejected: { RequestCopy.rejected($0.name) })
    }
}

extension RequestCardsCopy where Item == MessageRequest {
    /// "Wants to message you" (web MESSAGE_COPY).
    static var message: RequestCardsCopy<MessageRequest> {
        RequestCardsCopy(id: "message-request", title: MessageRequestCopy.title, detail: { MessageRequestCopy.detail($0) },
                         label: { MessageRequestCopy.cardLabel($0.name) }, hint: L10n.Requests.mrSwipeHint,
                         accept: MessageRequestCopy.accept, acceptLabel: { MessageRequestCopy.acceptLabel($0.name) },
                         rejectLabel: { MessageRequestCopy.declineLabel($0.name) }, rejectStamp: MessageRequestCopy.rejectStamp,
                         rejectHint: MessageRequestCopy.declineHint,
                         accepted: { MessageRequestCopy.accepted($0.name) }, rejected: { MessageRequestCopy.declined($0.name) })
    }
}

extension RequestCardsView where Item == PendingRequest, Detail == EmptyView, Footer == EmptyView {
    /// "These people say you've met": accept opens "where you met" (web PeoplePage RequestCards).
    init(requests: [PendingRequest], availableWidth: CGFloat) {
        self.init(requests: requests, availableWidth: availableWidth, copy: .meet,
                  accept: { model, request, _ in try await model.acceptRequest(request) },
                  afterAccept: { model, request, reduced in model.openAccepted(request, reduced: reduced) },
                  reject: { model, request in try await model.rejectRequest(request) },
                  detail: { _ in EmptyView() }, footer: { _, _ in EmptyView() })
    }
}

struct RequestCardsView<Item: RequestCardItem, Detail: View, Footer: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    let requests: [Item]
    /// The column width the stage can use (the card shrinks on narrow phones).
    let availableWidth: CGFloat
    let copy: RequestCardsCopy<Item>
    /// Accept: the full action (connect, or open the chat); `afterAccept` runs once the card left.
    let accept: @MainActor (AppModel, Item, Bool) async throws -> Void
    let afterAccept: (@MainActor (AppModel, Item, Bool) -> Void)?
    /// Silent reject / decline: nothing is sent to them; Settings lists it to undo.
    let reject: @MainActor (AppModel, Item) async throws -> Void
    /// Under the card: a message request's first message.
    let detail: (Item) -> Detail
    /// Under the buttons: Report and Block (`hide` takes the card away).
    let footer: (Item, @escaping () -> Void) -> Footer

    init(requests: [Item], availableWidth: CGFloat, copy: RequestCardsCopy<Item>,
         accept: @escaping @MainActor (AppModel, Item, Bool) async throws -> Void,
         afterAccept: (@MainActor (AppModel, Item, Bool) -> Void)? = nil,
         reject: @escaping @MainActor (AppModel, Item) async throws -> Void,
         @ViewBuilder detail: @escaping (Item) -> Detail,
         @ViewBuilder footer: @escaping (Item, @escaping () -> Void) -> Footer) {
        self.requests = requests; self.availableWidth = availableWidth; self.copy = copy
        self.accept = accept; self.afterAccept = afterAccept; self.reject = reject
        self.detail = detail; self.footer = footer
    }

    @State private var hidden: [String] = []
    @State private var busy = false
    @State private var status = ""
    @State private var dx: CGFloat = 0
    @State private var dragging = false
    @State private var leaving: RequestSwipe.Decision?
    @FocusState private var cardFocused: Bool


    private var visible: [Item] { requests.filter { !hidden.contains($0.id) } }

    var body: some View {
        Group {
            if let current = visible.first {
                VStack(spacing: 10) {
                    Text(copy.title)
                        .font(.lexend(16, .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("\(copy.id)-cards-title")
                    HStack(spacing: RequestCardsStyle.gap) {
                        rejectButton(current)
                        card(current)
                        acceptButton(current)
                    }
                    detail(current)
                    footer(current) { hidden.append(current.id) }
                    if let more = RequestCopy.more(visible.count - 1) {
                        Text(more)
                            .font(.lexend(13.6))
                            .foregroundStyle(theme.muted)
                            .padding(.top, 4)
                            .accessibilityIdentifier("\(copy.id)-more")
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
        .accessibilityIdentifier("\(copy.id)-cards")
    }

    @ViewBuilder private var statusLine: some View {
        if !status.isEmpty {
            Text(status)
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(copy.id)-status")
        }
    }

    // MARK: Card

    private var side: CGFloat {
        min(260, max(168, availableWidth - 2 * RequestCardsStyle.buttonSize - 2 * RequestCardsStyle.gap - 40))
    }

    private func card(_ request: Item) -> some View {
        let offset: CGFloat = leaving == .accept ? RequestSwipe.exitOffset : leaving == .reject ? -RequestSwipe.exitOffset : dx
        let lean = leaving ?? RequestSwipe.lean(offset: Double(dx))
        return ZStack(alignment: .bottomLeading) {
            photo(request)
                .frame(width: side, height: side)
                .clipped()
            LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: RequestCardsStyle.shade, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(request.name)
                    .font(.lexend(18.4, .bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(copy.detail(request))
                    .font(.lexend(12))
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            .foregroundStyle(Color.white)
            .shadow(color: .black.opacity(0.53), radius: 1.5, x: 0, y: 1)
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .overlay(alignment: .topLeading) {
            stamp(copy.accept, color: theme.success, angle: -10)
                .padding(.leading, 12).padding(.top, 14)
                .opacity(lean == .accept ? 1 : 0)
        }
        .overlay(alignment: .topTrailing) {
            stamp(copy.rejectStamp, color: RequestCardsStyle.rejectRed, angle: 10)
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
        .animation(dragging ? nil : (reduced ? Motion.fade : RequestCardsStyle.leave), value: offset)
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
        .accessibilityLabel(copy.label(request))
        .accessibilityHint(copy.hint)
        .accessibilityAction(named: Text(copy.accept)) { decide(.accept, request) }
        .accessibilityAction(named: Text(copy.rejectStamp)) { decide(.reject, request) }
        .accessibilityIdentifier("\(copy.id)-card")
    }

    @ViewBuilder private func photo(_ request: Item) -> some View {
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
    private func drag(_ request: Item) -> some Gesture {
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

    private func rejectButton(_ request: Item) -> some View {
        Button { decide(.reject, request) } label: {
            StrokeGlyph(path: "M6 6l12 12M18 6 6 18", size: 26, lineWidth: 2.4) // i18n-ignore: SVG path
                .foregroundStyle(theme.ink)
                .frame(width: RequestCardsStyle.buttonSize, height: RequestCardsStyle.buttonSize)
                .background(Circle().fill(theme.surface))
                .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: theme.buttonShadow, radius: 4, x: 0, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .accessibilityLabel(copy.rejectLabel(request))
        .accessibilityHint(copy.rejectHint)
        .accessibilityIdentifier("\(copy.id)-reject")
    }

    private func acceptButton(_ request: Item) -> some View {
        Button { decide(.accept, request) } label: {
            StrokeGlyph(path: "M5 12.5l4.5 4.5L19 7.5", size: 26, lineWidth: 2.6) // i18n-ignore: SVG path
                .foregroundStyle(Color.white)
                .frame(width: RequestCardsStyle.buttonSize, height: RequestCardsStyle.buttonSize)
                .background(Circle().fill(theme.success))
                .shadow(color: theme.buttonShadow, radius: 4, x: 0, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        // "We've met" under the check, outside the row's layout so both buttons stay level
        // with the card's middle.
        .overlay(alignment: .bottom) {
            Text(copy.accept)
                .font(.lexend(12, .semibold))
                .foregroundStyle(theme.success)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: RequestCardsStyle.buttonSize + RequestCardsStyle.gap)
                .alignmentGuide(.bottom) { $0[.top] - 6 }
                .accessibilityHidden(true)
        }
        .accessibilityLabel(copy.acceptLabel(request))
        .accessibilityIdentifier("\(copy.id)-accept")
    }

    // MARK: Decide

    private func decide(_ kind: RequestSwipe.Decision, _ request: Item) {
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
                    try await reject(model, request)
                    status = copy.rejected(request)
                } else {
                    try await accept(model, request, reduced)
                    try? await Task.sleep(for: wait)
                    hidden.append(request.id)
                    status = copy.accepted(request)
                    afterAccept?(model, request, reduced)
                }
                AccessibilityNotification.Announcement(status).post()
            } catch {
                hidden.removeAll { $0 == request.id }
                leaving = nil
                dx = 0
                status = CoreErrors.message(error, fallback: L10n.Requests.failed)
            }
        }
    }
}
