//! The lobby's social side: the pacer's group you're in and who comes and goes from it, time ridden in each group,
//! and now and then a thumbs-up from someone you've ridden near for a while.

use serde::Serialize;

use super::{IN_GROUP_S, PACER_SHOWN_S, PacerGroupStatus, WorldRiders};
use crate::group::GroupRide;

/// Seconds ridden within `NEAR_YOU_S` of someone before they may give you a thumbs-up, and the least time between two.
pub const THUMBS_AFTER_S: f64 = 180.0;
pub const THUMBS_APART_S: f64 = 300.0;
const NEAR_YOU_S: f64 = 5.0;

/// What the world says to the HUD's announcer.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase", tag = "kind")]
pub enum WorldEvent {
    Joined { name: String, pacer: String },
    Left { name: String, pacer: String },
    ThumbsUp { id: i64, name: String },
}

impl WorldRiders {
    /// Once a second: the pacer's group you're in (within 2.5 s of the pacer or anyone following them), else the
    /// nearest pacer on your road within 30 s; time in a group counted, and its comings and goings said.
    pub(crate) fn watch_your_group(&mut self, group: &GroupRide, your_speed: f64) {
        let you = group.you().distance;
        let pace = your_speed.max(4.0);
        let gap = |d: f64| (d - you) / pace;
        let mut best: Option<PacerGroupStatus> = None;
        for p in self.riders.iter().filter(|r| r.is_pacer() && r.local) {
            let Some(lead) = group.rider(p.id) else { continue };
            let members: Vec<f64> = self.riders.iter().filter(|r| r.leader == Some(p.id) && r.local).filter_map(|r| group.rider(r.id)).map(|g| g.distance).collect();
            let closest = members.iter().chain(std::iter::once(&lead.distance)).map(|&d| gap(d).abs()).fold(f64::INFINITY, f64::min);
            let status = PacerGroupStatus {
                pacer_id: p.id,
                name: p.name.clone(),
                country: p.country.into(),
                watts_per_kg: p.watts_per_kg,
                riders: members.len() + 1,
                gap_seconds: gap(lead.distance),
                is_in: !self.quiet && closest <= IN_GROUP_S,
            };
            let better = match &best {
                None => true,
                Some(b) => (status.is_in && !b.is_in) || (status.is_in == b.is_in && status.gap_seconds.abs() < b.gap_seconds.abs()),
            };
            if better && (status.is_in || status.gap_seconds.abs() <= PACER_SHOWN_S) {
                best = Some(status);
            }
        }
        let now: Vec<i64> = match best.as_ref().filter(|b| b.is_in) {
            Some(b) => self.riders.iter().filter(|r| r.leader == Some(b.pacer_id)).map(|r| r.id).collect(),
            None => vec![],
        };
        let same = best.as_ref().filter(|b| b.is_in).map(|b| b.pacer_id) == self.group.as_ref().filter(|g| g.is_in).map(|g| g.pacer_id);
        if let (true, Some(b)) = (same, best.as_ref().filter(|b| b.is_in)) {
            *self.group_seconds.entry(b.pacer_id).or_default() += 1.0;
            for id in now.iter().filter(|id| !self.members.contains(id)) {
                if let Some(r) = self.find(*id) {
                    self.events.push(super::WorldEvent::Joined { name: r.name.clone(), pacer: b.name.clone() });
                }
            }
            for id in self.members.iter().filter(|id| !now.contains(id)) {
                if let Some(r) = self.find(*id) {
                    self.events.push(super::WorldEvent::Left { name: r.name.clone(), pacer: b.name.clone() });
                }
            }
        }
        self.members = now;
        self.group = best;
    }

    /// Someone you've ridden within 5 s of for three minutes may give you a thumbs-up, one every five minutes at
    /// most and once each, never in a workout.
    pub(crate) fn thumbs_up(&mut self, group: &GroupRide, your_speed: f64) {
        let you = group.you().distance;
        let pace = your_speed.max(4.0);
        let close: Vec<i64> = self.riders.iter().filter(|r| r.local && !r.is_pacer()).filter_map(|r| group.rider(r.id)).filter(|g| ((g.distance - you) / pace).abs() <= NEAR_YOU_S).map(|g| g.id).collect();
        for id in &close {
            *self.ridden_with.entry(*id).or_default() += 1.0;
        }
        if self.quiet || self.clock - self.last_thumbs < THUMBS_APART_S || your_speed < 2.0 {
            return;
        }
        let Some(&id) = close.iter().find(|id| self.ridden_with.get(id).is_some_and(|&s| s >= THUMBS_AFTER_S)) else { return };
        if self.random.double_closed(0.0, 1.0) > 1.0 / 30.0 {
            return;
        }
        self.last_thumbs = self.clock;
        self.ridden_with.insert(id, f64::NEG_INFINITY);
        if let Some(r) = self.find(id) {
            self.events.push(super::WorldEvent::ThumbsUp { id, name: r.name.clone() });
        }
    }

    /// The minutes ridden in each pacer's group, a minute or more, by pacer name, most first.
    pub fn time_in_groups(&self) -> Vec<(String, f64)> {
        let mut out: Vec<(String, f64)> = self
            .group_seconds
            .iter()
            .filter(|(_, s)| **s >= 60.0)
            .filter_map(|(id, s)| super::pacer(*id).map(|p| (p.name.to_string(), *s)))
            .collect();
        out.sort_by(|a, b| b.1.total_cmp(&a.1));
        out
    }

    /// A thumbs-up rider `id` gave you back through the backend, said as any other.
    pub fn kudos_from(&mut self, id: i64) {
        if let Some(r) = self.find(id) {
            let name = r.name.clone();
            self.events.push(WorldEvent::ThumbsUp { id, name });
        }
    }
}
