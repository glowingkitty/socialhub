// Add space, opened from the Spaces section. Web counterpart: frontend/src/lib/components/AppShell.tsx (saveNew).
import SwiftUI
import SocialHubKit

struct AddGatheringModal: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void

    @State private var title = ""
    @State private var location = ""
    @State private var otherPlaces = ""
    @State private var city = ""
    @State private var category = ""
    @State private var hours = ""
    @State private var description = ""
    @State private var saving = false
    @State private var error: String?
    @State private var requestId = UUID().uuidString.lowercased()
    @State private var interests: [OwnInterest] = []
    @FocusState private var focused: Bool
    @FocusState private var locationFocused: Bool

    private var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        BottomSheet(maxWidth: 560, close: { if !saving { close() } }) {
            ScrollView {
                card.frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .onDisappear { model.sectionModalOpen = false }
        .onAppear { model.sectionModalOpen = true }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(L10n.Spaces.addHeading)
                .font(.lexend(20, .bold))
                .lineSpacing(1)
                .foregroundStyle(theme.ink)
                .padding(.trailing, 25)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 18) {
                field(L10n.Spaces.fieldName, identifier: "add-gathering-title") {
                    TextField("", text: $title)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                }
                field(L10n.Events.fieldLocation, identifier: "add-gathering-location") {
                    TextField("", text: $location)
                        .focused($locationFocused)
                }
                ItemTextField(label: L10n.Spaces.otherMeetingPlaces, identifier: "community-other-places",
                              text: $otherPlaces, limit: 2700, multiline: true)
                ItemHint(text: L10n.Spaces.addressPerLine)
                if model.guest.isLive {
                    ItemTextField(label: L10n.Shell.city, identifier: "add-space-city", text: $city, limit: 120)
                    ItemTextField(label: L10n.Shell.category, identifier: "add-space-category", text: $category, limit: 80)
                    ItemTextField(label: L10n.Shell.hours, identifier: "add-space-hours", text: $hours, limit: 200)
                    ItemTextField(label: L10n.Shell.description, identifier: "add-space-description", text: $description, limit: 4000, multiline: true)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.Events.interestsOptional).font(.lexend(14.4)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    InterestPickerView(value: $interests, gathering: true)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Events.interestsOptional)
                .accessibilityIdentifier("add-gathering-interests")
                Button(action: save) {
                    Text(saving ? L10n.Events.saving : L10n.Spaces.addSpace)
                        .font(.lexend(14.4, .medium))
                        .foregroundStyle(theme.inverse)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("add-gathering-submit")
                .disabled(saving || !valid)
                .opacity(saving || !valid ? 0.6 : 1)
                if let error {
                    Text(error).font(.lexend(12.8)).foregroundStyle(theme.ink)
                        .accessibilityIdentifier("add-gathering-error")
                }
            }
            .disabled(saving)
        }
        .onChange(of: title) { _, _ in resetRequest() }
        .onChange(of: location) { _, _ in resetRequest() }
        .onChange(of: otherPlaces) { _, _ in resetRequest() }
        .onChange(of: interests) { _, _ in resetRequest() }
        .onChange(of: [city, category, hours, description]) { _, _ in resetRequest() }
        .padding(30)
        .background(RoundedRectangle(cornerRadius: 25, style: .continuous).fill(theme.page))
        .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Text(verbatim: "×")
                    .font(.lexend(20.8))
                    .foregroundStyle(theme.ink)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(theme.surfaceSoft))
            }
            .buttonStyle(.pressable)
            .disabled(saving)
            .accessibilityLabel(L10n.Events.closeNewItem)
            .accessibilityIdentifier("close-add")
            .padding(.top, 10).padding(.trailing, 13)
        }
        .shadow(color: .black.opacity(0.2), radius: 40, x: 0, y: 25)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Spaces.addSpace)
        .accessibilityIdentifier("add-gathering")
    }

    private func field<Input: View>(_ label: String, identifier: String, @ViewBuilder input: () -> Input) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.lexend(14.4)).foregroundStyle(theme.ink)
            input()
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
                // A tap anywhere in the box focuses its field (not only on the text line).
                .contentShape(Rectangle())
                .onTapGesture {
                    if identifier == "add-gathering-title" { focused = true }
                    if identifier == "add-gathering-location" { locationFocused = true }
                }
        }
    }

    private func resetRequest() {
        requestId = UUID().uuidString.lowercased()
        error = nil
    }

    private func save() {
        guard valid, !saving else { return }
        let places = otherPlaces.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let tags = interests.map(\.key)
        let id = requestId
        focused = false
        locationFocused = false
        saving = true
        error = nil
        Task { @MainActor in
            defer { saving = false }
            do {
                try await model.addSpace(id: id, title: name, location: address, interests: tags,
                                         otherPlaces: Array(places.prefix(9)), city: city, category: category,
                                         hours: hours, description: description)
                close()
            } catch {
                self.error = CoreErrors.message(error)
            }
        }
    }
}
