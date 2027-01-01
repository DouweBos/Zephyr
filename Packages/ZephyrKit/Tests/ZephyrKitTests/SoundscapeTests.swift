import Foundation
import Testing
@testable import ZephyrKit

struct SoundscapeTests {
  private func input(speed: Double = 10, cadence: Double = 90, power: Double = 200, surface: RoadSurface = .asphalt,
                     ambience: Ambience = .fields, atmosphere: Atmosphere = .afternoon, crowd: Double = 0,
                     townSquare: Double = 0, paused: Bool = false) -> Soundscape.Input {
    Soundscape.Input(speed: speed, cadence: cadence, power: power, surface: surface, ambience: ambience,
                     atmosphere: atmosphere, crowd: crowd, townSquare: townSquare, paused: paused)
  }

  /// RMS of each channel over `seconds` of the synth playing `levels`, after a second to settle.
  private func loudness(_ levels: SoundLevels, seconds: Double = 1, cue: SoundCue? = nil, volume: Double = 1,
                        mode: SoundMode = .on, peak: UnsafeMutablePointer<Float>? = nil) -> (left: Double, right: Double) {
    let synth = SoundSynth(sampleRate: 48_000)
    synth.setVolume(volume, mode: mode)
    synth.set(levels)
    let block = 512
    let left = UnsafeMutablePointer<Float>.allocate(capacity: block), right = UnsafeMutablePointer<Float>.allocate(capacity: block)
    defer { left.deallocate(); right.deallocate() }
    for _ in 0..<(48_000 / block) { synth.render(frames: block, left: left, right: right) }
    if let cue { synth.cue(cue) }
    var sumL = 0.0, sumR = 0.0, n = 0
    for _ in 0..<Int(seconds * 48_000 / Double(block)) {
      synth.render(frames: block, left: left, right: right)
      for i in 0..<block {
        sumL += Double(left[i] * left[i])
        sumR += Double(right[i] * right[i])
        peak?.pointee = max(peak?.pointee ?? 0, abs(left[i]), abs(right[i]))
      }
      n += block
    }
    return ((sumL / Double(n)).squareRoot(), (sumR / Double(n)).squareRoot())
  }

  @Test func coastingTicksAndPedallingHums() {
    let coasting = Soundscape.levels(input(cadence: 0, power: 0))
    #expect(coasting.freewheel > 0 && coasting.drivetrain == 0)
    #expect(abs(coasting.freewheelRate - 10 / Soundscape.wheelM * Soundscape.ratchetTeeth) < 1e-9)
    let pedalling = Soundscape.levels(input())
    #expect(pedalling.freewheel == 0 && pedalling.drivetrain > 0)
    #expect(pedalling.meshHz == 75 && pedalling.strokeHz == 3)
    // Stopped: no ticking, no tyres, no wind; the country still sounds.
    let stopped = Soundscape.levels(input(speed: 0, cadence: 0, power: 0))
    #expect(stopped.freewheel == 0 && stopped.tyres == 0 && stopped.wind == 0 && stopped.ambienceLevel > 0)
  }

  @Test func roughRoadsAreLouderAndWindRisesWithSpeed() {
    let asphalt = Soundscape.levels(input(surface: .asphalt)), cobbles = Soundscape.levels(input(surface: .cobbles))
    #expect(cobbles.tyres > asphalt.tyres * 2)
    #expect(Soundscape.levels(input(speed: 14)).wind > Soundscape.levels(input(speed: 7)).wind * 3)
    var cobbled = SoundLevels(), smooth = SoundLevels()
    cobbled.tyres = cobbles.tyres; cobbled.speed = 10; cobbled.surface = .cobbles
    smooth.tyres = asphalt.tyres; smooth.speed = 10
    #expect(loudness(cobbled).left > loudness(smooth).left * 1.5)
  }

  @Test func pausedRidesKeepOnlyTheCountry() {
    let paused = Soundscape.levels(input(paused: true))
    #expect(paused.tyres == 0 && paused.wind == 0 && paused.drivetrain == 0 && paused.freewheel == 0)
    var silent = SoundLevels()
    silent.ambienceLevel = 0
    #expect(loudness(silent).left < 1e-6)
  }

  @Test func everyLayerSoundsAndNothingClips() {
    var all = Soundscape.levels(input(speed: 18, cadence: 110, power: 900, surface: .cobbles, ambience: .coast, crowd: 1,
                                      townSquare: 1))
    all.rain = 1
    all.gusts = 1
    var peak = Float(0)
    let level = loudness(all, cue: .segmentFinish, peak: &peak)
    #expect(level.left > 0.05 && level.right > 0.05)
    #expect(peak < 1)
    for ambience in Ambience.allCases {
      var bed = SoundLevels()
      bed.ambience = ambience
      bed.ambienceLevel = 0.5
      #expect(loudness(bed, seconds: 4).left > 0.001, "\(ambience)")
    }
  }

  @Test func cuesRingAndVolumeScales() {
    var quiet = SoundLevels()
    quiet.ambienceLevel = 0
    #expect(loudness(quiet, seconds: 0.4, cue: .intervalChange).left > 0.01)
    let bed = Soundscape.levels(input())
    let full = loudness(bed).left, half = loudness(bed, volume: 0.3).left
    #expect(half < full * 0.5 && loudness(bed, volume: 0).left < 1e-6)
  }

  @Test func chimesOnlyRingsTheBellsAndSilencesTheRest() {
    var everything = Soundscape.levels(input(speed: 14, surface: .cobbles, ambience: .coast, crowd: 1, townSquare: 1))
    everything.rain = 1
    everything.gusts = 1
    // The bike, wind, country, weather and crowds go silent; they play in full with sound on.
    #expect(loudness(everything, mode: .chimesOnly).left < 1e-6)
    #expect(loudness(everything, mode: .on).left > 0.05)
    // Each chime still rings, as loud as with sound on.
    var quiet = SoundLevels()
    quiet.ambienceLevel = 0
    for cue in [SoundCue.intervalChange, .segmentStart, .segmentFinish] {
      let chimes = loudness(quiet, seconds: 0.4, cue: cue, volume: 0.7, mode: .chimesOnly).left
      let on = loudness(quiet, seconds: 0.4, cue: cue, volume: 0.7, mode: .on).left
      #expect(chimes > 0.01 && abs(chimes - on) < on * 0.01, "\(cue)")
      #expect(loudness(quiet, seconds: 0.4, cue: cue, volume: 0.7, mode: .off).left < 1e-6, "\(cue)")
    }
    // The volume scales the chimes in chimes only too.
    #expect(loudness(quiet, seconds: 0.4, cue: .intervalChange, volume: 0.3, mode: .chimesOnly).left
      < loudness(quiet, seconds: 0.4, cue: .intervalChange, volume: 1, mode: .chimesOnly).left * 0.5)
  }

  @Test func theAlpesHairpinCrowdsAreHeard() throws {
    let route = try #require(TestRoutes.route(id: "alpe-dhuez"))
    #expect(WorldLife.hairpinCrowds.count >= 15)
    let distances = Array(stride(from: 0.0, to: route.lengthM, by: Route.spacing))
    for knot in WorldLife.hairpinCrowds {
      let nearest = try #require(distances.min { a, b in
        let p = route.position(at: a), q = route.position(at: b)
        return hypot(p.x - knot.x, p.y - knot.y) < hypot(q.x - knot.x, q.y - knot.y)
      })
      // The Koppenberg's steep crowd is on another island.
      let p = route.position(at: nearest)
      guard hypot(p.x - knot.x, p.y - knot.y) < 50 else { continue }
      #expect(Soundscape.crowd(on: route, at: nearest) > 0.9)
    }
    let quiet = distances.filter { Soundscape.crowd(on: route, at: $0) == 0 }
    #expect(Double(quiet.count) > Double(distances.count) * 0.3, "the crowd isn't everywhere")
  }

  @Test func crowdsLineTheClimbTopsAndSprintLines() throws {
    let route = try #require(TestRoutes.aeolia.first { $0.segments.contains { $0.segment.kind == .climb } })
    let climb = try #require(route.segments.first { $0.segment.kind == .climb })
    #expect(Soundscape.crowd(on: route, at: climb.endM) > 0.99)
    #expect(abs(Soundscape.crowd(on: route, at: climb.endM - 150) - 0.5) < 0.01)
    #expect(Soundscape.crowd(on: route, at: climb.endM + 200) == 0 || route.segments.count > 1)
    #expect(Soundscape.crowd(on: route, at: climb.startM - 10) < 1)
  }

  @Test func townSquaresWithPeopleMurmur() throws {
    // Full in the square where its knots of people stand, fading out down the street, silent out of town and in hamlets.
    for square in WorldLife.squares { #expect(WorldLife.townSquare(x: square.x + 40, y: square.y) == 1) }
    let market = try #require(WorldMap.aeolia.junction("market"))
    #expect(WorldLife.townSquare(x: market.x + 115, y: market.y) > 0.4 && WorldLife.townSquare(x: market.x + 115, y: market.y) < 0.6)
    #expect(WorldLife.townSquare(x: market.x + 400, y: market.y) == 0)
    let hamlets = Town.aeolia.filter { $0.kind == .hamlet }.compactMap { WorldMap.aeolia.junction($0.junction) }
    #expect(hamlets.allSatisfy { j in WorldLife.squares.allSatisfy { hypot($0.x - j.x, $0.y - j.y) > 1 } })
    #expect(WorldLife.squares.count == Town.aeolia.filter { $0.kind != .hamlet }.count)
    // Mixed under the country's bed, and heard while stopped.
    let square = Soundscape.levels(input(townSquare: 1, paused: true))
    #expect(square.murmur > 0.2 && square.murmur < square.ambienceLevel)
    #expect(Soundscape.levels(input()).murmur == 0)
    var murmur = SoundLevels()
    murmur.ambienceLevel = 0
    murmur.murmur = square.murmur
    let heard = loudness(murmur, seconds: 2)
    #expect(heard.left > 0.003 && heard.right > 0.003)
  }

  @Test func theCountryFollowsTheIsland() {
    #expect(Ambience.at(x: 0, y: 0, elevationM: 1_200) == .pass)
    #expect(Ambience.at(x: -9_000, y: 0, elevationM: 5.5) == .fields)
    let woods = stride(from: -6_000.0, to: 6_000, by: 250).contains { x in
      Ambience.at(x: x, y: 1_000, elevationM: 150) == .woods
    }
    #expect(woods)
  }

  /// ZEPHYR_SOUND_WAVS=<folder> swift test --filter rendersScenesToListenTo: eight seconds of each scene as a wav, with
  /// the recordings in ZEPHYR_SOUND_CLIPS (see `SoundRecordingsTests.recording`) when it's set.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["ZEPHYR_SOUND_WAVS"] != nil))
  func rendersScenesToListenTo() throws {
    let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ZEPHYR_SOUND_WAVS"]))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let night = Atmosphere(hour: 23, dayOfYear: WorldClock.equinox, weather: .rain, wetness: 1)
    let scenes: [(String, Soundscape.Input, SoundCue?)] = [
      ("coasting", input(speed: 9, cadence: 0, power: 0), nil),
      ("pedalling", input(speed: 10, cadence: 92, power: 230), .intervalChange),
      ("cobbles", input(speed: 9, surface: .cobbles), nil),
      ("gravel", input(speed: 8, surface: .gravel, ambience: .woods), nil),
      ("boardwalk", input(speed: 7, surface: .boardwalk, ambience: .coast), nil),
      ("town-square", input(speed: 6, surface: .bricks, townSquare: 1), nil),
      ("descent", input(speed: 17, cadence: 0, power: 0, ambience: .pass), nil),
      ("summit", input(speed: 4, cadence: 70, power: 300, ambience: .pass, crowd: 1), .segmentFinish),
      ("night-rain", input(speed: 9, atmosphere: night), .segmentStart),
    ]
    for (name, scene, cue) in scenes {
      let synth = SoundSynth(sampleRate: 48_000)
      for r in SoundRecording.allCases { if let clip = SoundRecordingsTests.recording(r) { synth.load(clip, as: r) } }
      synth.set(Soundscape.levels(scene))
      var pcm = Data()
      let block = 480
      let left = UnsafeMutablePointer<Float>.allocate(capacity: block), right = UnsafeMutablePointer<Float>.allocate(capacity: block)
      defer { left.deallocate(); right.deallocate() }
      for b in 0..<(8 * 100) {
        if b == 300, let cue { synth.cue(cue) }
        synth.render(frames: block, left: left, right: right)
        for i in 0..<block {
          for sample in [left[i], right[i]] { withUnsafeBytes(of: Int16(sample * 32_767).littleEndian) { pcm.append(contentsOf: $0) } }
        }
      }
      var wav = Data("RIFF".utf8)
      func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
      func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
      u32(UInt32(36 + pcm.count)); wav.append(contentsOf: Data("WAVEfmt ".utf8)); u32(16); u16(1); u16(2)
      u32(48_000); u32(48_000 * 4); u16(4); u16(16); wav.append(contentsOf: Data("data".utf8)); u32(UInt32(pcm.count))
      try (wav + pcm).write(to: folder.appendingPathComponent("\(name).wav"))
    }
  }

  /// spec/composites/tunnels.md: inside, the reverb rises and the country and weather fall away, easing at the portals.
  @Test func aTunnelAddsReverbAndQuietsTheCountry() throws {
    let points = (0...100).map { "[\($0 * 10), \($0 * 10), 0, 50, 0, 0]" }.joined(separator: ",")
    let json = #"{"id": "t", "isLoop": false, "points": [\#(points)], "tunnels": [{"startM": 300, "endM": 700}]}"#
    let route = try #require(Route(engineJSON: Data(json.utf8)))
    #expect(Soundscape.tunnel(on: route, at: 200) == 0)
    #expect(Soundscape.tunnel(on: route, at: 290) > 0 && Soundscape.tunnel(on: route, at: 310) < 1)
    #expect(Soundscape.tunnel(on: route, at: 500) == 1)
    #expect(Soundscape.tunnel(on: route, at: 690) < 1)
    var rainy = Atmosphere.afternoon
    rainy.weather.rain = 0.8
    var outside = input(atmosphere: rainy)
    var inside = outside
    inside.tunnel = Soundscape.tunnel(on: route, at: 500)
    outside.tunnel = Soundscape.tunnel(on: route, at: 100)
    let (open, under) = (Soundscape.levels(outside), Soundscape.levels(inside))
    #expect(open.reverb == 0 && under.reverb == 1)
    #expect(under.ambienceLevel < open.ambienceLevel * 0.2 && under.rain == 0)
    #expect(under.wind == open.wind && under.tyres == open.tyres)
  }
}
