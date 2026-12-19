// Geofences for saved spaces (docs/specs/check-ins.md "Detection"): iOS region monitoring, 150 m,
// at most 20 regions (the system limit; the nearest to the last known position). Only with
// Settings → Check-ins → "Suggest check-ins near saved spaces" on, which asks for Always location
// access. The regions and the position stay on this device: the server learns nothing until the
// person taps "I'm here". Never automatic. Leaving the region ends a check-in there.
//
// Web counterpart: frontend/src/lib/checkin-state.ts (compares the position when the app opens,
// only with location already allowed).
#if os(iOS)
import CoreLocation
import Foundation
import SocialHubKit
import UIKit

@MainActor
final class CheckinRegions: NSObject {
    static let shared = CheckinRegions()
    private static let prefix = "checkin:" // i18n-ignore: region identifier prefix
    private let manager = CLLocationManager()
    private weak var model: AppModel?
    private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest")

    override init() {
        super.init()
        manager.delegate = self
    }

    /// Asks for Always access (only when the person turns the setting on).
    func requestAccess() {
        guard enabled else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse: manager.requestAlwaysAuthorization()
        default: break
        }
    }

    /// Monitors the right regions for the state (none when off).
    func update(_ model: AppModel) {
        self.model = model
        guard enabled, CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        let status = manager.authorizationStatus
        let allowed = status == .authorizedAlways || status == .authorizedWhenInUse
        let from = manager.location.map { GeoPoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
        let wanted = allowed ? Checkins.regions(model.catalogSpaces.filter { !model.isFiller(space: $0) }, from: from,
                                                settings: model.checkins.settings) : []
        let ids = Set(wanted.map { Self.prefix + $0.id })
        for region in manager.monitoredRegions where region.identifier.hasPrefix(Self.prefix) && !ids.contains(region.identifier) {
            manager.stopMonitoring(for: region)
        }
        let monitored = Set(manager.monitoredRegions.map(\.identifier))
        for space in wanted where !monitored.contains(Self.prefix + space.id) {
            guard let latitude = space.latitude, let longitude = space.longitude else { continue }
            let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                                          radius: Checkins.nearMetres, identifier: Self.prefix + space.id)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            manager.startMonitoring(for: region)
        }
    }

    func stop() {
        for region in manager.monitoredRegions where region.identifier.hasPrefix(Self.prefix) { manager.stopMonitoring(for: region) }
    }

    fileprivate func entered(_ id: String) {
        guard let model, let space = model.space(id), model.checkins.settings.enabled,
              !model.checkins.settings.muted.contains(id), model.checkins.space == nil,
              let latitude = space.latitude, let longitude = space.longitude else { return }
        // The banner compares this point with the saved spaces on the device.
        model.checkins.near = GeoPoint(latitude: latitude, longitude: longitude)
        if UIApplication.shared.applicationState == .active {
            model.afterCheckinChange()
        } else if !model.checkinDismissed.contains(id) {
            Task { await CheckinNotices.nearby(space) }
        }
    }

    fileprivate func exited(_ id: String) {
        guard let model else { return }
        if model.checkins.near.flatMap({ near in model.space(id).map { $0.latitude == near.latitude && $0.longitude == near.longitude } }) == true {
            model.checkins.near = nil
        }
        if model.checkins.space?.spaceId == id { Task { await model.checkOutSpace(quiet: true) } }
        model.afterCheckinChange()
    }
}

extension CheckinRegions: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in
            guard id.hasPrefix(Self.prefix) else { return }
            CheckinRegions.shared.entered(String(id.dropFirst(Self.prefix.count)))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in
            guard id.hasPrefix(Self.prefix) else { return }
            CheckinRegions.shared.exited(String(id.dropFirst(Self.prefix.count)))
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let shared = CheckinRegions.shared
            if shared.manager.authorizationStatus == .authorizedWhenInUse, shared.model?.checkins.settings.nearby == true {
                shared.manager.requestAlwaysAuthorization()
            }
            if let model = shared.model { shared.update(model) }
        }
    }
}
#endif
