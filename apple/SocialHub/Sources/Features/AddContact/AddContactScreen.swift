// Add contact: the full-screen task flow (no top bar or tab bar). Scanner (camera QR, NFC,
// QR from a photo, username/link search) → contact form (rising from the bottom sheet, or
// sliding in after a scan) → saved contact profile in People. A SocialHub profile found by
// scan or search opens a connection-request confirmation instead.
//
// View changes move like the web: a scanned account slides the form in from the right over
// the scanner; "Swipe up" raises the form from the sheet; "Back" lets the form sink down or
// slide out right; with Reduce Motion everything crossfades.
//
// Web counterparts: frontend/src/lib/pages/AddContactPage.tsx, AddContactPage.css,
// docs/specs (add contact flow)
import SwiftUI
import SocialHubKit

struct AddContactScreen: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var theme
    @Environment(\.reducedMotion) var reduced

    enum Mode: Equatable { case scan, form, confirm, requested }

    /// How the next view change moves (web `ViewMotion`).
    struct ViewMotion: Equatable {
        enum Enter: Equatable { case right, fade, none, up(CGFloat) }
        enum Exit: Equatable { case stay, right, down, fade, none }
        var enter: Enter
        var exit: Exit
    }

    @State var mode: Mode = .scan
    @State var draft: ContactDraft?
    @State var editingId: String?
    @State var pendingPhoto: Data?
    @State var scanPlatform: TypedPlatform?
    @State var focusName = false
    @State var query = ""
    @State var entryError = ""
    @State var message = ""
    @State var candidate: Person?
    /// The live connection token of a scanned QR (nothing is sent before "Send").
    @State var scannedToken: String?
    @State var sendingRequest = false
    @State var cameraStatus: CameraStatus = .starting
    @State var cameraAttempt = 0
    @State var motion = ViewMotion(enter: .fade, exit: .none)
    @State var leaving = false
    @State var sheetOffset: CGFloat = 0
    @State var prepared = false
    @State var importingSignal = false
    @State private var recoveringContacts = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            theme.page.ignoresSafeArea()
            if recoveringContacts {
                ContactRecoveryView { model.closeAddContact(reduced: reduced) }
            } else if importingSignal {
                SignalImportView { importingSignal = false }
            } else {
                currentView
                .id(viewKey)
                .transition(viewTransition)
                .zIndex(leaving && exitsOnTop ? 2 : 1)
                backPill
                    .zIndex(8)
            }
        }
        .onAppear(perform: prepare)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("add-contact")
    }

    // MARK: Views

    var viewKey: String {
        switch mode {
        case .form where draft != nil: "form"
        case .confirm where candidate != nil: "confirm"
        case .requested where candidate != nil: "requested"
        default: "scan"
        }
    }

    @ViewBuilder
    private var currentView: some View {
        switch viewKey {
        case "form":
            ContactFormView(
                draft: Binding(get: { draft ?? ContactDraft() }, set: { draft = $0 }),
                pendingPhoto: $pendingPhoto,
                editingId: editingId,
                focusName: focusName,
                onAddPlatform: addPlatform,
                onSave: save,
                onCancel: cancelForm,
                onOpenContact: { id in model.closeAddContact(reduced: reduced, showing: id) }
            )
        case "confirm":
            if let candidate {
                ConfirmConnectionView(person: candidate, onBack: backToScan, onSend: confirmRequest,
                                      onViewProfile: { model.openPersonFromAddContact(candidate.id, reduced: reduced) })
            }
        case "requested":
            if let candidate {
                ConnectionRequestedView(person: candidate,
                                        onPeople: { model.closeAddContact(reduced: reduced) },
                                        onAnother: addAnother)
            }
        default:
            scanner
        }
    }

    private var exitsOnTop: Bool { motion.exit == .right || motion.exit == .down }

    private var viewTransition: AnyTransition {
        if reduced { return .opacity }
        let insertion: AnyTransition
        switch motion.enter {
        case .right: insertion = .move(edge: .trailing)
        case .fade: insertion = .opacity
        case .none: insertion = .stay
        case .up(let distance): insertion = .offset(y: max(0, distance))
        }
        let removal: AnyTransition
        switch motion.exit {
        case .stay, .none: removal = .stay
        case .right: removal = .move(edge: .trailing)
        case .down: removal = .move(edge: .bottom)
        case .fade: removal = .opacity
        }
        return .asymmetric(insertion: insertion, removal: removal)
    }

    /// Set the motion first (so the outgoing view renders with it), then change the view.
    func changeView(_ next: ViewMotion, drag: Bool = false, _ change: @escaping () -> Void) {
        motion = next
        leaving = true
        let animation: Animation = reduced ? Motion.fade : (drag ? Motion.easeOut : Motion.page)
        DispatchQueue.main.async {
            withAnimation(animation) {
                leaving = false
                change()
            }
        }
    }

    // MARK: Back pill

    private var backAction: (label: String, run: () -> Void)? {
        if mode == .form && draft != nil && editingId == nil { return ("Back to scanner", formToScan) }
        if mode == .scan && scanPlatform != nil && draft != nil { return ("Back to the contact form", platformScanToForm) }
        return nil
    }

    @ViewBuilder
    private var backPill: some View {
        if let back = backAction {
            let live = mode == .scan && cameraStatus == .live
            Button(action: back.run) {
                HStack(spacing: 7.2) {
                    IconView(.back, width: 11, height: 20)
                    Text("Back").font(.lexend(14, .bold))
                }
                .foregroundStyle(live ? Color.white : theme.muted)
                .padding(.leading, 9.6).padding(.trailing, 13.6)
                .frame(minHeight: 40)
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
        if AddContactLaunch.shared.importSignal {
            AddContactLaunch.shared.importSignal = false
            importingSignal = true
        }
        if let id = AddContactLaunch.shared.editId {
            AddContactLaunch.shared.editId = nil
            if let contact = model.savedContact(id) {
                editingId = id
                draft = ContactDraft(contact: contact)
                mode = .form
            }
        }
    }

    /// A scanned/pasted/typed account: start or extend the draft and show the form.
    @discardableResult
    func accept(_ parsed: ParsedContactLink, via: String) -> Bool {
        if let current = draft, current.accounts.contains(where: { ContactLinks.sameAccount($0, parsed) }) {
            message = "This \(parsed.platform.displayName) account is already linked."
            return false
        }
        var next = draft ?? ContactDraft()
        next.accounts.append(parsed.linkedAccount(id: UUID().uuidString.lowercased(), addedAt: ContactBook.isoNow(), via: via))
        let nameEmpty = next.name.trimmingCharacters(in: .whitespaces).isEmpty
        Haptics.success()
        changeView(ViewMotion(enter: .right, exit: .stay)) {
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

    func select(_ person: Person) {
        changeView(ViewMotion(enter: .right, exit: .stay)) {
            candidate = person
            mode = .confirm
            message = ""
        }
    }

    /// Decoded QR/NFC text: a SocialHub profile opens the connection request, anything else links an account.
    @discardableResult
    func scanned(_ text: String, via: String) -> Bool {
        guard mode == .scan else { return false }
        if model.guest.isLive {
            // A live connection QR: the existing "confirm you are connecting" screen first.
            if scanPlatform == nil, let code = ConnectionQR.parse(text) {
                scannedToken = code.token
                select(.live(id: "scanned", name: code.username.isEmpty ? "Someone nearby" : code.username, handle: code.username))
                return true
            }
        } else if let person = ContactInputClassifier.socialHubPerson(text, people: model.searchablePeople) {
            select(person)
            return true
        }
        guard let parsed = ContactLinks.parse(text) else { return false }
        return accept(parsed, via: via)
    }

    func chooseTyped(_ platform: TypedPlatform) {
        switch ContactLinks.typedAccount(platform, query) {
        case .error(let text): entryError = text
        case .account(let parsed): accept(parsed, via: "typed")
        }
    }

    /// Open the form rising from the sheet's position (`released` after a drag).
    func openForm(from sheetTop: CGFloat, released: Bool) {
        let needsDraft = draft == nil
        changeView(ViewMotion(enter: .up(sheetTop), exit: .stay), drag: released) {
            scanPlatform = nil
            query = ""
            entryError = ""
            message = ""
            if needsDraft {
                draft = ContactDraft()
                focusName = true
            } else {
                focusName = false
            }
            sheetOffset = 0
            mode = .form
        }
    }

    private func addPlatform(_ platform: TypedPlatform) {
        changeView(ViewMotion(enter: .right, exit: .stay)) {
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
        }
        let wasEditing = editingId != nil
        let saved = model.saveContact(current, id: editingId)
        Haptics.success()
        model.notify(wasEditing ? "Contact updated on this device." : "Contact saved on this device.")
        model.showSavedContact(saved.id)
    }

    /// "Close": leave the create flow (an edit returns to the saved contact).
    func cancelForm() {
        model.closeAddContact(reduced: reduced, showing: editingId)
    }

    private func backToScan() {
        changeView(ViewMotion(enter: .none, exit: .right)) {
            mode = .scan
            candidate = nil
            scannedToken = nil
        }
    }

    /// "Back": to the scan screen, keeping the form state.
    private func formToScan() {
        changeView(ViewMotion(enter: .none, exit: .down)) {
            scanPlatform = nil
            focusName = false
            mode = .scan
        }
    }

    /// "Back" while scanning another platform: to the form (reverse of the slide-in).
    private func platformScanToForm() {
        changeView(ViewMotion(enter: .none, exit: .right)) {
            scanPlatform = nil
            query = ""
            entryError = ""
            message = ""
            focusName = false
            mode = .form
        }
    }

    private func confirmRequest() {
        guard let candidate else { return }
        if let token = scannedToken, let live = model.guest.live {
            guard !sendingRequest else { return }
            sendingRequest = true
            Task {
                defer { sendingRequest = false }
                do {
                    // Asks for the username and consent first when needed (web connectDevice).
                    let result = try await live.scan(token)
                    scannedToken = nil
                    if candidate.handle.isEmpty { self.candidate?.name = result.name }
                    Haptics.success()
                    changeView(ViewMotion(enter: .fade, exit: .fade)) { mode = .requested }
                } catch {
                    guard CoreErrors.code(error) != CoreError.profileRequired.code else { return }
                    model.notify(CoreErrors.scanMessage(error))
                }
            }
            return
        }
        guard model.guest.hasProfile || !model.guest.active else {
            model.guest.require(.connect) { confirmRequest() }
            return
        }
        model.requestConnection(with: candidate.id)
        model.notify("Connection request sent in this demo.")
        changeView(ViewMotion(enter: .fade, exit: .fade)) { mode = .requested }
    }

    private func addAnother() {
        changeView(ViewMotion(enter: .fade, exit: .fade)) {
            mode = .scan
            query = ""
            candidate = nil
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
