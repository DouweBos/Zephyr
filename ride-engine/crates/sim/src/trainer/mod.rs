//! Trainer logic (ZephyrKit `Trainer/`): bytes in and out of trainers and sensors, the trainer's feel of the road,
//! virtual shifting, power match and the smart fan. Bluetooth transport stays with the platform.

pub mod fan;
pub mod feel;
pub mod ftms;
pub mod headwind;
pub mod power_match;
// pub mod ride_sensors; (waits for workout::activity)
pub mod road_feel;
pub mod sensors;
pub mod shifters;
pub mod zwift;

pub use fan::{FanDirector, FanMode, FanSettings};
pub use feel::{CadenceAverage, TrainerFeel, VirtualGears};
pub use power_match::PowerMatch;
// pub use ride_sensors::RideSensors;
pub use road_feel::RoadFeel;
