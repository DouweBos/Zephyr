// Assistant/AssistantHistory.swift
// Zephyr
//
// Chats kept on disk in the rider's Claude folder, one JSON file each beside a small index, so a closed tab or a
// relaunch can bring a conversation back. The Claude session itself is the CLI's; reopening resumes it by id.

import Foundation
import os

/// A whole chat as saved: its transcript and the session to resume.
struct AssistantChatRecord: Codable {
    var id: UUID
    var title: String
    var created: Date
    var updated: Date
    var sessionID: String?
    /// The Claude account the session lives under; another account can't resume it.
    var accountID: UUID?
    var totalCost: Double
    var items: [TranscriptItem]
}

/// What the history list shows and searches, without loading the transcript.
struct AssistantChatSummary: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var updated: Date
    /// The chat's words, lowercased, for the history search.
    var searchText: String

    init(_ record: AssistantChatRecord) {
        id = record.id
        title = record.title
        updated = record.updated
        searchText = record.items.compactMap { item -> String? in
            switch item.kind {
            case .user(let text), .assistant(let text): text
            default: nil
            }
        }
        .joined(separator: "\n").prefix(8_000).lowercased()
    }

    func matches(_ query: String) -> Bool {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        return words.allSatisfy { title.lowercased().contains($0) || searchText.contains($0) }
    }
}

/// A nil folder keeps everything in memory, for the mock and previews.
final class AssistantHistoryStore: @unchecked Sendable {
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "assistant-history")
    private let folder: URL?
    private let queue = DispatchQueue(label: "dev.houwert.zephyr.assistant-history")
    private var index: [AssistantChatSummary] = []
    private var memory: [UUID: AssistantChatRecord] = [:]

    init(folder: URL?) {
        self.folder = folder
        guard let folder, let data = try? Data(contentsOf: folder.appending(path: "index.json")) else { return }
        index = (try? Self.decoder.decode([AssistantChatSummary].self, from: data)) ?? []
    }

    /// Newest first.
    var summaries: [AssistantChatSummary] {
        queue.sync { index.sorted { $0.updated > $1.updated } }
    }

    func save(_ record: AssistantChatRecord) {
        queue.async { [self] in
            index.removeAll { $0.id == record.id }
            index.append(AssistantChatSummary(record))
            guard let folder else { return memory[record.id] = record }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Self.encoder.encode(record).write(to: file(record.id, in: folder), options: .atomic)
                try writeIndex(in: folder)
            } catch {
                Self.log.error("Saving chat failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func load(_ id: UUID) -> AssistantChatRecord? {
        queue.sync {
            guard let folder else { return memory[id] }
            guard let data = try? Data(contentsOf: file(id, in: folder)) else { return nil }
            return try? Self.decoder.decode(AssistantChatRecord.self, from: data)
        }
    }

    func delete(_ id: UUID) {
        queue.async { [self] in
            index.removeAll { $0.id == id }
            memory[id] = nil
            guard let folder else { return }
            try? FileManager.default.removeItem(at: file(id, in: folder))
            try? writeIndex(in: folder)
        }
    }

    /// Waits for pending writes, before the app quits or a test reads back.
    func flush() {
        queue.sync {}
    }

    private func file(_ id: UUID, in folder: URL) -> URL { folder.appending(path: "\(id.uuidString.lowercased()).json") }

    private func writeIndex(in folder: URL) throws {
        try Self.encoder.encode(index).write(to: folder.appending(path: "index.json"), options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
