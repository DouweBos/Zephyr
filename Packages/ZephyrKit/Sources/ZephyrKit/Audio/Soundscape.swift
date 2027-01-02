import Foundation

/// The country round the rider, by its sound: birdsong in the woods and fields, the sea and gulls on the coast, wind
/// on the pass.
nonisolated public enum Ambience: UInt8, Sendable, CaseIterable {
  case fields, woods, coast, pass

  /// Where on Aeolia (or a climb island) a point is, by the island's own country and woods.
  public static func at(x: Double, y: Double, elevationM: Double) -> Ambience {
    if WorldMap.aeolia.island(x: x, y: y) != nil {
      return elevationM > 1_500 ? .pass : (elevationM < 15 ? .coast : .woods)
    }
    if elevationM > 700 { return .pass }
    if IslandTerrain.forest(x: x, y: y, elevationM: elevationM) > 0.35 { return .woods }
    if IslandTerrain.style(x: x, y: y) == .coast || elevationM < 2 { return .coast }
    return .fields
  }
}

/// A one-off sound: a chime when a workout's interval changes or a segment starts or finishes.
nonisolated public enum SoundCue: UInt8, Sendable {
  case intervalChange, segmentStart, segmentFinish
}

/// What the ride plays: everything, only the interval, segment and finish chimes (the rest silent, so a workout's
/// changes aren't missed under the TV), or nothing.
nonisolated public enum SoundMode: String, Sendable, CaseIterable, Identifiable {
  case on, chimesOnly, off

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .on: "On"
    case .chimesOnly: "Chimes only"
    case .off: "Off"
    }
  }

  /// What the bike, wind, country and crowds play at, beside the volume.
  public var worldGain: Double { self == .on ? 1 : 0 }
  /// What the chimes play at, beside the volume.
  public var chimeGain: Double { self == .off ? 0 : 1 }
}

/// What the ride sounds like at a moment: each layer's loudness (0–1) and what drives its pitch or rhythm. The app's
/// audio engine renders it with `SoundSynth`; it's computed from the ride, so tests can check it without a speaker.
nonisolated public struct SoundLevels: Hashable, Sendable {
  /// Freewheel pawls ticking while coasting; ticks per second.
  public var freewheel = 0.0
  public var freewheelRate = 0.0
  /// The chain over the teeth while pedalling; the tooth-mesh frequency (Hz) and the pedal stroke (Hz).
  public var drivetrain = 0.0
  public var meshHz = 0.0
  public var strokeHz = 0.0
  /// Tyres on the road: loudness, metres per second, and what the road is.
  public var tyres = 0.0
  public var speed = 0.0
  public var surface = RoadSurface.asphalt
  /// Air past the ears, rising steeply with speed.
  public var wind = 0.0
  /// The country's bed: fields and woods sing, the coast washes, the pass blows; night swaps birds for crickets.
  public var ambience = Ambience.fields
  public var ambienceLevel = 0.0
  public var daylight = 1.0
  /// Rain on the road and the weather's wind in the trees.
  public var rain = 0.0
  public var gusts = 0.0
  /// Crowds along the last few hundred metres of a climb or sprint, loudest at the line.
  public var crowd = 0.0
  /// People talking in a town square as the rider passes through it.
  public var murmur = 0.0
  /// How much of a tunnel's echo the mix gets (0–1), rising through its portals.
  public var reverb = 0.0

  public init() {}
}

/// Turns the ride's state into `SoundLevels` (convention: Zephyr, after what a bike on a road sounds like and Zwift's
/// mix: drivetrain and tyres under the wind, the country quiet beneath them, cues just above).
nonisolated public enum Soundscape {
  public struct Input: Sendable {
    public var speed: Double
    public var cadence: Double
    public var power: Double
    public var surface: RoadSurface
    public var ambience: Ambience
    public var atmosphere: Atmosphere
    /// 0–1: how close the rider is to a crowd at a climb's top or a sprint's line (`crowd(on:at:)`).
    public var crowd: Double
    /// 0–1: how close the rider is to a town square with people in it (`WorldLife.townSquare`).
    public var townSquare: Double
    /// 0–1: how far into a tunnel the rider is (`tunnel(on:at:)`).
    public var tunnel: Double
    public var paused: Bool

    public init(speed: Double, cadence: Double, power: Double, surface: RoadSurface, ambience: Ambience,
                atmosphere: Atmosphere, crowd: Double, townSquare: Double = 0, tunnel: Double = 0, paused: Bool) {
      self.speed = speed
      self.cadence = cadence
      self.power = power
      self.surface = surface
      self.ambience = ambience
      self.atmosphere = atmosphere
      self.crowd = crowd
      self.townSquare = townSquare
      self.tunnel = tunnel
      self.paused = paused
    }
  }

  /// A 700×28c wheel rolls about 2.1 m a turn; a 36-tooth ratchet ticks 36 times a turn; a 50-tooth ring meshes 50.
  public static let wheelM = 2.1
  public static let ratchetTeeth = 36.0
  public static let ringTeeth = 50.0
  /// Coasting: no pedals turning, or too little power to drive the hub.
  public static let coastCadence = 15.0
  public static let coastPower = 10.0

  public static func levels(_ input: Input) -> SoundLevels {
    var out = SoundLevels()
    out.ambience = input.ambience
    out.daylight = input.atmosphere.daylight
    out.ambienceLevel = input.ambience == .pass ? 0.5 : 0.4
    out.rain = input.atmosphere.weather.rain
    out.gusts = min(1, input.atmosphere.weather.windSpeed / 12)
    // The square's chatter sits a little under the country's bed, and goes on while the rider stops.
    out.murmur = input.townSquare * 0.35
    // Under the hill the country and weather fall away and the bore echoes; the rider's own air stays.
    let under = min(1, max(0, input.tunnel))
    out.reverb = under
    out.ambienceLevel *= 1 - 0.85 * under
    out.rain *= 1 - under
    out.gusts *= 1 - under
    guard !input.paused else { return out }
    let speed = max(0, input.speed)
    let rolling = min(1, speed / 2)
    let coasting = input.cadence < coastCadence || input.power < coastPower
    out.speed = speed
    out.surface = input.surface
    out.freewheel = coasting ? rolling * 0.35 : 0
    out.freewheelRate = speed / wheelM * ratchetTeeth
    out.drivetrain = coasting ? 0 : min(1, input.cadence / 90) * (0.25 + 0.25 * min(1, input.power / 300))
    out.meshHz = input.cadence / 60 * ringTeeth
    out.strokeHz = input.cadence / 60 * 2
    out.tyres = rolling * min(1, 0.25 + speed / 14) * tyreLoudness(input.surface)
    out.wind = min(1, pow(speed / 16, 2)) * 0.6
    out.crowd = input.crowd * 0.7
    return out
  }

  /// How loud each surface is under the tyres beside smooth asphalt.
  public static func tyreLoudness(_ surface: RoadSurface) -> Double {
    switch surface {
    case .asphalt: 0.35
    case .worn, .concrete: 0.5
    case .bricks: 0.6
    case .boardwalk: 0.7
    case .gravel, .hardpack, .forest: 0.8
    case .chunky: 0.95
    case .sand: 0.55
    case .cobbles: 1
    }
  }

  /// A tunnel's sound eases in from `portalOutsideM` before a portal to full `portalInsideM` inside it.
  public static let portalOutsideM = 20.0
  public static let portalInsideM = 30.0

  public static func tunnel(on route: Route, at distanceM: Double) -> Double {
    let d = route.wrap(distanceM)
    return route.tunnels.map { t in
      let inside = min(d - t.startM, t.endM - d)
      return min(1, max(0, (inside + portalOutsideM) / (portalOutsideM + portalInsideM)))
    }.max() ?? 0
  }

  /// Crowds line the last `leadM` metres to every climb and sprint segment's line and a little past it, and gather at
  /// the Alpe's hairpins (`WorldLife.hairpinCrowd`).
  public static let leadM = 300.0
  public static let trailM = 60.0

  public static func crowd(on route: Route, at distanceM: Double) -> Double {
    let d = route.wrap(distanceM), here = route.position(at: d)
    let lines = route.segments.filter { $0.segment.kind != .sector }.map { segment in
      let before = segment.endM - d
      if before >= 0, before < leadM { return 1 - before / leadM }
      if before < 0, -before < trailM { return 1 + before / trailM }
      return 0
    }.max() ?? 0
    return max(lines, WorldLife.hairpinCrowd(x: here.x, y: here.y))
  }
}
