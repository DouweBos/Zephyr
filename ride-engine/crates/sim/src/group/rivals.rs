//! Rivals picked from a race's field (ZephyrKit `Ride/GroupRide+Rivals.swift`; convention: JOIN Ride's quick picks).

use super::event::EventRun;
use super::{GroupRide, GroupRider, sort_by_less};
use crate::events::{RaceCategory, RivalOutcome};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

pub const RIVAL_AROUND_SHARE: f64 = 0.05;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RivalPick {
    pub id: i64,
    pub name: String,
    pub watts_per_kg: f64,
    pub category: Option<RaceCategory>,
    pub is_rival: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RivalPicks {
    pub your_watts_per_kg: f64,
    pub around: Vec<RivalPick>,
    pub easier: Vec<RivalPick>,
    pub faster: Vec<RivalPick>,
    pub rivals: Vec<RivalPick>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RivalGap {
    pub id: i64,
    pub name: String,
    pub place: i64,
    pub gap_seconds: f64,
}

impl GroupRide {
    /// The field offered as rivals, `limit` in each band nearest your W/kg first; races only.
    pub fn rival_picks(&self, limit: usize) -> Option<RivalPicks> {
        let run = self.run.as_ref().filter(|r| r.is_race())?;
        if self.you().kg <= 0.0 {
            return None;
        }
        let yours = self.you().ftp / self.you().kg;
        let mut field: Vec<RivalPick> = self
            .bots()
            .iter()
            .map(|r| RivalPick {
                id: r.id,
                name: r.name.clone(),
                watts_per_kg: r.ftp / r.kg,
                category: r.category,
                is_rival: run.rivals.contains(&r.id),
            })
            .collect();
        sort_by_less(&mut field, |a, b| (a.watts_per_kg - yours).abs() < (b.watts_per_kg - yours).abs());
        let band = yours * RIVAL_AROUND_SHARE;
        let take = |f: &dyn Fn(&RivalPick) -> bool| field.iter().filter(|p| f(p)).take(limit).cloned().collect::<Vec<_>>();
        let mut rivals: Vec<RivalPick> = field.iter().filter(|p| p.is_rival).cloned().collect();
        sort_by_less(&mut rivals, |a, b| a.name < b.name);
        Some(RivalPicks {
            your_watts_per_kg: yours,
            around: take(&|p| (p.watts_per_kg - yours).abs() <= band),
            easier: take(&|p| p.watts_per_kg < yours - band),
            faster: take(&|p| p.watts_per_kg > yours + band),
            rivals,
        })
    }

    /// Picks `id` as a rival, or lets them go; in a race only.
    pub fn toggle_rival(&mut self, id: i64) {
        if id == 0 || !self.riders.iter().any(|r| r.id == id) {
            return;
        }
        let Some(run) = self.run.as_mut().filter(|r| r.is_race()) else { return };
        if !run.rivals.remove(&id) {
            run.rivals.insert(id);
        }
    }

    pub fn rival_ids(&self) -> BTreeSet<i64> {
        self.run.as_ref().map(|r| r.rivals.clone()).unwrap_or_default()
    }

    pub(crate) fn rival_gaps(&self, order: &[&GroupRider], run: &EventRun) -> Vec<RivalGap> {
        order
            .iter()
            .enumerate()
            .filter(|(_, r)| run.rivals.contains(&r.id))
            .map(|(i, r)| RivalGap { id: r.id, name: r.name.clone(), place: i as i64 + 1, gap_seconds: self.race_gap(r, run) })
            .collect()
    }

    pub(crate) fn rival_outcomes(&self, order: &[&GroupRider], run: &EventRun) -> Vec<RivalOutcome> {
        let yours = order.iter().position(|r| r.is_you());
        order
            .iter()
            .enumerate()
            .filter(|(_, r)| run.rivals.contains(&r.id))
            .map(|(i, r)| RivalOutcome {
                name: r.name.clone(),
                place: run.finish_times.contains_key(&r.id).then_some(i as i64 + 1),
                beaten: run.finish_times.contains_key(&0) && yours.unwrap_or(usize::MAX) < i,
            })
            .collect()
    }
}
