//! Watching the rest of a race after your line (ZephyrKit `Ride/RaceWatch.swift`): follows a target, holds a rider over
//! the line for a few seconds, then moves on, until the last rider is in.

use crate::events::RaceCategory;
use crate::group::{GroupRide, GroupRider, sort_by_less};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WatchTarget {
    Leader,
    NextToFinish,
    Rival,
    Rider(i64),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WatchRow {
    pub id: i64,
    pub place: i64,
    pub name: String,
    pub category: Option<RaceCategory>,
    pub seconds: Option<f64>,
    pub metres_to_go: f64,
    pub is_you: bool,
    pub is_rival: bool,
    pub is_watched: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RaceWatchStatus {
    pub target: WatchTarget,
    #[serde(rename = "riderID")]
    pub rider_id: Option<i64>,
    pub rider_name: Option<String>,
    pub place: Option<i64>,
    pub metres_to_go: Option<f64>,
    pub finished: bool,
    pub racing: i64,
    pub rows: Vec<WatchRow>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RaceWatch {
    pub target: WatchTarget,
    pub rider_id: Option<i64>,
    crossed_at: Option<f64>,
}

pub const HOLD_S: f64 = 5.0;
pub const LEADER_SLACK_M: f64 = 10.0;
pub const NEXT_SLACK_S: f64 = 2.0;

impl GroupRide {
    /// The field still riding to the line, front first; never you.
    pub fn still_racing(&self) -> Vec<&GroupRider> {
        let Some(run) = &self.run else { return vec![] };
        let mut out: Vec<&GroupRider> =
            self.riders.iter().filter(|r| !r.is_you() && r.is_on_road && !run.finish_times.contains_key(&r.id)).collect();
        sort_by_less(&mut out, |a, b| a.distance > b.distance);
        out
    }

    pub fn race_is_over(&self) -> bool {
        self.run.as_ref().is_some_and(|r| r.is_race()) && self.still_racing().is_empty()
    }

    pub fn has_finished(&self, id: i64) -> bool {
        self.run.as_ref().is_some_and(|r| r.finish_times.contains_key(&id))
    }
}

impl RaceWatch {
    pub fn new(target: WatchTarget, group: &GroupRide) -> Self {
        let mut watch = Self { target, rider_id: None, crossed_at: None };
        watch.follow(target, group);
        watch
    }

    /// Follows `target`; asking for a rival again moves to the next rival still racing.
    pub fn follow(&mut self, target: WatchTarget, group: &GroupRide) {
        let current = self.rider_id;
        self.crossed_at = None;
        self.target = target;
        match target {
            WatchTarget::Rival => {
                let ids = group.rival_ids();
                let rivals: Vec<&GroupRider> = group.still_racing().into_iter().filter(|r| ids.contains(&r.id)).collect();
                if rivals.is_empty() {
                    return self.follow(WatchTarget::Leader, group);
                }
                let next = current
                    .and_then(|id| rivals.iter().position(|r| r.id == id))
                    .map(|i| (i + 1) % rivals.len())
                    .unwrap_or(0);
                self.rider_id = Some(rivals[next].id);
            }
            WatchTarget::Rider(id) => {
                if group.riders.iter().any(|r| r.id == id && !r.is_you()) {
                    self.rider_id = Some(id);
                }
            }
            WatchTarget::Leader | WatchTarget::NextToFinish => self.rider_id = Self::resolve(target, None, group),
        }
    }

    /// The rider ahead of (or behind) the one followed among those still racing.
    pub fn step(&mut self, ahead: bool, group: &GroupRide) {
        let racing = group.still_racing();
        if racing.is_empty() {
            return;
        }
        let index = self.rider_id.and_then(|id| racing.iter().position(|r| r.id == id));
        let next = index.map(|i| (racing.len() as i64 - 1).min(0.max(i as i64 + if ahead { -1 } else { 1 })) as usize).unwrap_or(0);
        let id = racing[next].id;
        self.follow(WatchTarget::Rider(id), group);
    }

    /// Once a second: the leader or next to finish as the race changes, and a rider over the line held, then left.
    pub fn update(&mut self, group: &GroupRide) {
        let Some(id) = self.rider_id else {
            let target = if self.target == WatchTarget::Rival { WatchTarget::Leader } else { self.target };
            self.rider_id = Self::resolve(target, None, group);
            return;
        };
        if !group.has_finished(id) {
            if matches!(self.target, WatchTarget::Leader | WatchTarget::NextToFinish) {
                self.rider_id = Self::resolve(self.target, Some(id), group);
            }
            return;
        }
        let crossed = self.crossed_at.unwrap_or(group.time);
        self.crossed_at = Some(crossed);
        if !(group.time - crossed >= HOLD_S && !group.race_is_over()) {
            return;
        }
        match self.target {
            WatchTarget::Rider(_) => self.follow(WatchTarget::Leader, group),
            target => self.follow(target, group),
        }
    }

    /// The last rider is in and has been on camera over the line.
    pub fn is_done(&self, group: &GroupRide) -> bool {
        group.race_is_over() && self.crossed_at.map(|c| group.time - c >= HOLD_S).unwrap_or(true)
    }

    fn resolve(target: WatchTarget, current: Option<i64>, group: &GroupRide) -> Option<i64> {
        let racing = group.still_racing();
        let (Some(run), Some(front)) = (&group.run, racing.first()) else { return current };
        let held = current.and_then(|id| racing.iter().find(|r| r.id == id));
        match target {
            WatchTarget::NextToFinish => {
                let eta = |r: &GroupRider| (run.finish_m - r.distance).max(0.0) / r.speed.max(1.0);
                let soonest = crate::group::first_min_by(racing.iter(), |a, b| eta(a) < eta(b)).unwrap_or(&front);
                if let Some(held) = held {
                    if eta(held) - eta(soonest) <= NEXT_SLACK_S {
                        return Some(held.id);
                    }
                }
                Some(soonest.id)
            }
            _ => {
                if let Some(held) = held {
                    if front.distance - held.distance <= LEADER_SLACK_M {
                        return Some(held.id);
                    }
                }
                Some(front.id)
            }
        }
    }

    pub fn status(&self, group: &GroupRide) -> Option<RaceWatchStatus> {
        let run = group.run.as_ref()?;
        let rivals = group.rival_ids();
        let rows: Vec<WatchRow> = group
            .race_order()
            .iter()
            .enumerate()
            .map(|(i, r)| WatchRow {
                id: r.id,
                place: i as i64 + 1,
                name: r.name.clone(),
                category: r.category,
                seconds: run.finish_times.get(&r.id).copied(),
                metres_to_go: (run.finish_m - r.distance).max(0.0),
                is_you: r.is_you(),
                is_rival: rivals.contains(&r.id),
                is_watched: Some(r.id) == self.rider_id,
            })
            .collect();
        let watched = rows.iter().find(|r| r.is_watched);
        Some(RaceWatchStatus {
            target: self.target,
            rider_id: self.rider_id,
            rider_name: watched.map(|w| w.name.clone()),
            place: watched.map(|w| w.place),
            metres_to_go: watched.map(|w| w.metres_to_go),
            finished: watched.is_some_and(|w| w.seconds.is_some()),
            racing: group.still_racing().len() as i64,
            rows,
        })
    }
}
