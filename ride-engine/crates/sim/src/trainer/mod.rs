//! Trainer logic (ZephyrKit `Trainer/`): bytes in and out of trainers and sensors, the trainer's feel of the road,
//! virtual shifting, power match and the smart fan. Bluetooth transport stays with the platform.

pub mod feel;
pub mod road_feel;

pub use feel::{CadenceAverage, TrainerFeel, VirtualGears};
pub use road_feel::RoadFeel;
