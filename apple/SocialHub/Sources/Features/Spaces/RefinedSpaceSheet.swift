// Create or edit a space in the refined design: the main page with name, words, type, address and hours,
// and pages of their own for the address, the tags and further meeting places. The state and what is
// saved are SpaceComposer's.
//
// Web counterparts: frontend/src/lib/components/SpaceComposer.tsx (`REFINED`), FormSheet.css
import SocialHubKit
import SwiftUI

extension SpaceComposer {
    private var main: Bool { page == .main }
    private var type: PictureType { .of(category: category, interests: interests.map(\.key)) }

    var refinedSheet: some View {
        RefinedSheet(title: sheetTitle, note: main && space == nil ? L10n.Spaces.whatIsASpace : nil, picture: AnyView(picture),
                     pictureHeight: 150, tint: Color.rgba(type.colour), footer: AnyView(footer), closeDisabled: saving,
                     staysOnOutsideTap: space != nil, closeLabel: main ? nil : L10n.Common.back,
                     closeIdentifier: main ? "item-composer-close" : "space-page-back", identifier: "space-composer", close: closeOrBack) {
            VStack(spacing: 18) { pageContent }
        }
        .environment(phase)
        .holdsSectionModal()
    }

    private var sheetTitle: String {
        switch page {
        case .main: space == nil ? L10n.Spaces.newSpace : L10n.Spaces.editSpace
        case .address: L10n.Shell.location
        case .tags: L10n.Interests.tags
        case .places: L10n.Spaces.morePlaces
        }
    }

    private var picture: some View {
        Color.clear.overlay { Image(type.asset).resizable().scaledToFill() }.clipped()
    }

    @ViewBuilder private var pageContent: some View {
        switch page {
        case .main: mainPage
        case .address: addressPage
        case .tags: InterestPickerView(value: $interests, gathering: true)
        case .places:
            RefinedFormField(label: L10n.Spaces.otherMeetingPlaces, placeholder: L10n.Spaces.addressPerLine, text: $otherPlaces,
                             limit: 2700, kind: .text, identifier: "community-other-places")
        }
    }

    // MARK: Main page

    @ViewBuilder private var mainPage: some View {
        RefinedFormField(label: L10n.Shell.spaceName, text: $title, limit: 120, kind: .title, identifier: "space-title")
        RefinedFormField(label: L10n.Shell.description, placeholder: L10n.Spaces.whatLike, text: $description, limit: 4000, kind: .text,
                         identifier: "space-description")
        RefinedChoicePills(label: L10n.Spaces.type, choices: typeChoices, selection: storedType)
        RefinedFormRow(title: address.isEmpty ? L10n.Shell.location : address, note: address.isEmpty ? L10n.Events.findOnMap : city,
                       identifier: "space-address", action: { page = .address }) { placePicture }
        RefinedFormField(label: L10n.Spaces.openingHours, text: $hours, limit: 200, icon: .clock, trailing: weekBars, identifier: "space-hours")
        HStack(spacing: 8) {
            RefinedFormOption(icon: .tag, label: L10n.Interests.tags, on: !interests.isEmpty, count: interests.count,
                              identifier: "space-tags") { page = .tags }
            if space == nil {
                RefinedFormOption(icon: .mapPin, label: L10n.Spaces.morePlaces, on: !trimmed(otherPlaces).isEmpty,
                                  identifier: "space-more-places") { page = .places }
            }
        }
        if requirePoint && point == nil { RefinedFormHint(L10n.Events.spaceNeedsMapPoint) }
    }

    private var storedType: Binding<String> {
        Binding(get: { SpaceType.stored(category) }, set: { category = $0 })
    }

    /// The known types; a stored one outside the list stays choosable.
    private var typeChoices: [RefinedChoice<String>] {
        var choices = SpaceType.allCases.enumerated().map { index, type in
            RefinedChoice(value: type.rawValue, title: type.label, icon: type.icon, identifier: "space-type-\(index)")
        }
        if let own = space?.category, !trimmed(own).isEmpty, SpaceType.of(own) == nil {
            choices.insert(RefinedChoice(value: own, title: own, icon: .doorOpen, identifier: "space-type-own"), at: 0)
        }
        return choices
    }

    @ViewBuilder private var placePicture: some View {
        if let point {
            MapPreviewView(point: point, small: true).allowsHitTesting(false)
        } else {
            RefinedFormIconPicture(icon: .mapPin)
        }
    }

    private var weekBars: AnyView? {
        guard let week = OpeningWeek(hours) else { return nil }
        return AnyView(WeekBars(week: week).accessibilityElement(children: .ignore).accessibilityLabel(week.spoken))
    }

    // MARK: Address

    @ViewBuilder private var addressPage: some View {
        RefinedFormField(label: L10n.Shell.location, placeholder: L10n.Spaces.streetAndCity, text: typedAddress, limit: 300, icon: .search,
                         identifier: "space-location")
            .onSubmit(find)
        if let point {
            MapPreviewView(point: point).frame(height: 190).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        } else {
            RefinedFormAdd(icon: .mapPinned, title: searching ? L10n.Events.searching : L10n.Events.findOnMap, identifier: "space-find", action: find)
                .disabled(searching || trimmed(address).count < 3)
        }
        if let found {
            if found.isEmpty { RefinedFormHint(L10n.Events.nothingFound) }
            VStack(spacing: 8) {
                ForEach(Array(found.prefix(5).enumerated()), id: \.offset) { entry in placeRow(entry.element, index: entry.offset) }
            }
        }
        RefinedFormField(label: L10n.Shell.city, text: $city, limit: 120, identifier: "space-city")
    }

    /// Typing makes the found point wrong, setting the same text again doesn't.
    private var typedAddress: Binding<String> {
        Binding(get: { address }, set: { value in
            guard value != address else { return }
            address = value
            point = nil
            found = nil
        })
    }

    private func placeRow(_ place: MeetingPlace, index: Int) -> some View {
        let street = place.address ?? ""
        let note = [street, place.city ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        return RefinedFormRow(title: place.name.isEmpty ? street : place.name, note: note, end: nil, name: label(place),
                              identifier: "space-place-\(index)", action: { choose(place) }) {
            RefinedFormIconPicture(icon: .mapPin)
        }
    }

    // MARK: Buttons

    private var footer: some View {
        VStack(spacing: 12) {
            if !error.isEmpty { RefinedFormNotice(text: error) }
            // Two buttons, never one that changes: a tap on "Save" must not end as a tap on "Create".
            if main {
                RefinedMainButton(title: saveTitle, icon: .check, name: space != nil && !saving ? L10n.Events.saveChanges : nil,
                                  identifier: "space-submit", action: save)
                    .disabled(!canSave)
                    .id("main")
            } else {
                RefinedMainButton(title: L10n.Common.save, icon: .check, identifier: "space-page-save") { page = .main }
                    .id("page")
            }
        }
    }

    private var saveTitle: String {
        if saving { return L10n.Events.saving }
        return space == nil ? L10n.Events.create : L10n.Common.save
    }

    private func closeOrBack() {
        if main { leave() } else { page = .main }
    }

    /// Slides away first.
    func leave() {
        guard !phase.closing else { return }
        phase.closing = true
        Task {
            try? await Task.sleep(for: .seconds(RefinedSheetPhase.duration))
            close()
        }
    }
}
