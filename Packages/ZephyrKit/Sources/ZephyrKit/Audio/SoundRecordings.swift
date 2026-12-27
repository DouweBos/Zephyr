import Foundation

/// The recorded sounds the ride layers in place of its most synthetic voices (CC0 field recordings, credited in the
/// app's `Ride/Sounds/CREDITS.md`). The app decodes them and hands the samples to `SoundSynth.load`; without them the
/// synth's own voices play.
nonisolated public enum SoundRecording: Int, CaseIterable, Sendable {
  case crowd, coast, fields, woods, night, leaves, rain, pass, gravel, cobbles, freewheel

  /// The bundled file's name, without its extension.
  public var fileName: String {
    "ride-" + String(describing: self)
  }

  /// One-shots cut into equal slots (the freewheel's single pawl clicks), struck one at a time; the rest loop.
  public var slots: Int {
    self == .freewheel ? 12 : 1
  }

  /// Tyre recordings were made at about this speed (m/s); they play faster or slower with the rider's.
  public var recordedSpeed: Double {
    switch self {
    case .gravel: 5.5
    case .cobbles: 6.5
    default: 0
    }
  }
}

/// A decoded recording: mono samples at their own rate. Loops are cross-faded at their seam when they're prepared,
/// so playing past the end back to the start never clicks.
nonisolated public struct SoundClip: Sendable {
  public let samples: [Float]
  public let sampleRate: Double

  public init(samples: [Float], sampleRate: Double) {
    self.samples = samples
    self.sampleRate = sampleRate
  }
}

/// Plays a looping clip from a read head that moves `rate` samples of the clip per output sample, interpolating
/// between samples; a second head half a loop away gives a bed its stereo width.
nonisolated struct LoopHead {
  var position: Double

  init(start: Double = 0) {
    position = start
  }

  mutating func next(_ samples: UnsafeBufferPointer<Float>, rate: Double) -> Float {
    let count = samples.count
    guard count > 1 else { return 0 }
    let i = Int(position)
    let frac = Float(position - Double(i))
    let a = samples[i], b = samples[i + 1 < count ? i + 1 : 0]
    position += rate
    if position >= Double(count) { position -= Double(count) }
    return a + (b - a) * frac
  }
}

/// Up to six one-shots from a bank of slots playing at once: the freewheel's clicks overlap at speed.
nonisolated struct GrainPool {
  private var heads = [Double](repeating: -1, count: 6)
  private var ends = [Double](repeating: 0, count: 6)
  private var gains = [Float](repeating: 0, count: 6)
  private var next = 0

  mutating func strike(slot: Int, slots: Int, count: Int, gain: Float) {
    let length = count / max(slots, 1)
    heads[next] = Double(slot * length)
    ends[next] = Double((slot + 1) * length - 1)
    gains[next] = gain
    next = (next + 1) % heads.count
  }

  mutating func run(_ samples: UnsafeBufferPointer<Float>, rate: Double) -> Float {
    var out = Float(0)
    for g in heads.indices where heads[g] >= 0 {
      let i = Int(heads[g])
      out += samples[i] * gains[g]
      heads[g] += rate
      if heads[g] >= ends[g] { heads[g] = -1 }
    }
    return out
  }
}

/// A loaded clip's samples, copied once into memory the audio thread reads without retaining or copying arrays.
nonisolated final class ClipStorage: @unchecked Sendable {
  let buffer: UnsafeMutableBufferPointer<Float>

  init(_ samples: [Float]) {
    buffer = .allocate(capacity: samples.count)
    _ = buffer.initialize(from: samples)
  }

  deinit {
    buffer.deallocate()
  }
}

/// Every recording the synth has been given, and the read heads that play them; touched only on the audio thread.
nonisolated struct Recordings {
  private var storage = [ClipStorage?](repeating: nil, count: SoundRecording.allCases.count)
  /// Per recording: its samples (empty until loaded) and the rate that maps them onto the output.
  private var clips = [UnsafeBufferPointer<Float>](repeating: UnsafeBufferPointer(start: nil, count: 0),
                                                   count: SoundRecording.allCases.count)
  private var step = [Double](repeating: 1, count: SoundRecording.allCases.count)
  private var left = SoundRecording.allCases.map { _ in LoopHead() }
  private var right = SoundRecording.allCases.map { _ in LoopHead() }
  private var grains = GrainPool()
  /// This block's output of each loaded loop, at unit gain, filled before the synth mixes them.
  private(set) var blockL: [[Float]]
  private(set) var blockR: [[Float]]

  private let outputRate: Double

  init(maxFrames: Int, outputRate: Double) {
    self.outputRate = outputRate
    blockL = SoundRecording.allCases.map { _ in [Float](repeating: 0, count: maxFrames) }
    blockR = blockL
  }

  func has(_ r: SoundRecording) -> Bool {
    clips[r.rawValue].count > 1
  }

  /// Takes a clip copied into `storage` off the audio thread, so loading never stalls it.
  mutating func load(_ kept: ClipStorage, sampleRate: Double, as r: SoundRecording) {
    let i = r.rawValue
    storage[i] = kept
    clips[i] = UnsafeBufferPointer(kept.buffer)
    step[i] = sampleRate / outputRate
    // Each layer starts somewhere of its own and the right ear half a loop on, so beds never line up.
    let count = Double(kept.buffer.count)
    left[i] = LoopHead(start: count * Double((i * 7) % 11) / 11)
    right[i] = LoopHead(start: (left[i].position + count / 2).truncatingRemainder(dividingBy: max(count, 1)))
  }

  /// Plays `frames` (at most `maxFrames`) of a loaded loop into its block buffers at `rate` times its own speed (the
  /// tyres follow the rider); `stereo` reads a second head for the right ear.
  mutating func fill(_ r: SoundRecording, frames: Int, rate: Double = 1, stereo: Bool = true) {
    let i = r.rawValue, step = step[i] * rate, clip = clips[i]
    guard clip.count > 1 else { return }
    for f in 0..<frames {
      blockL[i][f] = left[i].next(clip, rate: step)
      blockR[i][f] = stereo ? right[i].next(clip, rate: step) : blockL[i][f]
    }
  }

  func left(_ r: SoundRecording, _ f: Int) -> Float { blockL[r.rawValue][f] }
  func right(_ r: SoundRecording, _ f: Int) -> Float { blockR[r.rawValue][f] }

  /// One freewheel click from a random slot.
  mutating func click(_ noise: inout Noise32, gain: Float) {
    let r = SoundRecording.freewheel
    guard has(r) else { return }
    let slot = min(r.slots - 1, Int(noise.unit() * Float(r.slots)))
    grains.strike(slot: slot, slots: r.slots, count: clips[r.rawValue].count, gain: gain)
  }

  mutating func clicks() -> Float {
    let i = SoundRecording.freewheel.rawValue
    return grains.run(clips[i], rate: step[i])
  }
}

/// Each recording's gain in the mix, so it sits where the synthesized voice it replaces did (measured on renders of
/// each layer alone; recordings are prepared to -20 to -24 dBFS RMS). The synth's strikes stay under recorded roads.
nonisolated enum RecordedMix {
  static let crowd: Float = 2
  static let coast: Float = 0.87
  static let fields: Float = 0.92
  static let woods: Float = 1.7
  static let night: Float = 0.68
  static let leaves: Float = 0.95
  static let rain: Float = 0.88
  static let pass: Float = 1.07
  static let gravel: Float = 1.12
  static let cobbles: Float = 1.19
  static let freewheel: Float = 1.8
  static let cobbleStrikes: Float = 0.6
  static let gravelCrunch: Float = 0.4
  static let drops: Float = 0.4
}

/// Which recordings are loaded, read once a block.
nonisolated struct Recorded {
  var crowd = false, coast = false, birds = false, night = false, leaves = false, rain = false, pass = false
  var gravel = false, cobbles = false, clicks = false
}

extension SynthState {
  /// Plays this block of every loaded loop that could be heard, before the samples are mixed.
  mutating func fillRecordings(frames: Int, levels l: SoundLevels) -> Recorded {
    var has = Recorded()
    func on(_ r: SoundRecording, _ heard: Bool, rate: Double = 1, stereo: Bool = true) -> Bool {
      guard recorded.has(r) else { return false }
      if heard { recorded.fill(r, frames: frames, rate: rate, stereo: stereo) }
      return true
    }
    let quiet = Float(0.0001)
    let fields = l.ambience == .fields || ambienceMix[0].value > quiet, woods = l.ambience == .woods || ambienceMix[1].value > quiet
    let coast = l.ambience == .coast || ambienceMix[2].value > quiet, pass = l.ambience == .pass || ambienceMix[3].value > quiet
    has.crowd = on(.crowd, l.crowd > 0 || crowdGain.value > quiet)
    has.coast = on(.coast, coast)
    has.pass = on(.pass, pass)
    let green = fields || woods || pass
    has.birds = on(.fields, green) && on(.woods, green)
    has.night = on(.night, green && (l.daylight < 0.35 || nightGain.value > quiet))
    has.leaves = on(.leaves, green)
    has.rain = on(.rain, l.rain > 0 || rainGain.value > quiet)
    let tyres = l.tyres > 0 || tyreGain.value > quiet
    func pace(_ r: SoundRecording) -> Double { min(1.35, max(0.75, l.speed / r.recordedSpeed)) }
    has.gravel = on(.gravel, tyres && (l.surface == .gravel || surfaceMix[3].value > quiet), rate: pace(.gravel),
                    stereo: false)
    has.cobbles = on(.cobbles, tyres && (l.surface == .cobbles || surfaceMix[2].value > quiet), rate: pace(.cobbles),
                     stereo: false)
    has.clicks = recorded.has(.freewheel)
    return has
  }
}
