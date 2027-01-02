//! Free rides' C calls: the open road that grows at each junction the way the rider turns, on the loaded world.

use std::ffi::c_char;
use std::sync::Arc;

use ride_core::meshes::World;
use ride_core::world::free_ride::{FreeRide, Growth, Spot, TurnChoice};
use ride_core::world::road::Traversal;
use ride_core::world::world_map::Turn;
use serde_json::{json, Value};

use crate::imports::{hand_out, text};

pub struct RideFreeRide {
    world: Arc<World>,
    ride: FreeRide,
    start_m: f64,
    /// The streamed level's ground, fetched ahead of the rider (spec/composites/world-tiles.md).
    ground: Option<crate::tiles::Ground>,
    /// Said while the ride turns round at the edge of what's on the device.
    warning: Option<&'static str>,
}

const TURNING_ROUND: &str = "Turning round: the road ahead isn't on this device yet. Connect to ride on.";

impl RideFreeRide {
    fn new(world: Arc<World>, ride: FreeRide, start_m: f64) -> Self {
        let ground = crate::tiles::Ground::of(&world);
        let r = Self { world, ride, start_m, ground, warning: None };
        r.fetch_ahead();
        r
    }

    /// Queues the ground of the road being ridden and of every way on at its junction.
    fn fetch_ahead(&self) {
        if let Some(g) = &self.ground {
            let mut roads = vec![*self.ride.traversals.last().expect("a free ride has a road")];
            roads.extend(self.ride.ways_ahead(&self.world.map));
            g.fetch(&roads);
        }
    }
}

fn traversal(v: &Value) -> Option<Traversal> {
    Some(Traversal { road: v.get(0)?.as_u64()? as usize, forward: v.get(1)?.as_bool().or_else(|| v[1].as_i64().map(|f| f != 0))? })
}

fn spot_json(world: &World, s: Spot) -> Value {
    json!({"road": s.traversal.road, "forward": s.traversal.forward, "metres": s.metres, "roadName": s.road_name(&world.map)})
}

/// A free ride on the loaded world from `from_json`: NULL or `{}` from Market Square, `{"road", "forward", "metres"}`
/// carrying on from where one stopped, or `{"traversals": [[road, forward], …]}` resuming a checkpoint's road. NULL
/// with no design loaded or a road the world hasn't got.
///
/// # Safety
/// `from_json` must be NULL or NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_free_ride_create(from_json: *const c_char) -> *mut RideFreeRide {
    let Some(source) = crate::world::SOURCE.lock().unwrap_or_else(|e| e.into_inner()).clone() else { return std::ptr::null_mut() };
    let Ok(world) = source.world() else { return std::ptr::null_mut() };
    let from: Value = text(from_json).and_then(|t| serde_json::from_str(&t).ok()).unwrap_or(Value::Null);
    let roads = world.map.roads.len();
    let (ride, start_m) = if let Some(list) = from["traversals"].as_array() {
        let ts: Vec<Traversal> = list.iter().filter_map(traversal).collect();
        if ts.is_empty() || ts.iter().any(|t| t.road >= roads) {
            return std::ptr::null_mut();
        }
        (FreeRide::resumed(&world.map, &ts), 0.0)
    } else if let Some(road) = from["road"].as_u64() {
        if road as usize >= roads {
            return std::ptr::null_mut();
        }
        let t = Traversal { road: road as usize, forward: from["forward"].as_bool().unwrap_or(true) };
        Spot::new(t, from["metres"].as_f64().unwrap_or(0.0)).free_ride(&world.map)
    } else {
        Spot::market_square(&world.map).free_ride(&world.map)
    };
    Box::into_raw(Box::new(RideFreeRide::new(world, ride, start_m)))
}

/// # Safety
/// `ride` must come from `ride_free_ride_create` and not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_free_ride_destroy(ride: *mut RideFreeRide) {
    if !ride.is_null() {
        drop(unsafe { Box::from_raw(ride) });
    }
}

/// How far along its first road the ride starts, metres.
///
/// # Safety
/// `ride` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_free_ride_start_m(ride: *const RideFreeRide) -> f64 {
    unsafe { ride.as_ref() }.map_or(0.0, |r| r.start_m)
}

/// The turn at the next junction: 0 left, 1 straight on, 2 right; changeable until the rider is within sight of it.
///
/// # Safety
/// `ride` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_free_ride_set_turn(ride: *mut RideFreeRide, turn: u8) {
    if let Some(r) = unsafe { ride.as_mut() } {
        r.ride.turn = match turn {
            0 => Turn::Left,
            2 => Turn::Right,
            _ => Turn::Straight,
        };
    }
}

/// Adds the next road once the rider, `distance_m` in, is within sight of the junction: 1 when the road grew (take
/// the new `ride_free_ride_route`), else 0.
///
/// # Safety
/// `ride` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_free_ride_extend(ride: *mut RideFreeRide, distance_m: f64) -> u8 {
    let Some(r) = (unsafe { ride.as_mut() }) else { return 0 };
    // Offline, a way on onto ground that isn't on the device turns the rider round; online it's fetched as they go.
    let growth = match &r.ground {
        Some(g) if !g.online() => r.ride.extend_within(&r.world.map, distance_m, |t| g.on_device(t)),
        _ => r.ride.extend_within(&r.world.map, distance_m, |_| true),
    };
    match growth {
        Growth::Same => return 0,
        Growth::Grew => r.warning = None,
        Growth::TurnedRound => r.warning = Some(TURNING_ROUND),
    }
    r.fetch_ahead();
    1
}

/// The road so far as a ride_core route (as `ride_engine_route` gives one). Lives until the next call on this thread
/// returning a string.
///
/// # Safety
/// `ride` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_free_ride_route(ride: *const RideFreeRide) -> *const c_char {
    let Some(r) = (unsafe { ride.as_ref() }) else { return std::ptr::null() };
    hand_out(ride_core::route_json::route_to_json(&r.ride.route))
}

/// Where the ride is `distance_m` in, as JSON: `junction` ({id, name, x, y, elevationM} or null) and `toJunctionM` ahead, the `turn`
/// (left, straight, right), the `traversals` so far, the `spot` to carry on from next time ({road, forward, metres,
/// roadName}), `turnRoad`, the first samples `[x, y, elevation]` of the road the turn takes, for the minimap, and
/// `warning`, said while the ride turns round offline at the edge of the ground on the device (else null).
///
/// # Safety
/// `ride` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_free_ride_status(ride: *const RideFreeRide, distance_m: f64) -> *const c_char {
    let Some(r) = (unsafe { ride.as_ref() }) else { return std::ptr::null() };
    let map = &r.world.map;
    let turn = turn_name(r.ride.turn);
    hand_out(
        json!({
            "junction": r.ride.next_junction(map).map(|j| json!({"id": j.id, "name": j.name, "x": j.x, "y": j.y, "elevationM": j.elevation_m})),
            "toJunctionM": r.ride.metres_to_junction(distance_m),
            "turn": turn,
            "traversals": r.ride.traversals.iter().map(|t| json!([t.road, t.forward])).collect::<Vec<_>>(),
            "spot": spot_json(&r.world, r.ride.spot(map, distance_m)),
            "turnRoad": r.ride.turn_road(map).iter().map(|s| json!([s.x, s.y, s.elevation_m])).collect::<Vec<_>>(),
            "warning": r.warning,
        })
        .to_string(),
    )
}

fn turn_name(turn: Turn) -> &'static str {
    match turn {
        Turn::Left => "left",
        Turn::Straight => "straight",
        Turn::Right => "right",
    }
}

fn turn_cards_json(c: &TurnChoice) -> Value {
    let branches: Vec<Value> = c
        .branches
        .iter()
        .map(|b| {
            json!({
                "turn": turn_name(b.turn), "angle": b.angle, "road": b.road, "towards": b.towards,
                "segment": b.segment.as_ref().map(|(name, kind)| json!({"name": name, "kind": kind.name()})),
                "shape": b.shape.iter().map(|p| json!([(p[0] * 10.0).round() / 10.0, (p[1] * 10.0).round() / 10.0])).collect::<Vec<_>>(),
            })
        })
        .collect();
    json!({"junction": c.junction.name, "toJunctionM": c.to_junction_m, "locked": c.locked, "chosen": c.chosen, "branches": branches})
}

/// The turn cards `distance_m` in, as JSON: the `junction`'s name, `toJunctionM`, whether its way on is `locked`
/// (laid already), the `chosen` card and the `branches` left to right, each with the `turn` that takes it, its
/// `angle` (radians, positive left), `road` name, the junction it leads `towards`, a climb or sprint `segment` on it
/// ({name, kind}) and its `shape` ([right, ahead] metres from the junction). `null` with no junction ahead.
///
/// # Safety
/// `ride` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_free_ride_turn_cards(ride: *const RideFreeRide, distance_m: f64) -> *const c_char {
    let Some(r) = (unsafe { ride.as_ref() }) else { return std::ptr::null() };
    hand_out(r.ride.turn_choice(&r.world.map, distance_m).as_ref().map_or(Value::Null, turn_cards_json).to_string())
}

/// Market Square's spot, where free rides start by default, as `ride_free_ride_status`'s spot. NULL with no design.
#[unsafe(no_mangle)]
pub extern "C" fn ride_free_ride_market_square() -> *const c_char {
    let Some(source) = crate::world::SOURCE.lock().unwrap_or_else(|e| e.into_inner()).clone() else { return std::ptr::null() };
    let Ok(world) = source.world() else { return std::ptr::null() };
    hand_out(spot_json(&world, Spot::market_square(&world.map)).to_string())
}
