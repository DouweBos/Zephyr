//! The riders the worlds draw besides you, slot by slot: an event's drawn bunch on the ride's route, or the world's
//! riders, each on the ride's route while they ride in its group and on their own route otherwise.

use crate::route::Route;
use crate::world_riders::DRAWN;

use super::RideSession;

/// A drawn rider where the sim has them; `key` changes when they move between your road and their own, so the
/// worlds take the switch of route at once rather than gliding across it.
#[derive(Debug, Clone, Copy)]
pub struct DrawnRider<'a> {
    pub key: i64,
    pub id: i64,
    pub name: &'a str,
    pub country: Option<&'a str>,
    pub route: &'a Route,
    pub distance: f64,
    pub lane: f64,
    pub lane_speed: f64,
    pub speed: f64,
    pub power: f64,
    pub ftp: f64,
    pub cadence: f64,
    pub watts_per_kg: f64,
    /// Riding in the ride's group (an event's bunch, or a world rider on your road).
    pub in_group: bool,
}

/// A remote rider's glide key: apart from every rider id, and apart per route.
const REMOTE_KEY: i64 = 1_000_000;

impl RideSession {
    /// The slots the worlds draw, in order (you are drawn apart): None where the slot is empty.
    pub fn drawn(&self) -> Vec<Option<DrawnRider<'_>>> {
        let Some(world) = &self.world else {
            return self
                .group
                .drawn()
                .into_iter()
                .map(|b| {
                    b.is_on_road.then(|| DrawnRider {
                        key: b.id,
                        id: b.id,
                        name: &b.name,
                        country: b.country.as_deref(),
                        route: &self.route,
                        distance: b.distance,
                        lane: b.lane,
                        lane_speed: b.lane_speed,
                        speed: b.speed,
                        power: b.power,
                        ftp: b.ftp,
                        cadence: b.cadence(),
                        watts_per_kg: b.watts_per_kg(),
                        in_group: true,
                    })
                })
                .collect();
        };
        (0..DRAWN)
            .map(|k| {
                let r = world.find(world.drawn.get(k).copied().flatten()?)?;
                if r.local
                    && let Some(b) = self.group.rider(r.id).filter(|b| b.is_on_road)
                {
                    return Some(DrawnRider {
                        key: b.id,
                        id: b.id,
                        name: &r.name,
                        country: Some(r.country),
                        route: &self.route,
                        distance: b.distance,
                        lane: b.lane,
                        lane_speed: b.lane_speed,
                        speed: b.speed,
                        power: b.power,
                        ftp: b.ftp,
                        cadence: b.cadence(),
                        watts_per_kg: r.watts_per_kg,
                        in_group: true,
                    });
                }
                Some(DrawnRider {
                    key: r.id + REMOTE_KEY * (r.route as i64 + 1),
                    id: r.id,
                    name: &r.name,
                    country: Some(r.country),
                    route: &world.routes[r.route],
                    distance: r.distance,
                    lane: r.lane,
                    lane_speed: r.lane_speed,
                    speed: r.speed,
                    power: r.power,
                    ftp: r.ftp(),
                    cadence: r.cadence(),
                    watts_per_kg: r.watts_per_kg,
                    in_group: false,
                })
            })
            .collect()
    }
}
