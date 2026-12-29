import CoreGraphics
import Foundation
import simd
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct RideGalleryStoreTests {
    private func scratch() -> RideGalleryStore {
        RideGalleryStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("RideGalleryStoreTests-\(UUID().uuidString)"))
    }

    /// Stands in for Zephyr World writing the still.
    private func write(_ request: StillRequest) throws {
        let context = try #require(CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.3, green: 0.6, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        let image = try #require(context.makeImage())
        try FileManager.default.createDirectory(at: request.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #require(RideGallery.jpeg(image, quality: 0.8)).write(to: request.file)
    }

    @Test func aSavedRidesGalleryIsFoundByItsActivity() throws {
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        let gallery = RideGallery()
        gallery.store = store
        #expect(gallery.request(RideMoment(kind: .summit, caption: "Col de Brise", second: 600, distance: 8000)))
        for request in gallery.takeRequests() {
            try write(request)
            gallery.written(request.id, ok: true)
        }
        #expect(gallery.stills.count == 1)
        #expect(gallery.stills[0].thumbnail != nil && gallery.stills[0].phoneThumbnail != nil)
        gallery.keep(for: "activity-1")
        let kept = store.stills(forActivity: "activity-1")
        #expect(kept.map(\.moment.caption) == ["Col de Brise"])
        #expect(kept.allSatisfy { FileManager.default.fileExists(atPath: $0.file.path) })
        #expect(gallery.phoneStills.count == 1)
    }

    @Test func aStillThatGaveWayWhileDrawnIsDeleted() throws {
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        let gallery = RideGallery()
        gallery.store = store
        // Fill the gallery with landmarks and shots, then a milestone takes a landmark's place before it's drawn.
        for k in 0..<3 { gallery.request(RideMoment(kind: .scenic, caption: "Mill \(k)", second: k * 100, distance: Double(k) * 3000)) }
        for k in 0..<5 { gallery.request(RideMoment(kind: .manual, caption: "Shot \(k)", second: 400 + k * 10, distance: 10000)) }
        let drawing = gallery.takeRequests()
        #expect(drawing.count == RideGalleryPlanner.maxStills)
        #expect(gallery.request(RideMoment(kind: .finish, caption: "Harbour race", second: 900, distance: 20000)))
        for request in drawing + gallery.takeRequests() {
            try write(request)
            gallery.written(request.id, ok: true)
        }
        #expect(gallery.stills.count == RideGalleryPlanner.maxStills)
        #expect(gallery.stills.contains { $0.moment.kind == .finish })
        let files = try FileManager.default.contentsOfDirectory(atPath: gallery.folder.path).filter { $0.hasSuffix(".jpg") }
        #expect(files.count == RideGalleryPlanner.maxStills, "the landmark that gave way is deleted")
        gallery.discard()
        #expect(!FileManager.default.fileExists(atPath: gallery.folder.path))
    }

    @Test func onlyTheNewestGalleriesAreKept() throws {
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        for k in 0..<5 {
            let folder = store.folder(for: "ride-\(k)")
            store.save(.init(activityID: k == 3 ? nil : "activity-\(k)", moments: [], files: []), in: folder)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(k) * 1000)], ofItemAtPath: folder.path)
        }
        store.prune(keeping: 3)
        let kept = store.galleries().map(\.lastPathComponent)
        #expect(kept == ["ride-4", "ride-2"], "the newest three, less the unsaved ride-3")
    }

    @Test func progressShowsTheNewestSavedRidesStills() throws {
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        for k in 0..<4 {
            let folder = store.folder(for: "ride-\(k)")
            let moment = RideMoment(kind: .summit, caption: "Top \(k)", second: 60, distance: 1000)
            let request = StillRequest(id: 1, moment: moment, file: folder.appendingPathComponent("1.jpg"))
            try write(request)
            store.save(.init(activityID: k == 1 ? nil : "activity-\(k)", moments: [moment], files: ["1.jpg"]), in: folder)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(k) * 1000)], ofItemAtPath: folder.path)
        }
        #expect(store.recentStills(rides: 2).map(\.activityID) == ["activity-3", "activity-2"])
        // A deleted ride's stills leave the gallery; the unsaved ride never shows.
        let shown = PastRideStill.load(from: store, activities: ["activity-3", "activity-0"])
        #expect(shown.map(\.moment.caption) == ["Top 3", "Top 0"])
        #expect(shown.allSatisfy { $0.thumbnail != nil })
        try ScreensTests.render(NavigationStack { ProgressGalleryCard(stills: shown).padding().background(Theme.background) }
                                    .environment(AppSession.mock()),
                                name: "progress-gallery", size: CGSize(width: 520, height: 260))
    }

    @Test func aSnapCrossesTheLinkAndItsReplyNamesTheStill() {
        let camera = WorldLink.StillCamera(transform: matrix_identity_float4x4, fieldOfView: 0.6)
        let message = WorldLink.snap(id: 7, camera: camera, size: (1600, 900), quality: 85, path: "/tmp/still.jpg")
        #expect(message.first == WorldLink.Message.snap.rawValue)
        let length = message.subdata(in: 1..<5).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian
        #expect(Int(length) == 4 + 48 + 4 + 2 + 2 + 1 + 1 + 2 + "/tmp/still.jpg".utf8.count)
        #expect(message.subdata(in: 5..<9).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian == 7)
        #expect(String(bytes: message.suffix("/tmp/still.jpg".utf8.count), encoding: .utf8) == "/tmp/still.jpg")

        var buffer = Data([WorldLink.Reply.snapped.rawValue, 5, 0, 0, 0, 7, 0, 0, 0, 1, WorldLink.Reply.snapped.rawValue, 5])
        let replies = WorldLink.replies(&buffer)
        #expect(replies.count == 1 && replies[0].0 == .snapped && replies[0].1 == Data([7, 0, 0, 0, 1]))
        #expect(buffer.count == 2, "a partial reply waits for the rest")
    }

    @Test func theScriptAndPTakeAShot() throws {
        var script = RideScript("10 snap; 20 snap now")
        #expect(script.due(at: 20) == [.snap, .snap])
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        ride.gallery.store = store
        ride.snapPhoto()
        #expect(ride.gallery.takeRequests().isEmpty, "nothing to take before the ride starts")
        ride.worldLoading(.ready)
        ride.start()
        ride.snapPhoto()
        let requests = ride.gallery.takeRequests()
        #expect(requests.map(\.moment.kind) == [.manual])
        #expect(requests.first?.moment.caption.hasPrefix("Your shot at") == true)
    }

    @Test func theCompanionTakesAShot() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        ride.gallery.store = store
        ride.worldLoading(.ready)
        ride.start()
        ride.perform(.snapPhoto)
        #expect(ride.gallery.takeRequests().map(\.moment.kind) == [.manual])
    }
}
