// Models/MapCamera.swift
// Zephyr
//
// Where the route builder's map looks: a Web Mercator centre and a zoom, and the sums between its points, the real
// map's latitude and longitude, and the tiles it shows.

import CoreGraphics
import Foundation
import ZephyrKit

struct MapCamera: Equatable {
    /// The centre in Web Mercator's 0...1 square, y down from the north.
    var x: Double
    var y: Double
    var zoom: Double

    /// A tile spans this many points at its own zoom.
    static let tilePoints = 256.0
    static let zoomRange = 3.0...17.0
    /// The map's tiles go no deeper; nearer in, zoom 14's are drawn larger.
    static let deepestTiles = 14
    /// Europe, for a rider with nothing imported yet.
    static let start = MapCamera(lat: 47, lon: 8, zoom: 5)

    init(lat: Double, lon: Double, zoom: Double) {
        let p = MapTile.unit(lat: lat, lon: lon)
        x = p.x
        y = p.y
        self.zoom = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, zoom))
    }

    var worldPoints: Double { Self.tilePoints * pow(2, zoom) }
    var tileZoom: Int { min(Self.deepestTiles, max(0, Int(zoom.rounded()))) }

    func point(lat: Double, lon: Double, in size: CGSize) -> CGPoint {
        let p = MapTile.unit(lat: lat, lon: lon)
        return CGPoint(x: size.width / 2 + (p.x - x) * worldPoints, y: size.height / 2 + (p.y - y) * worldPoints)
    }

    func point(_ p: RoadRouter.Point, in size: CGSize) -> CGPoint { point(lat: p.lat, lon: p.lon, in: size) }

    func location(at point: CGPoint, in size: CGSize) -> RoadRouter.Point {
        let ll = MapTile.latLon(unitX: x + (point.x - size.width / 2) / worldPoints, unitY: y + (point.y - size.height / 2) / worldPoints)
        return RoadRouter.Point(lat: ll.lat, lon: ll.lon)
    }

    /// Where a tile lands in the view.
    func rect(of tile: MapTile, in size: CGSize) -> CGRect {
        let n = Double(1 << tile.z), side = worldPoints / n
        return CGRect(x: size.width / 2 + (Double(tile.x) / n - x) * worldPoints,
                      y: size.height / 2 + (Double(tile.y) / n - y) * worldPoints, width: side, height: side)
    }

    /// The tiles the view shows at `zoom`, nearest the middle first.
    func tiles(in size: CGSize, zoom z: Int? = nil) -> [MapTile] {
        let z = z ?? tileZoom, n = Double(1 << z)
        let halfW = size.width / 2 / worldPoints, halfH = size.height / 2 / worldPoints
        let x0 = max(0, Int(floor((x - halfW) * n))), x1 = min(Int(n) - 1, Int(floor((x + halfW) * n)))
        let y0 = max(0, Int(floor((y - halfH) * n))), y1 = min(Int(n) - 1, Int(floor((y + halfH) * n)))
        guard x0 <= x1, y0 <= y1 else { return [] }
        let cx = x * n - 0.5, cy = y * n - 0.5
        return (y0...y1).flatMap { ty in (x0...x1).map { MapTile(z: z, x: $0, y: ty) } }
            .sorted { hypot(Double($0.x) - cx, Double($0.y) - cy) < hypot(Double($1.x) - cx, Double($1.y) - cy) }
    }

    mutating func pan(by translation: CGSize, from start: MapCamera) {
        x = min(1, max(0, start.x - translation.width / start.worldPoints))
        y = min(1, max(0, start.y - translation.height / start.worldPoints))
    }

    /// Zooms by `steps` (1 doubles the scale), keeping the point under `anchor` where it is.
    mutating func zoom(by steps: Double, from start: MapCamera, around anchor: CGPoint? = nil, in size: CGSize) {
        let target = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, start.zoom + steps))
        let a = anchor ?? CGPoint(x: size.width / 2, y: size.height / 2)
        let ux = start.x + (a.x - size.width / 2) / start.worldPoints, uy = start.y + (a.y - size.height / 2) / start.worldPoints
        zoom = target
        x = ux - (a.x - size.width / 2) / worldPoints
        y = uy - (a.y - size.height / 2) / worldPoints
    }

    /// Frames these points with a margin, no nearer than zoom 15.
    static func fitting(_ points: [RoadRouter.Point], in size: CGSize) -> MapCamera? {
        guard let first = points.first else { return nil }
        let units = points.map { MapTile.unit(lat: $0.lat, lon: $0.lon) }
        let minX = units.map(\.x).min()!, maxX = units.map(\.x).max()!, minY = units.map(\.y).min()!, maxY = units.map(\.y).max()!
        let span = max((maxX - minX) / max(1, size.width), (maxY - minY) / max(1, size.height)) * 1.4
        let zoom = span > 0 ? log2(1 / (span * tilePoints)) : 15
        var camera = MapCamera(lat: first.lat, lon: first.lon, zoom: min(15, zoom))
        camera.x = (minX + maxX) / 2
        camera.y = (minY + maxY) / 2
        return camera
    }
}
