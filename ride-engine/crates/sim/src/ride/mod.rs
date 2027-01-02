//! One Zephyr Ride, as the apps' `ZephyrRideSession` runs it: moves you along the route from your power at 20 Hz with
//! the group, times segments, records a sample a second, plays the workout and tells the trainer what to do. Time comes
//! in as arguments and trainer writes go out as commands, so the host owns the clock, the sensors and the device.

mod controls;
mod drawn;
mod finish;
pub use drawn::DrawnRider;

use crate::events::RideEvent;
use crate::group::{GroupRide, GroupStanding};
use crate::partner::PacePartnerStatus;
use crate::world_riders::{PacerGroupStatus, WorldEvent, WorldRiders};
use std::sync::Arc;
use crate::physics::RidePhysics;
use crate::route::Route;
use crate::segments::{LivePass, SegmentTimer, TimedRider};
use crate::surface::RoadSurface;
use crate::trainer::{CadenceAverage, RoadFeel, TrainerFeel, VirtualGears};
use crate::workout::{
    ComplianceTracker, GearChange, PowerSource, RideDevice, RideRecorder, Road, TrainerCommand, TrainerDirector,
    TrainerHandover, WorkoutPlayer, WorkoutStep,
};

pub use finish::RideSummary;

pub const TICK_RATE: f64 = 20.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Phase {
    Ready,
    Riding,
    Finished,
}

/// What the trainer and sensors read this instant (the apps' `TrainerMetrics` plus the recorder's source and devices).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Metrics {
    pub power: Option<f64>,
    pub cadence: Option<f64>,
    pub heart_rate: Option<f64>,
    pub source: Option<PowerSource>,
    pub devices: Vec<RideDevice>,
}

/// A workout to ride: its indoor steps as ridden (max-sustainable choice applied by the planner) and what the plan
/// expects of it. `planned_tss` is the session's planned load, or the template's indoor TSS without one.
#[derive(Debug, Clone, PartialEq)]
pub struct RideWorkout {
    pub id: String,
    pub name: String,
    pub steps: Vec<WorkoutStep>,
    pub ends_on_failure: bool,
    pub planned_tss: Option<f64>,
    pub session_id: Option<String>,
}

/// The workout's part of the ride, in recorded seconds.
#[derive(Debug, Clone, PartialEq)]
pub struct WorkoutPart {
    pub workout: RideWorkout,
    pub start_sec: i64,
    pub end_sec: Option<i64>,
}

/// Everything a ride starts from. `day` is whole days since 2001-01-01 UTC, which seeds the field as the apps do.
#[derive(Debug, Clone)]
pub struct RideSetup {
    pub route: Route,
    pub start_m: f64,
    pub ftp: f64,
    pub kg: f64,
    pub threshold_hr: f64,
    pub day: i64,
    pub workout: Option<RideWorkout>,
    /// The pacer whose group the ride starts in (a steady session's rides the road with ERG off).
    pub pacer: Option<i64>,
    /// Seconds into the local day the ride opens at: where the world's riders are.
    pub second_of_day: f64,
    /// An event and, for a group workout, its template's (indoor minutes, intensity factor).
    pub event: Option<(RideEvent, Option<(i64, f64)>)>,
    pub event_session_id: Option<String>,
    pub feel: TrainerFeel,
}

pub struct RideSession {
    pub route: Route,
    pub ftp: f64,
    pub kg: f64,
    pub threshold_hr: f64,
    pub phase: Phase,
    pub is_paused: bool,
    pub distance: f64,
    pub speed: f64,
    pub climbed: f64,
    pub group: GroupRide,
    pub standings: Vec<GroupStanding>,
    pub draft: f64,
    /// An event's group ride leader.
    pub partner: Option<PacePartnerStatus>,
    /// The world's riders round you, outside an event, once the world's routes are in (`populate`).
    pub world: Option<WorldRiders>,
    pub pacer: Option<i64>,
    pub pacer_group: Option<PacerGroupStatus>,
    pub world_events: Vec<WorldEvent>,
    pub second_of_day: f64,
    pub day: i64,
    pub player: Option<WorkoutPlayer>,
    pub workout_part: Option<WorkoutPart>,
    pub recorder: RideRecorder,
    pub display_power: Option<i64>,
    pub tracker: ComplianceTracker,
    pub segments: SegmentTimer,
    pub live_segment: Option<LivePass>,
    pub feel: TrainerFeel,
    pub gears: VirtualGears,
    pub gear_cadence: CadenceAverage,
    pub gear_changes: Vec<GearChange>,
    pub physics: RidePhysics,
    pub start_distance: f64,
    pub handover: Option<TrainerHandover>,
    pub lap_marks: Vec<i64>,
    pub event: Option<RideEvent>,
    pub event_session_id: Option<String>,
    pub event_laps_marked: usize,
    pub event_finished_sec: Option<i64>,
    pub event_left_sec: Option<i64>,
    /// Watching the rest of a race past your line: nothing is timed or recorded, and the trainer spins easy.
    pub watching: bool,
    /// The indoor ride: no road for the trainer to ride, so off ERG it's released.
    pub indoor: bool,
    /// The sensors' latest reading, as the trainer's `metrics` reads in the apps.
    pub metrics: Metrics,
    director: TrainerDirector,
    last_second: f64,
    recent: Vec<f64>,
    draft_sum: f64,
    draft_ticks: i64,
    commands: Vec<TrainerCommand>,
}

/// FNV-1a of `"<id>|<day>"`: the same field all day for a route or event.
pub fn seed(id: &str, day: i64) -> u64 {
    format!("{id}|{day}").bytes().fold(0xCBF2_9CE4_8422_2325, |h, b| (h ^ b as u64).wrapping_mul(0x100_0000_01B3))
}

impl RideSession {
    pub fn new(setup: RideSetup) -> Self {
        let RideSetup { route, start_m, ftp, kg, threshold_hr, day, workout, pacer, second_of_day, event, event_session_id, feel } =
            setup;
        // An event's group lines up where it has room; an open road's starts where its pen and line stand.
        let start_m = if event.is_some() && route.is_loop { crate::group::open_start(&route, start_m) } else { start_m };
        let mut group = match &event {
            Some((e, w)) => GroupRide::for_event(e, &route, *w, kg, ftp, start_m, seed(&e.id, day)),
            None => GroupRide::alone(seed(&route.id, day), kg, ftp, start_m, route.is_loop),
        };
        let pacer = pacer.filter(|_| event.is_none());
        group.lobby = event.is_none();
        if event.is_some() {
            group.line_up(&route);
        }
        let mut player = workout.as_ref().map(|w| WorkoutPlayer::new(&w.steps, ftp, w.ends_on_failure));
        // In a pacer's group the workout is ridden over the road (SIM), not held in ERG.
        if pacer.is_some() {
            if let Some(p) = player.as_mut() {
                p.toggle_erg();
            }
        }
        let standings = group.standings(8);
        let partner_status = group.partner_status();
        RideSession {
            ftp,
            kg,
            threshold_hr,
            phase: Phase::Ready,
            is_paused: false,
            distance: start_m,
            speed: 0.0,
            climbed: 0.0,
            group,
            standings,
            draft: 0.0,
            partner: partner_status,
            world: None,
            pacer,
            pacer_group: None,
            world_events: vec![],
            second_of_day,
            day,
            player,
            workout_part: workout.map(|w| WorkoutPart { workout: w, start_sec: 0, end_sec: None }),
            recorder: RideRecorder::default(),
            display_power: None,
            tracker: ComplianceTracker::new(),
            segments: SegmentTimer::new(),
            live_segment: None,
            feel,
            gears: VirtualGears::default(),
            gear_cadence: CadenceAverage::default(),
            gear_changes: vec![],
            physics: RidePhysics::new(kg),
            start_distance: start_m,
            handover: None,
            lap_marks: vec![],
            event: event.map(|(e, _)| e),
            event_session_id,
            event_laps_marked: 0,
            event_finished_sec: None,
            event_left_sec: None,
            watching: false,
            indoor: false,
            metrics: Metrics::default(),
            director: TrainerDirector::new(),
            last_second: 0.0,
            recent: vec![],
            draft_sum: 0.0,
            draft_ticks: 0,
            commands: vec![],
            route,
        }
    }

    /// Rides `bike` from here on: your drag and mass only; the world's riders keep the standard bike.
    pub fn equip(&mut self, bike: crate::physics::Bike) {
        self.physics = self.physics.with_bike(bike);
    }

    /// The unix second the ride began at: day `day` (from 2001-01-01 UTC) at `second_of_day`.
    pub fn world_unix(&self) -> i64 {
        978_307_200 + self.day * 86_400 + self.second_of_day.floor() as i64
    }

    /// The world's riders round you on `routes` (the world's, `world_riders::route_ids`), before the ride starts: a ride
    /// with a pacer starts at the back of their group where they are right then, at their speed.
    pub fn populate(&mut self, routes: Arc<Vec<Route>>) {
        if self.event.is_some() || self.world.is_some() || routes.is_empty() {
            return;
        }
        let mut world = WorldRiders::new(routes, self.world_unix(), &self.route, self.distance, self.pacer);
        world.quiet = self.workout_part.is_some() && self.pacer.is_none();
        if let Some((d, speed)) = self.pacer.and_then(|p| world.start_with(p, &self.route)) {
            self.distance = d;
            self.start_distance = d;
            self.speed = speed;
            self.group.riders[0].distance = d;
            self.group.riders[0].speed = speed;
        }
        world.second(&mut self.group, &self.route, self.distance, self.speed);
        self.pacer_group = world.group.clone();
        world.take_events();
        self.standings = self.group.standings(8);
        self.world = Some(world);
    }

    /// What the world said since the last call: joins and leaves of your group, thumbs-ups.
    pub fn take_world_events(&mut self) -> Vec<WorldEvent> {
        std::mem::take(&mut self.world_events)
    }

    /// The trainer writes decided since the last call, in order.
    pub fn take_commands(&mut self) -> Vec<TrainerCommand> {
        std::mem::take(&mut self.commands)
    }

    pub fn ridden(&self) -> f64 {
        self.distance - self.start_distance
    }

    pub fn lap(&self) -> i64 {
        if !self.route.is_loop {
            return 1;
        }
        let length = self.route.length_m();
        (self.distance / length) as i64 - (self.start_distance / length) as i64 + 1
    }

    pub fn surface(&self) -> RoadSurface {
        self.route.surface(self.distance)
    }

    pub fn is_erg(&self) -> bool {
        self.player.as_ref().is_some_and(|p| !p.is_erg_paused && !p.is_paused)
    }

    /// The gun, or the first pedal stroke: `now` and `unix` are the host's monotonic and wall clocks in seconds. A
    /// resumed recording carries on with a gap instead of starting afresh.
    pub fn start(&mut self, now: f64, unix: f64, resumes: bool) {
        if self.phase != Phase::Ready {
            return;
        }
        if resumes {
            self.recorder.resume(unix);
        } else {
            self.recorder = RideRecorder::new(unix);
        }
        self.phase = Phase::Riding;
        self.last_second = now;
        self.push_trainer();
    }

    /// One frame: `dt` of riding at the current metrics; the second's work runs once `now` is a second on, and then
    /// it returns true (watching, the host does the second's work itself).
    pub fn tick(&mut self, dt: f64, now: f64) -> bool {
        if self.phase != Phase::Riding || self.is_paused {
            return false;
        }
        let before = self.route.elevation(self.distance);
        let power = self.metrics.power.unwrap_or(0.0);
        // The surface under the wheels sets the rolling resistance and the vibration loss.
        let mut physics = self.physics;
        physics.roll(self.surface());
        // The group is spaced round where you'll be once this tick moves you, so nobody is drawn on your front wheel.
        self.group.step(&self.route, self.distance + self.speed * dt, self.speed, power, dt);
        if let Some(world) = self.world.as_mut() {
            world.step(dt, &self.group);
        }
        let grade = self.route.grade(self.distance);
        // The sticky bottle moves you, never your power or the trainer.
        self.speed = self.group.towed(physics.advance(self.speed, power, grade, self.group.you().draft, dt));
        self.draft_sum += self.group.you().draft;
        self.draft_ticks += 1;
        self.distance += self.speed * dt;
        // Past the line while watching, nothing more is yours to time.
        if !self.watching {
            self.time_segments(power, dt);
        }
        self.climbed += (self.route.elevation(self.distance) - before).max(0.0);
        // A hair under a second, so a sped-up clock's rounding never stretches a ride second to 21 ticks.
        if now - self.last_second < 0.999 {
            return false;
        }
        self.last_second = now;
        if !self.watching {
            self.second();
        }
        true
    }

    fn time_segments(&mut self, power: f64, dt: f64) {
        let riders: Vec<TimedRider> = self
            .group
            .riders
            .iter()
            .filter(|r| r.is_on_road)
            .map(|r| TimedRider {
                id: r.id,
                name: r.name.clone(),
                distance: if r.is_you() { self.distance } else { r.distance },
                power: if r.is_you() { power } else { r.power },
            })
            .collect();
        let erg = self.is_erg();
        self.segments.step(&self.route, &riders, dt, erg);
    }

    fn second(&mut self) {
        let m = self.metrics.clone();
        self.recorder.record(m.power, m.heart_rate, m.cadence, m.source.as_ref(), &m.devices);
        // Indoors the road is only the physics' stand-in: no distance or climbing to keep.
        if !self.indoor {
            self.recorder.record_position(self.ridden(), self.route.elevation(self.distance));
        }
        self.record_gear();
        self.recent.push(m.power.unwrap_or(0.0));
        if self.recent.len() > 3 {
            self.recent.remove(0);
        }
        self.display_power =
            Some((self.recent.iter().fold(0.0, |a, b| a + b) / self.recent.len() as f64).round() as i64);
        self.draft =
            if self.draft_ticks > 0 { self.draft_sum / self.draft_ticks as f64 } else { self.group.you().draft };
        self.draft_sum = 0.0;
        self.draft_ticks = 0;
        if let Some(world) = self.world.as_mut() {
            world.quiet = self.workout_part.as_ref().is_some_and(|p| p.end_sec.is_none()) && self.pacer.is_none();
            world.second(&mut self.group, &self.route, self.distance, self.speed);
            self.pacer_group = world.group.clone();
            // In a pacer's group you ride inside it; on a workout you keep your own line.
            let working = self.player.as_ref().is_some_and(|p| !p.is_finished());
            self.group.ride_in = self.pacer_group.as_ref().filter(|g| g.is_in && !working).map(|g| g.pacer_id);
            self.world_events.extend(world.take_events());
        }
        self.standings = self.group.standings(8);
        self.partner = self.group.partner_status();
        self.live_segment = self.segments.live(self.distance);
        self.refresh_event();
        // A finished workout rides on as a free ride on the road until the rider ends it, as after a cool-down outside.
        if let Some(player) = self.player.as_mut().filter(|p| !p.is_finished()) {
            self.tracker.record_player(m.power, player);
            player.observe(m.power, m.cadence);
            player.advance(1);
            if player.is_finished() {
                if let Some(part) = self.workout_part.as_mut() {
                    part.end_sec = Some(self.recorder.seconds());
                }
            }
        }
        if let Some(h) = self.handover.as_mut() {
            h.step();
            if h.is_done() {
                self.handover = None;
            }
        }
        self.gear_cadence.add(m.cadence);
        self.push_trainer();
    }

    /// Once a second in an event: laps at the roll-out's end, each lap and the line, and one where you left it.
    fn refresh_event(&mut self) {
        let Some(run) = self.group.run.as_ref() else {
            return;
        };
        let lap_m = self.route.length_m();
        let mut marks = vec![run.roll_out_m];
        if lap_m > 0.0 {
            // Swift's floating stride: start + n × step, not a running sum.
            let mut n = 1.0;
            while run.start_m + n * lap_m < run.finish_m {
                marks.push(run.start_m + n * lap_m);
                n += 1.0;
            }
        }
        marks.push(run.finish_m);
        let passed = marks.iter().filter(|&&m| self.distance >= m).count();
        let (is_race, finished) = (run.is_race(), run.finish_times.contains_key(&0));
        if is_race && passed > self.event_laps_marked {
            self.event_laps_marked = passed;
            self.mark_lap();
        }
        if self.event_left_sec.is_none() && self.group.left_event_at().is_some() {
            self.event_left_sec = Some(self.recorder.seconds());
            self.mark_lap();
        }
        if self.event_finished_sec.is_none() && finished {
            self.event_finished_sec = Some(self.recorder.seconds());
            if !is_race {
                self.mark_lap();
            }
        }
    }

    pub fn rides_the_road(&self) -> bool {
        self.phase != Phase::Finished && !self.is_paused && self.player.as_ref().and_then(|p| p.erg_watts()).is_none()
    }

    pub fn can_shift(&self) -> bool {
        self.feel.virtual_shifting && self.rides_the_road()
    }

    pub fn shown_gear(&self) -> Option<i64> {
        self.can_shift().then_some(self.gears.gear)
    }

    fn record_gear(&mut self) {
        let Some(gear) = self.shown_gear() else {
            return;
        };
        if self.gear_changes.last().map(|c| c.gear) == Some(gear) {
            return;
        }
        self.gear_changes.push(GearChange { second: (self.recorder.seconds() - 1).max(0), gear });
    }

    pub fn push_trainer(&mut self) {
        if self.watching {
            // A flat road with no draft or road feel: an easy spin whatever the field rides.
            let control = crate::workout::Control::Road { grade: 0.0, crr: RoadSurface::Asphalt.crr(), draft: 0.0 };
            let commands = self.director.commands(control, Some(RoadFeel::OFF));
            self.commands.extend(commands);
            return;
        }
        let road = Road {
            grade: self.feel.road_grade(&self.route, self.distance),
            crr: self.surface().crr_on(self.physics.tyres),
            draft: self.draft,
            feel: self.feel,
            gear: self.gears.gear,
            cadence: self.gear_cadence.value().or(self.metrics.cadence),
            mass_kg: self.physics.mass_kg(),
        };
        let wanted = TrainerDirector::control(self.player.as_ref(), (!self.indoor).then_some(road), self.is_paused);
        let control = match self.handover.as_mut() {
            Some(h) => h.shape(wanted),
            None => wanted,
        };
        let feel = if self.is_paused { RoadFeel::OFF } else { self.feel.road_feel_on(self.surface(), self.speed) };
        let commands = self.director.commands(control, Some(feel));
        self.commands.extend(commands);
    }

    fn director_commands(&mut self, control: crate::workout::Control, feel: RoadFeel) -> Vec<TrainerCommand> {
        self.director.commands(control, Some(feel))
    }

    fn queue(&mut self, commands: Vec<TrainerCommand>) {
        self.commands.extend(commands);
    }

    /// Whether the power meter's match should pause: a short, hard interval in ERG.
    pub fn pauses_power_match(&self) -> bool {
        self.player.as_ref().is_some_and(|p| p.pauses_power_match())
    }
}
