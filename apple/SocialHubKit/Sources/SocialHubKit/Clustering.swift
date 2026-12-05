// Map maths shared by the native maps: Web Mercator projection, screen-distance clustering
// of nearby places into count bubbles (roughly supercluster's behaviour: everything within
// `radius` points of a seed merges at the current zoom), fitting a set of places into a view
// with paddings (Leaflet `fitBounds`), and the zoom a cluster needs to split.
// Foundation only, so it is unit-tested on Linux; the SwiftUI/MapKit side lives in the app
// (Features/Common/MapClustering.swift).
//
// Web counterparts: frontend/src/lib/components/CommunityLeaflet.tsx (supercluster radius 32,
// fitBounds paddings, maxZoom 16, setView zoom 15), frontend/src/lib/people-map.ts
import Foundation

/// A place to show on a map (any feature: events, spaces, posts…).
public struct ClusterPoint: Hashable, Sendable, Identifiable {
    public var id: String
    public var point: GeoPoint
    public init(id: String, point: GeoPoint) { self.id = id; self.point = point }
}

/// One marker on screen: a single place, or a bubble of several (`memberIds.count > 1`).
public struct PointCluster: Hashable, Sendable, Identifiable {
    public var memberIds: [String]
    public var center: GeoPoint
    /// Stable per member set, so SwiftUI keeps views while the map moves.
    public var id: String { memberIds.count == 1 ? memberIds[0] : "cluster:" + memberIds.joined(separator: "|") }
    public var isCluster: Bool { memberIds.count > 1 }
    public var count: Int { memberIds.count }
    public init(memberIds: [String], center: GeoPoint) { self.memberIds = memberIds; self.center = center }
}

/// The visible map area: centre, span in degrees and the view size in points.
public struct ClusterViewport: Hashable, Sendable {
    public var center: GeoPoint
    public var latitudeDelta: Double
    public var longitudeDelta: Double
    public var width: Double
    public var height: Double
    public init(center: GeoPoint, latitudeDelta: Double, longitudeDelta: Double, width: Double, height: Double) {
        self.center = center; self.latitudeDelta = latitudeDelta; self.longitudeDelta = longitudeDelta
        self.width = width; self.height = height
    }

    /// Size of the whole world in points at this zoom (256 at zoom 0, like map tiles).
    public var worldSize: Double { width / max(longitudeDelta / 360, 1e-12) }
    /// Slippy-map zoom level (Leaflet/OSM): 0 = whole world in 256 points.
    public var zoom: Double { log2(max(worldSize, 1e-9) / 256) }
}

/// Paddings in points (top, left, bottom, right), like Leaflet's paddingTopLeft/BottomRight.
public struct ClusterPadding: Hashable, Sendable {
    public var top: Double, left: Double, bottom: Double, right: Double
    public init(top: Double = 0, left: Double = 0, bottom: Double = 0, right: Double = 0) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }
}

/// Web Mercator in unit coordinates: x 0…1 west → east, y 0…1 north → south.
public enum Mercator {
    static let maxLatitude = 85.05112878
    public static func x(_ longitude: Double) -> Double { (longitude + 180) / 360 }
    public static func y(_ latitude: Double) -> Double {
        let clamped = min(max(latitude, -maxLatitude), maxLatitude) * Double.pi / 180
        return (1 - log(tan(clamped) + 1 / cos(clamped)) / Double.pi) / 2
    }
    public static func longitude(_ x: Double) -> Double { x * 360 - 180 }
    public static func latitude(_ y: Double) -> Double {
        let n = Double.pi * (1 - 2 * y)
        return atan(sinh(n)) * 180 / Double.pi
    }
}

public enum MapClustering {
    /// supercluster `radius: 32` with 256-pt tiles: 32 points on screen.
    public static let defaultRadius: Double = 32
    /// Leaflet `fitBounds({ maxZoom: 16 })`.
    public static let maxFitZoom: Double = 16
    /// Leaflet `setView(…, 15)` for a single place.
    public static let singleZoom: Double = 15
    /// Clusters split for good above this zoom (supercluster `maxZoom: 16`).
    public static let maxClusterZoom: Double = 16

    /// Groups places closer than `radius` points at the viewport's zoom. Places are seeded in
    /// the given order; a bubble sits at the mean (Mercator) position of its members. Ids in
    /// `excluded` (the selected place) always stay single.
    public static func clusters(_ points: [ClusterPoint], viewport: ClusterViewport, radius: Double = defaultRadius,
                                excluded: Set<String> = []) -> [PointCluster] {
        let world = viewport.worldSize
        let projected = points.map { (x: Mercator.x($0.point.longitude) * world, y: Mercator.y($0.point.latitude) * world) }
        var used = [Bool](repeating: false, count: points.count)
        var result: [PointCluster] = []
        let splitForGood = viewport.zoom > maxClusterZoom
        for index in points.indices where !used[index] {
            used[index] = true
            var members = [index]
            if !splitForGood && !excluded.contains(points[index].id) {
                for other in points.indices where !used[other] && !excluded.contains(points[other].id) {
                    let dx = projected[other].x - projected[index].x
                    let dy = projected[other].y - projected[index].y
                    if (dx * dx + dy * dy).squareRoot() <= radius {
                        used[other] = true
                        members.append(other)
                    }
                }
            }
            if members.count == 1 {
                result.append(PointCluster(memberIds: [points[index].id], center: points[index].point))
                continue
            }
            let meanX = members.reduce(0.0) { $0 + projected[$1].x } / Double(members.count) / world
            let meanY = members.reduce(0.0) { $0 + projected[$1].y } / Double(members.count) / world
            result.append(PointCluster(memberIds: members.map { points[$0].id },
                                       center: GeoPoint(latitude: Mercator.latitude(meanY), longitude: Mercator.longitude(meanX))))
        }
        return result
    }

    /// The markers inside the viewport and a margin of `margin` viewports around it.
    public static func visible(_ markers: [PointCluster], in viewport: ClusterViewport, margin: Double = 0.5) -> [PointCluster] {
        let latitude = viewport.latitudeDelta * (0.5 + margin)
        let longitude = viewport.longitudeDelta * (0.5 + margin)
        return markers.filter { marker in
            var east = abs(marker.center.longitude - viewport.center.longitude)
            if east > 180 { east = 360 - east }
            return abs(marker.center.latitude - viewport.center.latitude) <= latitude && east <= longitude
        }
    }

    /// The viewport of a given size centred on `center` at slippy-map `zoom`.
    public static func viewport(center: GeoPoint, zoom: Double, width: Double, height: Double) -> ClusterViewport {
        let world = 256 * pow(2, zoom)
        let cy = Mercator.y(center.latitude)
        let north = Mercator.latitude(cy - height / 2 / world)
        let south = Mercator.latitude(cy + height / 2 / world)
        return ClusterViewport(center: center, latitudeDelta: abs(north - south), longitudeDelta: width / world * 360,
                           width: width, height: height)
    }

    /// Leaflet `fitBounds`: the largest zoom (≤ `maxZoom`) that shows every point inside the
    /// padded area; one point gets `singleZoom`, none falls back to `fallback`.
    public static func fit(_ points: [GeoPoint], width: Double, height: Double, padding: ClusterPadding = ClusterPadding(),
                           maxZoom: Double = maxFitZoom, fallback: GeoPoint = GeoPoint(latitude: 52.505, longitude: 13.44)) -> ClusterViewport {
        guard width > 0, height > 0 else {
            return ClusterViewport(center: points.first ?? fallback, latitudeDelta: 0.05, longitudeDelta: 0.05, width: max(width, 1), height: max(height, 1))
        }
        guard let first = points.first else { return viewport(center: fallback, zoom: 13, width: width, height: height) }
        if points.count == 1 { return viewport(center: first, zoom: singleZoom, width: width, height: height) }
        let xs = points.map { Mercator.x($0.longitude) }
        let ys = points.map { Mercator.y($0.latitude) }
        let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        let usableWidth = max(width - padding.left - padding.right, 1)
        let usableHeight = max(height - padding.top - padding.bottom, 1)
        let spanX = max(maxX - minX, 1e-12), spanY = max(maxY - minY, 1e-12)
        var world = min(usableWidth / spanX, usableHeight / spanY)
        world = min(world, 256 * pow(2, maxZoom))
        // Leaflet snaps to whole zoom levels (zoomSnap 1).
        let zoom = floor(log2(world / 256))
        world = 256 * pow(2, zoom)
        // Centre of the bounds, shifted so the padded area (not the whole view) is centred.
        let cx = (minX + maxX) / 2 + (padding.right - padding.left) / 2 / world
        let cy = (minY + maxY) / 2 + (padding.bottom - padding.top) / 2 / world
        let center = GeoPoint(latitude: Mercator.latitude(cy), longitude: Mercator.longitude(cx))
        return viewport(center: center, zoom: zoom, width: width, height: height)
    }

    /// Where a tap on a bubble goes: centred on it, zoomed in until its members no longer
    /// merge (at most zoom 18, like the web's flyTo).
    public static func expansion(of cluster: PointCluster, points: [ClusterPoint], from viewport: ClusterViewport,
                                 radius: Double = defaultRadius) -> ClusterViewport {
        let members = points.filter { cluster.memberIds.contains($0.id) }
        var zoom = floor(viewport.zoom) + 1
        while zoom < 18 {
            let next = self.viewport(center: cluster.center, zoom: zoom, width: viewport.width, height: viewport.height)
            if clusters(members, viewport: next, radius: radius).count > 1 { break }
            zoom += 1
        }
        return self.viewport(center: cluster.center, zoom: min(zoom, 18), width: viewport.width, height: viewport.height)
    }

    /// The places within `metres` of `center` (the first view fits the current city's places;
    /// farther ones join on zoom-out). Falls back to all of them when none are near.
    public static func focus(_ points: [GeoPoint], around center: GeoPoint?, metres: Double = 25_000) -> [GeoPoint] {
        guard let center else { return points }
        let near = points.filter { Geo.distanceMetres(center, $0) <= metres }
        return near.isEmpty ? points : near
    }
}
