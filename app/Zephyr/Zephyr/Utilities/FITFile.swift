// Utilities/FITFile.swift
// Zephyr
//
// A ride shared as a .fit file, written only when the share sheet asks for it.

import CoreTransferable
import Foundation
import UniformTypeIdentifiers
import ZephyrKit

struct FITFile: Transferable {
    let activity: Activity

    static let contentType = UTType(filenameExtension: "fit", conformingTo: .data) ?? .data

    var fileName: String {
        let day = activity.startDate.formatted(.iso8601.year().month().day())
        let name = activity.name.replacingOccurrences(of: "/", with: "-")
        return "\(day) \(name).fit"
    }

    func write(to directory: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let url = directory.appending(path: fileName)
        try FITEncoder.encode(activity).write(to: url, options: .atomic)
        return url
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: contentType) { file in SentTransferredFile(try file.write()) }
            .suggestedFileName { $0.fileName }
    }
}
