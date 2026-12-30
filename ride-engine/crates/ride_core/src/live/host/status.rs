//! What the ride shows, as JSON for the apps' view model: the HUD's numbers, the group, the workout, segments, the
//! event and race watch; and the finished ride's summary in the shape the apps save.

use serde_json::{json, Value};
use sim::partner::PacePartner;
use sim::ride::{Phase, RideSummary};
use sim::workout::{ErgStatus, WorkoutCompliance, WorkoutPlayer};

use super::RideHost;

fn phase(p: Phase) -> &'static str {
    match p {
        Phase::Ready => "ready",
        Phase::Riding => "riding",
        Phase::Finished => "finished",
    }
}

fn erg_status(s: ErgStatus) -> &'static str {
    match s {
        ErgStatus::Holding => "holding",
        ErgStatus::Paused => "paused",
        ErgStatus::Off => "off",
        ErgStatus::AllOut => "allOut",
        ErgStatus::FreeRide => "freeRide",
        ErgStatus::MaxSustainable => "maxSustainable",
        ErgStatus::Eased => "eased",
    }
}

/// The player's state with what the HUD reads off it worked out.
pub fn player(p: &WorkoutPlayer) -> Value {
    let mut v = serde_json::to_value(p).unwrap_or(Value::Null);
    if let Value::Object(o) = &mut v {
        let extra = json!({
            "totalSec": p.total_sec(),
            "isFinished": p.is_finished(),
            "currentIndex": p.current_index(),
            "timeLeftInInterval": p.time_left_in_interval(),
            "timeLeft": p.time_left(),
            "targetWatts": p.target_watts(),
            "guideWatts": p.guide_watts(),
            "cue": p.cue(),
            "ergWatts": p.erg_watts(),
            "ergStatus": erg_status(p.erg_status()),
            "nextTargetWatts": p.next_target_watts(),
        });
        if let Value::Object(e) = extra {
            o.extend(e);
        }
    }
    v
}

/// The compliance as the apps' `WorkoutCompliance` decodes it.
pub fn compliance(c: &WorkoutCompliance) -> Value {
    let zones: serde_json::Map<String, Value> = c.time_in_zone.iter().map(|(z, s)| (z.to_string(), json!(s))).collect();
    json!({
        "intervals": c.intervals,
        "loadRatio": c.load_ratio,
        "plannedTSS": c.planned_tss,
        "actualTSS": c.actual_tss,
        "timeInZone": zones,
    })
}

impl RideHost {
    /// The recording's seconds from `from` on, for the HUD's graph and averages.
    pub fn recording_json(&self, from: usize) -> Value {
        let r = &self.session.recorder;
        let tail = |v: &Vec<f64>| v.get(from.min(v.len())..).unwrap_or_default().to_vec();
        json!({
            "from": from,
            "time": r.time.get(from.min(r.time.len())..).unwrap_or_default(),
            "power": tail(&r.power),
            "heartRate": tail(&r.heart_rate),
            "cadence": tail(&r.cadence),
            "distance": tail(&r.distance),
            "altitude": tail(&r.altitude),
            "start": r.start,
        })
    }

    pub fn status_json(&self) -> Value {
        let s = &self.session;
        let group = &s.group;
        let live = s.live_segment.as_ref().map(|l| {
            json!({ "segment": l.segment, "elapsed": l.elapsed, "metresToGo": l.metres_to_go, "fraction": l.fraction, "field": l.field })
        });
        let drawn: Vec<Value> = group.drawn().iter().map(|b| json!({ "id": b.id, "name": b.name, "wattsPerKg": b.watts_per_kg() })).collect();
        // The pace partner's place among the riders drawn (you are 0), to dress them in their pace's kit.
        let partner_rider = group.drawn().iter().position(|b| b.partner_pace.is_some()).map(|k| json!({ "index": k + 1, "pace": group.drawn()[k].partner_pace }));
        let rival_ids = group.rival_ids();
        let rival_distances: Vec<f64> = group.riders.iter().filter(|r| rival_ids.contains(&r.id) && r.is_on_road).map(|r| r.distance).collect();
        let partners: Vec<PacePartner> = PacePartner::partners(s.ftp, s.kg);
        json!({
            "phase": phase(s.phase),
            "isPaused": s.is_paused,
            "worldReady": self.world_ready,
            "startsWhenReady": self.starts_when_ready,
            "penSeconds": self.pen_seconds,
            "distance": s.distance,
            "startDistance": s.start_distance,
            "speed": s.speed,
            "climbed": s.climbed,
            "draft": s.draft,
            "draftWatts": s.physics.draft_saving(s.speed, s.draft),
            "displayPower": s.display_power,
            "seconds": s.recorder.seconds(),
            "scriptSecond": self.script_second(),
            "standings": s.standings,
            "partner": s.partner,
            "partnerIsSessionTarget": s.partner_is_session_target,
            "canChangePartner": s.can_change_partner(),
            "partners": partners,
            "player": s.player.as_ref().map(player),
            "intervalAverage": s.player.as_ref().and_then(|p| p.current_index()).and_then(|i| s.tracker.average_watts(i as i64)),
            "workoutPart": s.workout_part.as_ref().map(|p| json!({ "id": p.workout.id, "name": p.workout.name, "sessionID": p.workout.session_id, "startSec": p.start_sec, "endSec": p.end_sec })),
            "isRidingWorkout": s.is_riding_workout(),
            "isErg": s.is_erg(),
            "feel": s.feel,
            "gear": s.gears.gear,
            "shownGear": s.shown_gear(),
            "canShift": s.can_shift(),
            "ridesTheRoad": s.rides_the_road(),
            "lapCount": s.lap_marks.len() + 1,
            "lap": s.lap(),
            "liveSegment": live,
            "segmentResult": self.segment_result,
            "efforts": s.segments.efforts,
            "announcement": self.announcement,
            "racePosition": self.race_position,
            "lineBanner": self.line_banner,
            "fence": self.fence,
            "catchUp": self.catch_up,
            "eventFinishedSec": s.event_finished_sec,
            "eventResult": s.event_finished_sec.and(s.event.as_ref())
                .and_then(|e| group.event_result(&e.id, Some(group.riders.len() as i64), 10)),
            "eventLeftSec": s.event_left_sec,
            "rivalIDs": rival_ids,
            "rivalPicks": group.rival_picks(8),
            "rivalDistances": rival_distances,
            "riders": drawn,
            "partnerRider": partner_rider,
            "course": group.run.as_ref().map(|run| {
                let layout = sim::events::layout::EventCourseLayout::new(run, &s.route, group.riders.len() as i64);
                let arch = |a: sim::events::layout::Arch| match a {
                    sim::events::layout::Arch::Start => "start",
                    sim::events::layout::Arch::Finish => "finish",
                    sim::events::layout::Arch::StartFinish => "startFinish",
                };
                json!({
                    "gates": layout.gates.iter().map(|g| json!({ "arch": arch(g.arch), "metres": g.metres })).collect::<Vec<_>>(),
                    "pen": layout.pen.map(|(a, b)| vec![a, b]),
                })
            }),
            "riderCount": group.riders.len(),
            "packDistances": group.bots().iter().filter(|b| b.is_on_road).map(|b| b.distance).collect::<Vec<_>>(),
            "category": group.you().category,
            "canWatch": self.can_watch(),
            "isWatching": self.is_watching(),
            "watchedRiderID": self.watch.as_ref().and_then(|w| w.rider_id),
            "watchStatus": self.watch_status,
            "raceIsOver": group.run.is_some() && group.race_is_over(),
            "bottlesTaken": group.bottles_taken(),
            "revision": self.revision,
        })
    }
}

/// The finished ride as the apps save it: the activity with its streams, the session's load, compliance, segment
/// efforts and event result; ridden past a race's line while watching, the distance and climb stay those at the line.
pub fn summary(host: &RideHost, s: RideSummary, watched: bool) -> Value {
    let mut activity = s.activity;
    if watched {
        if let Some(at) = host.at_finish() {
            activity.distance_m = Some(at.distance - at.start_m);
            activity.elevation_m = Some(at.climbed);
        }
    }
    let mean_max: Option<Vec<Value>> = activity.mean_max.as_ref().map(|m| m.iter().map(|(d, w)| json!({ "seconds": d, "watts": w })).collect());
    let mut a = serde_json::to_value(&activity).unwrap_or(Value::Null);
    a["meanMax"] = json!(mean_max);
    json!({
        "activity": a,
        "sessionTSS": s.session_tss,
        "sessionID": s.session_id,
        "workoutID": s.workout_id,
        "compliance": s.compliance.as_ref().map(compliance),
        "segmentEfforts": s.segment_efforts,
        "eventResult": s.event_result,
    })
}
