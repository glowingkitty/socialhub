// "Add event" / "Add community" dialog, opened by the shell's + button (model.pendingAdd).
// A custom overlay like the web <dialog class="modal">: dimmed, blurred backdrop; a 25pt
// rounded card (page colour, line border) with a round × close, the heading, labelled fields
// and the primary "Add event"/"Add community" button.
//
// Web counterparts: frontend/src/lib/components/AppShell.tsx (state.adding, saveNew, Modal),
// frontend/src/lib/Modal.tsx, frontend/src/lib/styles.css (.modal, .close, label, input, .button.primary),
// frontend/src/lib/components/InterestPicker.tsx (mode "gathering": "Interests (optional)", curated only, at most 5)
import SwiftUI
import SocialHubKit

struct AddGatheringModal: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let kind: GatheringKind
    let close: () -> Void

    @State private var title = ""
    @State private var location = Gatherings.defaultNewLocation
    @State private var otherPlaces = ""
    @State private var date = Gatherings.defaultNewEventDate
    @State private var time = Gatherings.defaultNewTime
    @State private var shown = false
    @State private var interests: [OwnInterest] = []
    @FocusState private var focused: Bool
    @FocusState private var locationFocused: Bool

    private var isEvent: Bool { kind == .event }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.hex(0x17231f, alpha: 0x66))
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            ScrollView {
                card
                    .frame(maxWidth: 520)
                    .padding(18)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center)
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduced ? 0 : 8)
            .scaleEffect(shown || reduced ? 1 : 0.985)
        }
        .onDisappear { model.sectionModalOpen = false }
        .onAppear {
            model.sectionModalOpen = true
            withAnimation(reduced ? nil : .timingCurve(0.215, 0.61, 0.355, 1, duration: 0.14)) { shown = true }
            // No auto-focus: the web dialog focuses its close button, so no keyboard covers the
            // form until a field is tapped.
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(isEvent ? L10n.Events.composerHeading : L10n.Spaces.addHeading)
                .font(.lexend(20, .bold))
                .lineSpacing(1)
                .foregroundStyle(theme.ink)
                .padding(.trailing, 25)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 18) {
                field(isEvent ? L10n.Events.fieldName : L10n.Spaces.fieldName, identifier: "add-gathering-title") {
                    TextField("", text: $title)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                }
                field(L10n.Events.fieldLocation, identifier: "add-gathering-location") {
                    TextField("", text: $location)
                        .focused($locationFocused)
                }
                if !isEvent {
                    ItemTextField(label: L10n.Spaces.otherMeetingPlaces, identifier: "community-other-places",
                                  text: $otherPlaces, limit: 2700, multiline: true)
                    ItemHint(text: L10n.Spaces.addressPerLine)
                }
                if isEvent {
                    field(L10n.Events.fieldDate, identifier: "add-gathering-date") {
                        // The OS date picker (web <input type="date">), inside the field look.
                        DatePicker(L10n.Events.fieldDate, selection: $date, displayedComponents: .date)
                            .labelsHidden()
                            .datePickerStyle(.compact)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    field(L10n.Events.fieldTime, identifier: "add-gathering-time") {
                        TextField("", text: $time)
                    }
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
                    Text(isEvent ? L10n.Events.addEvent : L10n.Spaces.addSpace)
                        .font(.lexend(14.4, .medium))
                        .foregroundStyle(theme.inverse)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("add-gathering-submit")
                Text(L10n.Events.addedDemoOnly)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
            }
        }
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
            .accessibilityLabel(L10n.Events.closeNewItem)
            .accessibilityIdentifier("close-add")
            .padding(.top, 10).padding(.trailing, 13)
        }
        .shadow(color: .black.opacity(0.2), radius: 40, x: 0, y: 25)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isEvent ? L10n.Events.addEvent : L10n.Spaces.addSpace)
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

    private func save() {
        let added: Bool
        if isEvent {
            added = model.addEvent(title: title, location: location, date: date, time: time, interests: interests.map(\.key))
        } else {
            let places = otherPlaces.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            added = model.addSpace(title: title, location: location, interests: interests.map(\.key), otherPlaces: Array(places.prefix(9)))
        }
        if added { close() } else { focused = true }
    }
}
