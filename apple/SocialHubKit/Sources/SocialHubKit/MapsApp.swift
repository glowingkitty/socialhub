// Settings → Appearance → "Default maps app": Google Maps (default) or Apple Maps. Navigate lists
// it first; the event Live Activity's Navigate opens it directly. Kept in the sealed private
// settings under the web's key. Web counterpart: frontend/src/lib/maps-app.ts.
import Foundation

public enum MapsApp: String, CaseIterable, Sendable {
    case google, apple

    /// The private settings key (web `socialhub-maps-app`).
    public static let key = "socialhub-maps-app"

    /// The stored choice; Google Maps when nothing (or something unknown) is stored.
    public static func stored(_ prefs: PrivatePrefs = .shared) -> MapsApp {
        prefs.string(forKey: key).flatMap(MapsApp.init(rawValue:)) ?? .google
    }

    public static func store(_ value: MapsApp, _ prefs: PrivatePrefs = .shared) {
        prefs.set(value.rawValue, forKey: key)
    }

    /// The Navigate chooser's order: the default app first.
    public static func ordered(default chosen: MapsApp) -> [MapsApp] {
        chosen == .apple ? [.apple, .google] : [.google, .apple]
    }

    /// The link one tap opens (the Live Activity's Navigate): Google Maps in its app when it can be
    /// opened (`googleAppInstalled`, from `canOpenURL`), else Google's web directions; Apple Maps
    /// with the coordinates when known, else the address.
    public func navigateURL(_ place: MapDestination, googleAppInstalled: Bool) -> URL? {
        switch self {
        case .google: googleAppInstalled ? place.googleApp ?? place.googleWeb : place.googleWeb
        case .apple: place.appleMaps
        }
    }
}
