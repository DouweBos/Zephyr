//! What a climb's roadside reads: the kilometre board the rider is passing, and the Ventoux's summit wind
//! (ZephyrKit `ClimbSigns`; the boards themselves are `segments::ClimbKilometre`).

use crate::route::Route;
use crate::segments::{ClimbKilometre, SegmentKind};
use crate::swift::smoothstep;
use crate::world_map::WorldMap;

impl Route {
    /// The kilometre of a climb the rider is on, as the boards beside the road read it; None off a climb segment
    /// or below its first board.
    pub fn climb_kilometre(&self, distance_m: f64) -> Option<ClimbKilometre> {
        let d = self.wrap(distance_m);
        let climb = self.segments.iter().find(|s| s.segment.kind == SegmentKind::Climb && d >= s.start_m && d < s.end_m)?;
        ClimbKilometre::boards(climb.start_m, climb.end_m, |m| self.position(m).elevation_m).into_iter().rev().find(|k| k.start_m <= d)
    }
}

/// Wind at the summit of the Ventoux, m/s.
pub const SUMMIT_WIND_MS: f64 = 11.0;

/// Extra wind at a point, m/s: none below Chalet Reynard (1400 m), rising to `SUMMIT_WIND_MS` at the Ventoux's top.
/// Seen in the plants and clouds and heard, never felt: weather's wind never reaches the trainer.
pub fn summit_wind(x: f64, y: f64, elevation_m: f64, map: &WorldMap) -> f64 {
    match map.island(x, y) {
        Some(island) if island.id == "ventoux-bedoin" => {
            SUMMIT_WIND_MS * smoothstep(1400.0, 1900.0, elevation_m - island.elevation_shift)
        }
        _ => 0.0,
    }
}
