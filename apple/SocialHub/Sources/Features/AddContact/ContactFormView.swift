// The contact form: curved header, photo circle ("Capture a photo of you two"), linked
// accounts (Signal, Telegram, Instagram, WhatsApp + others), name, where you met, home cities,
// home address, phone, and the floating Save over a fade. The page scrolls as a whole; the
// curved top and the photo move off-screen and Save stays reachable. No Close button: the
// add-contact screen's back button leaves. After a scanned SocialHub QR the form arrives
// prefilled, Save reads "Save and send request", and "where you met" fills in from your
// position when location is already allowed (an event or space within 300 m first).
//
// Web counterparts: frontend/src/lib/components/ContactForm.tsx, ContactForm.css,
// frontend/src/lib/pages/AddContactPage.css (".form-layer" during the transition)
import SwiftUI
import PhotosUI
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
    @State private var photoItem: PhotosPickerItem?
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
        .onChange(of: photoItem) { _, item in loadPhoto(item) }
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
            PhotosPicker(selection: $photoItem, matching: .images) {
                ZStack(alignment: .top) {
                    Circle().fill(theme.surfaceStrong)
                    if hasPhoto {
                        ContactPortrait(photoId: draft.photoId, name: draft.name, size: 170, pendingPhoto: pendingPhoto)
                    } else {
                        VStack(spacing: 11.2) {
                            IconView(.camera, width: 49, height: 36.75)
                                .foregroundStyle(theme.accent)
                            Text("Capture a photo\nof you two")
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
            .disabled(photoItem != nil)
            .accessibilityLabel("Take or choose a photo of you two")
            .accessibilityIdentifier("contact-photo")
            if hasPhoto {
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
                .disabled(photoItem != nil)
                .offset(x: -12.8, y: 1.6)
                .accessibilityLabel("Remove photo")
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
            draft.homeAddress = HomeAddress(label: "Torstraße 1, 10119 Berlin, Germany", street: "Torstraße", housenumber: "1",
                                            postcode: "10119", city: "Berlin", country: "Germany",
                                            latitude: 52.5294, longitude: 13.4010, source: "search")
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task { @MainActor in
            do {
                // Re-encoded off the main thread: upright JPEG, at most 1024 px (web preparePhoto).
                let picked = try await item.loadTransferable(type: Data.self)
                let prepared: Data? = await Task.detached(priority: .userInitiated) {
                    picked.flatMap { ContactPhotoImaging.prepared($0) }
                }.value
                if let data = prepared {
                    pendingPhoto = data
                    error = ""
                } else {
                    error = "That photo couldn't be read. Try another one."
                }
            } catch {
                self.error = "That photo couldn't be read. Try another one."
            }
            photoItem = nil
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
                        onLocated: { here in prefillCity(at: here) },
                        onChoose: changePlace)
            if draft.meetingPlace != nil {
                if let when = MeetingDate.parse(draft.meetingPlace?.date) {
                    DatePicker("When you met", selection: Binding(get: { MeetingDate.parse(draft.meetingPlace?.date) ?? when },
                        set: { draft.meetingPlace?.date = ISO8601DateFormatter().string(from: $0) }))
                        .font(.lexend(14)).accessibilityIdentifier("contact-meeting-time")
                    Button("Clear meeting time") { draft.meetingPlace?.date = nil }
                        .buttonStyle(.pressableFlat)
                } else {
                    Button("Add meeting time") { draft.meetingPlace?.date = ISO8601DateFormatter().string(from: Date()) }
                        .buttonStyle(.pressableFlat)
                }
            }
            HomeCitiesField(value: draft.homeCities) { cities, added in
                draft.homeCities = cities
                draft.homeCitiesTouched = true
                if let added { draft.homeCityPoints[added.label] = added.point }
            }
            HomeAddressField(value: draft.homeAddress, onChange: changeAddress, near: homeCityPoint)
            TextField("Phone number", text: $draft.phone, prompt: fieldPrompt("Phone number", theme))
                .fieldBox()
                #if os(iOS)
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                #endif
                .accessibilityIdentifier("contact-phone")
            Text("Saved only on this device. Place and address search send what you type to Apple Maps.")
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
        let prompt = handleLabel.map { "Name (\($0))" } ?? "Name"
        return TextField("Name", text: $draft.name, prompt: fieldPrompt(prompt, theme))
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
            Text("Already saved as \(name).").font(.lexend(13.6)).foregroundStyle(theme.ink)
            Button { onOpenContact(duplicate.id) } label: {
                Text("Open \(name)").font(.lexend(13.6)).underline().foregroundStyle(theme.accent)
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
                             label: "\(account.platform.displayName) linked: \(account.label)")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 46)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Linked accounts")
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
            .accessibilityLabel("Add \(name)")
            .accessibilityIdentifier("add-platform-\(platform.rawValue)")
        } else {
            linkedButton(id: platform.rawValue, platform: platform.platform,
                         label: "\(name) linked: \(linked.map(\.label).joined(separator: ", "))")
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
        .accessibilityValue(open ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("linked-\(id)")
    }

    private func platformDetails(_ id: String) -> some View {
        let accounts = draft.accounts.filter { $0.platform.rawValue == id || $0.id == id }
        return VStack(spacing: 6.4) {
            ForEach(accounts) { account in
                HStack(spacing: 9.6) {
                    VStack(alignment: .leading, spacing: 1.6) {
                        (Text(account.platform.displayName).font(.lexend(13.6, .bold)) + Text(" " + account.label).font(.lexend(13.6)))
                            .foregroundStyle(theme.ink)
                        if let note = account.note {
                            Text(note).font(.lexend(11.5)).foregroundStyle(theme.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    TextLink(title: "Remove") {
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
        .accessibilityLabel("Linked account details")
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
                    Text(submitLabel ?? "Save")
                        .font(.lexend(16, .bold))
                        .foregroundStyle(theme.inverse)
                        .padding(.horizontal, 18)
                        .frame(minWidth: 174, minHeight: 40)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accent))
                        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                }
                .buttonStyle(.pressable)
                .disabled(photoItem != nil)
                .padding(.bottom, 11)
                .accessibilityLabel(submitLabel ?? "Save contact")
                .accessibilityIdentifier("contact-save")
            }
            .frame(height: 62)
        }
    }

    private func submit() {
        guard photoItem == nil else { return }
        guard draft.canSave else {
            error = "Please enter a name for your contact."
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

    private func prefillCity(at point: GeoPoint) {
        Task { @MainActor in
            let city = await PlaceLookup.city(at: point)
            draft.prefillCity(city)
        }
    }

    /// A chosen place without a city gets one from reverse lookup; it can also prefill the home city.
    private func changePlace(_ place: MeetingPlace?) {
        guard let place else { return }
        if place.city != nil && place.country != nil {
            draft.prefillCity(ContactBook.placeCity(place))
            return
        }
        guard let point = place.point else {
            draft.prefillCity(ContactBook.placeCity(place))
            return
        }
        Task { @MainActor in
            guard let label = await PlaceLookup.city(at: point) else { return }
            let parts = label.components(separatedBy: ", ")
            if draft.meetingPlace == place {
                var updated = place
                if updated.city == nil { updated.city = parts.first }
                if updated.country == nil && parts.count > 1 { updated.country = parts[1] }
                draft.meetingPlace = updated
            }
            draft.prefillCity(label)
        }
    }

    private func changeAddress(_ address: HomeAddress?) {
        draft.homeAddress = address
        if address?.source == "search" { draft.prefillCity(ContactBook.addressCity(address)) }
    }
}
