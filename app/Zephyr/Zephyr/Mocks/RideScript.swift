// Mocks/RideScript.swift
// Zephyr
//
// `-ZephyrRideScript`: a mock ride driven end to end without a pointer, so agents can ride every switch and screen.

import Foundation
import ZephyrKit

/// Timed ride actions, `"<ride second> <action> [argument]"` separated by `;`. Actions after `end` need no second.
struct RideScript: Equatable {
    enum Action: Equatable {
        case workout(String)
        case freeRide
        case partner(PacePartner.Pace)
        case erg
        case lap
        case skip
        case end
        case fit(URL)
        case done
        /// Quits at once without saving, as a crash would: the last checkpoint is what the next launch offers.
        case crash
        /// The mock rider's effort on the flat off ERG, to sit in a race's bunch, sprint or sit up.
        case watts(Double)
        /// The trainer feel for this ride only (not kept): a virtual shift, difficulty or descent feel in percent,
        /// steady climb or virtual shifting on or off.
        case shift(up: Bool)
        case difficulty(Double)
        case descents(Double)
        case steady(Bool)
        case gears(Bool)
        /// Takes a group ride's sticky bottle.
        case bottle
        /// Picks a race rival by name, or the first offered `around`, `easier` or `faster`.
        case rival(String)
        /// The mock power meter sends or goes quiet (a dropout).
        case meter(Bool)
        /// A hardware shifter's button pressed, through the rider's bindings, by its name (`rightShoulder`, `a`).
        case press(ControllerButton)
        /// Zephyr World's camera: `first`, `roadside`, `drone`, `chase`, `high` or `side`.
        case camera(RideCamera)
        /// The clean view on or off.
        case clean(Bool)
        /// A still for the gallery from the camera showing, as P takes.
        case snap
        /// In a race: once over the line (it waits for it), watch the `leader`, a `rival`, the `next` to finish or a rider by
        /// name; `done` leaves.
        case watch(String)
        /// The smart fan for this ride only: `speed`, `hr`, `off`, or a fixed percent.
        case fan(FanMode, percent: Int?)
    }

    struct Step: Equatable {
        let second: Int
        let action: Action
    }

    private(set) var steps: [Step]

    // swiftlint:disable:next cyclomatic_complexity
    init(_ text: String) {
        steps = text.split(separator: ";").compactMap { entry in
            var words = entry.split(separator: " ").map(String.init)
            let second = words.first.flatMap(Int.init)
            if second != nil { words.removeFirst() }
            guard let name = words.first else { return nil }
            let argument = words.dropFirst().joined(separator: " ")
            let action: Action? = switch name {
            case "workout": .workout(argument.isEmpty ? "today" : argument)
            case "free": .freeRide
            case "partner": PacePartner.Pace(rawValue: argument).map(Action.partner)
            case "erg": .erg
            case "lap": .lap
            case "skip": .skip
            case "end": .end
            case "fit": argument.isEmpty ? nil : .fit(URL(fileURLWithPath: argument))
            case "done": .done
            case "crash": .crash
            case "watts": Double(argument).map(Action.watts)
            case "shift": ["up", "down"].contains(argument) ? .shift(up: argument == "up") : nil
            case "difficulty": Double(argument).map { .difficulty($0 / 100) }
            case "descents": Double(argument).map { .descents($0 / 100) }
            case "steady": ["on", "off"].contains(argument) ? .steady(argument == "on") : nil
            case "gears": ["on", "off"].contains(argument) ? .gears(argument == "on") : nil
            case "bottle": .bottle
            case "rival": argument.isEmpty ? nil : .rival(argument)
            case "meter": ["on", "off"].contains(argument) ? .meter(argument == "on") : nil
            case "press": ControllerButton(rawValue: argument).map(Action.press)
            case "camera": RideCamera(scriptName: argument).map(Action.camera)
            case "clean": ["on", "off"].contains(argument) ? .clean(argument == "on") : nil
            case "snap": .snap
            case "watch": argument.isEmpty ? nil : .watch(argument)
            case "fan": Self.fan(argument)
            default: nil
            }
            return action.map { Step(second: second ?? 0, action: $0) }
        }
    }

    private static func fan(_ argument: String) -> Action? {
        switch argument {
        case "speed": .fan(.speed, percent: nil)
        case "hr": .fan(.heartRate, percent: nil)
        case "off": .fan(.off, percent: nil)
        default: Int(argument).map { .fan(.fixed, percent: min(max($0, 0), 100)) }
        }
    }

    /// The actions due by `second`, taken off the script.
    mutating func due(at second: Int) -> [Action] {
        let due = steps.prefix { $0.second <= second }
        steps.removeFirst(due.count)
        return due.map(\.action)
    }

    /// Puts `action` back at the front, due at `second`, ahead of everything after it.
    mutating func postpone(_ action: Action, to second: Int) {
        steps.insert(Step(second: second, action: action), at: 0)
    }

    var isEmpty: Bool { steps.isEmpty }
}

#if DEBUG
extension AppSession {
    /// Plays `script` against the ride under way, once a (ride) second, until it runs out or the ride closes.
    func play(_ script: RideScript) async {
        var script = script
        while !script.isEmpty, let ride = zephyrRide {
            let second = ride.scriptSecond, due = script.due(at: second)
            for (k, action) in due.enumerated() {
                // Watching waits for your line, and what follows it with it, so a script needn't know when that is.
                if case .watch(let who) = action, who != "done", ride.isRace, ride.phase == .riding, !ride.canWatch, !ride.isWatching {
                    for later in due[k...].reversed() { script.postpone(later, to: second + 1) }
                    break
                }
                perform(action, in: ride)
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func perform(_ action: RideScript.Action, in ride: ZephyrRideSession) {
        switch action {
        case .workout(let id):
            if id == "today", let session = plannedRideThisWeek, let template = session.rideTemplate {
                startWorkoutInRide(template, session: session)
            } else if let template = WorkoutLibrary.template(id: id) {
                startWorkoutInRide(template)
            }
        case .freeRide: ride.dropWorkout()
        case .partner(let pace): ride.changePartner(to: pace)
        case .erg: ride.toggleErg()
        case .lap: ride.markLap()
        case .skip: ride.skipInterval()
        case .end: ride.finish()
        case .fit(let url):
            guard let activity = ride.savedActivity else { return }
            try? FITEncoder.encode(activity).write(to: url, options: .atomic)
        case .done: closeZephyrRide()
        case .crash: exit(0)
        case .watts(let watts): (trainer as? MockTrainer)?.baseWatts = watts
        case .shift(let up): ride.shift(up: up)
        case .bottle: ride.takeBottle()
        case .rival(let who): pickRival(who, in: ride)
        case .meter(let on): (trainer as? MockTrainer)?.meterSends = on
        case .press(let button): shifters.press(button)
        case .camera(let camera): ride.setCamera(camera)
        case .clean(let on): ride.setCleanView(on)
        case .snap: ride.snapPhoto()
        case .watch(let who): watch(who, in: ride)
        case .fan(let mode, let percent):
            var settings = fan.settings
            settings.mode = mode
            if let percent { settings.fixedPercent = percent }
            fan.setSettings(settings, keep: false)
        case .difficulty, .descents, .steady, .gears: perform(feel: action, in: ride)
        }
    }

    private func watch(_ who: String, in ride: ZephyrRideSession) {
        switch who {
        case "done": ride.stopWatching()
        case "leader": ride.watchRace(.leader)
        case "rival": ride.watchRace(.rival)
        case "next": ride.watchRace(.nextToFinish)
        default:
            guard let rider = ride.group.bots.first(where: { $0.name.localizedCaseInsensitiveContains(who) }) else { return }
            ride.watchRace(.rider(rider.id))
        }
    }

    private func pickRival(_ who: String, in ride: ZephyrRideSession) {
        guard let picks = ride.rivalPicks else { return }
        let band = ["around": picks.around, "easier": picks.easier, "faster": picks.faster][who]
        let field = picks.around + picks.easier + picks.faster
        let rider = band?.first { !$0.isRival } ?? field.first { $0.name.localizedCaseInsensitiveContains(who) }
            ?? ride.group.bots.first { $0.name.localizedCaseInsensitiveContains(who) }.map {
                RivalPick(id: $0.id, name: $0.name, wattsPerKg: 0, category: nil, isRival: false)
            }
        if let rider { ride.toggleRival(rider.id) }
    }

    private func perform(feel action: RideScript.Action, in ride: ZephyrRideSession) {
        var feel = ride.feel
        switch action {
        case .difficulty(let share): feel.difficulty = share
        case .descents(let share): feel.descentShare = share
        case .steady(let on): feel.steadyClimb = on
        case .gears(let on): feel.virtualShifting = on
        default: return
        }
        ride.setFeel(feel, keep: false)
    }
}
#endif
