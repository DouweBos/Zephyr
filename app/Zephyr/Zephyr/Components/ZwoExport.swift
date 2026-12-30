// Components/ZwoExport.swift
// Zephyr
//
// A workout as a Zwift file for sharing; the backend writes it at the rider's FTP when the share asks for the data.

import CoreTransferable
import UniformTypeIdentifiers
import ZephyrKit

struct ZwoExport: Transferable {
    let name: String
    let fetch: @Sendable () async throws -> ZwoFile

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .xml) { export in
            Data(try await export.fetch().xml.utf8)
        }
        .suggestedFileName { "\($0.name).zwo" }
    }
}
