// Ride/RideCheckpoint.swift
// Zephyr
//
// A Zephyr Ride in progress, written every 10 s so a crash or quit doesn't lose it: the next launch offers to resume it
// or save what was ridden.

import Foundation
import ZephyrKit

/// Everything a ride needs to carry on where it stopped: what only the app knows (the road, the planned sessions, the
/// devices, the event) beside the engine's own checkpoint of the ride (`engine`, its JSON).
struct RideCheckpoint: Codable, Equatable {
    var savedAt: Date
    var name: String
    var routeID: String
    /// A free ride's road so far; nil on a named route.
    var freeRide: [Traversal]?
    var ftp: Double
    /// The workout under way (or the one ridden for the plan) and where it was laid along the route.
    var template: WorkoutTemplate?
    var workoutSession: PlannedSession?
    var workoutStartM: Double?
    var usesPowerMeter: Bool
    var devices: [TrainerDevice]
    var partner: PacePartner?
    var event: RideEvent?
    var eventSession: PlannedSession?
    var feel: TrainerFeel
    var engine: String

    /// The engine checkpoint's numbers the card and the resume read.
    struct Numbers: Decodable {
        struct Recorder: Decodable { var power: [Double]; var start: Double }
        struct Player: Decodable { var intervals: [ResolvedInterval]; var position: Int }
        var startM: Double
        var distance: Double
        var climbed: Double
        var lapMarks: [Int]
        var recorder: Recorder
        var player: Player?
    }

    var numbers: Numbers? { try? JSONDecoder().decode(Numbers.self, from: Data(engine.utf8)) }
    var seconds: Int { numbers?.recorder.power.count ?? 0 }
    var startDate: Date { numbers.map { Date(timeIntervalSince1970: $0.recorder.start) } ?? savedAt }
    /// Whether the workout was still under way when the ride stopped.
    var isRidingWorkout: Bool {
        guard let player = numbers?.player, let last = player.intervals.last else { return false }
        return player.position < last.startSec + last.durationSec
    }

    static func == (a: Self, b: Self) -> Bool { a.savedAt == b.savedAt && a.engine == b.engine }

    /// A race rode on without you, so it can only be saved; a group ride or workout takes you back into its field.
    var canResume: Bool { event?.kind != .race }

    var summary: UnfinishedRideSummary {
        let n = numbers
        let step: String? = n?.player.flatMap { player in
            guard let index = player.intervals.lastIndex(where: { $0.startSec <= player.position }), isRidingWorkout else { return nil }
            return "Interval \(index + 1) of \(player.intervals.count)"
        }
        return UnfinishedRideSummary(name: name, seconds: seconds, distanceM: (n?.distance ?? 0) - (n?.startM ?? 0), stoppedAt: savedAt,
                                     step: step, isRace: !canResume)
    }
}

/// What the unfinished-ride card says about a checkpoint.
struct UnfinishedRideSummary: Equatable {
    let name: String
    let seconds: Int
    let distanceM: Double
    let stoppedAt: Date
    let step: String?
    let isRace: Bool
}

@MainActor
protocol RideCheckpointStoring: AnyObject {
    func load() -> RideCheckpoint?
    func save(_ checkpoint: RideCheckpoint)
    func clear()
}

/// JSON beside the rest of the local store. Written in place (a couple of hundred kB for an hour), so a late write can
/// never bring back a checkpoint the ride has already cleared.
@MainActor
final class FileRideCheckpointStore: RideCheckpointStoring {
    private let url: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zephyr", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("ride-checkpoint.json")
    }

    /// The mock's checkpoint outlives the app, so a simulated crash can be resumed: `-ZephyrCheckpointFolder` or a scratch
    /// folder, with a folder in it for each rider, so an interrupted ride offers itself only to its rider.
    static func mock(rider: Rider?, folder: URL? = nil) -> FileRideCheckpointStore {
        let base = folder ?? LaunchOptions.checkpointFolder
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("ZephyrMockRide", isDirectory: true)
        return FileRideCheckpointStore(directory: base.appendingPathComponent(rider?.storageKey ?? "guest", isDirectory: true))
    }

    func load() -> RideCheckpoint? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder.zephyr.decode(RideCheckpoint.self, from: data)
    }

    func save(_ checkpoint: RideCheckpoint) {
        guard let data = try? JSONEncoder.zephyr.encode(checkpoint) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}

/// For previews and tests.
@MainActor
final class MemoryRideCheckpointStore: RideCheckpointStoring {
    private(set) var checkpoint: RideCheckpoint?

    init(_ checkpoint: RideCheckpoint? = nil) {
        self.checkpoint = checkpoint
    }

    func load() -> RideCheckpoint? { checkpoint }
    func save(_ checkpoint: RideCheckpoint) { self.checkpoint = checkpoint }
    func clear() { checkpoint = nil }
}
