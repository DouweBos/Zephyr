//! Lines about the race round you in a free ride (an attack, the break going or caught, a sprint, a KOM line ahead)
//! and the rider's progress in any ride (a level, a badge), the lobby's comings and goings from your group and its
//! thumbs-ups, one at a time (ZephyrKit's former `RideAnnouncer`).

use serde::{Deserialize, Serialize};
use sim::group::{GroupRide, Move};
use sim::route::Route;
use sim::world_riders::WorldEvent;
use std::collections::{BTreeMap, BTreeSet};
use world::segments::SegmentKind;

pub const SHOW_SECONDS: f64 = 5.0;
pub const LEVEL_UP_SECONDS: f64 = 8.0;
/// A line that waited longer than this goes unsaid rather than late.
pub const STALE_SECONDS: f64 = 12.0;
/// A KOM line is announced this far before it.
pub const KOM_AHEAD_M: f64 = 500.0;
/// Attacks further than this from you go unsaid: you wouldn't see them.
pub const NEARBY_M: f64 = 200.0;
/// The break is caught once its riders have sat up and are this close to you, or behind.
pub const CAUGHT_M: f64 = 15.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Kind {
    Attack,
    Breakaway,
    Caught,
    Sprint,
    Kom,
    LevelUp,
    Badge,
    Joined,
    Left,
    /// A thumbs-up from `rider`, which a key or click gives back; or one given (no rider).
    ThumbsUp,
    /// A free ride turning round offline at the edge of the ground on the device (spec/composites/world-tiles.md).
    TurnRound,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Announcement {
    pub kind: Kind,
    pub message: String,
    #[serde(default)]
    pub level: Option<i64>,
    #[serde(default)]
    pub unlock: Option<String>,
    /// The world's rider a thumbs-up came from, to give one back.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rider: Option<i64>,
}

impl Announcement {
    fn new(kind: Kind, message: String) -> Self {
        Self { kind, message, level: None, unlock: None, rider: None }
    }

    /// A thumbs-up given back to `name`.
    pub fn thumbs_given(name: &str) -> Self {
        Self::new(Kind::ThumbsUp, format!("Thumbs-up to {name}"))
    }

    fn show_seconds(&self) -> f64 {
        if self.kind == Kind::LevelUp { LEVEL_UP_SECONDS } else { SHOW_SECONDS }
    }

    fn is_race(&self) -> bool {
        !matches!(self.kind, Kind::LevelUp | Kind::Badge | Kind::ThumbsUp | Kind::TurnRound)
    }
}

#[derive(Debug, Clone, Default)]
pub struct Announcer {
    pub current: Option<Announcement>,
    shown_at: f64,
    waiting: Vec<(Announcement, f64)>,
    moves: BTreeMap<i64, Move>,
    breakaway: Vec<i64>,
    said: BTreeSet<String>,
}

fn same(a: Move, b: Move) -> bool {
    std::mem::discriminant(&a) == std::mem::discriminant(&b)
}

impl Announcer {
    /// One second on, at `time` on the ride's clock: what the group and the road say now.
    pub fn observe(&mut self, group: &GroupRide, route: &Route, distance: f64, time: f64) {
        for a in self.news(group, route, distance) {
            self.waiting.push((a, time));
        }
        self.advance(time);
    }

    /// The lobby's news: joins and leaves of your group only riding free (a workout is in no group), thumbs-ups.
    pub fn world(&mut self, events: Vec<WorldEvent>, free: bool, time: f64) {
        for e in events {
            let line = match e {
                WorldEvent::Joined { name, pacer } if free => Announcement::new(Kind::Joined, format!("{name} joins {pacer}'s group")),
                WorldEvent::Left { name, pacer } if free => Announcement::new(Kind::Left, format!("{name} drops off {pacer}'s group")),
                WorldEvent::ThumbsUp { id, name } => {
                    Announcement { rider: Some(id), ..Announcement::new(Kind::ThumbsUp, format!("{name} gives you a thumbs-up")) }
                }
                _ => continue,
            };
            self.waiting.push((line, time));
        }
    }

    pub fn post(&mut self, announcement: Announcement, time: f64) {
        self.waiting.push((announcement, time));
    }

    /// In a workout: race lines go at once, shown or waiting; progress lines keep their turn.
    pub fn quiet_race(&mut self, time: f64) {
        if self.current.as_ref().is_some_and(Announcement::is_race) {
            self.current = None;
        }
        self.waiting.retain(|(a, _)| !a.is_race());
        self.advance(time);
    }

    pub fn advance(&mut self, time: f64) {
        if self.current.as_ref().is_some_and(|c| time - self.shown_at >= c.show_seconds()) {
            self.current = None;
        }
        // A level-up waits its turn however long it takes; it happens once.
        self.waiting.retain(|(a, at)| time - at <= STALE_SECONDS || a.kind == Kind::LevelUp);
        if self.current.is_none() && !self.waiting.is_empty() {
            self.current = Some(self.waiting.remove(0).0);
            self.shown_at = time;
        }
    }

    fn news(&mut self, group: &GroupRide, route: &Route, distance: f64) -> Vec<Announcement> {
        let mut out = vec![];
        let length = route.length_m();
        let lap = if route.is_loop && length > 0.0 { (distance / length).floor() } else { 0.0 };
        let bots: Vec<_> = group.bots().iter().filter(|b| b.is_on_road).collect();
        let mut sprinting = vec![];
        let mut away = vec![];
        for bot in &bots {
            let was = self.moves.get(&bot.id).copied().unwrap_or_default();
            self.moves.insert(bot.id, bot.mv);
            if same(was, bot.mv) {
                continue;
            }
            match bot.mv {
                Move::Attack(_) if (bot.distance - distance).abs() < NEARBY_M => {
                    out.push(Announcement::new(Kind::Attack, format!("{} attacks", bot.name)));
                }
                Move::Breakaway(_) => away.push(*bot),
                Move::Sprint(_) => {
                    let at = route.wrap(bot.distance);
                    if let Some(s) = route.segments.iter().find(|s| s.start_m <= at && at < s.end_m && s.segment.kind == SegmentKind::Sprint) {
                        sprinting.push(s);
                    }
                }
                _ => {}
            }
        }
        if !away.is_empty() {
            self.breakaway = away.iter().map(|b| b.id).collect();
            let names: Vec<_> = away.iter().map(|b| b.name.as_str()).collect();
            let verb = if names.len() == 1 { "goes" } else { "go" };
            out.push(Announcement::new(Kind::Breakaway, format!("{} {verb} up the road", names.join(" and "))));
        }
        if !self.breakaway.is_empty() {
            let riders: Vec<_> = bots.iter().filter(|b| self.breakaway.contains(&b.id)).collect();
            // Once they've sat up, they're caught when they're back with you.
            let sat = riders.iter().all(|b| !matches!(b.mv, Move::Breakaway(_)));
            if riders.is_empty() || sat && riders.iter().all(|b| b.distance - distance < CAUGHT_M) {
                self.breakaway.clear();
                out.push(Announcement::new(Kind::Caught, "The break is caught".into()));
            }
        }
        if let Some(sprint) = sprinting.first() {
            if self.said.insert(format!("sprint-{}-{lap}", sprint.id())) {
                out.push(Announcement::new(Kind::Sprint, format!("Sprint on: {}", sprint.segment.name)));
            }
        }
        let into = distance - lap * length;
        for climb in route.segments.iter().filter(|s| s.segment.kind == SegmentKind::Climb) {
            if into > climb.start_m && climb.end_m - into <= KOM_AHEAD_M && climb.end_m > into && self.said.insert(format!("kom-{}-{lap}", climb.id())) {
                let metres = ((climb.end_m - into) / 50.0).round() as i64 * 50;
                out.push(Announcement::new(Kind::Kom, format!("KOM line in {metres} m: {}", climb.segment.name)));
            }
        }
        out
    }
}
