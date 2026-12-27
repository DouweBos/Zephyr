import Foundation

/// Hand-placed shapes laid over the island's noise where the design needs a place to be just so: harbour towns at
/// sea level in their own inlets, the salt flats, and the knolls the Chapel Wall and Beacon Hill climb.
/// Positions in kilometres, like `RoadLayout`.
nonisolated enum Landforms {
  /// Ground eased to `level` inside `inner` km of a centre, back to the noise by `outer`.
  struct Flat {
    let x: Double, y: Double, inner: Double, outer: Double, level: Double
  }

  /// The sea let in along a channel from `a` to `b`, `radius` km wide either side.
  struct Inlet {
    let a: (Double, Double), b: (Double, Double), radius: Double
  }

  /// A rounded hill raised `height` metres, falling off with `sigma` km.
  struct Knoll {
    let x: Double, y: Double, height: Double, sigma: Double
  }

  static let flats: [Flat] = [
    Flat(x: 0.0, y: -8.5, inner: 0.55, outer: 1.7, level: 3),   // Havenmouth on its harbour
    Flat(x: 0.7, y: -9.05, inner: 0.3, outer: 0.85, level: 3),  // and its quay
    Flat(x: -1.0, y: 7.9, inner: 0.55, outer: 1.7, level: 3),   // North Bay
    Flat(x: -5.6, y: -7.3, inner: 1.2, outer: 2.6, level: 2),   // the Saltpans' tidal flats
  ]

  static let inlets: [Inlet] = [
    Inlet(a: (0.0, -9.35), b: (0.4, -10.9), radius: 0.55),
    Inlet(a: (-1.0, 8.8), b: (-1.3, 10.7), radius: 0.55),
    Inlet(a: (-6.3, -8.0), b: (-8.0, -9.3), radius: 0.4),
  ]

  static let knolls: [Knoll] = [
    Knoll(x: 1.9, y: -4.2, height: 85, sigma: 0.38),   // Chapel Hill
    Knoll(x: 1.4, y: 5.1, height: 80, sigma: 0.45),    // Beacon Hill
  ]

  /// The ground after the landforms, before the coast falls away; `kx`, `ky` in kilometres.
  static func shape(_ h: Double, kx: Double, ky: Double) -> Double {
    var h = h
    for knoll in knolls {
      let d2 = (kx - knoll.x) * (kx - knoll.x) + (ky - knoll.y) * (ky - knoll.y)
      h += knoll.height * exp(-d2 / (2 * knoll.sigma * knoll.sigma))
    }
    // Shores and flats wander rather than drawing circles.
    let wander = Noise.fbm(kx * 1.3, ky * 1.3, octaves: 3, seed: 0xBA75) * 0.35
    for flat in flats {
      let d = hypot(kx - flat.x, ky - flat.y) * (1 + wander)
      h += (flat.level - h) * smoothstep(flat.outer, flat.inner, d)
    }
    return h
  }

  /// How much of the land is left where inlets let the sea in (1 is dry land).
  static func land(kx: Double, ky: Double) -> Double {
    var land = 1.0
    let wander = Noise.fbm(kx * 1.7, ky * 1.7, octaves: 3, seed: 0x5EA) * 0.3
    for inlet in inlets {
      let (d, t) = distance(kx, ky, to: inlet.a, inlet.b)
      // Each inlet opens out like a bay towards the sea.
      let radius = inlet.radius * (1 + 2.2 * t) * (1 + wander)
      land *= smoothstep(radius * 0.55, radius, d)
    }
    return land
  }

  /// Distance to the segment, and how far along it the nearest point lies (0 at `a`).
  static func distance(_ x: Double, _ y: Double, to a: (Double, Double), _ b: (Double, Double)) -> (Double, Double) {
    let ex = b.0 - a.0, ey = b.1 - a.1
    let t = min(1, max(0, ((x - a.0) * ex + (y - a.1) * ey) / (ex * ex + ey * ey)))
    return (hypot(x - a.0 - ex * t, y - a.1 - ey * t), t)
  }
}
