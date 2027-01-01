// Ride/RideSound.swift
// Zephyr
//
// The ride's sound: ZephyrKit's synth (freewheel, drivetrain, tyres by surface, wind, the country, crowds, chimes, a tunnel's echo)
// with the CC0 recordings in Ride/Sounds layered in, played through an AVAudioEngine, its levels read from the ride
// ten times a second. Plays on the device riding; the iPhone remote stays silent.

import AVFoundation
import SwiftUI
import ZephyrKit

/// Opened and started off the main actor (`opened()`), then only updated and stopped on it.
@MainActor
final class RideSound: @unchecked Sendable {
    private let engine = AVAudioEngine()
    /// A tunnel's echo over the whole mix, dry outside (`SoundLevels.reverb`).
    private let reverb = AVAudioUnitReverb()
    private let synth: SoundSynth
    private var ambience = Ambience.fields
    private var ambienceAt = Date.distantPast

    nonisolated init() {
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        synth = SoundSynth(sampleRate: rate > 0 ? rate : 48_000)
    }

    /// A started sound, its audio engine spun up off the main thread (a fifth of a second).
    nonisolated static func opened() async -> RideSound {
        await Task.detached(priority: .userInitiated) {
            let sound = RideSound()
            sound.start()
            return sound
        }.value
    }

    nonisolated func start() {
        #if os(iOS)
        // Ambient: the ring/silent switch silences it, and it plays under the rider's own music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        guard let format = AVAudioFormat(standardFormatWithSampleRate: synth.sampleRate, channels: 2) else { return }
        let node = Self.sourceNode(synth, format: format)
        engine.attach(node)
        engine.attach(reverb)
        reverb.loadFactoryPreset(.largeChamber)
        reverb.wetDryMix = 0
        engine.connect(node, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)
        try? engine.start()
        // Decoded off the main actor; each layer stays synthesized until its recording is in.
        Task.detached(priority: .utility) { [synth] in Self.loadRecordings(into: synth) }
    }

    nonisolated private static func loadRecordings(into synth: SoundSynth) {
        for recording in SoundRecording.allCases {
            let url = ["m4a", "caf"].lazy.compactMap { Bundle.main.url(forResource: recording.fileName, withExtension: $0) }.first
            guard let url, let file = try? AVAudioFile(forReading: url),
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buffer)) != nil, let channels = buffer.floatChannelData else { continue }
            let samples = Array(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
            synth.load(SoundClip(samples: samples, sampleRate: file.processingFormat.sampleRate), as: recording)
        }
    }

    func stop() {
        engine.stop()
    }

    /// Off the main actor: the engine calls the block on its audio thread.
    nonisolated private static func sourceNode(_ synth: SoundSynth, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frames, buffers -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            guard list.count >= 2, let left = list[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = list[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            synth.render(frames: Int(frames), left: left, right: right)
            return noErr
        }
    }

    func update(from ride: ZephyrRideSession) {
        let here = ride.route.position(at: ride.distance)
        if Date.now.timeIntervalSince(ambienceAt) > 1 {
            ambienceAt = .now
            ambience = Ambience.at(x: here.x, y: here.y, elevationM: here.elevationM)
        }
        let riding = ride.phase == .riding && !ride.isPaused
        let input = Soundscape.Input(speed: ride.speed, cadence: riding ? ride.metrics.cadence ?? 0 : 0,
                                     power: riding ? ride.metrics.power ?? 0 : 0, surface: ride.surface, ambience: ambience,
                                     atmosphere: ride.atmosphere, crowd: Soundscape.crowd(on: ride.route, at: ride.distance),
                                     townSquare: WorldLife.townSquare(x: here.x, y: here.y),
                                     tunnel: Soundscape.tunnel(on: ride.route, at: ride.distance), paused: !riding)
        let levels = Soundscape.levels(input)
        synth.set(levels)
        reverb.wetDryMix = Float(levels.reverb * Self.tunnelWetPercent)
        synth.setVolume(ride.conditions.volume, mode: ride.conditions.sound)
        for cue in ride.takeCues() { synth.cue(cue) }
    }
}

extension RideSound {
    /// The reverb's wet share deep in a tunnel, percent: the bore's echo under the bike, not a cathedral.
    nonisolated static let tunnelWetPercent = 35.0
}

extension View {
    /// Plays the ride's sound while the view shows; never in previews or tests.
    func rideSound(_ ride: ZephyrRideSession) -> some View {
        task {
            guard !LaunchOptions.isSandboxed else { return }
            let sound = await RideSound.opened()
            while !Task.isCancelled {
                sound.update(from: ride)
                try? await Task.sleep(for: .milliseconds(100))
            }
            sound.stop()
        }
    }
}
