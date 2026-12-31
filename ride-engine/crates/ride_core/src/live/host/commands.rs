//! The rider's controls as the apps send them, one JSON object each: `{"do": "skip"}`, `{"do": "shift", "up": true}`.

use serde::Deserialize;
use serde_json::Value;
use sim::race_watch::WatchTarget;
use sim::trainer::TrainerFeel;

use super::announcer::Announcement;
use super::gallery::Moment;
use super::setup::WorkoutJson;
use super::{Event, RideHost};

#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "do", rename_all = "camelCase")]
pub enum Command {
    Start,
    /// The event's pen, and the planned session the event stands in for.
    Pen {
        seconds: f64,
        #[serde(default, rename = "sessionID")]
        session_id: Option<String>,
    },
    WorldLoaded,
    Pause,
    Erg,
    HandOver,
    Intensity { up: bool },
    Skip,
    Extend,
    Lap,
    StartWorkout { workout: WorkoutJson },
    DropWorkout,
    Shift { up: bool },
    Feel { feel: TrainerFeel },
    /// A thumbs-up back to the world's rider `id`.
    ThumbsUp { id: i64 },
    /// The backend's lobby: who rides on Aeolia now.
    Lobby { lobby: sim::world_riders::Lobby },
    /// A thumbs-up the backend says rider `id` gave you back.
    KudosFrom { id: i64 },
    Bottle,
    Rival { id: i64 },
    Watch { target: WatchTarget },
    WatchStep { ahead: bool },
    Finish,
    Discard,
    SaveAsRidden,
    Post { announcement: Announcement },
    Moment { moment: Moment },
    /// The server's segment results (or the app's cached copy): your bests, for the ghosts.
    Segments { segments: Vec<super::segment_boards::ServedSegment> },
    /// A free ride's road grown ahead (or any route swapped in under the rider): ride_core's route JSON.
    Route { route: Value },
}

impl RideHost {
    /// Runs one control; `unix` is the wall clock. An unknown or malformed command is an error, nothing changes.
    pub fn command(&mut self, json: &str, unix: f64) -> Result<(), String> {
        let command: Command = serde_json::from_str(json).map_err(|e| format!("command {json}: {e}"))?;
        let s = &mut self.session;
        match command {
            Command::Start => self.start(unix),
            Command::Pen { seconds, session_id } => {
                s.event_session_id = session_id;
                self.open_pen(seconds, unix)
            }
            Command::WorldLoaded => self.world_loaded(unix),
            Command::Pause => s.toggle_pause(),
            Command::Erg => s.toggle_erg(),
            Command::HandOver => s.hand_over(),
            Command::Intensity { up } => s.adjust_intensity(up),
            Command::Skip => s.skip_interval(),
            Command::Extend => s.extend_interval(),
            Command::Lap => s.mark_lap(),
            Command::StartWorkout { workout } => s.start_workout(workout.ride_workout()),
            Command::DropWorkout => s.drop_workout(),
            Command::Shift { up } => {
                if s.shift(up) {
                    self.events.push(Event::Shifted(up));
                }
            }
            Command::Feel { feel } => s.set_feel(feel),
            Command::ThumbsUp { id } => self.thumbs_up(id),
            Command::Lobby { lobby } => {
                if let Some(world) = self.session.world.as_mut() {
                    world.serve(&lobby);
                }
            }
            Command::KudosFrom { id } => {
                if let Some(world) = self.session.world.as_mut() {
                    world.kudos_from(id);
                }
            }
            Command::Bottle => {
                s.take_bottle();
                self.catch_up = self.session.group.catch_up_status();
            }
            Command::Rival { id } => s.toggle_rival(id),
            Command::Watch { target } => self.watch_race(target),
            Command::WatchStep { ahead } => self.watch_step(ahead),
            Command::Finish => self.finish(),
            Command::Discard => self.discard(),
            Command::SaveAsRidden => self.save_as_ridden(),
            Command::Post { announcement } => self.post(announcement),
            Command::Moment { moment } => {
                if self.session.phase != sim::ride::Phase::Ready {
                    self.request_still(moment);
                }
            }
            Command::Segments { segments } => self.boards.serve(segments),
            Command::Route { route } => {
                let route = crate::route_json::route_from_json(&route.to_string())?;
                self.session.route = route;
            }
        }
        self.changed();
        Ok(())
    }
}
