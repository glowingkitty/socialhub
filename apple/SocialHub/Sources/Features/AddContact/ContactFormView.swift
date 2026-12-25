// The contact form: curved header, photo circle ("Capture a photo of you two"), linked
// accounts (Signal, Telegram, Instagram, WhatsApp + others), name, where you met,
// home address, phone, and the floating Save over a fade. The page scrolls as a whole; the
// curved top and the photo move off-screen and Save stays reachable. No Close button: the
// add-contact screen's back button leaves. After a scanned SocialHub QR the form arrives
// prefilled, Save reads "Save and send request", and "where you met" fills in from your
// position when location is already allowed (an event or space within 300 m first).
//
// Web counterparts: frontend/src/lib/components/ContactForm.tsx, ContactForm.css,
// frontend/src/lib/pages/AddContactPage.css (".form-layer" during the transition)
import SwiftUI
import SocialHubKit

struct ContactFormView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Binding var draft: ContactDraft
    /// A photo picked here, saved to the photo store on Save.
    @Binding var pendingPhoto: Data?
    var editingId: String?
    var focusName: Bool
    /// During the scanner ↔ form transition the sheet's circle stands in for the header circle.
    var hidesHeaderCircle = false
    /// During the transition the form is transparent while it fades in over the scanner.
    var revealing = false
    /// The save button's text (e.g. "Save and send request" after a SocialHub QR).
    var submitLabel: String? = nil
    /// After a scan: find where you met from your position right away (when location is granted).
    var autoLocate = false
    /// Events and spaces you might be at right now: preferred as "where you met" when close by.
    var gatherings: [GatheringPlace] = []
    /// The event or space a scanned connection code named (`MetDefault.parseHint`).
    var metHint: MetHint?
    /// The default place was already offered for this draft (a removed place stays removed).
    @Binding var metPrefilled: Bool
    let onAddPlatform: (TypedPlatform) -> Void
    let onSave: () -> Void
    let onOpenContact: (String) -> Void
    /// Whether the form is scrolled to its top.
    var onAtTopChange: (Bool) -> Void = { _ in }

    @State private var error = ""
    @State private var choosingPhoto = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ScrollView {
                // The scroll view runs under the status bar; the web layout starts below it.
                content(width: width, top: proxy.safeAreaInsets.top)
                    .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top <= 8 } action: { _, top in onAtTopChange(top) }
            .ignoresSafeArea(.container, edges: .top)
            // Save is pinned below the scrolling content (never over a field), above the home indicator.
            .safeAreaInset(edge: .bottom, spacing: 0) { saveArea }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("contact-form")
        }
        // Transparent while it fades in over the scanner (web `.form-layer form`).
        .background(theme.page.opacity(revealing ? 0 : 1).ignoresSafeArea())
        .task { await prefillMetPlace() }
        .onAppear {
            onAtTopChange(true)
            useTestFixturesIfAsked()
            if focusName {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { nameFocused = true }
            }
        }
        .onChange(of: focusName) { _, focus in
            if focus { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { nameFocused = true } }
        }
        .modifier(ImageCropUpload(choosing: $choosingPhoto, testPhoto: testCrop) { photo in
            pendingPhoto = photo
        })
    }

    private var editingContact: SavedContact? {
        editingId.flatMap { id in model.state.contacts.first { $0.id == id } }
    }

    private var testCrop: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-SHUITest") && arguments.contains("-SHTestContactCrop")
    }

    // MARK: Content

    private func content(width: CGFloat, top: CGFloat) -> some View {
        let fieldWidth = min(width - 62, 400)
        return ZStack(alignment: .top) {
            ZStack {
                Circle().fill(theme.accentSoft)
                if let saved = editingContact {
                    // The same background the profile shows (the contact's own, else the generated one).
                    ProfileBackgroundSurface(display: ProfileBackgrounds.display(id: ContactBook.person(saved).id, background: nil,
                                                                                contactPhotoId: saved.backgroundId),
                                             isHeader: true)
                        .frame(width: 587, height: 587)
                        .clipShape(Circle())
                        .accessibilityIdentifier("contact-form-background")
                }
            }
            .frame(width: 587, height: 587)
            .offset(y: RevealFlow.headerCircleTop)
            .frame(width: width, height: 163, alignment: .top)
            .opacity(hidesHeaderCircle ? 0 : 1)
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                photoPicker.padding(.top, 93)
                photoActions.padding(.top, 12)
                fields
                    .frame(width: max(0, fieldWidth))
                    .padding(.top, 31)
                    .padding(.bottom, 24)
            }
            .frame(width: width)
        }
        .padding(.top, top)
        .frame(width: width)
    }

    // MARK: Photo

    private var photoPicker: some View {
        let hasPhoto = pendingPhoto != nil || draft.photoId != nil
        return ZStack(alignment: .bottomLeading) {
            Button { choosingPhoto = true } label: {
                ZStack(alignment: .top) {
                    Circle().fill(theme.surfaceStrong)
                    if hasPhoto {
                        ContactPortrait(photoId: draft.photoId, name: draft.name, size: 170, pendingPhoto: pendingPhoto)
                    } else {
                        VStack(spacing: 11.2) {
                            UploadGlyph().foregroundStyle(theme.muted)
                            Text(L10n.AddContact.photoCapture)
                                .font(.lexend(14, .bold))
                                .foregroundStyle(theme.muted)
                                .multilineTextAlignment(.center)
                                .lineSpacing(1.5)
                        }
                        .padding(.top, 50)
                    }
                }
                .frame(width: 170, height: 170)
                .clipShape(Circle())
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.AddContact.photoInput)
            .accessibilityIdentifier("contact-photo")
        }
    }

    /// Change / add and remove: two labelled icon buttons under the portrait, never over it.
    private var photoActions: some View {
        let hasPhoto = pendingPhoto != nil || draft.photoId != nil
        return HStack(spacing: 10) {
            Button { choosingPhoto = true } label: {
                HStack(spacing: 6) {
                    ActionGlyph(path: ActionGlyph.camera, color: theme.accent, size: 18)
                    Text(hasPhoto ? L10n.AddContact.photoChange : L10n.AddContact.photoAdd).font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
                }
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(Capsule().fill(theme.accentSoft))
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("contact-photo-change")
            if hasPhoto {
                Button {
                    pendingPhoto = nil
                    draft.photoId = nil
                } label: {
                    HStack(spacing: 6) {
                        ActionGlyph(path: ActionGlyph.trash, color: Color.hex(0xc0392b), size: 18)
                        Text(L10n.AddContact.removePhoto).font(.lexend(14, .semibold)).foregroundStyle(Color.hex(0xc0392b))
                    }
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Capsule().fill(Color.hex(0xc0392b).opacity(0.14)))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.AddContact.removePhoto)
                .accessibilityIdentifier("contact-photo-remove")
            }
        }
    }

    /// UI tests only (with `-SHUITest`). The photo picker is OS UI and address search needs
    /// the network, so a new contact can start with fixtures that then save the normal way:
    /// `-SHTestContactPhoto` draws the same test image as the web, `-SHTestHomeAddress` sets a Berlin
    /// home address with coordinates (so the contact gets a People map pin).
    private func useTestFixturesIfAsked() {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-SHUITest"), editingId == nil else { return }
        if arguments.contains("-SHTestContactPhoto"), pendingPhoto == nil, draft.photoId == nil {
            pendingPhoto = ContactPhotoImaging.testJPEG()
        }
        if arguments.contains("-SHTestHomeAddress"), draft.homeAddress == nil {
            changeAddress(HomeAddress(label: "Torstraße 1, 10119 Berlin, Germany", street: "Torstraße", housenumber: "1", // i18n-ignore: UI test fixture
                                            postcode: "10119", city: "Berlin", country: "Germany",
                                            latitude: 52.5294, longitude: 13.4010, source: "search"))
        }
    }

    // MARK: Fields

    private var duplicate: SavedContact? { model.duplicateContact(for: draft, editing: editingId) }

    private func section<Content: View>(_ glyph: String, _ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(glyph: glyph, title: title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 14)
    }

    private var fields: some View {
        VStack(spacing: 8) {
            if let duplicate { notice(duplicate) }
            section(ActionGlyph.person, L10n.AddContact.formName) { nameField }
            // The same big tiles as the profile: the added ways, then the greyed ones with a "+",
            // the inline editor below; phone and email are tiles here too.
            section(ActionGlyph.chat, L10n.AddContact.formWays) {
                MessengerCirclesView(entries: PrivateMessengers.entries(draft), locks: false,
                                     addLabel: L10n.AddContact.a11yAddWayThem,
                                     onSave: { await saveWay($0) },
                                     onRemove: { entry in draft = PrivateMessengers.without(draft, entry.id) },
                                     opensLinks: false,
                                     tiles: true,
                                     onReorder: { draft = PrivateMessengers.withOrder(draft, $0) },
                                     phoneHint: draft.phone,
                                     editOnTap: true)
            }
            section(ActionGlyph.pin, L10n.AddContact.formMet) {
                PlacePicker(value: $draft.meetingPlace, fallback: placeFallback, autoLocate: autoLocate,
                            socialHub: MetSource(events: model.catalogEvents, spaces: model.catalogSpaces, fixtures: model.fixtures),
                            previousPlaces: model.state.contacts.compactMap(\.meetingPlace),
                            onChoose: changePlace)
                if let place = draft.meetingPlace {
                    MeetingDateField(value: Binding(get: { draft.meetingPlace?.date },
                                                    set: { draft.meetingPlace?.date = $0 }))
                        .id(place.name)
                }
            }
            section(ActionGlyph.home, L10n.AddContact.formHome) {
                HomeAddressField(value: draft.homeAddress, onChange: changeAddress, near: homeCityPoint)
            }
            // A birthday for this contact (private to you; the phone's contact card fills it on import).
            section(ActionGlyph.cake, L10n.AddContact.formBirthday) {
                HStack {
                    Text(L10n.AddContact.birthdayLabel).font(.lexend(15)).foregroundStyle(theme.muted)
                    Spacer(minLength: 8)
                    BirthdayFields(value: draft.birthday, onChange: { draft.birthday = $0 })
                    if draft.birthday != nil {
                        Button(L10n.Profile.birthdayRemove) { draft.birthday = nil }
                            .font(.lexend(14)).foregroundStyle(theme.accent)
                    }
                }
                .fieldBox()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("contact-birthday")
            }
            section(ActionGlyph.notes, L10n.AddContact.formNotes) {
                TextField(L10n.People.notes, text: Binding(get: { draft.notes ?? "" }, set: { draft.notes = $0 }),
                          prompt: fieldPrompt(L10n.People.notes, theme), axis: .vertical)
                    .lineLimit(3...8)
                    .fieldBox()
                    .accessibilityIdentifier("contact-notes")
            }
            Text(L10n.AddContact.formNoteDevice)
                .font(.lexend(11.2))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.vertical, 6.4)
                .frame(maxWidth: .infinity)
        }
    }

    /// Add or change one way to reach them in the draft (phone and email included).
    private func saveWay(_ current: MessengerEditing) async -> String? {
        switch PrivateMessengers.with(draft, current.field, current.value, replacing: current.replacing) {
        case .error(let message): return message
        case .draft(let next):
            draft = next
            return nil
        }
    }

    private var nameField: some View {
        let handleLabel = draft.accounts.first { $0.handle?.isEmpty == false }?.label
        let prompt = handleLabel.map { L10n.AddContact.nameWithHandle(handle: ContactLinks.displayText($0)) } ?? L10n.AddContact.name
        return TextField(L10n.AddContact.name, text: $draft.name, prompt: fieldPrompt(prompt, theme))
            .fieldBox()
            #if os(iOS)
            .textInputAutocapitalization(.words)
            #endif
            .autocorrectionDisabled()
            .submitLabel(.next)
            .focused($nameFocused)
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(theme.accent, lineWidth: !error.isEmpty && draft.name.isEmpty ? 2 : 0)
            )
            .onChange(of: draft.name) { _, _ in error = "" }
            .accessibilityIdentifier("contact-name")
    }

    private func notice(_ duplicate: SavedContact) -> some View {
        let name = ContactBook.displayName(duplicate)
        return HStack(spacing: 4) {
            Text(L10n.AddContact.alreadySavedAs(name: name)).font(.lexend(13.6)).foregroundStyle(theme.ink)
            Button { onOpenContact(duplicate.id) } label: {
                Text(L10n.AddContact.openContact(name: name)).font(.lexend(13.6)).underline().foregroundStyle(theme.accent)
            }
            .buttonStyle(.pressableFlat)
        }
        .padding(.horizontal, 12.8).padding(.vertical, 9.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.accentSoft))
        .accessibilityElement(children: .contain)
    }

    // MARK: Save

    private var saveArea: some View {
        VStack(spacing: 0) {
            if !error.isEmpty {
                Text(error)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.accent)
                    .lineSpacing(4)
                    .padding(.horizontal, 12.8).padding(.vertical, 10.4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.page))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.accent, lineWidth: 1))
                    .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                    .padding(.horizontal, 31)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("form-error")
            }
            ZStack(alignment: .bottom) {
                Button(action: submit) {
                    Text(submitLabel ?? L10n.Common.save)
                        .font(.lexend(16, .bold))
                        .foregroundStyle(theme.inverse)
                        .padding(.horizontal, 18)
                        .frame(minWidth: 174, minHeight: 40)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accent))
                        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(submitLabel ?? L10n.AddContact.saveContact)
                .accessibilityIdentifier("contact-save")
            }
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity)
        .background(theme.page.opacity(revealing ? 0 : 1)
            .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) })
    }

    private func submit() {
        guard draft.canSave else {
            error = L10n.AddContact.nameRequired
            return
        }
        error = ""
        onSave()
    }

    // MARK: Places

    private var homeCityPoint: GeoPoint? {
        guard let first = draft.homeCities.first else { return nil }
        return draft.homeCityPoints[first] ?? ContactBook.knownCity(first, in: model.fixtures.knownCities)
    }

    /// Without your position the map opens at the home city, else the last place you saved, else your city.
    private var placeFallback: GeoPoint? {
        if let point = homeCityPoint { return point }
        if let last = model.state.contacts.first(where: { $0.meetingPlace?.point != nil })?.meetingPlace?.point { return last }
        let me = model.state.me
        return ContactBook.knownCity(me.currentCity ?? me.homeCity ?? me.location, in: model.fixtures.knownCities)
    }

    /// A new contact starts with where you probably are (docs/specs/met-default.md): checked in,
    /// a joined event on now, the event or space of a scanned code, a saved space you are near.
    /// Only a place nobody chose yet; you can change or remove it. Never prompts for location.
    private func prefillMetPlace() async {
        guard editingId == nil, !metPrefilled, draft.meetingPlace == nil else { return }
        metPrefilled = true
        guard let place = await model.defaultMetPlace(hint: metHint), draft.meetingPlace == nil else { return }
        draft.meetingPlace = place
    }

    /// Complete the chosen meeting place with its city and country when needed.
    private func changePlace(_ place: MeetingPlace?) {
        guard let place, place.city == nil || place.country == nil, let point = place.point else { return }
        Task { @MainActor in
            guard let label = await PlaceLookup.city(at: point) else { return }
            let parts = label.components(separatedBy: ", ")
            if draft.meetingPlace == place {
                var updated = place
                if updated.city == nil { updated.city = parts.first }
                if updated.country == nil && parts.count > 1 { updated.country = parts[1] }
                draft.meetingPlace = updated
            }
        }
    }

    private func changeAddress(_ address: HomeAddress?) {
        draft.homeAddress = address
        let city = ContactBook.addressCity(address)
        draft.homeCities = city.map { [$0] } ?? []
        draft.homeCityPoints = [:]
        draft.homeCitiesTouched = true
        guard let city, ContactBook.knownCity(city, in: model.fixtures.knownCities) == nil else { return }
        Task { @MainActor in
            guard let options = try? await PlaceLookup.cities(city),
                  let point = options.first(where: { $0.label.caseInsensitiveCompare(city) == .orderedSame })?.point,
                  draft.homeAddress == address else { return }
            draft.homeCityPoints[city] = point
        }
    }
}
