//! The server's segment results handed to the ride (`GET /api/world/segments`, or the app's cached copy offline): your
//! best on each segment with its trace, which the ride replays as a ghost through the segment, a faster lap of this
//! ride taking over at once.

use std::collections::HashMap;

use serde::Deserialize;
use sim::segments::{LivePass, SegmentEffort, TRACE_POINTS};

#[derive(Debug, Clone, Deserialize)]
pub struct ServedBest {
    pub seconds: f64,
    pub trace: Vec<f64>,
}

/// One segment as the server answers it.
#[derive(Debug, Clone, Deserialize)]
pub struct ServedSegment {
    #[serde(rename = "segmentID")]
    pub segment_id: String,
    pub best: Option<ServedBest>,
}

/// Where the ghost is: route metres (laps included, as your distance) and its share of the segment.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct GhostSpot {
    pub distance: f64,
    pub fraction: f64,
}

#[derive(Debug, Clone, Default)]
pub struct SegmentBoards {
    bests: HashMap<String, ServedBest>,
}

impl SegmentBoards {
    /// The server's answer; a faster effort this ride already set is kept over an older best it sends.
    pub fn serve(&mut self, segments: Vec<ServedSegment>) {
        for s in segments {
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

    /// Ahead (negative) or behind your best, in seconds, where you are now in the pass.
    pub fn gap(&self, live: &LivePass) -> Option<f64> {
        let best = self.bests.get(&live.segment.id)?;
        SegmentEffort::ghost_delta(live.elapsed, live.fraction, &best.trace)
    }
}
