//! Timing everyone in a ride over the route's segments (ZephyrKit `Ride/SegmentTimer.swift`, `SegmentEffort.swift`).
//! A pass starts at a start line and ends at the finish, each crossing timed between ticks; only whole passes count.

use crate::route::Route;
use crate::surface::{RouteSegment, Segment, SegmentKind};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct FieldTime {
    pub name: String,
    pub seconds: f64,
}

/// One ride of a segment, saved on the activity.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SegmentEffort {
    #[serde(rename = "segmentID")]
    pub segment_id: String,
    pub name: String,
    pub kind: SegmentKind,
    pub length_m: f64,
    pub seconds: f64,
    pub start_sec: f64,
    pub avg_power: Option<f64>,
    pub erg: bool,
    /// Seconds elapsed at each tenth of the way, 0 first and `seconds` last.
    pub splits: Vec<f64>,
    pub field: Vec<FieldTime>,
    /// Your seconds elapsed at each hundredth of the way, for the ghost that replays it; empty for older efforts.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub trace: Vec<f64>,
}

/// Hundredths kept in an effort's trace, 0 included.
pub const TRACE_POINTS: usize = 101;

impl SegmentEffort {
    pub fn id(&self) -> String {
        format!("{}@{}", self.segment_id, self.start_sec as i64)
    }

    pub fn rank(&self) -> usize {
        self.field.iter().filter(|f| f.seconds < self.seconds).count() + 1
    }

    pub fn field_size(&self) -> usize {
        self.field.len() + 1
    }

    pub fn speed_kmh(&self) -> f64 {
        if self.seconds > 0.0 { self.length_m / self.seconds * 3.6 } else { 0.0 }
    }

    /// Ahead (negative) or behind a ghost who rode these splits, at `fraction` of the way with `elapsed` gone.
    pub fn ghost_delta(elapsed: f64, fraction: f64, splits: &[f64]) -> Option<f64> {
        if splits.len() < 2 {
            return None;
        }
        let f = fraction.max(0.0).min(1.0) * (splits.len() - 1) as f64;
        let i = (splits.len() - 2).min(f as usize);
        Some(elapsed - (splits[i] + (splits[i + 1] - splits[i]) * (f - i as f64)))
    }

    /// The share of the way a ghost riding `trace` (seconds at even shares of the way) has come `elapsed` seconds in;
    /// None before it starts or once it has finished.
    pub fn trace_fraction(trace: &[f64], elapsed: f64) -> Option<f64> {
        let last = *trace.last()?;
        if trace.len() < 2 || elapsed < 0.0 || elapsed >= last {
            return None;
        }
        let i = trace.partition_point(|&t| t <= elapsed).clamp(1, trace.len() - 1);
        let (t0, t1) = (trace[i - 1], trace[i]);
        let within = if t1 > t0 { (elapsed - t0) / (t1 - t0) } else { 0.0 };
        Some(((i - 1) as f64 + within) / (trace.len() - 1) as f64)
    }
}

/// A rider on the move: id (you are 0), name, metres along the route (laps included) and power.
#[derive(Debug, Clone, PartialEq)]
pub struct TimedRider {
    pub id: i64,
    pub name: String,
    pub distance: f64,
    pub power: f64,
}

/// Your pass under way.
#[derive(Debug, Clone, PartialEq)]
pub struct LivePass {
    pub segment: Segment,
    /// Route metres (laps included) at its start line, and its length.
    pub start_m: f64,
    pub length_m: f64,
    pub elapsed: f64,
    pub metres_to_go: f64,
    pub fraction: f64,
    pub field: Vec<FieldTime>,
}

#[derive(Debug, Clone, PartialEq)]
struct Pass {
    segment: Segment,
    start_m: f64,
    end_m: f64,
    start_time: f64,
    splits: Vec<f64>,
    trace: Vec<f64>,
    work: f64,
    erg: bool,
}

impl Pass {
    fn key(&self) -> String {
        format!("{}@{}", self.segment.id, self.start_m as i64)
    }
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct SegmentTimer {
    pub time: f64,
    /// Your finished efforts, in order.
    pub efforts: Vec<SegmentEffort>,
    passes: BTreeMap<i64, Vec<Pass>>,
    last: BTreeMap<i64, f64>,
    fields: BTreeMap<String, Vec<FieldTime>>,
    effort_keys: BTreeMap<String, usize>,
}

impl SegmentTimer {
    pub fn new() -> Self {
        Self::default()
    }

    /// A resumed ride's efforts so far; passes under way when the app closed don't count.
    pub fn restore(&mut self, efforts: Vec<SegmentEffort>) {
        self.efforts = efforts;
    }

    /// Moves the clock on `dt` seconds with everyone where they are now; returns the efforts you finished in it.
    pub fn step(&mut self, route: &Route, riders: &[TimedRider], dt: f64, erg: bool) -> Vec<SegmentEffort> {
        let before = self.time;
        self.time += dt;
        let mut finished = vec![];
        for rider in riders {
            let from = self.last.insert(rider.id, rider.distance);
            let Some(from) = from else { continue };
            if !(rider.distance > from) {
                continue;
            }
            let to = rider.distance;
            let at = |m: f64| before + (m - from) / (to - from) * dt;
            let mut open = self.passes.remove(&rider.id).unwrap_or_default();
            for pass in &mut open {
                let tenth = (pass.end_m - pass.start_m) / 10.0;
                while pass.splits.len() < 11 && pass.start_m + pass.splits.len() as f64 * tenth <= to {
                    let split = at(pass.start_m + pass.splits.len() as f64 * tenth) - pass.start_time;
                    pass.splits.push(split);
                }
                if rider.id == 0 {
                    let hundredth = (pass.end_m - pass.start_m) / (TRACE_POINTS - 1) as f64;
                    while pass.trace.len() < TRACE_POINTS && pass.start_m + pass.trace.len() as f64 * hundredth <= to {
                        let at_mark = at(pass.start_m + pass.trace.len() as f64 * hundredth) - pass.start_time;
                        pass.trace.push(at_mark);
                    }
                }
                pass.work += rider.power * dt;
                pass.erg = pass.erg || (rider.id == 0 && erg);
            }
            for pass in open.iter().filter(|p| p.end_m <= to) {
                let seconds = at(pass.end_m) - pass.start_time;
                if rider.id == 0 {
                    finished.push(self.finish(pass, seconds));
                } else {
                    self.record(FieldTime { name: rider.name.clone(), seconds }, &pass.key());
                }
            }
            open.retain(|p| p.end_m > to);
            for segment in &route.segments {
                for line in starts(segment, route, from, to) {
                    open.push(Pass {
                        segment: segment.segment.clone(),
                        start_m: line,
                        end_m: line + segment.length_m(),
                        start_time: at(line),
                        splits: vec![0.0],
                        trace: if rider.id == 0 { vec![0.0] } else { vec![] },
                        work: 0.0,
                        erg: rider.id == 0 && erg,
                    });
                }
            }
            self.passes.insert(rider.id, open);
        }
        finished
    }

    /// Your pass under way, if you're in one.
    pub fn live(&self, distance: f64) -> Option<LivePass> {
        let pass = crate::group::first_min_by(self.passes.get(&0)?.iter(), |a, b| a.end_m < b.end_m)?;
        let length = pass.end_m - pass.start_m;
        Some(LivePass {
            segment: pass.segment.clone(),
            start_m: pass.start_m,
            length_m: length,
            elapsed: self.time - pass.start_time,
            metres_to_go: (pass.end_m - distance).max(0.0),
            fraction: if length > 0.0 { 1f64.min(0f64.max((distance - pass.start_m) / length)) } else { 0.0 },
            field: self.fields.get(&pass.key()).cloned().unwrap_or_default(),
        })
    }

    fn finish(&mut self, pass: &Pass, seconds: f64) -> SegmentEffort {
        let mut splits = pass.splits.clone();
        while splits.len() < 11 {
            splits.push(seconds);
        }
        splits[10] = seconds;
        let mut trace = pass.trace.clone();
        trace.resize(TRACE_POINTS, seconds);
        trace[TRACE_POINTS - 1] = seconds;
        let key = pass.key();
        let effort = SegmentEffort {
            segment_id: pass.segment.id.clone(),
            name: pass.segment.name.clone(),
            kind: pass.segment.kind,
            length_m: pass.segment.length_m(),
            seconds,
            start_sec: pass.start_time,
            avg_power: (seconds > 0.0).then(|| pass.work / seconds),
            erg: pass.erg,
            splits,
            field: self.fields.get(&key).cloned().unwrap_or_default(),
            trace,
        };
        self.effort_keys.insert(key, self.efforts.len());
        self.efforts.push(effort.clone());
        effort
    }

    /// A group rider's time joins the pass's field, and your effort's if you've already finished it.
    fn record(&mut self, time: FieldTime, key: &str) {
        let field = self.fields.entry(key.to_string()).or_default();
        field.push(time);
        crate::group::sort_by_less(field, |a, b| a.seconds < b.seconds);
        if let Some(&index) = self.effort_keys.get(key) {
            self.efforts[index].field = field.clone();
        }
    }
}

/// Start lines crossed going from `from` to `to`, in route metres with laps included.
fn starts(segment: &RouteSegment, route: &Route, from: f64, to: f64) -> Vec<f64> {
    if !route.is_loop || route.length_m() <= 0.0 {
        return if from < segment.start_m && segment.start_m <= to { vec![segment.start_m] } else { vec![] };
    }
    let lap = route.length_m();
    let mut k = ((from - segment.start_m) / lap).floor() + 1.0;
    let mut out = vec![];
    while segment.start_m + k * lap <= to {
        out.push(segment.start_m + k * lap);
        k += 1.0;
    }
    out
}
