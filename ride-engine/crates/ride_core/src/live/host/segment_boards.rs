//! The server's segment results handed to the ride (`GET /api/world/segments`, or the app's cached copy offline): your
//! best on each segment with its trace, which the ride replays as a ghost through the segment, a faster lap of this
//! ride taking over at once; and each segment's leaderboard, for your place at the line and the rider you're racing.

use std::collections::HashMap;

use serde::{Deserialize, Serialize};
use sim::segments::{LivePass, SegmentEffort, TRACE_POINTS};

#[derive(Debug, Clone, Deserialize)]
pub struct ServedBest {
    pub seconds: f64,
    pub trace: Vec<f64>,
}

/// A rider on a segment's leaderboard; `you` marks your own best.
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct BoardEntry {
    pub name: String,
    pub seconds: f64,
    #[serde(default)]
    pub you: bool,
}

/// One segment as the server answers it.
#[derive(Debug, Clone, Deserialize)]
pub struct ServedSegment {
    #[serde(rename = "segmentID")]
    pub segment_id: String,
    pub best: Option<ServedBest>,
    #[serde(default)]
    pub board: Vec<BoardEntry>,
}

/// Where an effort finished on the leaderboard: your place among everyone on it, and whether it beat your best.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BoardPlace {
    /// Absent without a leaderboard.
    pub place: Option<usize>,
    pub size: Option<usize>,
    pub pr: bool,
    pub previous_best: Option<f64>,
}

/// You against the next rider ahead on the leaderboard, on your projected time.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HeadToHead {
    pub name: String,
    pub seconds: f64,
    /// Your projected time, and how far it is behind theirs (negative ahead).
    pub eta: f64,
    pub gap: f64,
    /// The place your projected time would take, of how many.
    pub place: usize,
    pub size: usize,
}

/// The share of the way from which a pass without a ghost is projected on its pace so far.
const PROJECT_FROM: f64 = 0.05;

/// Where the ghost is: route metres (laps included, as your distance) and its share of the segment.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct GhostSpot {
    pub distance: f64,
    pub fraction: f64,
}

#[derive(Debug, Clone, Default)]
pub struct SegmentBoards {
    bests: HashMap<String, ServedBest>,
    /// Everyone else on each leaderboard (your own entry left out), fastest first.
    boards: HashMap<String, Vec<BoardEntry>>,
}

impl SegmentBoards {
    /// The server's answer; a faster effort this ride already set is kept over an older best it sends.
    pub fn serve(&mut self, segments: Vec<ServedSegment>) {
        for s in segments {
            let mut others: Vec<BoardEntry> = s.board.into_iter().filter(|e| !e.you && e.seconds > 0.0).collect();
            others.sort_by(|a, b| a.seconds.total_cmp(&b.seconds));
            if !others.is_empty() {
                self.boards.insert(s.segment_id.clone(), others);
            }
            let Some(best) = s.best.filter(|b| b.trace.len() == TRACE_POINTS && b.seconds > 0.0) else { continue };
            if self.bests.get(&s.segment_id).is_none_or(|held| best.seconds < held.seconds) {
                self.bests.insert(s.segment_id, best);
            }
        }
    }

    /// An effort you just finished: the ghost from now on if it's your fastest.
    pub fn record(&mut self, effort: &SegmentEffort) {
        if effort.trace.len() != TRACE_POINTS {
            return;
        }
        if self.bests.get(&effort.segment_id).is_none_or(|held| effort.seconds < held.seconds) {
            self.bests.insert(effort.segment_id.clone(), ServedBest { seconds: effort.seconds, trace: effort.trace.clone() });
        }
    }

    pub fn best(&self, segment_id: &str) -> Option<&ServedBest> {
        self.bests.get(segment_id)
    }

    /// The ghost of your best `elapsed` seconds into the pass under way; None without a best or once it has finished.
    pub fn ghost(&self, live: &LivePass, elapsed: f64) -> Option<GhostSpot> {
        let best = self.bests.get(&live.segment.id)?;
        let fraction = SegmentEffort::trace_fraction(&best.trace, elapsed)?;
        Some(GhostSpot { distance: live.start_m + fraction * live.length_m, fraction })
    }

    /// Where `effort` finished: its place on the leaderboard (before it's recorded as your best) and whether it's a PR,
    /// against the server's best and this ride's earlier laps.
    pub fn place(&self, effort: &SegmentEffort) -> BoardPlace {
        let previous_best = self.bests.get(&effort.segment_id).map(|b| b.seconds);
        let pr = previous_best.is_none_or(|b| effort.seconds < b);
        let (place, size) = match self.boards.get(&effort.segment_id) {
            Some(board) => (Some(board.partition_point(|e| e.seconds < effort.seconds) + 1), Some(board.len() + 1)),
            None => (None, None),
        };
        BoardPlace { place, size, pr, previous_best }
    }

    /// You against the next rider ahead on the leaderboard: your projected time from your ghost's pace (your gap to it
    /// added to its time) or, without one, your pace so far; None without a leaderboard or too early to tell.
    pub fn head_to_head(&self, live: &LivePass) -> Option<HeadToHead> {
        let board = self.boards.get(&live.segment.id)?;
        let eta = match (self.bests.get(&live.segment.id), self.gap(live)) {
            (Some(best), Some(gap)) if live.fraction > 0.0 => best.seconds + gap,
            _ if live.fraction >= PROJECT_FROM => live.elapsed / live.fraction,
            _ => return None,
        };
        let faster = board.partition_point(|e| e.seconds < eta);
        // The slowest of those faster than you; ahead of everyone, the fastest you're beating.
        let rival = &board[faster.checked_sub(1).unwrap_or(0)];
        Some(HeadToHead { name: rival.name.clone(), seconds: rival.seconds, eta, gap: eta - rival.seconds, place: faster + 1, size: board.len() + 1 })
    }

    /// Ahead (negative) or behind your best, in seconds, where you are now in the pass.
    pub fn gap(&self, live: &LivePass) -> Option<f64> {
        let best = self.bests.get(&live.segment.id)?;
        SegmentEffort::ghost_delta(live.elapsed, live.fraction, &best.trace)
    }
}
