//! How much air drag a rider's slipstream takes off the riders behind it (ZephyrKit `Ride/Drafting.swift`).

/// Where a rider is in a group: metres along the route and metres right of the centre line.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct PackSpot {
    pub distance: f64,
    pub lane: f64,
}

pub const BIKE_LENGTH_M: f64 = 1.7;
pub const WHEEL_SAVING: f64 = 0.41;
pub const DECAY_M: f64 = 3.6;
pub const REACH_M: f64 = 12.0;
pub const WAKE_WIDTH_M: f64 = 0.3;
/// Deep in a large bunch a rider sees as little as 5–10% of their solo drag.
pub const MAX_SAVING: f64 = 0.9;
/// A rider on your wheel pushes a little air off your back.
pub const LEADER_SAVING: f64 = 0.03;
pub const LEADER_DECAY_M: f64 = 0.8;

pub fn lateral_share(offset: f64) -> f64 {
    // black_box keeps libm's pow: optimised, LLVM turns powf(2.0) into a multiply, which differs in the last bit.
    (-0.5 * (offset / WAKE_WIDTH_M).powf(std::hint::black_box(2.0))).exp()
}

/// The saving behind one rider `ahead` metres in front, `offset` metres to the side.
pub fn behind(ahead: f64, offset: f64) -> f64 {
    if !(ahead > 0.3 && ahead < REACH_M) {
        return 0.0;
    }
    let gap = (ahead - BIKE_LENGTH_M).max(0.0);
    WHEEL_SAVING * (-gap / DECAY_M).exp() * lateral_share(offset)
}

/// A rider's saving among others: each wake takes its share of what the others leave, plus the push from behind.
pub fn saving(spot: PackSpot, others: impl IntoIterator<Item = PackSpot>) -> f64 {
    let (mut exposed, mut push) = (1.0, 0.0f64);
    for other in others {
        let ahead = other.distance - spot.distance;
        let offset = other.lane - spot.lane;
        exposed *= 1.0 - behind(ahead, offset);
        if ahead < -0.3 && ahead > -REACH_M {
            let gap = (-ahead - BIKE_LENGTH_M).max(0.0);
            push = push.max(LEADER_SAVING * (-gap / LEADER_DECAY_M).exp() * lateral_share(offset));
        }
    }
    MAX_SAVING.min(1.0 - exposed * (1.0 - push))
}
