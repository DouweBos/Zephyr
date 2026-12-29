import Foundation

// The building blocks of the ride's sound, all synthesized: noise, filters, smoothing and the scheduled voices (birds,
// gulls, bells, impacts). Plain value types with no allocation, safe to run on the audio thread.

/// A fast, deterministic noise source (xorshift32).
nonisolated struct Noise32 {
  private var state: UInt32

  init(seed: UInt32) {
    state = seed == 0 ? 0x9E37_79B9 : seed
  }

  /// Uniform in -1...1.
  mutating func next() -> Float {
    state ^= state << 13
    state ^= state >> 17
    state ^= state << 5
    return Float(Int32(bitPattern: state)) / Float(Int32.max)
  }

  /// Uniform in 0...1.
  mutating func unit() -> Float { next() * 0.5 + 0.5 }
}

/// A state-variable filter (Simper's trapezoidal form): stable while its cutoff moves every sample.
nonisolated struct SVF {
  private var ic1 = Float(0), ic2 = Float(0)
  private var g = Float(0), k = Float(1), a1 = Float(0), a2 = Float(0), a3 = Float(0)

  init(cutoff: Float, q: Float, sampleRate: Float) {
    tune(cutoff: cutoff, q: q, sampleRate: sampleRate)
  }

  mutating func tune(cutoff: Float, q: Float, sampleRate: Float) {
    g = tan(Float.pi * min(cutoff, sampleRate * 0.45) / sampleRate)
    k = 1 / max(q, 0.05)
    a1 = 1 / (1 + g * (g + k))
    a2 = g * a1
    a3 = g * a2
  }

  /// Low, band and high pass of one sample.
  mutating func run(_ x: Float) -> (low: Float, band: Float, high: Float) {
    let v3 = x - ic2
    let v1 = a1 * ic1 + a2 * v3
    let v2 = ic2 + a2 * ic1 + a3 * v3
    ic1 = 2 * v1 - ic1
    ic2 = 2 * v2 - ic2
    return (v2, v1, x - k * v1 - v2)
  }
}

/// Eases a level toward its target over about `seconds`, so nothing clicks when it changes.
nonisolated struct Smoothed {
  var value = Float(0)
  private let k: Float

  init(seconds: Float, sampleRate: Float) {
    k = 1 - exp(-1 / (seconds * sampleRate))
  }

  mutating func toward(_ target: Float) -> Float {
    value += (target - value) * k
    return value
  }
}

/// A burst that decays from 1: the strike of a tick, a stone or a plank.
nonisolated struct Strike {
  var level = Float(0)
  private let decay: Float

  init(seconds: Float, sampleRate: Float) {
    decay = exp(-1 / (seconds * sampleRate))
  }

  mutating func hit(_ strength: Float = 1) { level = max(level, strength) }

  mutating func next() -> Float {
    level *= decay
    return level
  }
}

/// Events that come round at a rate with some scatter: freewheel pawls, stones, planks, raindrops.
nonisolated struct Pulses {
  private var phase = Float(0)

  /// Whether one falls in this sample; `jitter` (0–1) scatters the gaps.
  mutating func tick(rate: Float, sampleRate: Float, jitter: Float, noise: inout Noise32) -> Bool {
    guard rate > 0 else { return false }
    phase += rate / sampleRate
    guard phase >= 1 else { return false }
    phase = -jitter * noise.unit()
    return true
  }
}

/// One songbird phrase or one gull call at a time, panned where it sings from.
nonisolated struct Caller {
  private var phase = Float(0)
  private var t = Float(0)
  private var length = Float(0)
  private var from = Float(0), to = Float(0)
  private var notes = 1, gull = false
  private(set) var pan = Float(0.5)
  private var loudness = Float(0)
  var isSinging: Bool { t < length }

  mutating func bird(_ noise: inout Noise32) {
    from = 2_600 + 2_400 * noise.unit()
    to = from * (0.7 + 0.7 * noise.unit())
    notes = 1 + Int(noise.unit() * 5)
    length = (0.06 + 0.1 * noise.unit()) * Float(notes)
    start(&noise, gull: false)
  }

  mutating func gullCall(_ noise: inout Noise32) {
    from = 850 + 200 * noise.unit()
    to = from * 1.5
    notes = 1 + Int(noise.unit() * 3)
    length = 0.38 * Float(notes)
    start(&noise, gull: true)
  }

  private mutating func start(_ noise: inout Noise32, gull: Bool) {
    self.gull = gull
    t = 0
    pan = 0.15 + 0.7 * noise.unit()
    loudness = 0.4 + 0.6 * noise.unit()
  }

  mutating func next(sampleRate: Float) -> Float {
    guard t < length else { return 0 }
    let note = length / Float(notes)
    let within = t.truncatingRemainder(dividingBy: note) / note
    // A rise then a fall within each note: the gull's "kee-ow", the bird's sweep.
    let bend = gull ? sin(within * .pi) : within
    let hz = from + (to - from) * bend
    phase += hz / sampleRate
    if phase > 1 { phase -= 1 }
    let envelope = sin(within * .pi) * loudness
    t += 1 / sampleRate
    let w = 2 * Float.pi * phase
    return gull ? envelope * (sin(w) + 0.5 * sin(2 * w) + 0.3 * sin(3 * w)) * 0.5 : envelope * sin(w)
  }
}

/// A small bell for the cues: three partials decaying over about a second.
nonisolated struct Bell {
  private var phase = (Float(0), Float(0), Float(0))
  private var hz = Float(0)
  private var level = Float(0)
  private var delay = 0
  private let decay: Float

  init(sampleRate: Float) {
    decay = exp(-1 / (0.55 * sampleRate))
  }

  var isRinging: Bool { delay > 0 || level > 0.0005 }

  mutating func strike(hz: Float, after samples: Int) {
    self.hz = hz
    delay = samples
    level = 0
  }

  mutating func next(sampleRate: Float) -> Float {
    if delay > 0 {
      delay -= 1
      if delay == 0 { level = 1 }
      return 0
    }
    guard level > 0.0005 else { return 0 }
    level *= decay
    phase.0 = (phase.0 + hz / sampleRate).truncatingRemainder(dividingBy: 1)
    phase.1 = (phase.1 + hz * 2.01 / sampleRate).truncatingRemainder(dividingBy: 1)
    phase.2 = (phase.2 + hz * 3.02 / sampleRate).truncatingRemainder(dividingBy: 1)
    let w = 2 * Float.pi
    return level * (sin(w * phase.0) + 0.35 * level * sin(w * phase.1) + 0.15 * level * sin(w * phase.2))
  }
}

/// One voice of a town square's chatter: syllables a fifth of a second long, each a vowel through its two formants over
/// a voiced buzz and breath, now and then a pause; heard together, the murmur of people talking.
nonisolated struct Chatter {
  private var f1: SVF, f2: SVF
  private var phase = Float(1), rate = Float(5), loud = Float(0)
  private var pitchPhase = Float(0), pitch = Float(150)
  let pan: Float

  init(sampleRate: Float, pan: Float, pitch: Float) {
    f1 = SVF(cutoff: 500, q: 5, sampleRate: sampleRate)
    f2 = SVF(cutoff: 1_500, q: 6, sampleRate: sampleRate)
    self.pan = pan
    self.pitch = pitch
  }

  /// Once a block: past the end of a syllable, the next one's vowel, length and loudness, or a pause.
  mutating func step(frames: Int, sampleRate: Float, noise: inout Noise32) {
    phase += rate * Float(frames) / sampleRate
    guard phase >= 1 else { return }
    phase = 0
    rate = 3.5 + 3 * noise.unit()
    loud = noise.unit() < 0.3 ? 0 : 0.4 + 0.6 * noise.unit()
    f1.tune(cutoff: 300 + 500 * noise.unit(), q: 5, sampleRate: sampleRate)
    f2.tune(cutoff: 900 + 1_500 * noise.unit(), q: 6, sampleRate: sampleRate)
    pitch *= 0.94 + 0.12 * noise.unit()
    pitch = min(max(pitch, 95), 260)
  }

  mutating func next(_ noise: inout Noise32, sampleRate: Float) -> Float {
    guard loud > 0 else { return 0 }
    let envelope = sin(Float.pi * min(phase, 1))
    pitchPhase = (pitchPhase + pitch / sampleRate).truncatingRemainder(dividingBy: 1)
    let source = (2 * pitchPhase - 1) * 0.6 + noise.next() * 0.4
    return (f1.run(source).band + f2.run(source).band * 0.6) * envelope * envelope * loud
  }
}
