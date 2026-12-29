//! Events as a ride needs them (ZephyrKit `Events/`): the event itself, its categories, expected load, results, course
//! furniture and the day's calendar.

pub mod layout;
pub mod load;
pub mod result;
pub mod ride_event;
pub mod schedule;

pub use layout::EventCourseLayout;
pub use load::EventLoad;
pub use result::{EventResult, Jersey, ResultRow, RivalOutcome};
pub use ride_event::{Availability, EventKind, Finish, RaceCategory, RideEvent};
