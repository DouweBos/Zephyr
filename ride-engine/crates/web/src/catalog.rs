//! The route list Zephyr for web shows before any world is built (`web/src/app/ride/routes.json`): each rideable
//! library route's id, name, style, length, climbing and profile, as the workers would build it from the baked level.
//! `ZEPHYR_WRITE_ROUTES=1 cargo test -p ride_web catalog` rewrites it.

use ride_core::meshes::baked::Baked;
use ride_core::world::route_library;
use std::sync::Arc;

/// Heights along each route's profile.
const PROFILE_POINTS: usize = 48;

fn catalog() -> String {
    let mut w = crate::world::tests::world();
    let level = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../world/level/aeolia");
    w.level = Some(Arc::new(Baked::open(std::path::Path::new(level)).expect("the baked level")));
    let map = &w.map;
    let rideable = |e: &route_library::Entry| {
        let stops: Vec<&str> = e.stops.iter().map(String::as_str).collect();
        map.traversals(&stops).is_some() || map.islands.iter().any(|i| e.stops == [i.id.clone()])
    };
    let routes: Vec<serde_json::Value> = w
        .route_entries()
        .iter()
        .filter(|e| rideable(e))
        .filter_map(|e| {
            let route = w.route(&e.id)?;
            let length = route.length_m();
            let step = length / PROFILE_POINTS as f64;
            let heights: Vec<f64> = (0..=PROFILE_POINTS).map(|k| route.elevation(k as f64 * step)).collect();
            // Climbing counted every 10 m, as the summary's climbed is ridden.
            let n = (length / 10.0).ceil() as usize;
            let gain: f64 = (1..=n).map(|k| (route.elevation(k as f64 * 10.0) - route.elevation((k - 1) as f64 * 10.0)).max(0.0)).sum();
            Some(serde_json::json!({
                "id": e.id, "name": e.name, "style": e.style.name(),
                "lengthM": length.round(), "gainM": gain.round(),
                "profile": heights.iter().map(|h| (h * 10.0).round() / 10.0).collect::<Vec<_>>(),
            }))
        })
        .collect();
    let lines: Vec<String> = routes.iter().map(|r| format!("    {r}")).collect();
    format!("{{\n  \"routes\": [\n{}\n  ]\n}}\n", lines.join(",\n"))
}

#[test]
fn the_web_route_list_matches_the_library() {
    let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../web/src/app/ride/routes.json");
    let built = catalog();
    if std::env::var_os("ZEPHYR_WRITE_ROUTES").is_some() {
        std::fs::write(path, &built).unwrap();
        return;
    }
    let saved = std::fs::read_to_string(path).unwrap_or_default();
    assert!(saved == built, "{path} is out of date: rerun with ZEPHYR_WRITE_ROUTES=1");
}
