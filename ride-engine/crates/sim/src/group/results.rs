//! Race order, your race position and the event's result (ZephyrKit `Ride/GroupRide+Results.swift`).

use super::event::EventRun;
use super::rivals::RivalGap;
use super::{GroupRide, GroupRider, first_max_by, sort_by_less};
use crate::events::{EventResult, Jersey, ResultRow};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// Riders closer than this many seconds at the field's speed ride in one group.
pub const GROUP_GAP_S: f64 = 2.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum RaceGroupLabel {
    Breakaway,
    Chase,
    Bunch,
    Dropped,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RaceGroup {
    pub label: RaceGroupLabel,
    pub riders: i64,
    pub gap_seconds: f64,
    pub has_you: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Neighbour {
    pub name: String,
    pub gap_seconds: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RacePosition {
    pub place: i64,
    pub field_size: i64,
    pub gap_to_leader_seconds: f64,
    pub metres_to_go: f64,
    pub groups: Vec<RaceGroup>,
    pub dropped_seconds: Option<f64>,
    pub sprint_points: i64,
    pub kom_points: i64,
    pub finished: bool,
    pub ahead: Option<Neighbour>,
    pub behind: Option<Neighbour>,
    pub eta_seconds: Option<f64>,
    pub rivals: Option<Vec<RivalGap>>,
}

impl RacePosition {
    pub fn is_in_bunch(&self) -> bool {
        self.groups.iter().any(|g| g.label == RaceGroupLabel::Bunch && g.has_you)
    }
}

fn points(map: &BTreeMap<i64, i64>, id: i64) -> i64 {
    map.get(&id).copied().unwrap_or(0)
}

impl GroupRide {
    /// Everyone in race order: over the line first by time, then by how far along the road.
    pub fn race_order(&self) -> Vec<&GroupRider> {
        let Some(run) = &self.run else { return vec![] };
        let mut done: Vec<&GroupRider> = run.finish_order.iter().filter_map(|id| self.riders.iter().find(|r| r.id == *id)).collect();
        let mut out: Vec<&GroupRider> =
            self.riders.iter().filter(|r| r.is_on_road && !run.finish_times.contains_key(&r.id)).collect();
        sort_by_less(&mut out, |a, b| a.distance > b.distance);
        done.extend(out);
        done
    }

    /// Your race position, once a second; None outside a race.
    pub fn race_position(&self) -> Option<RacePosition> {
        let run = self.run.as_ref().filter(|r| r.is_race())?;
        let order = self.race_order();
        let you = self.you();
        let pace = you.speed.max(8.0);
        let place = order.iter().position(|r| r.is_you()).unwrap_or(0) as i64 + 1;
        let leader_gap = match run.finish_order.first().and_then(|id| run.finish_times.get(id)) {
            Some(&won) => {
                run.finish_times.get(&0).copied().unwrap_or(self.time + (run.finish_m - you.distance).max(0.0) / pace) - won
            }
            None => (order.first().map(|r| r.distance).unwrap_or(you.distance) - you.distance) / pace,
        };
        // Groups among those still racing, front to back: a gap of two seconds splits them.
        let racing: Vec<&GroupRider> = order.iter().copied().filter(|r| !run.finish_times.contains_key(&r.id)).collect();
        let mut clusters: Vec<Vec<&GroupRider>> = vec![];
        for rider in racing {
            match clusters.last_mut() {
                Some(c) if c.last().unwrap().distance - rider.distance <= pace * GROUP_GAP_S => c.push(rider),
                _ => clusters.push(vec![rider]),
            }
        }
        let bunch_index = clusters
            .iter()
            .position(|c| c.iter().any(|r| r.is_pace_partner()))
            .or_else(|| first_max_by(0..clusters.len(), |&a, &b| clusters[a].len() < clusters[b].len()))
            .unwrap_or(0);
        let groups = clusters
            .iter()
            .enumerate()
            .map(|(index, members)| {
                let label = if index == bunch_index {
                    RaceGroupLabel::Bunch
                } else if index < bunch_index {
                    if index == 0 { RaceGroupLabel::Breakaway } else { RaceGroupLabel::Chase }
                } else {
                    RaceGroupLabel::Dropped
                };
                RaceGroup {
                    label,
                    riders: members.len() as i64,
                    gap_seconds: (members.first().map(|r| r.distance).unwrap_or(0.0) - you.distance) / pace,
                    has_you: members.iter().any(|r| r.is_you()),
                }
            })
            .collect();
        let your_group = clusters.iter().position(|c| c.iter().any(|r| r.is_you()));
        let dropped = your_group.and_then(|g| {
            (g > bunch_index)
                .then(|| (clusters[bunch_index].last().map(|r| r.distance).unwrap_or(you.distance) - you.distance) / pace)
        });
        let metres_to_go = (run.finish_m - you.distance).max(0.0);
        let mine = place - 1;
        let neighbour = |i: i64| -> Option<Neighbour> {
            (i >= 0 && (i as usize) < order.len())
                .then(|| Neighbour { name: order[i as usize].name.clone(), gap_seconds: self.race_gap(order[i as usize], run) })
        };
        Some(RacePosition {
            place,
            field_size: self.riders.len() as i64,
            gap_to_leader_seconds: leader_gap.max(0.0),
            metres_to_go,
            groups,
            dropped_seconds: dropped,
            sprint_points: points(&run.sprint_points, 0),
            kom_points: points(&run.kom_points, 0),
            finished: run.finish_times.contains_key(&0),
            ahead: neighbour(mine - 1),
            behind: neighbour(mine + 1),
            eta_seconds: (!run.finish_times.contains_key(&0)).then(|| metres_to_go / self.your_race_pace(run)),
            rivals: (!run.rivals.is_empty()).then(|| self.rival_gaps(&order, run)),
        })
    }

    /// Your average speed since the gun, and your speed now until a minute has gone, for the time to the line.
    fn your_race_pace(&self, run: &EventRun) -> f64 {
        if self.time < 60.0 {
            return self.you().speed.max(4.0);
        }
        4f64.max((self.you().distance - run.your_start_m) / self.time)
    }

    /// Seconds `rider` is ahead of you (positive) or behind.
    pub(crate) fn race_gap(&self, rider: &GroupRider, run: &EventRun) -> f64 {
        let you = self.you();
        match (run.finish_times.get(&0), run.finish_times.get(&rider.id)) {
            (Some(mine), Some(them)) => mine - them,
            (Some(mine), None) => mine - (self.time + (run.finish_m - rider.distance).max(0.0) / rider.speed.max(4.0)),
            (None, Some(them)) => self.time + (run.finish_m - you.distance).max(0.0) / you.speed.max(4.0) - them,
            (None, None) => {
                let behind = if rider.distance > you.distance { you } else { rider };
                (rider.distance - you.distance) / behind.speed.max(4.0)
            }
        }
    }

    /// How the event went for you, from the results so far.
    pub fn event_result(&self, event_id: &str, field_size: Option<i64>, top: usize) -> Option<EventResult> {
        let run = self.run.as_ref()?;
        let order = self.race_order();
        let finished = run.finish_times.contains_key(&0);
        let your_place = if finished { order.iter().position(|r| r.is_you()).map(|p| p as i64 + 1) } else { None };
        if !run.is_race() {
            let mut result = EventResult::new(event_id, run.kind, &run.name, None, self.riders.len() as i64);
            result.seconds = run.finish_times.get(&0).copied();
            result.left_after_seconds = run.left_at;
            result.sticky_bottles = (run.bottles > 0).then_some(run.bottles);
            return Some(result);
        }
        let category = self.you().category;
        let mates: Vec<&&GroupRider> = order.iter().filter(|r| r.category == category).collect();
        let rows: Vec<ResultRow> = order
            .iter()
            .enumerate()
            .map(|(i, r)| ResultRow {
                place: i as i64 + 1,
                name: r.name.clone(),
                category: r.category,
                seconds: run.finish_times.get(&r.id).copied(),
                sprint_points: points(&run.sprint_points, r.id),
                kom_points: points(&run.kom_points, r.id),
                is_you: r.is_you(),
            })
            .collect();
        let mut shown: Vec<ResultRow> = rows.iter().take(top).cloned().collect();
        shown.extend(rows.iter().skip(top).filter(|r| r.is_you).cloned());
        let winner = run.finish_order.first().and_then(|id| run.finish_times.get(id)).copied();
        // Yours when you finished with the field's most points, ties shared.
        let jerseys = if your_place.is_none() {
            vec![]
        } else {
            [(Jersey::Sprint, &run.sprint_points), (Jersey::Kom, &run.kom_points)]
                .into_iter()
                .filter_map(|(jersey, pts)| {
                    let yours = points(pts, 0);
                    (yours > 0 && yours >= pts.values().copied().max().unwrap_or(0)).then_some(jersey)
                })
                .collect()
        };
        let mut result = EventResult::new(event_id, run.kind, &run.name, your_place, field_size.unwrap_or(self.riders.len() as i64));
        result.category = category;
        result.category_place = your_place.and(mates.iter().position(|r| r.is_you()).map(|p| p as i64 + 1));
        result.category_size = Some(mates.len() as i64);
        result.seconds = run.finish_times.get(&0).copied();
        result.gap_seconds = result.seconds.zip(winner).map(|(a, b)| a - b);
        result.sprint_points = points(&run.sprint_points, 0);
        result.kom_points = points(&run.kom_points, 0);
        result.rows = shown;
        result.jerseys = Some(jerseys);
        result.rivals = (!run.rivals.is_empty()).then(|| self.rival_outcomes(&order, run));
        Some(result)
    }
}
