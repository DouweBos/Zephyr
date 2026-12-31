//! One Zephyr Ride as the apps run it (their former `ZephyrRideSession`): the sim's `RideSession` at 20 Hz with what
//! a ride shows and does round it — the world's wait and an event's pen, segment results and line banners, the race's
//! position, the announcer, race watch past your line, the gallery's moments, sound cues and checkpoints. The host
//! hands in time, the trainer link and the rider's controls; it reads back numbers, status, events and the summary.

mod announcer;
#[cfg(test)]
mod announcer_tests;
mod checkpoint;
pub mod commands;
#[cfg(test)]
mod ghost_rules;
pub mod segment_boards;
pub mod gallery;
mod setup;
mod status;
mod world;

use serde_json::{json, Value};
use sim::group::{CatchUpStatus, FenceStatus, LineResult, RacePosition};
use sim::race_watch::{RaceWatch, RaceWatchStatus};
use sim::ride::{Phase, RideSession, TICK_RATE};
use sim::segments::SegmentEffort;

use super::trainer::TrainerLink;
pub use announcer::{Announcement, Announcer};
pub use checkpoint::Checkpoint;
use gallery::{GalleryPlanner, Moment, MomentKind, Scenic};
pub use setup::Setup;
use segment_boards::{BoardPlace, GhostSpot, SegmentBoards};

/// Seconds a segment result stays up: shorter in a workout, so it never sits over the next interval.
const RESULT_SECONDS: f64 = 5.0;
const WORKOUT_RESULT_SECONDS: f64 = 4.0;
/// The line's points stay up this long.
const LINE_BANNER_SECONDS: f64 = 8.0;
/// Every this many ride seconds, from a minute in, the ride is written down.
const CHECKPOINT_SECONDS: i64 = 10;

/// What happened since the host last asked, in order.
#[derive(Debug, Clone, PartialEq)]
pub enum Event {
    Started,
    /// A chime: "intervalChange", "segmentStart" or "segmentFinish".
    Cue(&'static str),
    /// A virtual gear changed, harder (true) or easier.
    Shifted(bool),
    /// A still for the gallery, and every moment the gallery keeps now (one it gave way for goes).
    Still { moment: Moment, kept: Vec<Moment> },
    /// The ride as it stands, to write down; None once it's saved or discarded.
    Checkpoint(Option<Box<Checkpoint>>),
    /// The ride ended: its summary when it's long enough to save.
    Finished(Option<Value>),
}

pub struct RideHost {
    pub session: RideSession,
    pub setup: Setup,
    /// The world's tiles are in; until then the clock, the recording and the trainer wait.
    pub world_ready: bool,
    starts_when_ready: bool,
    /// Seconds left in an event's pen before the gun.
    pub pen_seconds: Option<f64>,
    /// Restored from a checkpoint: the next start carries on its recording after the gap.
    pub resumes: bool,
    clock: f64,
    pub since_tick: f64,
    /// Wall-clock seconds (since 1970) at the ride clock's zero, for the recording's start.
    unix_zero: f64,
    pub segment_result: Option<SegmentEffort>,
    /// The shown result's place on the leaderboard, judged before it became your best.
    pub segment_place: Option<BoardPlace>,
    result_shown_at: f64,
    pub line_banner: Option<LineResult>,
    line_shown_at: f64,
    line_shown_key: Option<String>,
    pub race_position: Option<RacePosition>,
    pub fence: Option<FenceStatus>,
    pub catch_up: Option<CatchUpStatus>,
    announcer: Announcer,
    pub announcement: Option<Announcement>,
    gallery: GalleryPlanner,
    scenery: Vec<Scenic>,
    pub watch: Option<RaceWatch>,
    pub watch_status: Option<RaceWatchStatus>,
    watch_seconds: i64,
    at_finish: Option<Checkpoint>,
    live_segment_id: Option<String>,
    /// The server's segment results: your bests, replayed as ghosts.
    pub boards: SegmentBoards,
    events: Vec<Event>,
    /// The saved ride's activity, for its FIT file.
    pub activity: Option<sim::workout::RideActivity>,
    /// Bumped whenever the status changes (each ride second, each control), so the host asks only then.
    pub revision: u32,
}

impl RideHost {
    pub fn new(setup: Setup) -> Result<Self, String> {
        let restore = setup.restore.clone();
        let mut session = RideSession::new(setup.ride_setup()?);
        session.indoor = setup.indoor;
        if let Some(bike) = setup.bike {
            session.equip(bike);
        }
        let scenery = setup.scenery.clone();
        let world_ready = setup.world_ready;
        let mut host = Self {
            session,
            setup,
            world_ready,
            starts_when_ready: false,
            pen_seconds: None,
            resumes: false,
            clock: 0.0,
            since_tick: 0.0,
            unix_zero: 0.0,
            segment_result: None,
            segment_place: None,
            result_shown_at: 0.0,
            line_banner: None,
            line_shown_at: 0.0,
            line_shown_key: None,
            race_position: None,
            fence: None,
            catch_up: None,
            announcer: Announcer::default(),
            announcement: None,
            gallery: GalleryPlanner::default(),
            scenery,
            watch: None,
            watch_status: None,
            watch_seconds: 0,
            at_finish: None,
            live_segment_id: None,
            boards: SegmentBoards::default(),
            events: vec![],
            activity: None,
            revision: 1,
        };
        if let Some(c) = restore {
            host.restore(*c);
        }
        Ok(host)
    }

    pub fn take_events(&mut self) -> Vec<Event> {
        std::mem::take(&mut self.events)
    }

    pub fn clock(&self) -> f64 {
        self.clock
    }

    /// Where your best's ghost rides in the pass under way, `since_tick` into the next tick and drawn a tick behind as
    /// you are; None outside a segment, without a best, once it has finished, or while watching a race.
    pub fn ghost_spot(&self, since_tick: f64) -> Option<GhostSpot> {
        if self.is_watching() || self.session.phase != Phase::Riding {
            return None;
        }
        let live = self.session.segments.live(self.session.distance)?;
        self.boards.ghost(&live, (live.elapsed + since_tick - 1.0 / TICK_RATE).max(0.0))
    }

    fn changed(&mut self) {
        self.revision = self.revision.wrapping_add(1);
    }

    pub fn is_watching(&self) -> bool {
        self.watch.is_some() && self.session.phase == Phase::Riding
    }

    pub fn is_race(&self) -> bool {
        self.session.event.as_ref().is_some_and(|e| e.kind == sim::events::EventKind::Race)
    }

    pub fn is_in_workout(&self) -> bool {
        self.session.is_riding_workout()
    }

    /// The ride's clock for scripts: on past the line while watching, though the recording stopped there.
    pub fn script_second(&self) -> i64 {
        if self.watch.is_some() { self.watch_seconds } else { self.session.recorder.seconds() }
    }

    /// The world's progress: once it's in, a start asked for while it loaded goes ahead.
    pub fn world_loaded(&mut self, unix: f64) {
        if self.world_ready {
            return;
        }
        self.world_ready = true;
        if self.starts_when_ready {
            self.starts_when_ready = false;
            self.start(unix);
        }
    }

    /// The gun, or the first pedal stroke; an event goes at the gun, and nothing goes before the world is in.
    pub fn start(&mut self, unix: f64) {
        if self.session.phase != Phase::Ready || self.pen_seconds.unwrap_or(0.0) > 0.0 {
            return;
        }
        if !self.world_ready {
            self.starts_when_ready = true;
            return;
        }
        self.find_world_riders();
        self.unix_zero = unix - self.clock;
        self.session.start(self.clock, unix, self.resumes);
        self.resumes = false;
        self.events.push(Event::Started);
        self.changed();
    }

    /// Into the pen: its clock counts down (on the ride's clock, once the world is in), then the ride goes.
    pub fn open_pen(&mut self, seconds: f64, unix: f64) {
        if seconds <= 0.0 {
            self.pen_seconds = None;
            return self.start(unix);
        }
        self.pen_seconds = Some(seconds);
        self.changed();
    }

    /// Runs the ride `dt` seconds on (the host's clock, sped up for testing): the trainer's readings into the sim at
    /// its 20 Hz, its commands out to the trainer, and each ride second's work. `trainer_now` is the link's clock;
    /// `unix` the wall clock.
    pub fn advance(&mut self, dt: f64, link: &mut TrainerLink, trainer_now: f64, unix: f64) {
        let dt = dt.clamp(0.0, 5.0);
        self.find_world_riders();
        self.count_pen(dt, unix);
        let step = 1.0 / TICK_RATE;
        self.since_tick += dt;
        while self.since_tick >= step {
            self.since_tick -= step;
            self.clock += step;
            self.session.metrics = link.metrics(trainer_now);
            self.tick(step);
            self.apply_commands(link, trainer_now);
            if self.session.phase == Phase::Finished {
                break;
            }
        }
        if self.session.phase != Phase::Riding {
            self.since_tick = 0.0;
        }
        // A control between ticks reaches the trainer at once, as `advance(0)` after a command asks.
        self.apply_commands(link, trainer_now);
    }

    /// The trainer told what the ride decided, and power match paused through short ERG intervals.
    pub fn apply_commands(&mut self, link: &mut TrainerLink, trainer_now: f64) {
        link.pause_match(!self.is_watching() && self.session.pauses_power_match(), trainer_now);
        for command in self.session.take_commands() {
            link.apply(&command, trainer_now);
        }
    }

    fn count_pen(&mut self, dt: f64, unix: f64) {
        let Some(left) = self.pen_seconds else { return };
        if !self.world_ready {
            return;
        }
        let left = (left - dt).max(0.0);
        if left <= 0.0 {
            self.pen_seconds = None;
            self.start(unix);
        } else {
            self.pen_seconds = Some(left);
            self.changed();
        }
    }

    fn tick(&mut self, dt: f64) {
        if self.session.phase == Phase::Ready && !self.starts_when_ready && self.world_ready && self.pen_seconds.is_none() && !self.setup.waits_for_start {
            // Turning the pedals starts the ride once the world is in, as setting off on the road does.
            let m = &self.session.metrics;
            if m.power.unwrap_or(0.0) > 0.0 || m.cadence.unwrap_or(0.0) > 0.0 {
                let unix = self.unix_zero + self.clock;
                self.start(unix);
            }
        }
        let efforts = self.session.segments.efforts.len();
        let interval = self.session.player.as_ref().and_then(|p| p.current_index());
        let second = self.session.tick(dt, self.clock);
        if self.session.segments.efforts.len() > efforts {
            self.segment_result = self.session.segments.efforts.last().cloned();
            self.segment_place = self.segment_result.as_ref().map(|e| self.boards.place(e));
            for effort in &self.session.segments.efforts[efforts..] {
                self.boards.record(effort);
            }
            self.result_shown_at = self.session.segments.time;
            self.events.push(Event::Cue("segmentFinish"));
        }
        if !second {
            return;
        }
        if self.watch.is_some() {
            self.watch_second();
        } else {
            if self.session.player.as_ref().and_then(|p| p.current_index()) != interval {
                self.events.push(Event::Cue("intervalChange"));
            }
            self.second();
        }
        if self.setup.indoor && self.session.phase == Phase::Riding && self.session.player.as_ref().is_some_and(|p| p.is_finished()) {
            self.finish();
        }
        self.changed();
    }

    /// Once a ride second, after the sim's: segments, the event, the gallery, the announcer and the checkpoint.
    fn second(&mut self) {
        self.refresh_segments();
        self.refresh_event();
        self.watch_gallery();
        self.announce();
        let seconds = self.session.recorder.seconds();
        if seconds >= 60 && seconds % CHECKPOINT_SECONDS == 0 {
            self.events.push(Event::Checkpoint(Some(Box::new(self.checkpoint()))));
        }
    }

    fn refresh_segments(&mut self) {
        let was = self.live_segment_id.clone();
        self.live_segment_id = self.session.live_segment.as_ref().map(|l| l.segment.id.clone());
        if self.live_segment_id.is_some() && self.live_segment_id != was {
            self.events.push(Event::Cue("segmentStart"));
        }
        let Some(shown) = &self.segment_result else { return };
        let lasts = if self.is_in_workout() { WORKOUT_RESULT_SECONDS } else { RESULT_SECONDS };
        // Riders finishing after you join its field while it's up.
        let id = shown.id();
        self.segment_result = if self.session.segments.time - self.result_shown_at > lasts {
            self.segment_place = None;
            None
        } else {
            self.session.segments.efforts.iter().find(|e| e.id() == id).cloned()
        };
    }

    /// Your race position, a line's points while they're fresh, the fence and the sticky bottle.
    fn refresh_event(&mut self) {
        let group = &self.session.group;
        let Some(run) = group.run.as_ref() else { return };
        self.race_position = group.race_position();
        // Each line shows once, its points filling in while it's up.
        if let Some(newest) = run.lines.last() {
            if Some(&newest.key) != self.line_shown_key.as_ref() {
                self.line_shown_key = Some(newest.key.clone());
                self.line_shown_at = group.time;
                self.line_banner = Some(newest.clone());
            } else if self.line_banner.is_some() {
                self.line_banner = Some(newest.clone());
            }
        }
        if self.line_banner.is_some() && group.time - self.line_shown_at > LINE_BANNER_SECONDS {
            self.line_banner = None;
        }
        self.fence = group.fence_status();
        self.catch_up = group.catch_up_status();
        let seconds = self.session.recorder.seconds();
        if self.session.event_left_sec == Some(seconds) {
            self.fence = None;
            self.events.push(Event::Cue("segmentFinish"));
        }
        if self.session.event_finished_sec == Some(seconds) {
            self.keep_finish();
            self.events.push(Event::Cue("segmentFinish"));
        }
    }

    /// The moments worth a still this second: a segment's or event's top or sprint, your finish, a landmark.
    fn watch_gallery(&mut self) {
        let second = self.session.recorder.seconds();
        let distance = self.session.distance;
        let moment = |kind, caption: &str| Moment { kind, caption: caption.to_string(), second, distance, focus_x: None, focus_y: None };
        let mut asked = vec![];
        if let Some(effort) = &self.segment_result {
            if let Some(kind) = MomentKind::of(effort.kind) {
                asked.push(moment(kind, &effort.name));
            }
        }
        if let Some(line) = &self.line_banner {
            if let Some(kind) = MomentKind::of(line.kind) {
                asked.push(moment(kind, &line.name));
            }
        }
        if let (Some(event), Some(finished)) = (&self.session.event, self.session.event_finished_sec) {
            if finished == second {
                asked.push(moment(MomentKind::Finish, &event.name));
            }
        }
        let here = self.session.route.position(distance);
        if let Some(mark) = gallery::scenic_landmark(here.x, here.y, here.heading, &self.scenery) {
            let mut scenic = moment(MomentKind::Scenic, &mark.name);
            (scenic.focus_x, scenic.focus_y) = (Some(mark.x), Some(mark.y));
            asked.push(scenic);
        }
        for m in asked {
            self.request_still(m);
        }
    }

    /// A still of `moment`, if the gallery takes it.
    pub fn request_still(&mut self, moment: Moment) {
        if self.gallery.consider(&moment) {
            let kept = self.gallery.taken.clone();
            self.events.push(Event::Still { moment, kept });
        }
    }

    /// The race's moves and the KOM lines ahead only when riding free, so a workout keeps the eye on its intervals.
    fn announce(&mut self) {
        let time = self.session.group.time;
        let world = self.session.take_world_events();
        self.announcer.world(world, !self.is_in_workout(), time);
        if self.is_in_workout() {
            self.announcer.quiet_race(time);
        } else {
            self.announcer.observe(&self.session.group, &self.session.route, self.session.distance, time);
        }
        self.announcement = self.announcer.current.clone();
    }

    /// A line from outside the race (a new level, a badge), queued so lines never stack.
    pub fn post(&mut self, announcement: Announcement) {
        let time = self.session.group.time;
        self.announcer.post(announcement, time);
        self.announcer.advance(time);
        self.announcement = self.announcer.current.clone();
        self.changed();
    }

    /// Once a second while watching: who's followed, the live results, the trainer kept easy; nothing is recorded.
    fn watch_second(&mut self) {
        self.watch_seconds += 1;
        let Some(mut watch) = self.watch.take() else { return };
        watch.update(&self.session.group);
        let done = watch.is_done(&self.session.group);
        self.watch = Some(watch);
        self.race_position = self.session.group.race_position();
        self.refresh_watch();
        self.session.push_trainer();
        if done {
            self.finish();
        }
    }

    fn refresh_watch(&mut self) {
        let id = self.watch.as_ref().and_then(|w| w.rider_id);
        self.session.group.focus(id);
        self.watch_status = self.watch.as_ref().and_then(|w| w.status(&self.session.group));
    }

    /// What the ride looked like at the line, kept so watching on records nothing past it.
    fn keep_finish(&mut self) {
        if self.is_race() && self.at_finish.is_none() {
            self.at_finish = Some(self.checkpoint());
        }
    }

    /// The ride's wall clock now.
    pub fn unix(&self) -> f64 {
        self.unix_zero + self.clock
    }

    /// Ends the ride: the trainer released, a summary when it's long enough to save.
    pub fn finish(&mut self) {
        if self.session.phase != Phase::Riding {
            return;
        }
        let watched = self.watch.is_some();
        let summary = self.session.finish().map(|mut s| {
            // Ridden past a race's line while watching, the distance and climb stay those at the line.
            if let (true, Some(at)) = (watched, self.at_finish()) {
                s.activity.distance_m = Some(at.distance - at.start_m);
                s.activity.elevation_m = Some(at.climbed);
            }
            // The FIT is written from this, so it carries what the summary does.
            self.activity = Some(s.activity.clone());
            status::summary(s, &self.session)
        });
        self.events.push(Event::Checkpoint(None));
        self.events.push(Event::Finished(summary));
        self.changed();
    }

    /// Ends the ride without saving it.
    pub fn discard(&mut self) {
        if self.session.phase == Phase::Finished {
            return;
        }
        self.session.discard();
        self.events.push(Event::Checkpoint(None));
        self.changed();
    }

    /// Saves a checkpointed ride as it stood, without riding on.
    pub fn save_as_ridden(&mut self) {
        if self.session.phase != Phase::Ready || !self.resumes {
            return;
        }
        self.session.phase = Phase::Riding;
        self.finish();
    }

    /// The events as JSON for the host app.
    pub fn events_json(events: Vec<Event>) -> Value {
        Value::Array(
            events
                .into_iter()
                .map(|e| match e {
                    Event::Started => json!({ "type": "started" }),
                    Event::Cue(cue) => json!({ "type": "cue", "cue": cue }),
                    Event::Shifted(up) => json!({ "type": "shifted", "up": up }),
                    Event::Still { moment, kept } => json!({ "type": "still", "moment": moment, "kept": kept }),
                    Event::Checkpoint(c) => json!({ "type": "checkpoint", "checkpoint": c }),
                    Event::Finished(summary) => json!({ "type": "finished", "summary": summary }),
                })
                .collect(),
        )
    }
}
