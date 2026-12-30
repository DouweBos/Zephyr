// Domain/WorkoutBuilderModel.swift
// Zephyr
//
// One workout being built: its blocks, read by the backend as they change into notation, the live profile and load.

import Foundation
import Observation
import ZephyrKit

/// Reads a draft into notation, blocks and the expanded workout (`POST /api/workouts/preview`); nil offline.
@MainActor
protocol WorkoutPreviewing {
    func previewWorkout(name: String, blocks: [WorkoutBlock]) async -> WorkoutPreview?
    func previewWorkout(name: String, notation: String) async -> WorkoutPreview?
}

@MainActor
@Observable
final class WorkoutBuilderModel: Identifiable {
    let id: String
    let isNew: Bool
    private(set) var name: String
    private(set) var notes: String
    private(set) var blocks: [WorkoutBlock]

    /// A new workout: a warm-up, one set of intervals and a cool-down to start from.
    init() {
        id = CustomWorkout.idPrefix + UUID().uuidString.lowercased()
        isNew = true
        name = ""
        notes = ""
        blocks = [.new(.warmup), .new(.intervals), .new(.cooldown)]
    }

    init(editing workout: CustomWorkout) {
        id = workout.id
        isNew = false
        name = workout.name
        notes = workout.notes
        blocks = []
        source = workout.notation
    }

    /// A copy of any workout, catalog or custom, saved as a new one of the rider's own.
    init(copying template: WorkoutTemplate) {
        id = CustomWorkout.idPrefix + UUID().uuidString.lowercased()
        isNew = true
        name = "\(template.name) (copy)"
        notes = template.summary
        blocks = []
        source = template.notation
    }

    /// Notation still to be read back into blocks by the backend before the first edit.
    private var source: String?
    /// The backend's read of the blocks as they were when it answered.
    private(set) var preview: WorkoutPreview?
    private var previewed: [WorkoutBlock]?

    var isReading: Bool { source != nil }
    var notation: String { preview?.notation ?? "" }
    var workout: CustomWorkout {
        let name = name.trimmingCharacters(in: .whitespaces)
        // The preview reads a nameless draft; the saved workout keeps this one's id and name.
        let saved = template.map { draft in
            var t = draft
            t.id = id
            t.family = id
            t.name = name
            return t
        }
        return CustomWorkout(id: id, name: name, notation: notation, notes: notes, template: saved)
    }
    var template: WorkoutTemplate? { preview?.workout }
    var steps: [WorkoutStep] { template?.steps(for: .indoor) ?? [] }
    /// Saves only what the backend has read as it stands.
    var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && template != nil && previewed == blocks }

    /// Asks the backend to read the workout: the notation it opened with, then the blocks after each change. An answer
    /// for blocks that changed meanwhile is dropped.
    func refreshPreview(_ reader: any WorkoutPreviewing) async {
        if let source {
            guard let read = await reader.previewWorkout(name: name, notation: source) else { return }
            self.source = nil
            blocks = read.blocks
            preview = read
            previewed = read.blocks
            return
        }
        let asked = blocks
        guard !asked.isEmpty else {
            preview = nil
            previewed = asked
            return
        }
        let read = await reader.previewWorkout(name: name, blocks: asked)
        guard blocks == asked else { return }
        preview = read
        previewed = read == nil ? nil : asked
    }

    func rename(_ name: String) { self.name = name }
    func setNotes(_ notes: String) { self.notes = notes }

    func add(_ kind: WorkoutBlock.Kind) {
        let block = WorkoutBlock.new(kind)
        switch kind {
        case .warmup: blocks.insert(block, at: 0)
        case .cooldown: blocks.append(block)
        default:
            // New work goes before the cool-down, where it's ridden.
            let end = blocks.last?.kind == .cooldown ? blocks.count - 1 : blocks.count
            blocks.insert(block, at: end)
        }
    }

    func remove(_ id: UUID) { blocks.removeAll { $0.id == id } }

    func move(_ id: UUID, by offset: Int) {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard blocks.indices.contains(target) else { return }
        blocks.swapAt(index, target)
    }

    func canMove(_ id: UUID, by offset: Int) -> Bool {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return false }
        return blocks.indices.contains(index + offset)
    }

    func update(_ id: UUID, _ change: (inout WorkoutBlock) -> Void) {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
        change(&blocks[index])
        blocks[index].clamp()
    }

    /// A set holds two to eight steps; a new one copies the last, so an over-under grows by its rhythm.
    func addStep(to id: UUID) {
        update(id) { block in
            guard block.kind == .set, block.steps.count < Self.maxSetSteps, let last = block.steps.last else { return }
            block.steps.append(WorkoutBlock.Step(durationSec: last.durationSec, power: last.power, cadence: last.cadence))
        }
    }

    func removeStep(_ step: UUID, from id: UUID) {
        update(id) { block in
            guard block.steps.count > Self.minSetSteps else { return }
            block.steps.removeAll { $0.id == step }
        }
    }

    static let minSetSteps = 2, maxSetSteps = 8

    // MARK: - Steps

    /// Durations step finer where seconds matter: 5 s under a minute, 15 s under five, a minute beyond.
    static func durationStep(_ seconds: Int, up: Bool) -> Int {
        let probe = up ? seconds : seconds - 1
        let step = probe < 60 ? 5 : probe < 300 ? 15 : 60
        return max(5, up ? seconds + step : seconds - step)
    }
}

extension WorkoutBlock {
    /// Keeps a block rideable whatever the steppers did.
    mutating func clamp() {
        durationSec = min(max(durationSec, 5), 4 * 3600)
        power = min(max(power, 0.3), 3.0)
        powerEnd = min(max(powerEnd, 0.3), 3.0)
        offPower = min(max(offPower, 0.3), 1.0)
        repeats = min(max(repeats, 1), 40)
        offDurationSec = min(max(offDurationSec, 0), 3600)
        cadence = cadence.map { min(max($0, 40), 130) }
        offCadence = offCadence.map { min(max($0, 40), 130) }
        for index in steps.indices {
            steps[index].durationSec = min(max(steps[index].durationSec, 5), 3600)
            steps[index].power = min(max(steps[index].power, 0.3), 3.0)
            steps[index].cadence = steps[index].cadence.map { min(max($0, 40), 130) }
        }
    }
}
