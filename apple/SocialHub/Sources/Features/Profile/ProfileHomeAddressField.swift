// The optional home address of your own profile (visible to close friends only; the fixtures
// demo's About me) with its caption and input style. Address suggestions come from MapKit
// search (the web uses Photon); the chosen address stays on the device. (The Edit profile page
// that used it is gone: the profile is edited in place, OwnAboutView.swift.)
//
// Web counterparts: frontend/src/lib/components/HomeAddressInput.tsx, HomeAddressInput.css,
// frontend/src/lib/components/OwnAbout.tsx (HomeAddressSection),
// frontend/src/lib/styles.css (label, input)
import SwiftUI
import MapKit
import SocialHubKit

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
                Text(L10n.People.homeAddress).font(.lexend(14.4, .semibold))
                Text(L10n.People.optional).font(.lexend(12)).foregroundStyle(theme.muted)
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
                    .accessibilityLabel(L10n.People.a11yHomeAddressMap)
            }
            Text(address.label).font(.lexend(14)).foregroundStyle(theme.ink)
            HStack(spacing: 10) {
                ProfileButton(title: L10n.People.changeAddress, identifier: "address-change") { editing = true }
                ProfileButton(title: L10n.People.removeAddress, identifier: "address-remove") { value = nil }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(L10n.People.streetPlaceholder, text: $query)
                #if os(iOS)
                .textContentType(.fullStreetAddress)
                #endif
                .submitLabel(.done)
                .autocorrectionDisabled()
                .profileInput()
                .onSubmit(submit)
                .accessibilityLabel(L10n.People.homeAddress)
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
                .accessibilityLabel(L10n.People.addressSuggestions)
            } else if searching {
                Text(L10n.People.searching).font(.lexend(13)).foregroundStyle(theme.muted)
            } else if failed {
                Text(L10n.People.addressSearchUnavailable)
                    .font(.lexend(13)).foregroundStyle(theme.muted)
            }
            if editing {
                Button {
                    editing = false
                    query = ""
                } label: {
                    Text(L10n.People.keepAddress).font(.lexend(13, .semibold)).foregroundStyle(theme.accent)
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
