// Ride/RideGallery.swift
// Zephyr
//
// The ride's gallery: stills Zephyr World takes at the moments that matter (tops, sprints, finishes, a level or badge,
// a few landmarks, the rider's own shots), kept as JPEGs in a folder with the activity, with thumbnails for the summary
// and the phone.

import CoreGraphics
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers
import ZephyrKit

/// A still of the ride: its moment, its JPEG, and a thumbnail once it's written.
struct RideStill: Identifiable, Equatable {
    let id: UInt32
    let moment: RideMoment
    let file: URL
    var thumbnail: CGImage?
    /// A few kilobytes, for the phone's summary.
    var phoneThumbnail: Data?

    static func == (a: RideStill, b: RideStill) -> Bool { a.id == b.id && a.file == b.file && (a.thumbnail == nil) == (b.thumbnail == nil) }
}

/// What Zephyr World is asked to draw for a still.
struct StillRequest: Equatable {
    let id: UInt32
    let moment: RideMoment
    let file: URL
}

@MainActor
@Observable
final class RideGallery {
    /// The stills written so far, in the order taken.
    private(set) var stills: [RideStill] = []
    /// The moments the engine's gallery keeps now (at most eight a ride; scenery gives way to milestones).
    @ObservationIgnored private(set) var kept: [RideMoment] = []
    @ObservationIgnored private var requests: [StillRequest] = []
    @ObservationIgnored private var asked: [UInt32: StillRequest] = [:]
    @ObservationIgnored private var nextID: UInt32 = 1
    @ObservationIgnored var store = RideGalleryStore.temporary
    /// The saved ride's activity, once there is one.
    @ObservationIgnored private(set) var activityID: String?
    /// This ride's folder, under the store's, made with the first still.
    @ObservationIgnored let rideID: String

    /// Stills are 1600 × 900 JPEGs at 85%, about 200–400 KB each: a ride's gallery stays a few megabytes.
    static let size = (width: 1600, height: 900)
    static let quality = 85
    static let thumbnailWidth = 320
    static let phoneThumbnailWidth = 128

    init(rideID: String = UUID().uuidString) {
        self.rideID = rideID
    }

    var folder: URL { store.folder(for: rideID) }

    /// The engine took a still of `moment`, keeping `kept`: one it gave way for goes, and Zephyr World is asked on
    /// its next frame.
    func take(_ moment: RideMoment, keeping kept: [RideMoment]) {
        self.kept = kept
        dropUnplanned()
        let id = nextID
        nextID += 1
        let file = folder.appendingPathComponent(String(format: "%02d-%@.jpg", id, moment.kind.rawValue))
        requests.append(StillRequest(id: id, moment: moment, file: file))
    }

    /// The stills to ask Zephyr World for now; each is asked once.
    func takeRequests() -> [StillRequest] {
        defer { requests = [] }
        for request in requests { asked[request.id] = request }
        return requests
    }

    /// Zephyr World wrote the still (or couldn't).
    func written(_ id: UInt32, ok: Bool) {
        guard let request = asked.removeValue(forKey: id) else { return }
        guard ok, FileManager.default.fileExists(atPath: request.file.path) else { return }
        // Given way to a later moment while it was drawn.
        guard kept.contains(request.moment) else {
            try? FileManager.default.removeItem(at: request.file)
            return
        }
        var still = RideStill(id: id, moment: request.moment, file: request.file)
        still.thumbnail = Self.thumbnail(of: request.file, width: Self.thumbnailWidth)
        still.phoneThumbnail = Self.thumbnail(of: request.file, width: Self.phoneThumbnailWidth).flatMap { Self.jpeg($0, quality: 0.5) }
        stills.append(still)
        saveManifest()
    }

    /// Stills the planner no longer keeps go, their files with them, or their requests if not yet drawn.
    private func dropUnplanned() {
        let planned = Set(kept)
        for still in stills where !planned.contains(still.moment) { try? FileManager.default.removeItem(at: still.file) }
        stills.removeAll { !planned.contains($0.moment) }
        requests.removeAll { !planned.contains($0.moment) }
    }

    /// The saved ride's activity, so its gallery is found with it.
    func keep(for activityID: String) {
        self.activityID = activityID
        if !stills.isEmpty { saveManifest() }
        store.prune()
    }

    private func saveManifest() {
        store.save(.init(activityID: activityID, moments: stills.map(\.moment), files: stills.map(\.file.lastPathComponent)), in: folder)
    }

    /// Stills the rider chose not to keep at the save step go, files and all.
    func drop(_ ids: Set<UInt32>) {
        for still in stills where ids.contains(still.id) { try? FileManager.default.removeItem(at: still.file) }
        stills.removeAll { ids.contains($0.id) }
    }

    /// A ride that wasn't kept takes its stills with it.
    func discard() {
        try? FileManager.default.removeItem(at: folder)
        stills = []
    }

    /// The phone's thumbnails, as many as fit in a status.
    var phoneStills: [RideRemoteStatus.Still] {
        RideRemoteStatus.Still.fitting(stills.compactMap { still in
            still.phoneThumbnail.map { RideRemoteStatus.Still(kind: still.moment.kind, caption: still.moment.caption, jpeg: $0) }
        })
    }

    nonisolated static func thumbnail(of file: URL, width: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: width, kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    nonisolated static func image(at file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    nonisolated static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
