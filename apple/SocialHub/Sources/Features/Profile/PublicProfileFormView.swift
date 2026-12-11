// Edit profile → "Public profile" (docs/specs/message-requests.md): the public display name and
// public city. Everyone sees them on your public profile, and People sorts by the distance
// between cities. Only the city is stored, its centre rounded to about a kilometre by the server,
// never an address. City suggestions come from the device's city lookup (PlaceLookup.cities, as
// the contact form's home cities); a typed city without a pick is looked up once on save.
//
// Web counterparts: frontend/src/lib/components/PublicProfileForm.tsx, PublicProfileForm.css,
// frontend/src/lib/places.ts (searchCities, cityPoint)
import SwiftUI
import SocialHubKit

struct PublicProfileFormView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let live: LiveSession

    @State private var name = ""
    @State private var city = ""
    @State private var savedCity = ""
    @State private var picked: CityOption?
    @State private var suggestions: [CityOption] = []
    @State private var status = ""
    @State private var saving = false

    static let nameLimit = 40
    static let cityLimit = 80

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(MessageRequestCopy.publicProfileTitle)
                .font(.lexend(15.2, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            field(MessageRequestCopy.publicName, text: Binding(get: { name }, set: { name = String($0.prefix(Self.nameLimit)) }),
                  identifier: "public-name")
            field(MessageRequestCopy.publicCity, text: Binding(get: { city }, set: { value in
                city = String(value.prefix(Self.cityLimit))
                picked = suggestions.first { $0.label == city }
            }), identifier: "public-city", hint: MessageRequestCopy.publicCityHelp)
            if !suggestions.isEmpty {
                VStack(spacing: 4.8) {
                    ForEach(suggestions, id: \.label) { option in
                        Button {
                            city = option.label
                            picked = option
                            suggestions = []
                        } label: {
                            Text(option.label)
                                .font(.lexend(15.2))
                                .foregroundStyle(theme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12.8).padding(.vertical, 9.6)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.surfaceSoft))
                        }
                        .buttonStyle(.pressableFlat)
                    }
                }
                .padding(5.6)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.People.citySuggestions)
                .accessibilityIdentifier("public-city-options")
            }
            Text(MessageRequestCopy.publicCityHelp)
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer(minLength: 0)
                ProfileButton(title: saving ? L10n.Profile.saving : MessageRequestCopy.savePublicProfile, kind: .outline,
                              identifier: "public-profile-save", action: save)
                    .disabled(saving)
                    .opacity(saving ? 0.6 : 1)
            }
            if !status.isEmpty {
                Text(status)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("public-profile-status")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("public-profile-form")
        .task {
            guard let fields = try? await live.publicProfile() else { return }
            name = fields.name ?? ""
            city = fields.city ?? ""
            savedCity = city
            model.ownPublicProfile = fields
        }
        .task(id: city) { await lookUp() }
    }

    private func field(_ label: String, text: Binding<String>, identifier: String, hint: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            TextField("", text: text)
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .disabled(saving)
                .padding(.vertical, 11).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel(label)
                .accessibilityValue(text.wrappedValue)
                .accessibilityHint(hint ?? "")
                .accessibilityIdentifier(identifier)
        }
    }

    /// Suggestions after a short pause (web: 300 ms, at least two letters, not for a picked or saved city).
    private func lookUp() async {
        let text = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2, picked?.label != text, text != savedCity else { suggestions = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await PlaceLookup.cities(text)) ?? []
        guard !Task.isCancelled else { return }
        suggestions = found
    }

    private func save() {
        guard !saving else { return }
        saving = true
        status = ""
        Task { @MainActor in
            let label = city.trimmingCharacters(in: .whitespacesAndNewlines)
            var point: GeoPoint?
            if let picked, picked.label == label {
                point = picked.point
            } else if !label.isEmpty {
                point = (try? await PlaceLookup.cities(label))?.first?.point
            }
            do {
                try await model.savePublicProfile(name: name.trimmingCharacters(in: .whitespacesAndNewlines), city: label, point: point)
                savedCity = label
                suggestions = []
                status = L10n.Profile.saved
            } catch {
                status = CoreErrors.message(error, fallback: L10n.People.publicProfileSaveFailed)
            }
            saving = false
            AccessibilityNotification.Announcement(status).post()
        }
    }
}
