// Edit your profile: Name, About me, the optional home address (visible to close friends
// only) and your interests (public or private each), then "Save profile". The web shows this as a dialog over the profile; natively it
// is the `.editProfile` detail page with the same card and fields. Address suggestions come
// from MapKit search (the web uses Photon); the chosen address stays on the device.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (edit modal, saveProfile),
// frontend/src/lib/components/HomeAddressInput.tsx, HomeAddressInput.css,
// frontend/src/lib/styles.css (.modal, label, input, textarea),
// frontend/src/lib/components/InterestPicker.tsx (the Interests section, saved with the form)
import SwiftUI
import MapKit
import SocialHubKit

struct EditProfileScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    @State private var name = ""
    @State private var about = ""
    @State private var address: HomeAddress?
    @State private var interests: [OwnInterest] = []
    @State private var loaded = false

    var body: some View {
        GeometryReader { proxy in
            let inPane = proxy.frame(in: .global).minX > 200
            let top: CGFloat = (inPane || model.section == .profile) ? 20 : 70
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Edit your profile")
                        .font(.lexend(20, .bold))
                        .foregroundStyle(theme.ink)
                        .padding(.trailing, 25)
                        .accessibilityAddTraits(.isHeader)
                    form
                }
                .padding(30)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 25, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: .black.opacity(0.12), radius: 30, x: 0, y: 18)
                .overlay(alignment: .topTrailing) { closeButton }
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 18)
                .padding(.top, top + 56)
                .padding(.bottom, 160)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .topLeading) {
                Breadcrumb(title: model.breadcrumbTitle, action: close)
                    .padding(.leading, 12)
                    .padding(.top, top)
            }
        }
        .background(theme.page)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edit-profile-page")
        .onAppear(perform: load)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 20) {
            ProfileFieldLabel(title: "Name") {
                TextField("", text: $name)
                    #if os(iOS)
                    .textContentType(.name)
                    #endif
                    .profileInput()
                    .onChange(of: name) { _, value in
                        if value.count > 80 { name = String(value.prefix(80)) }
                    }
                    .accessibilityLabel("Name")
                    .accessibilityIdentifier("edit-name")
            }
            ProfileFieldLabel(title: "About me") {
                TextField("", text: $about, axis: .vertical)
                    .lineLimit(5...12)
                    .profileInput()
                    .frame(minHeight: 110, alignment: .top)
                    .onChange(of: about) { _, value in
                        if value.count > 1500 { about = String(value.prefix(1500)) }
                    }
                    .accessibilityLabel("About me")
                    .accessibilityIdentifier("edit-about")
            }
            ProfileHomeAddressField(value: $address, hint: "Visible to close friends only")
            VStack(alignment: .leading, spacing: 10) {
                Text("Interests").font(.lexend(14.4)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
                InterestPickerView(value: $interests,
                                   checkTag: { tag, visibility in try await model.checkInterestTag(tag, visibility: visibility) })
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("edit-interests")
            Button(action: save) {
                Text("Save profile")
                    .font(.lexend(14.4, .medium))
                    .foregroundStyle(theme.inverse)
                    .padding(.vertical, 11).padding(.horizontal, 19)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(theme.accent))
                    .opacity(name.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
            }
            .buttonStyle(.pressable)
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityIdentifier("edit-save")
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            Text("×").font(.lexendFixed(20.8)).foregroundStyle(theme.ink)
                .frame(width: 34, height: 34)
                .background(Circle().fill(theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .padding(.top, 10).padding(.trailing, 13)
        .accessibilityLabel("Close edit profile")
        .accessibilityIdentifier("edit-close")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let me = model.state.me
        name = me.name
        about = me.about
        address = me.homeAddress
        interests = Interests.ownInterests(me)
    }

    private func save() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Haptics.success()
        model.profileSaveOwn(name: name, about: about, address: address, interests: interests)
        close()
    }

    private func close() {
        animate(reduced, Motion.page(reduced:)) { model.pop() }
    }
}

/// `label`: 14.4pt caption above its field, 8pt apart.
struct ProfileFieldLabel<Field: View>: View {
    let title: String
    @ViewBuilder var field: () -> Field
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.lexend(14.4)).accessibilityHidden(true)
            field()
        }
    }
}

private struct ProfileInputStyle: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content
            .font(.lexend(16))
            .foregroundStyle(theme.ink)
            .textFieldStyle(.plain)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }
}

extension View {
    /// Web `input`/`textarea`: page background, line border, 12pt corners and padding.
    func profileInput() -> some View { modifier(ProfileInputStyle()) }
}

/// Optional home address with street-level suggestions (MapKit search while typing).
struct ProfileHomeAddressField: View {
    @Environment(\.theme) private var theme
    @Binding var value: HomeAddress?
    var hint: String?

    @State private var query = ""
    @State private var results: [HomeAddress] = []
    @State private var searching = false
    @State private var failed = false
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Home address").font(.lexend(14.4, .semibold))
                Text("optional").font(.lexend(12)).foregroundStyle(theme.muted)
            }
            .accessibilityElement(children: .combine)
            if let hint {
                Text(hint).font(.lexend(12.8)).foregroundStyle(theme.muted)
            }
            if let value, !editing {
                chosen(value)
            }
            if value == nil || editing {
                controls
            }
        }
        .task(id: query) { await search() }
    }

    private func chosen(_ address: HomeAddress) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let point = address.point {
                ProfileMapPreview(point: point, label: nil, height: 140) {}
                    .allowsHitTesting(false)
                    .accessibilityLabel("Map of the home address")
            }
            Text(address.label).font(.lexend(14)).foregroundStyle(theme.ink)
            HStack(spacing: 10) {
                ProfileButton(title: "Change address", identifier: "address-change") { editing = true }
                ProfileButton(title: "Remove address", identifier: "address-remove") { value = nil }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Street and number", text: $query)
                #if os(iOS)
                .textContentType(.fullStreetAddress)
                #endif
                .submitLabel(.done)
                .autocorrectionDisabled()
                .profileInput()
                .onSubmit(submit)
                .accessibilityLabel("Home address")
                .accessibilityIdentifier("address-input")
            if !results.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(results, id: \.label) { address in
                        Button { choose(address) } label: {
                            Text(address.label)
                                .font(.lexend(14))
                                .foregroundStyle(theme.ink)
                                .multilineTextAlignment(.leading)
                                .padding(.vertical, 10).padding(.horizontal, 12)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressableFlat)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Address suggestions")
            } else if searching {
                Text("Searching…").font(.lexend(13)).foregroundStyle(theme.muted)
            } else if failed {
                Text("Address search isn't available. Type the address and press Enter.")
                    .font(.lexend(13)).foregroundStyle(theme.muted)
            }
            if editing {
                Button {
                    editing = false
                    query = ""
                } label: {
                    Text("Keep current address").font(.lexend(13, .semibold)).foregroundStyle(theme.accent)
                }
                .buttonStyle(.pressableFlat)
            }
        }
    }

    private func submit() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // Return picks the first suggestion; without one the typed text is kept (no map point).
        choose(results.first ?? HomeAddress(label: text, source: "typed"))
    }

    private func choose(_ address: HomeAddress) {
        value = address
        query = ""
        results = []
        editing = false
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3 else {
            results = []
            searching = false
            failed = false
            return
        }
        searching = true
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = .address
        do {
            let response = try await MKLocalSearch(request: request).start()
            guard !Task.isCancelled else { return }
            results = Array(response.mapItems.prefix(5).map(Self.address(from:)))
            failed = false
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            failed = true
        }
        searching = false
    }

    private static func address(from item: MKMapItem) -> HomeAddress {
        let mark = item.placemark
        let street = mark.thoroughfare
        let number = mark.subThoroughfare
        let line1 = [street, number].compactMap { $0 }.joined(separator: " ")
        let line2 = [mark.postalCode, mark.locality].compactMap { $0 }.joined(separator: " ")
        let parts = [line1, line2, mark.country ?? ""].filter { !$0.isEmpty }
        let label = parts.isEmpty ? (item.name ?? "") : parts.joined(separator: ", ")
        return HomeAddress(label: label, street: street, housenumber: number, postcode: mark.postalCode,
                           city: mark.locality, country: mark.country,
                           latitude: mark.coordinate.latitude, longitude: mark.coordinate.longitude,
                           source: "search")
    }
}
