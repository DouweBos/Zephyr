import Foundation

/// Local equirectangular metres round an origin, x east and y north, as `make_climbs.py` lays its climbs.
nonisolated public struct GeoFrame: Hashable, Sendable {
  public let lat0: Double, lon0: Double
  let kx: Double, ky: Double

  public init(lat: Double, lon: Double) {
    lat0 = lat
    lon0 = lon
    kx = 111_320 * cos(lat * .pi / 180)
    ky = 110_540
  }

  public func xy(lat: Double, lon: Double) -> (x: Double, y: Double) { ((lon - lon0) * kx, (lat - lat0) * ky) }
  public func latLon(x: Double, y: Double) -> (lat: Double, lon: Double) { (lat0 + y / ky, lon0 + x / kx) }
}

/// A Web Mercator ("slippy map") tile, as OpenFreeMap and the terrain tiles are cut.
nonisolated public struct MapTile: Hashable, Sendable, Comparable {
  public let z: Int, x: Int, y: Int

  public init(z: Int, x: Int, y: Int) {
    self.z = z
    self.x = x
    self.y = y
  }

  /// The tile a point falls in at `zoom`.
  public init(lat: Double, lon: Double, zoom: Int) {
    let p = Self.unit(lat: lat, lon: lon), n = Double(1 << zoom)
    self.init(z: zoom, x: min(Int(n) - 1, max(0, Int(p.x * n))), y: min(Int(n) - 1, max(0, Int(p.y * n))))
  }

  /// Web Mercator in 0...1, y down from the north.
  public static func unit(lat: Double, lon: Double) -> (x: Double, y: Double) {
    let clamped = min(85.05, max(-85.05, lat)) * .pi / 180
    return ((lon + 180) / 360, (1 - log(tan(clamped) + 1 / cos(clamped)) / .pi) / 2)
  }

  /// A point in Web Mercator's 0...1 square as latitude and longitude.
  public static func latLon(unitX x: Double, unitY y: Double) -> (lat: Double, lon: Double) {
    (atan(sinh(.pi * (1 - 2 * y))) * 180 / .pi, x * 360 - 180)
  }

  /// A point inside the tile, `u` and `v` in 0...1 from its north-west corner, as latitude and longitude.
  public func latLon(u: Double, v: Double) -> (lat: Double, lon: Double) {
    let n = Double(1 << z), wx = (Double(x) + u) / n, wy = (Double(y) + v) / n
    return (atan(sinh(.pi * (1 - 2 * wy))) * 180 / .pi, wx * 360 - 180)
  }

  /// Where a point falls inside the tile, 0...1 from its north-west corner (outside that range off the tile).
  public func uv(lat: Double, lon: Double) -> (u: Double, v: Double) {
    let p = Self.unit(lat: lat, lon: lon), n = Double(1 << z)
    return (p.x * n - Double(x), p.y * n - Double(y))
  }

  /// Every tile at `zoom` over a latitude and longitude box.
  public static func covering(south: Double, west: Double, north: Double, east: Double, zoom: Int) -> [MapTile] {
    let a = MapTile(lat: north, lon: west, zoom: zoom), b = MapTile(lat: south, lon: east, zoom: zoom)
    return (a.y...b.y).flatMap { y in (a.x...b.x).map { MapTile(z: zoom, x: $0, y: y) } }
  }

  public static func < (a: MapTile, b: MapTile) -> Bool { (a.z, a.y, a.x) < (b.z, b.y, b.x) }
}
