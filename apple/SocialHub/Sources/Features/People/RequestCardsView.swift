// The request stack at the top of People (docs/specs/invite-links.md, docs/specs/message-requests.md):
// message requests and "says you've met" share one stack (PeopleRequestsView.swift), one square
// card at a time in the People card style, with the private name and photo they sent with the
// request (else their generated avatar) and how they asked. Reject (X, left) and "We've met"
// (green check, right) sit outside the card; the card can also be dragged right (accept) or left
// (reject) with a slight tilt (at most 14°) and a "We've met" / "Reject" stamp, springing back
// otherwise. With the card focused (keyboard on iPad and Mac) ← rejects and → accepts; VoiceOver
// has both as actions. The next requests peek out under the card (like the in-app banner stack) and
// "1 of N" sits below; a "…" button on the card opens Report and Block, offered once more right
// after a reject. Accept opens "where you met"; reject is silent
// ("Rejected <name>. You can undo this in Settings."). Haptics on accept and reject are native
// extras. Reduce Motion: no fly-out, the card just changes.
//
// Each card's words come from a `RequestCardsCopy` (web `RequestCardsCopy`, MEET_COPY / MESSAGE_COPY);
// a message request adds its first message under the card, a meet request where and when.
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

/// One card of the People request stack (Kit PeopleRequestItem): a message request or a
/// "says you've met" request.
extension PeopleRequestItem: RequestCardItem {
    var personId: String {
        switch self {
        case .message(let request): request.personId
        case .meet(let request): request.personId
        }
    }
    var name: String {
        switch self {
        case .message(let request): request.name
        case .meet(let request): request.name
        }
    }
    var avatar: String {
        switch self {
        case .message(let request): request.avatar
        case .meet(let request): request.avatar
        }
    }
    var photo: Data? {
        if case .meet(let request) = self { return request.photo }
        return nil
    }
}

struct RequestCardsCopy<Item: RequestCardItem> {
    var id: String
    var title: String
    var detail: (Item) -> String
    var label: (Item) -> String
    var hint: String
    var accept: String
    var acceptLabel: (Item) -> String
    var rejectLabel: (Item) -> String
    var rejectStamp: String
    var rejectHint: String
    var accepted: (Item) -> String
    var rejected: (Item) -> String
    /// Refined design: the heading's round icon and the sign on the accept button.
    var icon: LucideIcon = .messageCircle
    var acceptIcon: LucideIcon = .check
}

extension RequestCardsCopy where Item == PeopleRequestItem {
    /// "Says you've met" (web MEET_COPY).
    static var meet: RequestCardsCopy<PeopleRequestItem> {
        RequestCardsCopy(id: "request", title: RequestCopy.title,
                         detail: { if case .meet(let request) = $0 { RequestCopy.via(request.via) } else { "" } },
                         label: { if case .meet(let request) = $0 { RequestCopy.cardLabel(request) } else { $0.name } },
                         hint: L10n.Requests.meetSwipeHint,
                         accept: L10n.Requests.meetAccept, acceptLabel: { RequestCopy.acceptLabel($0.name) },
                         rejectLabel: { RequestCopy.rejectLabel($0.name) }, rejectStamp: L10n.Requests.rejectStamp,
                         rejectHint: L10n.Requests.mrDeclineHint,
                         accepted: { RequestCopy.connected($0.name) }, rejected: { RequestCopy.rejected($0.name) },
                         icon: .heartHandshake)
    }

    /// "Wants to message you" (web MESSAGE_COPY).
    static var message: RequestCardsCopy<PeopleRequestItem> {
        RequestCardsCopy(id: "message-request", title: MessageRequestCopy.title,
                         detail: { if case .message(let request) = $0 { MessageRequestCopy.detail(request) } else { "" } },
                         label: { MessageRequestCopy.cardLabel($0.name) }, hint: L10n.Requests.mrSwipeHint,
                         accept: MessageRequestCopy.accept, acceptLabel: { MessageRequestCopy.acceptLabel($0.name) },
                         rejectLabel: { MessageRequestCopy.declineLabel($0.name) }, rejectStamp: MessageRequestCopy.rejectStamp,
                         rejectHint: MessageRequestCopy.declineHint,
                         accepted: { MessageRequestCopy.accepted($0.name) }, rejected: { MessageRequestCopy.declined($0.name) },
                         icon: .mail, acceptIcon: .reply)
    }

    static func of(_ item: PeopleRequestItem) -> RequestCardsCopy<PeopleRequestItem> {
        item.kind == .message ? .message : .meet
    }
}

/// A "…" menu entry on a request card.
struct RequestMenuItem: Identifiable {
    let id: String
    let title: String
    let icon: MenuActionIcon
    var danger = false
    let run: () -> Void
}

/// The request stack at the top of People (web RequestCards.tsx): one square card at a time, the
/// others peeking behind it like the in-app banner stack, "1 of N" under it, ✕/✓ outside the card,
/// swipe left/right, a "…" menu (Report, Block) on the card and a Block/Report follow-up after a
/// reject.
struct RequestCardsView<Item: RequestCardItem, Detail: View, FollowUp: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    let requests: [Item]
    /// The column width the stage can use (the card shrinks on narrow phones).
    let availableWidth: CGFloat
    /// The words of each card; one stack holds message requests and "says you've met".
    let copyOf: (Item) -> RequestCardsCopy<Item>
    /// The whole stack's name for VoiceOver.
    var label: String?
    /// Accept: the full action (connect, or open the chat); `afterAccept` runs once the card left.
    let accept: @MainActor (AppModel, Item, Bool) async throws -> Void
    let afterAccept: (@MainActor (AppModel, Item, Bool) -> Void)?
    /// Silent reject / decline: nothing is sent to them; Settings lists it to undo.
    let reject: @MainActor (AppModel, Item) async throws -> Void
    /// The card's "…" menu (Report, Block); the closure passed in takes the card off the stack.
    let menu: ((Item, @escaping () -> Void) -> [RequestMenuItem])?
    /// Under the card: a message request's first message, or where and when you met.
    let detail: (Item) -> Detail
    /// Right after a reject, in place of the status line: Block or Report them too.
    let followUp: (Item, @escaping () -> Void) -> FollowUp

    init(requests: [Item], availableWidth: CGFloat, copy: @escaping (Item) -> RequestCardsCopy<Item>, label: String? = nil,
         accept: @escaping @MainActor (AppModel, Item, Bool) async throws -> Void,
         afterAccept: (@MainActor (AppModel, Item, Bool) -> Void)? = nil,
         reject: @escaping @MainActor (AppModel, Item) async throws -> Void,
         menu: ((Item, @escaping () -> Void) -> [RequestMenuItem])? = nil,
         @ViewBuilder detail: @escaping (Item) -> Detail,
         @ViewBuilder followUp: @escaping (Item, @escaping () -> Void) -> FollowUp) {
        self.requests = requests; self.availableWidth = availableWidth; self.copyOf = copy; self.label = label
        self.accept = accept; self.afterAccept = afterAccept; self.reject = reject; self.menu = menu
        self.detail = detail; self.followUp = followUp
    }

    @State private var hidden: [String] = []
    @State private var busy = false
    @State private var status = ""
    @State private var dx: CGFloat = 0
    @State private var dragging = false
    @State private var leaving: RequestSwipe.Decision?
    /// The request just rejected, while its Block/Report follow-up shows.
    @State private var rejected: Item?
    @State private var menuOpen = false
    /// The next card moves forward from the pile.
    @State private var arriving = false
    @FocusState private var cardFocused: Bool


    private var visible: [Item] { requests.filter { !hidden.contains($0.id) } }

    var body: some View {
        Group {
            if let current = visible.first {
                let copy = copyOf(current)
                if RefinedDesign.isOn { refined(current, copy) } else {
                VStack(spacing: 10) {
                    Text(copy.title)
                        .font(.lexend(16, .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("\(copy.id)-cards-title")
                    HStack(spacing: RequestCardsStyle.gap) {
                        rejectButton(current, copy)
                        pile(current, copy)
                        acceptButton(current, copy)
                    }
                    // Room for the peeking cards under the pile.
                    .padding(.bottom, 10 * CGFloat(min(max(visible.count - 1, 0), 2)))
                    .zIndex(1)
                    detail(current)
                    if let position = PeopleRequestStack.position(count: visible.count) {
                        Text(position)
                            .font(.lexend(12.8))
                            .monospacedDigit()
                            .foregroundStyle(theme.muted)
                            .padding(.top, 8)
                            .accessibilityLabel(PeopleRequestStack.positionLabel(count: visible.count))
                            .accessibilityIdentifier("request-position")
                    }
                    after
                }
                .padding(.top, 16)
                .padding(.bottom, 26)
                }
            } else if !status.isEmpty || rejected != nil {
                after.padding(.top, 12).padding(.bottom, 18)
            }
        }
        .frame(maxWidth: .infinity)
        .onChange(of: visible.first?.id) { previous, next in
            if next != nil {
                dx = 0
                leaving = nil
                menuOpen = false
                guard previous != nil, !reduced else { return }
                arriving = true
                withAnimation(.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.24)) { arriving = false }
                AccessibilityNotification.Announcement(PeopleRequestStack.positionLabel(count: visible.count)).post()
            }
        }
        .onChange(of: requests.map(\.id)) { _, ids in
            hidden.removeAll { !ids.contains($0) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label ?? "")
        .accessibilityIdentifier("request-stack")
    }

    @ViewBuilder private var after: some View {
        if let rejected {
            followUp(rejected) { withAnimation(Motion.fade) { self.rejected = nil } }
        } else {
            statusLine
        }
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

    // MARK: Refined design

    /// Heading with "1 of 3", then not now, the card and yes in one row.
    private func refined(_ current: Item, _ copy: RequestCardsCopy<Item>) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                RefinedSectionHeader(icon: copy.icon, title: copy.title)
                    .accessibilityIdentifier("\(copy.id)-cards-title")
                if let position = PeopleRequestStack.position(count: visible.count) {
                    Text(position).font(RefinedText.value).monospacedDigit().foregroundStyle(theme.muted)
                        .accessibilityLabel(PeopleRequestStack.positionLabel(count: visible.count))
                        .accessibilityIdentifier("request-position")
                }
            }
            HStack(spacing: 0) {
                choice(.x, caption: L10n.Profile.notNow, primary: false, label: copy.rejectLabel(current), hint: copy.rejectHint,
                       identifier: "\(copy.id)-reject") { decide(.reject, current) }
                Spacer(minLength: 0)
                pile(current, copy)
                Spacer(minLength: 0)
                choice(copy.acceptIcon, caption: copy.accept, primary: true, label: copy.acceptLabel(current), hint: "",
                       identifier: "\(copy.id)-accept") { decide(.accept, current) }
            }
            .frame(maxWidth: 390)
            .zIndex(1)
            detail(current)
            after
        }
        .padding(.bottom, 24)
    }

    private func choice(_ icon: LucideIcon, caption: String, primary: Bool, label: String, hint: String, identifier: String,
                        action: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            RefinedRoundButton(icon: icon, label: label, tone: primary ? .primary : .raised, size: RequestCardsStyle.buttonSize, iconSize: 26,
                               lineWidth: 2.4, identifier: identifier, action: action)
                .disabled(busy)
                .accessibilityHint(hint)
            Text(caption).font(RefinedText.small).foregroundStyle(theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
        // The words may be a little wider than the button's column.
        .frame(width: 76)
        .padding(.horizontal, -6)
        .padding(.top, 24)
    }

    /// The next two cards look out above this one.
    private func refinedPeek(depth: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: depth == 1 ? 22 : 20, style: .continuous)
            .fill(Color.hex(depth == 1 ? 0x7a4f8f : 0x40619a))
            .opacity(depth == 1 ? 0.8 : 0.55)
            .frame(width: side - 28 * depth, height: 60)
            .frame(width: side, height: side + 24, alignment: .top)
            .offset(y: depth == 1 ? -1 : -12)
            .accessibilityHidden(true)
    }

    /// The word on the card comes up with the drag, not at a step.
    private func refinedStamp(_ icon: LucideIcon, _ text: String, _ kind: RequestSwipe.Decision) -> some View {
        let along = Double(kind == .accept ? dx : -dx) / 60
        return HStack(spacing: 6) {
            RefinedIcon(icon, size: 18, lineWidth: 2.6)
            Text(text).font(.lexend(15, .semibold)).lineLimit(1)
        }
        .foregroundStyle(kind == .accept ? theme.inverse : theme.ink)
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(Capsule().fill(kind == .accept ? theme.accent : theme.surfaceStrong))
        .padding(14)
        .opacity(leaving.map { $0 == kind ? 1 : 0 } ?? min(1, max(0, along)))
        .accessibilityHidden(true)
    }

    // MARK: Card

    private var side: CGFloat {
        if RefinedDesign.isOn { return min(availableWidth >= 700 ? 200 : 206, max(140, availableWidth - 136)) }
        return min(260, max(168, availableWidth - 2 * RequestCardsStyle.buttonSize - 2 * RequestCardsStyle.gap - 40))
    }

    /// The card with the next requests peeking out under it (web .request-peek), and its "…" menu.
    private func pile(_ request: Item, _ copy: RequestCardsCopy<Item>) -> some View {
        let count = visible.count
        return ZStack {
            if count > 2 { if RefinedDesign.isOn { refinedPeek(depth: 2) } else { peek(depth: 2) } }
            if count > 1 { if RefinedDesign.isOn { refinedPeek(depth: 1) } else { peek(depth: 1) } }
            card(request, copy)
                .padding(.top, RefinedDesign.isOn ? 24 : 0)
                .scaleEffect(arriving ? 0.94 : 1)
                .offset(y: arriving ? 10 : 0)
                .opacity(arriving ? 0.6 : 1)
        }
        .overlay(alignment: .topTrailing) {
            if menuOpen, let items = menu?(request, { hidden.append(request.id) }), !items.isEmpty {
                PostActionsMenu(items: items.map { PostMenuItem(id: $0.id, title: $0.title, icon: $0.icon, danger: $0.danger) },
                                label: PeopleRequestStack.optionsLabel(request.name),
                                menuIdentifier: "request-menu", itemPrefix: "request-menu-") { chosen in
                    menuOpen = false
                    items.first { $0.id == chosen.id }?.run()
                }
                .frame(width: PostActionsMenu.width)
                .offset(x: 8, y: RefinedDesign.isOn ? 76 : 52)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }
        }
        .zIndex(2)
    }

    private func peek(depth: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(theme.surfaceSoft)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            .frame(width: side - 24 * depth, height: side)
            .offset(y: 10 * depth)
            .accessibilityHidden(true)
    }

    private func optionsButton(_ request: Item) -> some View {
        Button {
            withAnimation(reduced ? Motion.fade : .spring(response: 0.25, dampingFraction: 0.85)) { menuOpen.toggle() }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.hex(0x171717, alpha: 0xa6)))
                .shadow(color: theme.buttonShadow, radius: 4, x: 0, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .padding(8)
        .accessibilityLabel(PeopleRequestStack.optionsLabel(request.name))
        .accessibilityIdentifier("request-options")
    }

    private func card(_ request: Item, _ copy: RequestCardsCopy<Item>) -> some View {
        let offset: CGFloat = leaving == .accept ? RequestSwipe.exitOffset : leaving == .reject ? -RequestSwipe.exitOffset : dx
        let lean = leaving ?? RequestSwipe.lean(offset: Double(dx))
        return ZStack(alignment: .bottomLeading) {
            photo(request)
                .frame(width: side, height: side)
                .clipped()
            LinearGradient(stops: [.init(color: .clear, location: RefinedDesign.isOn ? 0.45 : 0.4),
                                   .init(color: RefinedDesign.isOn ? .black.opacity(0.6) : RequestCardsStyle.shade, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(request.name)
                    .font(RefinedDesign.isOn ? .lexend(20, .semibold) : .lexend(18.4, .bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(copy.detail(request))
                    .font(.lexend(RefinedDesign.isOn ? 13 : 12))
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            .foregroundStyle(Color.white)
            .shadow(color: RefinedDesign.isOn ? .clear : .black.opacity(0.53), radius: 1.5, x: 0, y: 1)
            .padding(.horizontal, RefinedDesign.isOn ? 16 : 12)
            .padding(.bottom, RefinedDesign.isOn ? 14 : 10)
        }
        .overlay(alignment: .topLeading) {
            if RefinedDesign.isOn {
                refinedStamp(copy.acceptIcon, copy.accept, .accept)
            } else {
                stamp(copy.accept, color: theme.success, angle: -10)
                    .padding(.leading, 12).padding(.top, 52)
                    .opacity(lean == .accept ? 1 : 0)
            }
        }
        .overlay(alignment: .topTrailing) {
            if RefinedDesign.isOn {
                refinedStamp(.x, L10n.Profile.notNow, .reject)
            } else {
                stamp(copy.rejectStamp, color: RequestCardsStyle.rejectRed, angle: 10)
                    .padding(.trailing, 12).padding(.top, 52)
                    .opacity(lean == .reject ? 1 : 0)
            }
        }
        .frame(width: side, height: side)
        .background(theme.surfaceStrong)
        .clipShape(RoundedRectangle(cornerRadius: RefinedDesign.isOn ? RefinedTokens.radius : 14, style: .continuous))
        .shadow(color: RefinedDesign.isOn ? .clear : theme.shadow, radius: 9, x: 0, y: 5)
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
        .overlay(alignment: .topTrailing) {
            if menu != nil && leaving == nil && dx == 0 { optionsButton(request) }
        }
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

    private func rejectButton(_ request: Item, _ copy: RequestCardsCopy<Item>) -> some View {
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

    private func acceptButton(_ request: Item, _ copy: RequestCardsCopy<Item>) -> some View {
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
        rejected = nil
        menuOpen = false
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
                    status = copyOf(request).rejected(request)
                    rejected = request
                } else {
                    try await accept(model, request, reduced)
                    try? await Task.sleep(for: wait)
                    hidden.append(request.id)
                    status = copyOf(request).accepted(request)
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
