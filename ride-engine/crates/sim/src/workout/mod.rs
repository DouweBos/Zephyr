//! The workout a ride plays and what it records (ZephyrKit `Trainer/WorkoutPlayer.swift`, `WorkoutCompliance.swift`,
//! `TrainerDirector.swift`, `TrainerHandover.swift`), with the activity and load maths a recorded ride needs.

pub mod activity;
pub mod checkpoint;
pub mod compliance;
pub mod director;
pub mod handover;
pub mod player;
pub mod recorder;
pub mod steps;

pub use activity::{ActivityStreams, GearChange, Lap, PowerSource, PowerSourceKind, RideActivity, RideDevice, RideDeviceKind};
pub use checkpoint::WorkoutCheckpoint;
pub use compliance::{ComplianceTracker, WorkoutCompliance};
pub use director::{Control, Road, TrainerCommand, TrainerDirector};
pub use handover::TrainerHandover;
pub use player::{ErgStatus, ResolvedInterval, WorkoutPlayer};
pub use recorder::RideRecorder;
pub use steps::{StepKind, WorkoutCue, WorkoutStep};
