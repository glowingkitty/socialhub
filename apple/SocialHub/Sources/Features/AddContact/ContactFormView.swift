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
    let onAddPlatform: (TypedPlatform) -> Void
    let onSave: () -> Void
    let onOpenContact: (String) -> Void

    @State private var error = ""
    @State private var openPlatform: String?
    @State private var choosingPhoto = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .bottom) {
                ScrollView {
                    // The scroll view runs under the status bar; the web layout starts below it.
                    content(width: width, top: proxy.safeAreaInsets.top)
                        .frame(minHeight: proxy.size.height, alignment: .top)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .ignoresSafeArea(.container, edges: .top)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("contact-form")
                saveArea
            }
        }
        // Transparent while it fades in over the scanner (web `.form-layer form`).
        .background(theme.page.opacity(revealing ? 0 : 1).ignoresSafeArea())
        .onAppear {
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

    private var testCrop: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-SHUITest") && arguments.contains("-SHTestContactCrop")
    }

    // MARK: Content

    private func content(width: CGFloat, top: CGFloat) -> some View {
        let fieldWidth = min(width - 62, 400)
        return ZStack(alignment: .top) {
            Circle()
                .fill(theme.accentSoft)
                .frame(width: 587, height: 587)
                .offset(y: RevealFlow.headerCircleTop)
                .frame(width: width, height: 163, alignment: .top)
                .opacity(hidesHeaderCircle ? 0 : 1)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                photoPicker.padding(.top, 93)
                fields
                    .frame(width: max(0, fieldWidth))
                    .padding(.top, 31)
                    .padding(.bottom, 16 + 62)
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
            if hasPhoto {
                ProfileEditBadge().padding(8)
                Button {
                    pendingPhoto = nil
                    draft.photoId = nil
                } label: {
                    Text("×")
                        .font(.lexend(19.2))
                        .foregroundStyle(theme.ink)
                        .frame(width: 35.2, height: 35.2)
                        .background(Circle().fill(theme.page))
                }
                .buttonStyle(.pressable)
                    .offset(x: -12.8, y: 1.6)
                .accessibilityLabel(L10n.AddContact.removePhoto)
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

    private var fields: some View {
        VStack(spacing: 8) {
            if let duplicate { notice(duplicate) }
            platforms
            if let openPlatform { platformDetails(openPlatform) }
            nameField
            PlacePicker(value: $draft.meetingPlace, fallback: placeFallback, autoLocate: autoLocate, gatherings: gatherings,
                        previousPlaces: model.state.contacts.compactMap(\.meetingPlace),
                        onChoose: changePlace)
            if let place = draft.meetingPlace {
                MeetingDateField(value: Binding(get: { draft.meetingPlace?.date },
                                                set: { draft.meetingPlace?.date = $0 }))
                    .id(place.name)
            }
            HomeAddressField(value: draft.homeAddress, onChange: changeAddress, near: homeCityPoint)
            TextField(L10n.AddContact.phone, text: $draft.phone, prompt: fieldPrompt(L10n.AddContact.phone, theme))
                .fieldBox()
                #if os(iOS)
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                #endif
                .accessibilityIdentifier("contact-phone")
            // A birthday for this contact (private to you; the phone's contact card fills it on import).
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
            Text(L10n.AddContact.formNoteDevice)
                .font(.lexend(11.2))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.vertical, 6.4)
                .frame(maxWidth: .infinity)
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

    // MARK: Platforms

    private var otherAccounts: [LinkedAccount] {
        let form = Set(TypedPlatform.formOrder.map(\.platform))
        // The profile link and the SocialHub peer link are bookkeeping, not accounts to show (web parity).
        return draft.accounts.filter { !form.contains($0.platform) && $0.kind != "socialhub-profile" && $0.kind != "socialhub-peer" }
    }

    private var platforms: some View {
        ChipFlow(spacing: 12, lineSpacing: 12, centered: true) {
            ForEach(TypedPlatform.formOrder, id: \.self) { platform in platformButton(platform) }
            ForEach(otherAccounts) { account in
                linkedButton(id: account.id, platform: account.platform,
                             label: L10n.AddContact.a11yLinked(platform: account.platform.displayName, accounts: ContactLinks.displayText(account.label)))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 46)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.AddContact.linkedAccounts)
    }

    @ViewBuilder
    private func platformButton(_ platform: TypedPlatform) -> some View {
        let linked = draft.accounts.filter { $0.platform == platform.platform }
        let name = platform.platform.displayName
        if linked.isEmpty {
            Button { onAddPlatform(platform) } label: {
                ZStack(alignment: .bottomTrailing) {
                    PlatformIconView(platform.platform).opacity(0.3)
                    Text("+")
                        .font(.lexendFixed(13.6, .bold))
                        .foregroundStyle(theme.inverse)
                        .frame(width: 18.4, height: 18.4)
                        .background(Circle().fill(theme.accent))
                        .offset(x: 4, y: 2.4)
                }
                .frame(width: 46, height: 46)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.AddContact.a11yAddPlatform(platform: name))
            .accessibilityIdentifier("add-platform-\(platform.rawValue)")
        } else {
            linkedButton(id: platform.rawValue, platform: platform.platform,
                         label: L10n.AddContact.a11yLinked(platform: name, accounts: linked.map { ContactLinks.displayText($0.label) }.joined(separator: ", ")))
        }
    }

    private func linkedButton(id: String, platform: ContactPlatform, label: String) -> some View {
        let open = openPlatform == id
        return Button {
            withAnimation(Motion.small) { openPlatform = open ? nil : id }
        } label: {
            PlatformIconView(platform)
                .overlay(Circle().strokeBorder(theme.accent, lineWidth: 2).padding(-5).opacity(open ? 1 : 0))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityValue(open ? L10n.AddContact.a11yExpanded : L10n.AddContact.a11yCollapsed)
        .accessibilityIdentifier("linked-\(id)")
    }

    private func platformDetails(_ id: String) -> some View {
        let accounts = draft.accounts.filter { $0.platform.rawValue == id || $0.id == id }
        return VStack(spacing: 6.4) {
            ForEach(accounts) { account in
                HStack(spacing: 9.6) {
                    VStack(alignment: .leading, spacing: 1.6) {
                        (Text(account.platform.displayName).font(.lexend(13.6, .bold)) + Text(verbatim: " " + ContactLinks.displayText(account.label)).font(.lexend(13.6)))
                            .foregroundStyle(theme.ink)
                        if let note = account.note {
                            Text(ContactLinks.displayText(note)).font(.lexend(11.5)).foregroundStyle(theme.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    TextLink(title: L10n.Common.remove) {
                        draft.accounts.removeAll { $0.id == account.id }
                        openPlatform = nil
                    }
                }
            }
        }
        .padding(.horizontal, 11.2).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.surfaceSoft))
        .padding(.bottom, 4.8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.AddContact.linkedAccountDetails)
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
                LinearGradient(colors: [theme.page.opacity(0), theme.page], startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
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
                    .padding(.bottom, 11)
                .accessibilityLabel(submitLabel ?? L10n.AddContact.saveContact)
                .accessibilityIdentifier("contact-save")
            }
            .frame(height: 62)
        }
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
