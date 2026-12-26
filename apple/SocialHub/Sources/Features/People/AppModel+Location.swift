// Where you are shown to people you've met (docs/specs/people-location.md): kept on this device,
// detected with reduced-accuracy Core Location (rounded before any lookup) or picked by hand, and
// shared as names only through the core (LiveLocation.swift). Kit model: OwnLocation.swift.
//
// Web counterpart: frontend/src/lib/own-location.ts
import Foundation
import SocialHubKit

extension AppModel {
    /// Your home city: the one in your private profile (live), else the profile's (demo).
    var ownHomeCity: String? {
        let city = ownPerson.privateHomeCity ?? state.me.homeCity ?? state.me.privateHomeCity
        return city.flatMap { $0.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// "Berlin Mitte", the city you are visiting, or your home city.
    var shownPlace: String? { OwnLocation.place(ownLocation.current, home: ownHomeCity) ?? state.me.currentCity }

    /// Where to draw the circle: the coarse point, else the city's centre.
    var shownPoint: GeoPoint? { point(of: ownLocation.current) }

    func point(of shown: OwnLocation.Shown?) -> GeoPoint? { shown?.point ?? grouper.knownCity(shown?.city ?? ownHomeCity ?? here) }

    /// You as the People order sees you: the saved location wins over the stored current city.
    func locatedMe(_ me: Person) -> Person {
        guard let city = ownLocation.current?.city else { return me }
        var me = me
        me.currentCity = city
        return me
    }

    private func saveOwnLocation() {
        PrivatePrefs.shared.set(ownLocation.data, forKey: OwnLocation.storageKey)
    }

    /// Apply here and share the names with people you've met (never coordinates).
    private func applyLocation(_ next: OwnLocation.Shown?) async {
        let previous = ownLocation.current
        ownLocation.current = next
        saveOwnLocation()
        guard OwnLocation.differs(previous, next) else { return }
        try? await guest.live?.shareLocation(next)
    }

    /// A city (and optional area) chosen by hand; `point` only draws the circle here.
    func chooseLocation(city: String, area: String? = nil, point: GeoPoint? = nil, country: String? = nil) async {
        let clean = city.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard !clean.isEmpty else { return }
        ownLocation.auto = false
        if OwnLocation.isHome(city: clean, area: area, home: ownHomeCity) { return await backHome() }
        let trimmed = area?.trimmingCharacters(in: .whitespaces)
        await applyLocation(OwnLocation.Shown(city: clean, area: (trimmed?.isEmpty ?? true) ? nil : trimmed, country: country,
                                              source: .manual, at: Self.nowMs,
                                              point: point.map(OwnLocation.coarsen) ?? grouper.knownCity(clean)))
    }

    /// Shown in your home city again: nothing about your whereabouts is shared.
    func backHome() async {
        await applyLocation(nil)
    }

    enum LocationLookupError: Error { case unknownCity }

    /// Ask this device where it is (reduced accuracy, rounded here) and show you around that city
    /// or area. Turns on "Update when I travel".
    @discardableResult
    func useDeviceLocation() async throws -> OwnLocation.Shown? {
        let fix = try await LocationFetcher(coarse: true).current()
        let point = OwnLocation.coarsen(GeoPoint(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude))
        ownLocation.auto = true
        ownLocation.lastCheck = Date().timeIntervalSince1970
        do {
            let next = try await place(at: point)
            await applyLocation(next)
            return next
        } catch {
            saveOwnLocation()
            throw error
        }
    }

    /// Nil in your home city.
    private func place(at point: GeoPoint) async throws -> OwnLocation.Shown? {
        let named = await PlaceLookup.area(at: point)
        guard let city = named?.city ?? OwnLocation.nearestKnownCity(point, grouper: grouper) else { throw LocationLookupError.unknownCity }
        if OwnLocation.isHome(city: city, area: named?.area, home: ownHomeCity) { return nil }
        return OwnLocation.Shown(city: city, area: named?.area, country: named?.country, source: .device, at: Self.nowMs, point: point)
    }

    /// Where this device is, without showing or keeping it; nil in your home city.
    func detectLocation() async throws -> OwnLocation.Shown? {
        let fix = try await LocationFetcher(coarse: true).current()
        return try await place(at: OwnLocation.coarsen(GeoPoint(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)))
    }

    /// Show you where this device is. Turns on "Update when I travel".
    func showDetected(_ found: OwnLocation.Shown?) async {
        ownLocation.auto = true
        ownLocation.lastCheck = Date().timeIntervalSince1970
        await applyLocation(found)
    }

    /// "Update when I travel": at most every 30 minutes, and only when no prompt would appear.
    func autoCheckLocation() async {
        guard ownLocation.auto, Date().timeIntervalSince1970 - ownLocation.lastCheck >= OwnLocation.autoEvery,
              LocationFetcher.isGranted else { return }
        _ = try? await useDeviceLocation()
    }

    func setLocationAuto(_ on: Bool) {
        ownLocation.auto = on
        saveOwnLocation()
    }

    /// Count one People visit for the pull hint; true while it should still show.
    func takeLocationHint() -> Bool {
        guard ownLocation.hints < OwnLocation.hintTimes else { return false }
        ownLocation.hints += 1
        saveOwnLocation()
        return true
    }

    /// The panel was opened: the hint has done its job.
    func locationHintDone() {
        guard ownLocation.hints < OwnLocation.hintTimes else { return }
        ownLocation.hints = OwnLocation.hintTimes
        saveOwnLocation()
    }

    private static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}
