import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// Writes test renders to `build/snapshots/world/` and attaches them to the test, so they can be looked at.
enum SnapshotWriter {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../build/snapshots/world").standardized

    static func save(_ image: CGImage, name: String, in subfolder: String? = nil) throws {
        let folder = subfolder.map { folder.deletingLastPathComponent().appendingPathComponent($0) } ?? folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(name).png")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        Attachment.record(try Data(contentsOf: url), named: "\(name).png")
    }
}
