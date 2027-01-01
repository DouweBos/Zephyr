//! A route as data, in the shape ZephyrKit's `SimJSON.route` writes it: how the Mac, the iPhone and the web hand the
//! engine the road to ride until the world crate builds routes in-process everywhere.

use serde_json::{json, Value};
use sim::route::{Route, RoutePoint, RouteStyle};

pub fn route_from_json(text: &str) -> Result<Route, String> {
    let v: Value = serde_json::from_str(text).map_err(|e| e.to_string())?;
    let points = v["points"]
        .as_array()
        .ok_or("no points")?
        .iter()
        .map(|p| {
            let n: Vec<f64> = p.as_array().map(|a| a.iter().filter_map(Value::as_f64).collect()).unwrap_or_default();
            (n.len() == 6)
                .then(|| RoutePoint { distance_m: n[0], x: n[1], y: n[2], elevation_m: n[3], grade: n[4], heading: n[5] })
                .ok_or_else(|| format!("bad point {p}"))
        })
        .collect::<Result<Vec<_>, _>>()?;
    if points.len() < 2 {
        return Err("a route needs two points".into());
    }
    let text = |k: &str| v[k].as_str().unwrap_or_default().to_string();
    // The style by its name; flats when the sender left it out.
    let styles = [RouteStyle::Flats, RouteStyle::Coast, RouteStyle::Hills, RouteStyle::Alpine, RouteStyle::Classic];
    let style = styles.into_iter().find(|s| v["style"].as_str() == Some(s.name())).unwrap_or_default();
    let mut route = Route::from_points(&text("id"), &text("name"), style, points, v["isLoop"].as_bool().unwrap_or(false));
    let field = |k: &str| v.get(k).cloned().unwrap_or(Value::Array(vec![]));
    route.surfaces = serde_json::from_value(field("surfaces")).map_err(|e| format!("surfaces: {e}"))?;
    route.segments = serde_json::from_value(field("segments")).map_err(|e| format!("segments: {e}"))?;
    route.traversals = serde_json::from_value(field("traversals")).map_err(|e| format!("traversals: {e}"))?;
    route.junctions_m = serde_json::from_value(field("junctionsM")).map_err(|e| format!("junctionsM: {e}"))?;
    route.portals_m = serde_json::from_value(field("portalsM")).map_err(|e| format!("portalsM: {e}"))?;
    route.tunnels = serde_json::from_value(field("tunnels")).map_err(|e| format!("tunnels: {e}"))?;
    // The 1 m track, turnarounds and room, when the sender built the route (a route without them runs on its chords).
    let floats = |k: &str| -> Result<Vec<f32>, String> { serde_json::from_value(field(k)).map_err(|e| format!("{k}: {e}")) };
    route.track = floats("track")?.chunks_exact(2).map(|p| [p[0], p[1]]).collect();
    route.turnarounds_m = serde_json::from_value(field("turnaroundsM")).map_err(|e| format!("turnaroundsM: {e}"))?;
    route.room_right = floats("roomRight")?;
    route.room_left = floats("roomLeft")?;
    Ok(route)
}

pub fn route_to_json(route: &Route) -> String {
    let points: Vec<[f64; 6]> = route.points.iter().map(|p| [p.distance_m, p.x, p.y, p.elevation_m, p.grade, p.heading]).collect();
    json!({
        "id": route.id,
        "name": route.name,
        "style": route.style.name(),
        "isLoop": route.is_loop,
        "points": points,
        "surfaces": route.surfaces,
        "segments": route.segments,
        "traversals": route.traversals,
        "junctionsM": route.junctions_m,
        "portalsM": route.portals_m,
        "tunnels": route.tunnels,
        "profileLiftsM": route.profile_lifts(),
        "track": route.track.iter().flatten().collect::<Vec<_>>(),
        "turnaroundsM": route.turnarounds_m,
        "roomRight": route.room_right,
        "roomLeft": route.room_left,
    })
    .to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_sims_golden_routes_read_and_round_trip() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../tests/golden/sim/routes.json");
        let doc: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        for case in doc["cases"].as_array().unwrap() {
            let route = route_from_json(&case["input"].to_string()).unwrap();
            assert_eq!(route.points.len(), case["input"]["points"].as_array().unwrap().len());
            assert!(!route.surfaces.is_empty());
            let again = route_from_json(&route_to_json(&route)).unwrap();
            assert_eq!(again, route);
        }
    }
}
