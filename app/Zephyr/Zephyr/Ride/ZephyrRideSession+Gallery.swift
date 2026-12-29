// Ride/ZephyrRideSession+Gallery.swift
// Zephyr
//
// When the ride's gallery takes a still: over a climb's top or a sprint's line (a segment's or an event's), across an
// event's finish, beside a landmark, a level or badge once saved, and whenever the rider asks.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// Once a second, after the segments and the event have moved on.
    func watchGallery() {
        let second = recorder.seconds
        func moment(_ kind: RideMoment.Kind, _ caption: String) -> RideMoment {
            RideMoment(kind: kind, caption: caption, second: second, distance: distance)
        }
        if let effort = segmentResult, let kind = Self.galleryKind(effort.kind) {
            gallery.request(moment(kind, effort.name))
        }
        if let line = lineBanner, let kind = Self.galleryKind(line.kind) {
            gallery.request(moment(kind, line.name))
        }
        if let event, eventFinishedSec == second {
            gallery.request(moment(.finish, event.name))
        }
        let here = route.position(at: distance)
        if let mark = RideGalleryPlanner.scenicLandmark(x: here.x, y: here.y, heading: here.heading, among: Self.scenery) {
            var scenic = moment(.scenic, mark.name)
            scenic.focusX = mark.x
            scenic.focusY = mark.y
            gallery.request(scenic)
        }
    }

    /// A still from the camera showing (P, the controls, the phone or `snap` in a ride script).
    func snapPhoto() {
        guard phase != .ready else { return }
        gallery.request(RideMoment(kind: .manual, caption: "Your shot at \(Format.clock(recorder.seconds))", second: recorder.seconds,
                                   distance: distance))
    }

    /// The saved ride's level or badge, as the summary shows it.
    func galleryProgress(_ progress: ProgressMoment) {
        let second = recorder.seconds
        if progress.leveledUp {
            gallery.request(RideMoment(kind: .levelUp, caption: "Level \(progress.level.number)", second: second, distance: distance))
        } else if let badge = (progress.routeBadges + progress.achievements).first {
            gallery.request(RideMoment(kind: .badge, caption: badge.title, second: second, distance: distance))
        }
    }

    private static func galleryKind(_ kind: Segment.Kind) -> RideMoment.Kind? {
        switch kind {
        case .climb: .summit
        case .sprint: .sprint
        case .sector: nil
        }
    }

    /// The island's landmarks a scenic still can frame.
    private static let scenery = Landmark.aeolia.filter { RideGalleryPlanner.scenicKinds.contains($0.kind) }
}
