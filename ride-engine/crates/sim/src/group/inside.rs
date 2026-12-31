//! You riding inside a pacer's group, as in a real bunch: among its riders you hold a place in its formation, and the
//! riders whose places were there or behind drop back a row, so riders sit ahead, beside and behind you.

use super::steering::{LOOKAHEAD_MIN_M, LOOKAHEAD_S, LaneBand, ROW_M, band, pair_row, place};
use super::{GroupRide, GroupRider, Role};
use crate::route::Route;

/// How far your place's row may lag where you ride before you take the next, so a place never flickers between two.
const KEEP_ROW: f64 = 0.75;
/// How far across the middle you ride before you take a place on the other side.
const KEEP_SIDE_M: f64 = 0.25;

fn row_of(rank: i64, band: LaneBand) -> i64 {
    if band.abreast() == 1 { rank } else { pair_row(rank) }
}

impl GroupRide {
    /// Once a step: your place in `ride_in`'s group while you ride among its riders, else none.
    pub(crate) fn place_you(&mut self, route: &Route) {
        self.your_rank = self.your_place(route);
    }

    fn your_place(&self, route: &Route) -> Option<i64> {
        let head_id = self.ride_in?;
        let head = self.riders.iter().find(|r| r.id == head_id && r.is_on_road)?;
        let you = &self.riders[0];
        let rear = self
            .riders
            .iter()
            .filter(|r| self.follows_head(r) && r.is_on_road && !r.is_away() && self.in_touch(r, &self.riders))
            .map(|r| r.distance)
            .reduce(f64::min)?;
        if you.distance < rear - ROW_M || you.distance > head.distance + ROW_M {
            return None;
        }
        let band = band(route, you.distance, LOOKAHEAD_MIN_M.max(you.speed * LOOKAHEAD_S));
        let rows = (you.distance - head.distance) / ROW_M;
        let right = you.lane > band.middle();
        if let Some(was) = self.your_rank {
            let was_right = band.abreast() == 1 || place(was, band, 0.0, 1.0).1 > band.middle();
            let same_side = band.abreast() == 1 || was_right == right || (you.lane - band.middle()).abs() < KEEP_SIDE_M;
            if (rows - row_of(was, band) as f64).abs() < KEEP_ROW && same_side {
                return Some(was);
            }
        }
        let row = rows.round() as i64;
        Some(if band.abreast() == 1 {
            row.min(-1)
        } else if row >= 0 || !right {
            // Beside the pacer is the left of their row; they ride its right.
            2 * row.min(0) - 1
        } else {
            2 * row
        })
    }

    fn follows_head(&self, rider: &GroupRider) -> bool {
        rider.role == Role::Group && rider.leader.is_some() && rider.leader == self.ride_in
    }

    /// The place `rank` stands for while you hold yours in its group: from yours back, on your side, one row further back.
    pub(crate) fn rank_round_you(&self, rider: &GroupRider, rank: i64, band: LaneBand) -> i64 {
        let Some(yours) = self.your_rank.filter(|_| self.follows_head(rider)) else { return rank };
        if rank > yours {
            rank
        } else if band.abreast() == 1 {
            rank - 1
        } else if rank.abs() % 2 == yours.abs() % 2 {
            rank - 2
        } else {
            rank
        }
    }

    /// Rider's formation place round `anchor`, round you while you hold yours: on your side, a whole row from you for
    /// each row between your places, so riding between two places you never sit on a wheel.
    pub(crate) fn place_round_you(&self, rider: &GroupRider, band: LaneBand, anchor: f64, stretch: f64) -> (f64, f64) {
        let rank = self.rank_round_you(rider, rider.rank, band);
        let (at, lane) = place(rank, band, anchor, stretch);
        let Some(yours) = self.your_rank.filter(|_| self.follows_head(rider)) else { return (at, lane) };
        if band.abreast() == 2 && rank.abs() % 2 != yours.abs() % 2 {
            return (at, lane);
        }
        let from_you = self.riders[0].distance + (row_of(rank, band) - row_of(yours, band)) as f64 * ROW_M * stretch;
        (if rank > yours { at.max(from_you) } else { at.min(from_you) }, lane)
    }

    /// Your line while you hold a place in a group: that place's.
    pub(crate) fn your_place_lane(&self, band: LaneBand) -> Option<f64> {
        self.your_rank.map(|rank| place(rank, band, 0.0, 1.0).1)
    }
}
