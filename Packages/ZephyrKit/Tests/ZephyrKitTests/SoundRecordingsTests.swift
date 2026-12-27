import Foundation
import Testing
@testable import ZephyrKit

struct SoundRecordingsTests {
  /// A clip of `seconds` of a sine at `hz`, a whole number of cycles so it loops cleanly.
  static func sine(_ hz: Double, seconds: Double = 1, amplitude: Float = 0.1) -> SoundClip {
    let n = Int(seconds * 48_000)
    return SoundClip(samples: (0..<n).map { amplitude * Float(sin(2 * .pi * hz * Double($0) / 48_000)) }, sampleRate: 48_000)
  }

  /// The bundled recordings decoded to 32-bit float WAVs at 48 kHz (`afconvert -f WAVE -d LEF32@48000`), if a folder
  /// of them is named by ZEPHYR_SOUND_CLIPS.
  static func recording(_ r: SoundRecording) -> SoundClip? {
    guard let folder = ProcessInfo.processInfo.environment["ZEPHYR_SOUND_CLIPS"],
          let data = try? Data(contentsOf: URL(fileURLWithPath: folder).appendingPathComponent(r.fileName + ".wav")),
          let chunk = data.range(of: Data("data".utf8)) else { return nil }
    let samples = data[(chunk.upperBound + 4)...].withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    return SoundClip(samples: samples, sampleRate: 48_000)
  }

  /// Renders `seconds` after three to settle: the left channel, then the right if `both`.
  static func render(_ levels: SoundLevels, clips: [(SoundRecording, SoundClip)], seconds: Double = 2,
                     volume: Double = 1, both: Bool = false) -> [Float] {
    let synth = SoundSynth(sampleRate: 48_000)
    synth.setVolume(volume)
    for (r, clip) in clips { synth.load(clip, as: r) }
    synth.set(levels)
    let block = 700
    let left = UnsafeMutablePointer<Float>.allocate(capacity: block), right = UnsafeMutablePointer<Float>.allocate(capacity: block)
    defer { left.deallocate(); right.deallocate() }
    var out: [Float] = [], outR: [Float] = []
    for b in 0..<Int((3 + seconds) * 48_000 / Double(block)) {
      synth.render(frames: block, left: left, right: right)
      guard b >= 3 * 48_000 / block else { continue }
      out.append(contentsOf: UnsafeBufferPointer(start: left, count: block))
      if both { outR.append(contentsOf: UnsafeBufferPointer(start: right, count: block)) }
    }
    return out + outR
  }

  static func rmsDB(_ x: [Float]) -> Double {
    20 * log10((x.reduce(0) { $0 + Double($1 * $1) } / Double(max(x.count, 1))).squareRoot())
  }

  /// Share of the signal's power at `hz` (Goertzel).
  static func share(_ x: [Float], at hz: Double) -> Double {
    let w = 2 * Double.pi * hz / 48_000, c = 2 * cos(w)
    var s1 = 0.0, s2 = 0.0
    for v in x {
      let s = Double(v) + c * s1 - s2
      s2 = s1
      s1 = s
    }
    let power = (s1 * s1 + s2 * s2 - c * s1 * s2) * 2 / Double(x.count)
    return power / max(x.reduce(0) { $0 + Double($1 * $1) }, 1e-12)
  }

  private func crowd() -> SoundLevels {
    var l = SoundLevels()
    l.crowd = 0.7
    return l
  }

  @Test func aRecordingPlaysInPlaceOfItsSynthesizedVoice() {
    let synthesized = Self.render(crowd(), clips: [])
    let recorded = Self.render(crowd(), clips: [(.crowd, Self.sine(1_000))])
    #expect(Self.share(synthesized, at: 1_000) < 0.05)
    #expect(Self.share(recorded, at: 1_000) > 0.9)
  }

  @Test func loopsWrapWithoutAClick() {
    // A 0.25 s loop wraps eight times in the two seconds; a click at the seam would jump far past a sine's steepest
    // step (the soft clip flattens the peaks a little more than the slope through zero, hence the margin).
    let out = Self.render(crowd(), clips: [(.crowd, Self.sine(400, seconds: 0.25))])
    let steepest = zip(out, out.dropFirst()).map { abs($1 - $0) }.max() ?? 1
    let peak = out.map(abs).max() ?? 0
    #expect(steepest < peak * Float(2 * Double.pi * 400 / 48_000) * 1.25)
  }

  @Test func roughRoadRecordingsFollowTheSpeed() {
    func pitch(_ speed: Double) -> Double {
      var l = SoundLevels()
      l.tyres = 0.6
      l.speed = speed
      l.surface = .gravel
      let out = Self.render(l, clips: [(.gravel, Self.sine(300, amplitude: 0.5))])
      return [Double](stride(from: 200.0, to: 500, by: 1)).max { Self.share(out, at: $0) < Self.share(out, at: $1) } ?? 0
    }
    let base = SoundRecording.gravel.recordedSpeed
    #expect(abs(pitch(base) - 300) < 4)
    #expect(abs(pitch(base * 1.2) - 360) < 6)
    // Clamped, so a crawl or a sprint never turns the road into a drone or a squeal.
    #expect(abs(pitch(base * 3) - 405) < 6)
  }

  @Test func freewheelClicksComeAtTheRatchetRate() {
    // Twelve slots, each a single spike at its start.
    let slot = Int(48_000 * 0.03)
    let bank = (0..<(slot * 12)).map { $0 % slot == 0 ? Float(1) : 0 }
    var l = SoundLevels()
    l.freewheel = 0.35
    l.freewheelRate = 60
    let out = Self.render(l, clips: [(.freewheel, SoundClip(samples: bank, sampleRate: 48_000))])
    let clicks = out.filter { abs($0) > 0.1 }.count
    // The pawls' scatter (up to 15 % of a gap) slows the mean rate a little.
    #expect(Double(clicks) / 2 > 60 * 0.85 && Double(clicks) / 2 <= 61)
  }

  @Test func volumeStillScalesAndNothingClipsWithEveryRecording() {
    var all = Soundscape.levels(Soundscape.Input(speed: 9, cadence: 0, power: 0, surface: .cobbles, ambience: .woods,
                                                 atmosphere: .afternoon, crowd: 1, paused: false))
    all.rain = 1
    all.gusts = 1
    var noise = Noise32(seed: 7)
    // Noise at -15 dBFS RMS, louder than any prepared recording.
    let loud = SoundClip(samples: (0..<48_000).map { _ in noise.next() * 0.3 }, sampleRate: 48_000)
    let clips = SoundRecording.allCases.map { ($0, loud) }
    let full = Self.render(all, clips: clips)
    #expect((full.map(abs).max() ?? 1) < 1)
    #expect(Self.rmsDB(Self.render(all, clips: clips, volume: 0.3)) < Self.rmsDB(full) - 6)
    #expect((Self.render(all, clips: clips, volume: 0).map(abs).max() ?? 1) < 1e-4)
  }

  /// ZEPHYR_SOUND_CLIPS=<folder of decoded recordings> swift test --filter recordingsSitWhereTheSynthDid
  @Test(.enabled(if: ProcessInfo.processInfo.environment["ZEPHYR_SOUND_CLIPS"] != nil))
  func recordingsSitWhereTheSynthDid() throws {
    func levels(_ set: (inout SoundLevels) -> Void) -> SoundLevels {
      var l = SoundLevels()
      set(&l)
      return l
    }
    let scenes: [(SoundRecording, SoundLevels)] = [
      (.crowd, crowd()),
      (.coast, levels { $0.ambience = .coast; $0.ambienceLevel = 0.4 }),
      (.fields, levels { $0.ambience = .fields; $0.ambienceLevel = 0.4 }),
      (.woods, levels { $0.ambience = .woods; $0.ambienceLevel = 0.4 }),
      (.night, levels { $0.ambience = .fields; $0.ambienceLevel = 0.4; $0.daylight = 0 }),
      (.leaves, levels { $0.ambience = .woods; $0.ambienceLevel = 0.4; $0.gusts = 0.3 }),
      (.rain, levels { $0.rain = 1 }),
      (.pass, levels { $0.ambience = .pass; $0.ambienceLevel = 0.5 }),
      (.gravel, levels { $0.tyres = 0.5; $0.speed = 6; $0.surface = .gravel }),
      (.cobbles, levels { $0.tyres = 0.6; $0.speed = 7; $0.surface = .cobbles }),
      (.freewheel, levels { $0.freewheel = 0.35; $0.freewheelRate = 9 / Soundscape.wheelM * Soundscape.ratchetTeeth }),
    ]
    for (r, scene) in scenes {
      // The birds' recordings go in together, as the app loads them.
      let loads: [SoundRecording] = r == .fields || r == .woods ? [.fields, .woods] : [r]
      let clips = try loads.map { ($0, try #require(Self.recording($0))) }
      let synthesized = Self.rmsDB(Self.render(scene, clips: [], seconds: 12, both: true))
      let recorded = Self.rmsDB(Self.render(scene, clips: clips, seconds: 12, both: true))
      #expect(abs(synthesized - recorded) < 2, "\(r): synth \(synthesized) dB, recorded \(recorded) dB")
    }
  }
}
