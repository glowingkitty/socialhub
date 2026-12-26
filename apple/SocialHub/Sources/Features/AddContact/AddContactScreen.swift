// Add contact is presented in a blurred bottom sheet. The plus on People opens the
// scanner (camera QR, NFC, username/link search) → the contact form → the saved contact's
// profile in People. A scanned SocialHub QR (or a person found by username) continues in the
// same contact form, prefilled from what they share in their private profile; "Save and send
// request" stores the contact privately and then sends the connection request.
//
// Scanner ↔ form: one progress value (SocialHubKit RevealFlow.swift) moves both views with the
// drag on the sheet (up) or the form's top band (down): the scanner's content lifts and fades,
// the sheet's big circle travels up into the form's header circle, the form rises and fades in.
// On release, a tap or after a scan it eases to the nearer end from wherever it is. The form is
// never remounted at the end, so its state stays. Other view changes move like before: a
// scanned account slides the form in from the right over the scanner; with Reduce Motion
// everything only fades.
//
// One navigation control: the back button at the top left, labelled with its destination
// ("‹ People" on the scanner, "‹ Scan" on the new-contact form, "‹ <name>" when editing,
// "‹ People" on "where you met" after accepting a request in People).
//
// Web counterparts: frontend/src/lib/pages/AddContactPage.tsx, AddContactPage.css,
// frontend/src/lib/reveal-flow.ts, frontend/src/lib/connection-qr.ts,
// frontend/src/lib/backend/contact-map.ts (sharedToDraft), docs/specs/private-profile.md,
// frontend/src/lib/accepted-contact.ts, docs/specs/invite-links.md
import SwiftUI
import SocialHubKit

struct AddContactScreen: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var theme
    @Environment(\.reducedMotion) var reduced
    /// A phone on its side: the scanner scrolls (AddContactScreen+Scanner, LandscapeLayout).
    @Environment(\.screenLayout) var screen
    var inSheet: Bool

    init(inSheet: Bool = false) { self.inSheet = inSheet }

    enum Mode: Equatable { case scan, form, requested }
    enum Layer: Equatable { case scanner, form }

    /// How the next non-drag view change moves (web `ViewMotion`).
    struct ViewMotion: Equatable {
        enum Enter: Equatable { case right, fade, none }
        enum Exit: Equatable { case stay, right, fade, none }
        var enter: Enter
        var exit: Exit
    }

    /// A scanned SocialHub QR or a found person: the request is sent when the contact is saved.
    struct PendingConnect: Equatable {
        var token: String?
        var personId: String?
        var name: String
    }

    @State var mode: Mode = .scan
    @State var draft: ContactDraft?
    @State var editingId: String?
    @State var pendingPhoto: Data?
    /// "Where did you meet?" got its default place for this draft (docs/specs/met-default.md).
    @State var metPrefilled = false
    @State var scanPlatform: TypedPlatform?
    @State var focusName = false
    @State var query = ""
    @State var entryError = ""
    @State var message = ""
    @State var candidate: Person?
    @State var pendingConnect: PendingConnect?
    /// The contact saved before a failed request (an expired code): a retry updates it.
    @State var savedId: String?
    /// The form is "where you met" after accepting a request in People (back returns there).
    @State var fromAccepted = false
    @State var prefilling = false
    @State var sendingRequest = false
    @State var cameraStatus: CameraStatus = .starting
    @State var cameraAttempt = 0
    @State var motion = ViewMotion(enter: .fade, exit: .none)
    @State var topLayer: Layer = .form
    @State var prepared = false
    @State var importingSignal = false
    @State private var recoveringContacts = false

    /// Scanner ↔ form progress (0 scanner, 1 form) while `transitioning`.
    @State var reveal: Double = 0
    @State var transitioning = false
    @State var dragStart: Double?
    /// The sheet read "Back to editing contact" when the transition started.
    @State var sheetBackToForm = false
    @State private var revealTask: Task<Void, Never>?
    @State private var formAtTop = true

    /// UI tests only: a released drag stays where it is (so intermediate positions can be read).
    static let holdsReveal = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        && ProcessInfo.processInfo.arguments.contains("-SHRevealHold")
    static let probesReveal = ProcessInfo.processInfo.arguments.contains("-SHUITest")

    var body: some View {
        if inSheet {
            BottomSheet(maxWidth: 704, close: { model.closeAddContact(reduced: reduced, showing: editingId) }) {
                screenContent.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            screenContent
        }
    }

    private var screenContent: some View {
        ZStack(alignment: .topLeading) {
            theme.page.ignoresSafeArea()
            if recoveringContacts {
                ContactRecoveryView { model.closeAddContact(reduced: reduced) }
            } else if importingSignal {
                SignalImportView { importingSignal = false }
            } else {
                Group {
                    if mode == .requested, let candidate {
                        ConnectionRequestedView(person: candidate, demo: !model.guest.isLive,
                                                onPeople: { model.closeAddContact(reduced: reduced) },
                                                onAnother: addAnother)
                    } else {
                        flow
                    }
                }
                .transition(.opacity)
                backPill
                    .zIndex(8)
            }
        }
        .onAppear(perform: prepare)
        .onDisappear { revealTask?.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("add-contact")
    }

    // MARK: Scanner and form

    /// The progress the views show now.
    var progress: Double { transitioning ? reveal : (mode == .form ? 1 : 0) }

    private var showsScanner: Bool { mode == .scan || transitioning }
    private var showsForm: Bool { (mode == .form || transitioning) && draft != nil }

    private var flow: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let layout = RevealFlow.layout(progress: progress, height: height, sheetTop: height - Self.sheetHeight,
                                           reduced: reduced)
            ZStack(alignment: .top) {
                if showsScanner {
                    scanner(transitioning ? layout : nil, panelHeight: height)
                        .transition(transition(for: .scanner))
                        .zIndex(topLayer == .scanner ? 2 : 1)
                }
                if showsForm {
                    formLayer(transitioning ? layout : nil, height: height)
                        .transition(transition(for: .form))
                        .zIndex(topLayer == .form ? 2 : 1)
                }
                if transitioning && dragStart == nil {
                    // Grab the moving views anywhere: the drag continues from where they are.
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(revealDrag(height: height))
                        .zIndex(3)
                }
                if Self.probesReveal {
                    Text(String(format: "%.2f", progress))
                        .font(.system(size: 2))
                        .opacity(0.02)
                        .frame(width: 2, height: 2)
                        .accessibilityIdentifier("reveal-progress")
                        .zIndex(4)
                }
            }
            .frame(width: proxy.size.width, height: height, alignment: .top)
        }
    }

    private func formLayer(_ layout: RevealFlow.Layout?, height: CGFloat) -> some View {
        ContactFormView(
            draft: Binding(get: { draft ?? ContactDraft() }, set: { draft = $0 }),
            pendingPhoto: $pendingPhoto,
            editingId: editingId,
            focusName: focusName && !transitioning,
            hidesHeaderCircle: layout?.formCircleHidden ?? false,
            revealing: layout != nil,
            submitLabel: pendingConnect != nil ? L10n.AddContact.saveAndSend : nil,
            autoLocate: pendingConnect != nil || fromAccepted,
            gatherings: PrivateProfile.gatheringPlaces(events: model.state.events, spaces: model.state.spaces, fixtures: model.fixtures),
            metPrefilled: $metPrefilled,
            onAddPlatform: addPlatform,
            onSave: save,
            onOpenContact: { id in model.closeAddContact(reduced: reduced, showing: id) },
            onAtTopChange: { formAtTop = $0 }
        )
        .overlay(alignment: .top) {
            // Only at the top: over a scrolled form the band swallowed taps on the fields under it.
            if editingId == nil, formAtTop {
                // The band above the photo circle: pull down to go back to the scanner.
                Color.clear
                    .frame(height: 88)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .gesture(revealDrag(height: height))
                    .accessibilityHidden(true)
            }
        }
        .offset(y: layout?.formOffset ?? 0)
        .opacity(layout?.formOpacity ?? 1)
    }

    private func transition(for layer: Layer) -> AnyTransition {
        if reduced { return .opacity }
        let onTop = layer == topLayer
        // The layer on top moves; the one under it stays until the move is done.
        if motion.exit == .right || motion.exit == .fade {
            guard onTop else { return .identity }
            return .asymmetric(insertion: .stay, removal: motion.exit == .right ? .move(edge: .trailing) : .opacity)
        }
        guard onTop else { return .stay }
        switch motion.enter {
        case .right: return .asymmetric(insertion: .move(edge: .trailing), removal: .stay)
        case .fade: return .asymmetric(insertion: .opacity, removal: .stay)
        case .none: return .identity
        }
    }

    /// A non-drag view change: set the motion first (so both layers render with it), then change.
    func changeView(_ next: ViewMotion, top: Layer, _ change: @escaping () -> Void) {
        endReveal()
        motion = next
        topLayer = top
        DispatchQueue.main.async {
            withAnimation(Motion.page(reduced: reduced)) { change() }
        }
    }

    // MARK: Transition

    /// Mount both views for a transition (the form needs a draft).
    func beginTransition() {
        revealTask?.cancel()
        revealTask = nil
        guard !transitioning else { return }
        reveal = mode == .form ? 1 : 0
        sheetBackToForm = draft != nil
        if draft == nil { draft = ContactDraft() }
        motion = ViewMotion(enter: .none, exit: .none)
        topLayer = .form
        transitioning = true
    }

    /// Ease to the scanner (0) or the form (1) from wherever the progress is now.
    func runReveal(to target: Double, velocity: Double = 0) {
        beginTransition()
        let run = RevealFlow.Animation(from: reveal, to: target, velocity: velocity, reduced: reduced)
        let clock = ContinuousClock()
        let start = clock.now
        revealTask = Task { @MainActor in
            while !Task.isCancelled {
                let elapsed = (clock.now - start) / .seconds(1)
                reveal = run.value(at: elapsed)
                if run.isFinished(at: elapsed) { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
            guard !Task.isCancelled else { return }
            finishReveal(at: target)
        }
    }

    private func finishReveal(at target: Double) {
        revealTask = nil
        reveal = target
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            transitioning = false
            dragStart = nil
            if target >= 1 {
                mode = .form
            } else {
                mode = .scan
                focusName = false
            }
        }
    }

    /// Any other view change ends a running transition first (no late overwrite).
    private func endReveal() {
        revealTask?.cancel()
        revealTask = nil
        transitioning = false
        dragStart = nil
    }

    /// Drag on the sheet (up), the form's top band (down) or the moving views: the progress
    /// follows the finger; release eases to the nearer end.
    func revealDrag(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                if dragStart == nil {
                    let start = progress
                    beginTransition()
                    dragStart = start
                }
                reveal = RevealFlow.dragProgress(start: dragStart ?? 0, dy: value.translation.height, height: height)
            }
            .onEnded { value in
                guard dragStart != nil else { return }
                dragStart = nil
                if Self.holdsReveal { return }
                let velocity = value.velocity.height / 1000
                runReveal(to: RevealFlow.releaseTarget(progress: reveal, velocity: velocity), velocity: abs(velocity))
            }
    }

    /// Tap on the sheet: the same transition, run by itself.
    func openFromSheet() {
        scanPlatform = nil
        query = ""
        entryError = ""
        message = ""
        if draft == nil { focusName = true }
        runReveal(to: 1)
    }

    // MARK: Back button

    private var back: (label: String, text: String, run: () -> Void) {
        if mode == .form, draft != nil, let editingId {
            let name = model.savedContact(editingId).map(ContactBook.displayName) ?? L10n.AddContact.fallbackName
            return (L10n.AddContact.backTo(name: name), ProfileInfo.firstName(name), cancelForm)
        }
        if mode == .form, draft != nil, fromAccepted {
            return (L10n.AddContact.backToPeople, L10n.Common.people, { model.closeAddContact(reduced: reduced) })
        }
        if mode == .form, draft != nil { return (L10n.AddContact.backToScanner, L10n.AddContact.backScan, formToScan) }
        if mode == .scan, scanPlatform != nil, draft != nil { return (L10n.AddContact.backToForm, L10n.AddContact.backContact, platformScanToForm) }
        return (L10n.AddContact.backToPeople, L10n.Common.people, { model.closeAddContact(reduced: reduced) })
    }

    @ViewBuilder
    private var backPill: some View {
        if !(mode == .requested && candidate != nil) {
            let back = back
            let live = mode == .scan && !transitioning && cameraStatus == .live
            Button(action: back.run) {
                HStack(spacing: 7.2) {
                    IconView(.back, width: 11, height: 20)
                    Text(back.text).font(.lexend(14, .bold)).lineLimit(1)
                }
                .foregroundStyle(live ? Color.white : theme.muted)
                .padding(.leading, 9.6).padding(.trailing, 13.6)
                .frame(minWidth: 44, minHeight: 44)
                .background(Capsule().fill(live ? Color.black.opacity(0.32) : theme.page.opacity(0.8)))
                .background(Capsule().fill(.ultraThinMaterial).opacity(live ? 0 : 1))
                .shadow(color: live ? .clear : Color.black.opacity(0.08), radius: 3, x: 0, y: 1)
            }
            .buttonStyle(.pressableFlat)
            .padding(.leading, 12).padding(.top, 12)
            .accessibilityLabel(back.label)
            .accessibilityIdentifier("task-back")
            .transition(.opacity)
        }
    }

    // MARK: Flow

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        if AddContactLaunch.shared.recoverContacts {
            AddContactLaunch.shared.recoverContacts = false
            recoveringContacts = true
        }
        // Just accepted a request: their private name and photo from the request, and the
        // profile link, in the form (web AddContactPage `accepted`).
        if let accepted = AddContactLaunch.shared.accepted {
            AddContactLaunch.shared.accepted = nil
            var next = ContactDraft()
            next.name = accepted.name
            next.accounts = [PrivateMessengers.profileLinkAccount(accepted.personId)]
            draft = next
            pendingPhoto = accepted.photo
            fromAccepted = true
            mode = .form
        }
        if let id = AddContactLaunch.shared.editId {
            AddContactLaunch.shared.editId = nil
            if let contact = model.savedContact(id) {
                editingId = id
                draft = ContactDraft(contact: contact)
                mode = .form
            }
        }
        if let handoff = AddContactLaunch.shared.handoff {
            AddContactLaunch.shared.handoff = nil
            take(handoff)
        }
    }

    private func take(_ handoff: AddHandoff) {
        switch handoff {
        case .form:
            draft = ContactDraft()
            focusName = true
            mode = .form
        case .importing: importingSignal = true
        case .code(let text, let via): scanned(text, via: via)
        case .account(let parsed, let via): accept(parsed, via: via)
        case .person(let person): select(person)
        }
    }

    /// A scanned/pasted/typed account: start or extend the draft and show the form.
    @discardableResult
    func accept(_ parsed: ParsedContactLink, via: String) -> Bool {
        if let current = draft, current.accounts.contains(where: { ContactLinks.sameAccount($0, parsed) }) {
            message = L10n.AddContact.alreadyLinked(platform: parsed.platform.displayName)
            return false
        }
        var next = draft ?? ContactDraft()
        next.accounts.append(parsed.linkedAccount(id: UUID().uuidString.lowercased(), addedAt: ContactBook.isoNow(), via: via))
        let nameEmpty = next.name.trimmingCharacters(in: .whitespaces).isEmpty
        Haptics.success()
        changeView(ViewMotion(enter: .right, exit: .stay), top: .form) {
            draft = next
            focusName = nameEmpty
            scanPlatform = nil
            query = ""
            entryError = ""
            message = ""
            mode = .form
        }
        return true
    }

    /// A SocialHub person found by username or a scanned profile link: the same prefilled
    /// contact form as a scanned QR.
    func select(_ person: Person) {
        guard !prefilling, !transitioning else { return }
        if model.guest.isLive {
            pendingConnect = nil
            var next = ContactDraft()
            next.name = person.name
            next.accounts = [PrivateMessengers.profileLinkAccount(person.id)]
            startPrefilled(PrivateProfile.Prefill(personId: person.id, name: person.name, draft: next))
        } else {
            prefill(from: person)
        }
    }

    /// Decoded QR/NFC text: a SocialHub profile continues in the prefilled form, anything else
    /// links an account.
    @discardableResult
    func scanned(_ text: String, via: String) -> Bool {
        guard mode == .scan, !transitioning, !prefilling else { return false }
        // A group's QR code opens its invite link (a member goes straight to the chat).
        if scanPlatform == nil, let url = URL(string: text), GroupInvites.parse(url) != nil {
            model.openPostURL(url)
            return true
        }
        if model.guest.isLive {
            if scanPlatform == nil, let code = ConnectionQR.parse(text) {
                model.openConnectionScan(code)
                return true
            }
        } else if let person = ContactInputClassifier.socialHubPerson(text, people: model.searchablePeople) {
            prefill(from: person)
            return true
        }
        guard let parsed = ContactLinks.parse(text) else { return false }
        return accept(parsed, via: via)
    }

    /// The fixtures demo: what a fixture person shares, as the scanned private profile.
    private func prefill(from person: Person) {
        let photo = DemoMediaMode.replaces(person.avatar) ? nil
            : AssetName.forWebPath(person.avatar).flatMap(PlatformImage.jpegData(ofAsset:)).flatMap(ContactPhotoImaging.prepared)
        pendingConnect = PendingConnect(personId: person.id, name: person.name)
        startPrefilled(PrivateProfile.fixturePrefill(person, photo: photo))
    }

    /// Start the form with a prefilled draft and run the transition up.
    private func startPrefilled(_ prefill: PrivateProfile.Prefill) {
        draft = prefill.draft
        metPrefilled = false
        pendingPhoto = prefill.photo
        savedId = nil
        focusName = false
        scanPlatform = nil
        query = ""
        entryError = ""
        message = ""
        Haptics.success()
        runReveal(to: 1)
    }

    func chooseTyped(_ platform: TypedPlatform) {
        switch ContactLinks.typedAccount(platform, query) {
        case .error(let text): entryError = text
        case .account(let parsed): accept(parsed, via: "typed")
        }
    }

    private func addPlatform(_ platform: TypedPlatform) {
        changeView(ViewMotion(enter: .right, exit: .stay), top: .scanner) {
            scanPlatform = platform
            query = ""
            entryError = ""
            message = ""
            mode = .scan
        }
    }

    private func save() {
        // A guest chooses a username and accepts the terms before the first contact is stored.
        guard editingId != nil || model.guest.hasProfile || !model.guest.active else {
            model.guest.require(.contact) { save() }
            return
        }
        guard var current = draft else { return }
        if let photo = pendingPhoto {
            current.photoId = ContactPhotoStore.shared.put(photo)
            pendingPhoto = nil
            draft?.photoId = current.photoId
        }
        let wasEditing = editingId != nil
        let saved = model.saveContact(current, id: editingId ?? savedId)
        Haptics.success()
        if let target = pendingConnect {
            savedId = saved.id
            sendConnection(target)
            return
        }
        model.notify(wasEditing ? L10n.AddContact.updatedDevice : L10n.AddContact.savedDevice)
        model.showSavedContact(saved.id)
    }

    /// After saving the prefilled contact: send the connection request as before.
    private func sendConnection(_ target: PendingConnect) {
        func done(_ name: String) {
            candidate = Person.live(id: target.personId ?? "scanned", name: name, handle: "")
            pendingConnect = nil
            savedId = nil
            endReveal()
            withAnimation(Motion.fade) { mode = .requested }
        }
        if let token = target.token, let live = model.guest.live {
            guard !sendingRequest else { return }
            sendingRequest = true
            Task { @MainActor in
                defer { sendingRequest = false }
                do {
                    // Asks for the username and consent first when needed (web connectDevice).
                    let result = try await live.scan(token)
                    Haptics.success()
                    done(target.personId == nil ? result.name : target.name)
                } catch {
                    let code = CoreErrors.code(error)
                    guard code != CoreError.profileRequired.code else { return }
                    let expired = code.contains("unavailable") || code.contains("expired")
                    model.notify(expired ? L10n.AddContact.qrExpiredSaved
                                 : CoreErrors.scanMessage(error))
                }
            }
            return
        }
        if let id = target.personId { model.requestConnection(with: id) }
        model.notify(L10n.AddContact.demoSavedAndSent)
        done(target.name)
    }

    /// Leave the edit for the saved contact (the back button while editing).
    func cancelForm() {
        model.closeAddContact(reduced: reduced, showing: editingId)
    }

    /// "‹ Scan": back to the scan screen with the same transition, keeping the form state.
    private func formToScan() {
        scanPlatform = nil
        message = ""
        runReveal(to: 0)
    }

    /// "‹ Contact" while scanning another platform: to the form (reverse of the slide-in).
    private func platformScanToForm() {
        changeView(ViewMotion(enter: .none, exit: .right), top: .scanner) {
            scanPlatform = nil
            query = ""
            entryError = ""
            message = ""
            focusName = false
            mode = .form
        }
    }

    private func addAnother() {
        endReveal()
        withAnimation(Motion.fade) {
            mode = .scan
            query = ""
            candidate = nil
            draft = nil
            metPrefilled = false
            pendingPhoto = nil
            focusName = false
        }
    }
}

/// Keeps an outgoing view in place (under the incoming one) for the whole animation.
private struct StayModifier: ViewModifier {
    var amount: Double
    func body(content: Content) -> some View { content.opacity(amount) }
}

extension AnyTransition {
    static var stay: AnyTransition {
        .modifier(active: StayModifier(amount: 0.999), identity: StayModifier(amount: 1))
    }
}
