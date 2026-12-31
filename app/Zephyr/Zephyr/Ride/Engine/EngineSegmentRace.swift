// Ride/Engine/EngineSegmentRace.swift
// Zephyr
//
// The engine's segment race against the leaderboard: your place at the line and the rider you're racing before it.

import Foundation

/// Where a finished effort placed on the segment's leaderboard (the island's riders and real ones), and whether it's a PR.
struct SegmentPlace: Decodable, Hashable {
    /// Absent when the server sent no leaderboard (offline before any answer).
    var place: Int?
    var size: Int?
    var pr: Bool
    /// Your best before this effort, from the server and this ride's earlier laps.
    var previousBest: Double?
}

/// You against the next rider ahead on the leaderboard, on your projected time.
struct SegmentHeadToHead: Decodable, Hashable {
    var name: String
    var seconds: Double
    /// Your projected time and its gap to theirs: negative when you're on course to beat them.
    var eta: Double
    var gap: Double
    /// The place your projected time would take, of how many.
    var place: Int
    var size: Int
}
