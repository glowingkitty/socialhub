// The system side of "Add to calendar" and "Navigate" on event and space pages.
// iPhone/iPad: EventKitUI's editor, prefilled; it needs no calendar access and the app never
// reads the calendar. macOS has no such editor: Calendar opens the entry and asks where to add it.
// Web counterparts: frontend/src/lib/components/NavigateAction.tsx, frontend/src/lib/maps-app.ts.
import MapKit
import SwiftUI
import SocialHubKit
#if os(iOS)
import EventKit
import EventKitUI
#endif

/// Which events this device added (event id and start, so a moved event can be added again), in
/// the sealed private settings (`PrivatePrefs`; older builds used UserDefaults).
enum CalendarAdded {
    private static let key = "calendarAdded" // i18n-ignore: defaults key
    static func id(_ event: EventItem) -> String { "\(event.id)|\(event.startsAt ?? "")" } // i18n-ignore: id
    static func contains(_ event: EventItem) -> Bool { PrivatePrefs.shared.stringArray(forKey: key)?.contains(id(event)) == true }
    static func insert(_ event: EventItem) {
        guard !contains(event) else { return }
        PrivatePrefs.shared.set((PrivatePrefs.shared.stringArray(forKey: key) ?? []) + [id(event)], forKey: key)
    }

    /// The calendar entry's identifier per event, so Going and Interested update one entry.
    private static let entriesKey = "calendarEntries" // i18n-ignore: defaults key
    static func entry(_ event: EventItem) -> String? {
        (PrivatePrefs.shared.dictionary(forKey: entriesKey) as? [String: String])?[event.id]
    }
    static func remember(entry: String?, for event: EventItem) {
        var all = (PrivatePrefs.shared.dictionary(forKey: entriesKey) as? [String: String]) ?? [:]
        all[event.id] = entry
        PrivatePrefs.shared.set(all, forKey: entriesKey)
    }
}

#if os(iOS)
@MainActor
final class CalendarEditor: NSObject, EKEventEditViewDelegate {
    private static var active: CalendarEditor?
    private let saved: () -> Void
    private let closed: () -> Void
    let event: EKEvent

    private init(saved: @escaping () -> Void, closed: @escaping () -> Void, event: EKEvent) {
        self.saved = saved
        self.closed = closed
        self.event = event
    }

    /// The identifier of the entry the editor saved (nil until saved).
    static var lastSavedIdentifier: String? { active?.event.eventIdentifier }

    /// An entry this app added before, found again by its identifier (needs the calendar's full
    /// access, asked once, only when switching between Going and Interested).
    static func present(_ prefill: CalendarPrefill, interested: Bool = false, saved: @escaping () -> Void, closed: @escaping () -> Void = {}) {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = prefill.title
        event.timeZone = prefill.timeZone
        event.startDate = prefill.start
        event.endDate = prefill.end
        if !prefill.location.isEmpty {
            let place = EKStructuredLocation(title: prefill.location)
            if let latitude = prefill.latitude, let longitude = prefill.longitude {
                place.geoLocation = CLLocation(latitude: latitude, longitude: longitude)
            }
            event.structuredLocation = place
        }
        event.url = prefill.url
        event.notes = prefill.notes
        // Interested doesn't block time; going does.
        event.availability = interested ? .free : .busy
        presentEditor(store: store, event: event, saved: saved, closed: closed)
    }

    private static func presentEditor(store: EKEventStore, event: EKEvent, saved: @escaping () -> Void, closed: @escaping () -> Void) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard var top = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? scene?.windows.first?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let editor = EKEventEditViewController()
        editor.eventStore = store
        editor.event = event
        let delegate = CalendarEditor(saved: saved, closed: closed, event: event)
        editor.editViewDelegate = delegate
        active = delegate
        top.present(editor, animated: true)
    }

    nonisolated func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
        MainActor.assumeIsolated {
            if action == .saved { saved() }
            controller.dismiss(animated: true, completion: closed)
            Self.active = nil
        }
    }
}
#endif

@MainActor
enum Directions {
    static func openApple(_ place: MapDestination, openURL: OpenURLAction) {
        guard let latitude = place.latitude, let longitude = place.longitude else {
            if let url = place.appleMaps { openURL(url) }
            return
        }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)))
        item.name = place.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }

    /// The Google Maps app when installed, else the web link (as on chat place cards).
    static func openGoogle(_ place: MapDestination, openURL: OpenURLAction) {
        guard let fallback = place.googleWeb else { return }
        #if os(iOS)
        if let app = place.googleApp, UIApplication.shared.canOpenURL(app) {
            UIApplication.shared.open(app) { opened in
                if !opened { openURL(fallback) }
            }
            return
        }
        #endif
        openURL(fallback)
    }
}

/// The "Navigate" button with its Apple Maps / Google Maps choice (the default maps app first).
struct NavigateAction: View {
    let place: MapDestination
    let identifier: String
    @State private var choosing = false

    var body: some View {
        GatheringRoundAction(title: L10n.Spaces.navigate, symbol: "location", identifier: identifier) { choosing = true }
            .navigateSheet(isPresented: $choosing, place: place)
    }
}

extension View {
    /// The Apple Maps / Google Maps choice as the shared bottom sheet.
    @ViewBuilder func navigateSheet(isPresented: Binding<Bool>, place: MapDestination, distance: String? = nil) -> some View {
        if RefinedDesign.isOn {
            refinedSheet(isPresented: isPresented) {
                RefinedNavigateSheet(place: place, distance: distance) { isPresented.wrappedValue = false }
            }
        } else {
            modifier(NavigateSheet(isPresented: isPresented, place: place))
        }
    }
}

private struct NavigateSheet: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Binding var isPresented: Bool
    let place: MapDestination

    func body(content: Content) -> some View {
        content.postViewerPresentation(isPresented: $isPresented) {
            BottomSheet(title: L10n.Spaces.navigate, identifier: "navigate-sheet", close: { isPresented = false }) {
                // The default maps app (Settings → Appearance) first.
                VStack(spacing: 8) {
                    ForEach(MapsApp.ordered(default: MapsApp.stored()), id: \.self) { app in
                        switch app {
                        case .apple:
                            ItemButton(title: L10n.Chats.placeAppleMaps, kind: .plain, identifier: "navigate-apple", fill: true,
                                       icon: "map-apple") {
                                isPresented = false; Directions.openApple(place, openURL: openURL)
                            }
                        case .google:
                            ItemButton(title: L10n.Chats.placeGoogleMaps, kind: .plain, identifier: "navigate-google", fill: true,
                                       icon: "map-googlemaps") {
                                isPresented = false; Directions.openGoogle(place, openURL: openURL)
                            }
                        }
                    }
                }
            }
            .presentationBackground(.clear)
            .environment(model)
            .environment(\.theme, theme)
        }
    }
}
