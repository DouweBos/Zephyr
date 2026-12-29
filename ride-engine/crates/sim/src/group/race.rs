//! A race's pace at the front, its lines and finish, and its moves (ZephyrKit `Ride/GroupRide+Event.swift`).

use super::event::{EventRun, LineResult, ROLL_OUT_SHARE, ROLL_OUT_SPEED, Scorer};
use super::moves::{SPRINT_CHANCE, SPRINT_S};
use super::{GroupRide, Move, RESERVE_J, Role, sort_by_less};
use crate::events::result::points_for_place;
use crate::route::Route;
use crate::surface::SegmentKind;

/// The bunch's pace as shares of the field's median FTP per kilo, held by the rider at its front.
pub const RACE_PACE_SHARE: f64 = 1.12;
pub const RACE_SURGE_SHARE: f64 = 1.35;
pub const SURGE_S: (f64, f64) = (20.0, 40.0);
pub const SURGE_GAP_S: (f64, f64) = (120.0, 300.0);
pub const FINALE_M: f64 = 3000.0;
pub const FINALE_SHARE: f64 = 1.1;
pub const CHASE_SHARE: f64 = 1.08;
pub const LEAD_OUT_M: f64 = 400.0;
pub const LEAD_OUT_SHARE: f64 = 0.7;
const KOM_ATTACK_M: f64 = 500.0;
const KOM_ATTACK_CHANCE: f64 = 0.06;
const BREAKAWAY_CHANCE: f64 = 0.003;
const FINALE_SPRINT_M: (f64, f64) = (150.0, 450.0);

impl GroupRide {
    /// The front rider's pace: a W/kg, or in the roll-out a speed with that W/kg its ceiling.
    pub(crate) fn race_pace(&self, run: &mut EventRun, distance: f64) -> (f64, Option<f64>) {
        if distance < run.roll_out_m {
            let ceiling = run.field_wkg * ROLL_OUT_SHARE;
            // Nobody goes clear before the flag: the front follows you while you're ahead of it.
            let you = self.you();
            if !(you.distance > distance && you.kg > 0.0) {
                return (ceiling, Some(ROLL_OUT_SPEED));
            }
            return (ceiling.max(you.power / you.kg).min(run.field_wkg * 2.0), None);
        }
        (self.racing_pace(run, distance), None)
    }

    fn racing_pace(&self, run: &mut EventRun, distance: f64) -> f64 {
        let time = self.time;
        if time >= run.next_surge_at {
            run.surge_until = time + SURGE_S.0 + self.roll(0, time as i64, 11) * (SURGE_S.1 - SURGE_S.0);
            run.next_surge_at = time + SURGE_GAP_S.0 + self.roll(0, time as i64, 12) * (SURGE_GAP_S.1 - SURGE_GAP_S.0);
        }
        // Inside the last 400 m the front rider has done their work and leaves the line to the sprinters.
        if run.finish_m - distance < LEAD_OUT_M {
            return run.field_wkg * LEAD_OUT_SHARE;
        }
        let mut share = (if time < run.surge_until { RACE_SURGE_SHARE } else { RACE_PACE_SHARE }) * run.pace_scale;
        if run.finish_m - distance < FINALE_M {
            share *= FINALE_SHARE;
        }
        let gap = self.you().speed.max(8.0) * 8.0;
        let away = self.riders.iter().any(|r| r.is_away() && r.role == Role::Group && r.distance - distance > gap && !r.sits_up);
        if away {
            share *= CHASE_SHARE;
        }
        run.field_wkg * share
    }

    /// Who crossed a sprint or KOM line or the finish since the last second; points to the first six over each line.
    pub(crate) fn score_lines(&mut self, run: &mut EventRun, route: &Route) {
        let lap_m = route.length_m();
        for k in 0..self.riders.len() {
            if !self.riders[k].is_on_road {
                continue;
            }
            let rider = self.riders[k].clone();
            let Some(&before) = run.last.get(&rider.id) else { continue };
            if !(rider.distance > before) {
                continue;
            }
            if run.is_race() && lap_m > 0.0 {
                for (index, line) in route.segments.iter().enumerate() {
                    if line.segment.kind == SegmentKind::Sector {
                        continue;
                    }
                    let lap = ((before - line.end_m) / lap_m).ceil();
                    let at = lap * lap_m + line.end_m;
                    if !(at > before && at <= rider.distance && at > run.roll_out_m && at <= run.finish_m) {
                        continue;
                    }
                    let key = format!("{index}-{}", lap as i64);
                    let crossed = run.crossings.entry(key.clone()).or_default();
                    crossed.push(rider.id);
                    let points = points_for_place(crossed.len());
                    if points <= 0 {
                        continue;
                    }
                    let tally = if line.segment.kind == SegmentKind::Sprint { &mut run.sprint_points } else { &mut run.kom_points };
                    *tally.entry(rider.id).or_insert(0) += points;
                    let scorer = Scorer { name: rider.name.clone(), points, is_you: rider.is_you() };
                    if let Some(result) = run.lines.iter_mut().find(|l| l.key == key) {
                        result.top.push(scorer);
                    } else {
                        let lap_number = (lap - (run.start_m / lap_m).floor()) as i64 + 1;
                        run.lines.push(LineResult {
                            key,
                            name: line.segment.name.clone(),
                            kind: line.segment.kind,
                            lap: lap_number,
                            top: vec![scorer],
                        });
                    }
                }
            }
            // Out of the event, your line is a free ride's.
            if rider.is_you() && run.left_at.is_some() {
                continue;
            }
            if !run.finish_times.contains_key(&rider.id) && before < run.finish_m && rider.distance >= run.finish_m {
                let share = (run.finish_m - before) / (rider.distance - before).max(0.01);
                run.finish_times.insert(rider.id, self.time - 1.0 + share);
                run.finish_order.push(rider.id);
                let times = run.finish_times.clone();
                sort_by_less(&mut run.finish_order, |a, b| {
                    times.get(a).copied().unwrap_or(0.0) < times.get(b).copied().unwrap_or(0.0)
                });
                if !rider.is_you() {
                    self.riders[k].sits_up = true;
                    self.riders[k].mv = Move::None;
                    if Some(k) == self.partner_index {
                        self.riders[k].hold_watts_per_kg = Some(1.2);
                        self.riders[k].hold_speed = None;
                    }
                }
            }
        }
    }

    /// Climbers attack for the KOM, sprinters go for the line, one or two try off the front, and the bunch sprints.
    pub(crate) fn race_moves(&mut self, run: &EventRun, route: &Route) {
        let time = self.time;
        let tick = time as i64;
        for r in self.riders.iter_mut().skip(1) {
            r.mv = match r.mv {
                Move::Attack(until) if until <= time => Move::Spent(time + 30.0),
                Move::Sprint(until) if until <= time => Move::Spent(time + 20.0),
                Move::Breakaway(until) if until <= time => Move::Spent(time + 60.0),
                Move::Spent(until) if until <= time => Move::None,
                m => m,
            };
        }
        let ready: Vec<usize> = (1..self.riders.len())
            .filter(|&i| {
                let r = &self.riders[i];
                r.role == Role::Group
                    && r.is_on_road
                    && !r.sits_up
                    && r.mv == Move::None
                    && self.in_touch(r, &self.riders)
                    && r.distance > run.roll_out_m
            })
            .collect();
        let lap_m = route.length_m();
        for k in ready {
            let rider = self.riders[k].clone();
            let wkg = rider.ftp / rider.kg;
            let to_finish = run.finish_m - rider.distance;
            if to_finish >= FINALE_SPRINT_M.0 && to_finish <= FINALE_SPRINT_M.1 && rider.reserve >= RESERVE_J * 0.25 {
                self.riders[k].mv = Move::Sprint(time + 25.0);
                continue;
            }
            let into = if lap_m > 0.0 { rider.distance % lap_m } else { rider.distance };
            let lap = if lap_m > 0.0 { (rider.distance / lap_m) as i64 } else { 0 };
            for (index, line) in route.segments.iter().enumerate() {
                let to_line = line.end_m - into;
                match line.segment.kind {
                    SegmentKind::Climb
                        if to_line > 0.0 && to_line < KOM_ATTACK_M && wkg >= run.field_wkg && rider.reserve >= RESERVE_J * 0.6 =>
                    {
                        if self.roll(rider.id, tick, 21) < KOM_ATTACK_CHANCE {
                            self.riders[k].mv = Move::Attack(time + 25.0 + self.roll(rider.id, tick, 22) * 25.0);
                        }
                    }
                    SegmentKind::Sprint if to_line > 150.0 && to_line < 300.0 && rider.reserve >= RESERVE_J * 0.5 => {
                        if self.roll(rider.id, lap * 100 + index as i64, 23) < SPRINT_CHANCE {
                            self.riders[k].mv = Move::Sprint(time + SPRINT_S);
                        }
                    }
                    _ => {}
                }
                if self.riders[k].mv != Move::None {
                    break;
                }
            }
            let breakaways = self.riders.iter().filter(|r| matches!(r.mv, Move::Breakaway(_))).count();
            if self.riders[k].mv == Move::None
                && breakaways < 2
                && to_finish > 5000.0
                && wkg >= run.field_wkg * 0.97
                && rider.reserve >= RESERVE_J * 0.8
                && self.roll(rider.id, tick, 24) < BREAKAWAY_CHANCE
            {
                self.riders[k].mv = Move::Breakaway(time + 120.0 + self.roll(rider.id, tick, 25) * 180.0);
            }
        }
    }
}
