// The compact forms hosted by the Share Extension. Web: IncomingShareHost.tsx, PostComposer.tsx
// and EventComposer.tsx.
import MapKit
import SocialHubKit
import SwiftUI

struct ShareComposer: View {
    @Environment(\.theme) private var theme
    let choice: ShareSheetChoice
    let share: IncomingShare
    let publishingAllowed: Bool?
    let busy: Bool
    let finish: (ShareDestination) -> Void

    @State private var postText = ""
    @State private var postAudience = "close"
    @State private var eventAudience: ItemAudience = .close
    @State private var title = ""
    @State private var details = ""
    @State private var start = Date.now.addingTimeInterval(3600)
    @State private var end = Date.now.addingTimeInterval(7200)
    @State private var address = ""
    @State private var point: EventPlace?
    @State private var online = false
    @State private var matches: [MKMapItem] = []
    @State private var search = ""
    @State private var error: String?
    @State private var lookup: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if publishingAllowed == false {
                Text(choice == .post ? L10n.Billing.upgradeReasonPost : L10n.Billing.upgradeReasonEvent)
                    .font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink)
            } else if choice == .post {
                post
            } else if choice == .event {
                event
            }
            if let error {
                Text(error).font(.lexend(13.6)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("share-compose-error")
            }
        }
        .disabled(busy)
    }

    private var post: some View {
        VStack(alignment: .leading, spacing: 12) {
            field(L10n.Composer.placeholder, text: $postText, axis: .vertical)
                .accessibilityIdentifier("share-post-text")
            Text(PostAudienceCopy.legend).font(.lexend(13.6, .semibold)).foregroundStyle(theme.muted)
            ForEach(PostAudienceCopy.choices) { option in
                optionRow(option.label, selected: postAudience == option.value) { postAudience = option.value }
            }
            submit(L10n.Composer.post, id: "share-post-submit") {
                finish(.publishPost(text: postText.trimmingCharacters(in: .whitespacesAndNewlines), audience: postAudience))
            }
            .disabled(PostTextLimit.isOver(postText) || (postText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && share.files.isEmpty))
        }
        .task { postText = share.composedText }
    }

    private var event: some View {
        VStack(alignment: .leading, spacing: 12) {
            field(L10n.Shell.eventName, text: $title).accessibilityIdentifier("share-event-title")
            field(L10n.Shell.description, text: $details, axis: .vertical)
            DatePicker(L10n.Events.startDate, selection: $start).accessibilityIdentifier("share-event-start")
            DatePicker(L10n.Events.endDate, selection: $end).accessibilityIdentifier("share-event-end")
            optionRow(L10n.Events.online, selected: online) { online.toggle() }
            if !online {
                field(L10n.Events.address, text: $address).accessibilityIdentifier("share-event-address")
                    .onChange(of: address) { _, value in
                        if point?.address != value { point = nil }
                    }
                Button {
                    search = address.trimmingCharacters(in: .whitespacesAndNewlines)
                } label: {
                    Label(L10n.Places.postSearch, systemImage: "magnifyingglass")
                }
                .buttonStyle(ShareSheetPress())
                .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).count < 3)
                .accessibilityIdentifier("share-event-search")
                ForEach(Array(matches.enumerated()), id: \.offset) { _, match in
                    let name = match.name ?? match.placemark.title ?? ""
                    optionRow(name, selected: point?.label == name) {
                        let coordinate = match.placemark.coordinate
                        let selected = match.placemark.title ?? name
                        point = EventPlace(address: selected, label: name, latE6: Int((coordinate.latitude * 1_000_000).rounded()),
                                           lonE6: Int((coordinate.longitude * 1_000_000).rounded()))
                        address = selected
                        matches = []
                    }
                }
            }
            if let lookup { Text(lookup).font(.lexend(12.8)).foregroundStyle(theme.muted) }
            ForEach(ItemCopy.projectAudiences, id: \.audience) { option in
                optionRow(option.label, selected: eventAudience == option.audience) { eventAudience = option.audience }
            }
            submit(L10n.Events.createEvent, id: "share-event-submit", action: submitEvent)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .task(id: share.url) { await prefillEvent() }
        .task(id: search) {
            guard !search.isEmpty else { return }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = search
            do {
                let found = try await MKLocalSearch(request: request).start()
                if !Task.isCancelled {
                    matches = Array(found.mapItems.prefix(5))
                    error = matches.isEmpty ? L10n.Events.nothingFound : nil
                }
            } catch {
                if !Task.isCancelled { self.error = L10n.Events.nothingFound }
            }
        }
    }

    private func prefillEvent() async {
        guard let link = share.url else { return }
        title = share.title ?? link.host ?? ""
        details = share.text ?? ""
        lookup = L10n.ShareIn.lookingUp
        let fallbackTitle = title
        let fallbackDetails = details
        let initialStart = start
        let initialEnd = end
        let found = await EventPageLookup.read(link)
        guard !Task.isCancelled else { return }
        if let found {
            if title == fallbackTitle, let value = found.title { title = value }
            if details == fallbackDetails, let value = found.description { details = value }
            if start == initialStart, let value = found.startsAt { start = value }
            if end == initialEnd, let value = found.endsAt ?? found.startsAt?.addingTimeInterval(3600) { end = value }
            if address.isEmpty, let value = found.place { address = value }
            if address.isEmpty { online = found.online }
        }
        lookup = found == nil ? L10n.ShareIn.lookupFailed : L10n.ShareIn.lookupDone
    }

    private func submitEvent() {
        guard let link = share.url else { return }
        let zone = TimeZone.current
        let cleanAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        var place = online ? nil : point ?? EventPlace(address: cleanAddress)
        place?.visibility = eventAudience == .everyone ? .attendees : nil
        let body = EventBody(title: title.trimmingCharacters(in: .whitespacesAndNewlines), text: details,
                             startsAt: ItemDates.rfc3339(start, timeZone: zone), endsAt: ItemDates.rfc3339(end, timeZone: zone),
                             timezone: zone.identifier, place: place, online: online ? ItemLink(url: link.absoluteString) : nil,
                             external: ItemLink(url: link.absoluteString))
        do {
            try ItemValidation.check(body, audience: eventAudience, invitees: [])
            finish(.publishEvent(body: body, audience: eventAudience))
        } catch { self.error = ItemCopy.error(error) }
    }

    private func field(_ label: String, text: Binding<String>, axis: Axis = .horizontal) -> some View {
        TextField(label, text: text, axis: axis)
            .textFieldStyle(.plain)
            .font(.lexend(15.2)).foregroundStyle(theme.ink)
            .padding(12)
            .background(theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 14))
    }

    private func optionRow(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: selected ? "checkmark.circle.fill" : "circle")
                .font(.lexend(14.4))
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(ShareSheetPress())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func submit(_ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.lexend(16, .semibold)).foregroundStyle(theme.inverse)
                .padding(.horizontal, 22).frame(minHeight: 44)
                .background(theme.accent, in: Capsule())
        }
        .buttonStyle(ShareSheetPress())
        .accessibilityIdentifier(id)
    }
}
