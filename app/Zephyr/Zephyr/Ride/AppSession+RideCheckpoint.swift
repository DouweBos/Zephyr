// Ride/AppSession+RideCheckpoint.swift
// Zephyr
//
// A Zephyr Ride interrupted by a crash or quit, offered at the next launch: resume it where it stopped (reconnecting the
// trainer, ERG back on at the same step), save what was ridden, or discard it.

import Foundation
import ZephyrKit

extension AppSession {
    /// What the rider can do with an interrupted ride; also `-ZephyrUnfinishedRide resume|save|discard`.
    enum UnfinishedRideChoice: String {
        case resume, save, discard
    }

    /// At launch: an interrupted ride's checkpoint, if there is one, waits for the rider's choice.
    func offerUnfinishedRide() async {
        guard zephyrRide == nil, let checkpoint = checkpoints.load() else { return }
        unfinishedRide = checkpoint
        // Measured while the offer shows, so Resume doesn't wait for the route on the main thread.
        let route = EngineRoutes.route(id: checkpoint.routeID) ?? checkpoint.event.flatMap { EngineRoutes.route(id: $0.routeID) }
        EngineRoutes.prewarm(route)
        guard let choice = LaunchOptions.unfinishedRide.flatMap(UnfinishedRideChoice.init(rawValue:)) else { return }
        if choice == .resume, let route { await EngineRoutes.prepareRide(route) }
        handleUnfinishedRide(choice)
        #if DEBUG
        if choice == .resume, let script = LaunchOptions.rideScript { await play(script) }
        #endif
    }

    func handleUnfinishedRide(_ choice: UnfinishedRideChoice) {
        switch choice {
        case .resume: resumeUnfinishedRide()
        case .save: saveUnfinishedRide()
        case .discard: discardUnfinishedRide()
        }
    }

    /// Back on the road where it stopped: the trainer and sensors reconnect, the clock carries on after the gap, a workout
    /// picks up at its step in ERG (or SIM, as the rider had it), a group ride or workout rejoins its field. Not a race.
    func resumeUnfinishedRide() {
        guard let checkpoint = unfinishedRide, checkpoint.canResume,
              let ride = rebuild(checkpoint, world: .starting) else { return }
        unfinishedRide = nil
        trainer.setUsesPowerMeter(checkpoint.usesPowerMeter)
        trainer.reconnect(checkpoint.devices)
        select(.zephyrRide)
        zephyrRide = ride
        ride.start()
    }

    /// Saves the ride as far as it got, with its summary, without riding on.
    func saveUnfinishedRide() {
        guard let checkpoint = unfinishedRide, let ride = rebuild(checkpoint, world: .ready) else { return discardUnfinishedRide() }
        unfinishedRide = nil
        select(.zephyrRide)
        zephyrRide = ride
        ride.saveAsRidden()
        // The card's Save already chose to keep it: no save step, the default title and every still.
        saveRide()
    }

    func discardUnfinishedRide() {
        unfinishedRide = nil
        checkpoints.clear()
    }

    private func rebuild(_ checkpoint: RideCheckpoint, world: WorldLoad) -> ZephyrRideSession? {
        let ride = ZephyrRideSession.resuming(checkpoint, profile: training.profile, trainer: trainer,
                                              history: SegmentHistory(activities: training.activities), world: world,
                                              conditions: rideConditions, bike: training.rideBike)
        if let ride { wire(ride) }
        return ride
    }
}
