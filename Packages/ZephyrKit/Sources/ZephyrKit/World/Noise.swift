import Foundation

/// Deterministic noise for the world: the same seed gives the same island on every device and every run.
nonisolated public enum Noise {
  /// Smooth value noise in -1...1 on a unit grid.
  public static func value(_ x: Double, _ y: Double, seed: UInt64 = 0) -> Double {
    let xi = Int(floor(x)), yi = Int(floor(y))
    let fx = x - floor(x), fy = y - floor(y)
    let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
    let top = hash(xi, yi, seed) + (hash(xi + 1, yi, seed) - hash(xi, yi, seed)) * sx
    let bottom = hash(xi, yi + 1, seed) + (hash(xi + 1, yi + 1, seed) - hash(xi, yi + 1, seed)) * sx
    return top + (bottom - top) * sy
  }

  /// Fractal noise: octaves of value noise, each twice as fine and half as strong. Roughly -1...1.
  public static func fbm(_ x: Double, _ y: Double, octaves: Int = 5, seed: UInt64 = 0) -> Double {
    var sum = 0.0, amplitude = 0.5, frequency = 1.0
    for octave in 0..<octaves {
      sum += value(x * frequency, y * frequency, seed: seed &+ UInt64(octave)) * amplitude
      amplitude *= 0.5
      frequency *= 2.03
    }
    return sum / (1 - pow(0.5, Double(octaves)))
  }

  /// Ridged noise: sharp crests where value noise crosses zero, for mountain ridges. 0...1.
  public static func ridged(_ x: Double, _ y: Double, octaves: Int = 4, seed: UInt64 = 0) -> Double {
    var sum = 0.0, amplitude = 0.5, frequency = 1.0, weight = 1.0
    for octave in 0..<octaves {
      var n = 1 - abs(value(x * frequency, y * frequency, seed: seed &+ 97 &+ UInt64(octave)))
      n *= n * weight
      weight = min(1, n * 2)
      sum += n * amplitude
      amplitude *= 0.5
      frequency *= 2.1
    }
    return sum
  }

  static func hash(_ i: Int, _ j: Int, _ seed: UInt64) -> Double {
    var h = UInt64(bitPattern: Int64(i)) &* 0x9E37_79B9_7F4A_7C15
    h ^= UInt64(bitPattern: Int64(j)) &* 0xC2B2_AE3D_27D4_EB4F
    h ^= seed &* 0x1656_67B1_9E37_79F9
    h = (h ^ (h >> 31)) &* 0xBF58_476D_1CE4_E5B9
    h = (h ^ (h >> 29)) &* 0x94D0_49BB_1331_11EB
    return Double(h >> 11) / Double(1 << 53) * 2 - 1
  }
}

nonisolated public func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
  let t = min(1, max(0, (x - edge0) / (edge1 - edge0)))
  return t * t * (3 - 2 * t)
}

