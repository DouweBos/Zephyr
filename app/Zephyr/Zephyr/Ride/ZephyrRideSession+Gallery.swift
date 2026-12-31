// Ride/ZephyrRideSession+Gallery.swift
// Zephyr
//
// The ride's own stills: the engine takes them over tops, lines, finishes and landmarks; these are the rider's shots
// and the saved ride's level or badge, handed to it so its gallery keeps the best eight.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// A still from the camera showing (P, the controls, the phone or `snap` in a ride script).
    func snapPhoto() {
        guard phase != .ready else { return }
        moment(.manual, "Your shot at \(Format.clock(seconds))")
    }

    /// The summary's hero: a still of the finish, asked once as the summary of a saved ride opens.
    func snapFinish() {
        guard phase == .finished, savedActivity != nil, !finishSnapped else { return }
        finishSnapped = true
        moment(.finish, "The finish")
    }

    /// The still the summary opens on: the finish once written, else the latest.
    var heroStill: RideStill? {
        gallery.stills.last { $0.moment.kind == .finish } ?? gallery.stills.last
    }

    /// The saved ride's level or badge, as the summary shows it.
    func galleryProgress(_ progress: ProgressMoment) {
        if progress.leveledUp {
            moment(.levelUp, "Level \(progress.level.number)")
        } else if let badge = (progress.routeBadges + progress.achievements).first {
            moment(.badge, badge.title)
        }
    }

    private func moment(_ kind: RideMoment.Kind, _ caption: String) {
        let moment = RideMoment(kind: kind, caption: caption, second: seconds, distance: distance)
        if let json = Self.json(moment) { command(["do": "moment", "moment": json]) }
    }
}
