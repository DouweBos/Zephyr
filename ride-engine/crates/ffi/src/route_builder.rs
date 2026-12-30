//! The route builder's C calls: a drawing routed along the roads point by point, its edits, heights and profile,
//! the map's tiles ready to paint, and the drawing built into an island. Each call is a job of the imports it was made
//! from; one builder's jobs run one after another, in the order they were asked for.

use std::collections::HashSet;
use std::ffi::c_char;
use std::sync::atomic::AtomicBool;
use std::sync::{Arc, Mutex};

use ride_core::world::import::drawn_route::{DrawnRoute, Shape};
use ride_core::world::import::geo::MapTile;
use ride_core::world::import::router::{Leg, Point, RoadRouter, RouteBuildError, MAP_LAYERS};
use ride_core::world::import::source::BuildError;
use ride_core::world::import::vector_tile::{Kind, Layer, VectorTile};
use serde_json::{json, Value};

use crate::imports::{build, hand_out, text, Failure, Inner, RideImports};

struct Drawing {
    router: RoadRouter,
    drawn: DrawnRoute,
}

pub struct RideRouteBuilder {
    inner: Arc<Inner>,
    drawing: Arc<Mutex<Drawing>>,
}

impl From<RouteBuildError> for Failure {
    fn from(e: RouteBuildError) -> Self {
        match e {
            RouteBuildError::Source(b) => b.into(),
            RouteBuildError::TooManyTiles => Failure { kind: "tooManyTiles", message: e.message().into() },
            RouteBuildError::NoRoad | RouteBuildError::TooFar | RouteBuildError::NoWay => {
                Failure { kind: "route", message: e.message().into() }
            }
        }
    }
}

fn point(v: &Value) -> Option<Point> {
    Some(Point { lat: v.get(0)?.as_f64()?, lon: v.get(1)?.as_f64()? })
}

fn points(p: &[Point]) -> Value {
    Value::Array(p.iter().map(|q| json!([q.lat, q.lon])).collect())
}

/// The drawing as the builder shows it.
fn state(d: &DrawnRoute) -> Value {
    json!({
        "waypoints": points(d.waypoints()),
        "legs": d.legs().iter().map(|l| points(&l.points)).collect::<Vec<_>>(),
        "closing": d.closing().map(|l| points(&l.points)),
        "line": points(d.line()),
        "shape": d.shape().raw(),
        "drawnM": d.drawn_m(),
        "lapM": d.lap_m(),
        "canBuild": d.can_build(),
        "needsClosing": d.needs_closing(),
    })
}

/// One edit, as the builder's model asks for it.
fn edit(d: &mut DrawnRoute, router: &mut RoadRouter, op: &Value) -> Result<(), Failure> {
    let bad = || Failure { kind: "bad", message: format!("not an edit: {op}") };
    let index = |key: &str| op[key].as_u64().map(|k| k as usize);
    match op["op"].as_str().ok_or_else(bad)? {
        // The first point onto its nearest road, each next one along the roads from the last.
        "add" => {
            let p = point(&op["point"]).ok_or_else(bad)?;
            match d.waypoints().last().copied() {
                Some(last) => d.add(router.route(last, p)?),
                None => d.start(router.snap(p)?),
            }
        }
        "move" => {
            let (k, p) = (index("index").ok_or_else(bad)?, point(&op["point"]).ok_or_else(bad)?);
            let w = d.waypoints().to_vec();
            if k >= w.len() {
                return Ok(());
            }
            let arriving = if k > 0 { Some(router.route(w[k - 1], p)?) } else { None };
            let start = match arriving.as_ref().and_then(|a| a.points.last()) {
                Some(&end) => end,
                None => router.snap(p)?,
            };
            let leaving = if k + 1 < w.len() { Some(router.route(start, w[k + 1])?) } else { None };
            d.move_point(k, start, arriving, leaving);
        }
        // A new point on leg `leg`, between its two (on a loop's way back, after the last).
        "insert" => {
            let (leg, p) = (index("leg").ok_or_else(bad)?, point(&op["point"]).ok_or_else(bad)?);
            let w = d.waypoints().to_vec();
            if leg >= w.len() || (leg >= d.legs().len() && d.closing().is_none()) {
                return Ok(());
            }
            let next = if leg + 1 < w.len() { w[leg + 1] } else { w[0] };
            let arriving = router.route(w[leg], p)?;
            let from = arriving.points.last().copied().unwrap_or(p);
            let leaving = router.route(from, next)?;
            d.insert(leg + 1, arriving, leaving);
        }
        "remove" => {
            let k = index("index").ok_or_else(bad)?;
            let w = d.waypoints().to_vec();
            if k >= w.len() {
                return Ok(());
            }
            let joining = if k > 0 && k + 1 < w.len() { Some(router.route(w[k - 1], w[k + 1])?) } else { None };
            d.remove(k, joining);
        }
        "undo" => d.undo(),
        "clear" => d.clear(),
        "shape" => d.set_shape(op["shape"].as_str().and_then(Shape::named).ok_or_else(bad)?),
        _ => return Err(bad()),
    }
    Ok(())
}

/// A loop routes its last point back to its first.
fn close_if_needed(d: &mut DrawnRoute, router: &mut RoadRouter) -> Result<(), Failure> {
    if !d.needs_closing() {
        return Ok(());
    }
    let (Some(&last), Some(&first)) = (d.waypoints().last(), d.waypoints().first()) else { return Ok(()) };
    let leg: Leg = router.route(last, first)?;
    d.close(Some(leg));
    Ok(())
}

/// A builder drawing through `imports`' downloads, with a fresh tile budget.
///
/// # Safety
/// `imports` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_builder_create(imports: *const RideImports) -> *mut RideRouteBuilder {
    let Some(imports) = (unsafe { imports.as_ref() }) else { return std::ptr::null_mut() };
    let inner = imports.inner.clone();
    // The router's downloads belong to no one job: they stop only when the imports go.
    let router = RoadRouter::new(inner.source(inner.transport(0, Arc::new(AtomicBool::new(false)))));
    let drawing = Arc::new(Mutex::new(Drawing { router, drawn: DrawnRoute::default() }));
    Box::into_raw(Box::new(RideRouteBuilder { inner, drawing }))
}

/// # Safety
/// `builder` must come from `ride_builder_create` and not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_builder_destroy(builder: *mut RideRouteBuilder) {
    if !builder.is_null() {
        drop(unsafe { Box::from_raw(builder) });
    }
}

/// The drawing now: `{waypoints, legs, closing, line, shape, drawnM, lapM, canBuild, needsClosing}`, points as
/// `[lat, lon]`. Lives until the next call on this thread returning a string.
///
/// # Safety
/// `builder` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_builder_state(builder: *const RideRouteBuilder) -> *const c_char {
    let Some(b) = (unsafe { builder.as_ref() }) else { return std::ptr::null() };
    hand_out(state(&b.drawing.lock().unwrap_or_else(|e| e.into_inner()).drawn).to_string())
}

/// An edit, a job: `{"op": "add", "point": [lat, lon]}`, `{"op": "move", "index": k, "point": …}`,
/// `{"op": "insert", "leg": k, "point": …}`, `{"op": "remove", "index": k}`, `{"op": "undo"}`, `{"op": "clear"}` or
/// `{"op": "shape", "shape": "loop" | "outAndBack"}`. It's kept only if every leg routes; then a loop closes again.
/// Done with `{state, error}` (error: closing the loop failed, the edit kept), or failed with the drawing unchanged.
///
/// # Safety
/// `builder` must be live and `op_json` NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_builder_edit(builder: *const RideRouteBuilder, op_json: *const c_char) -> u64 {
    let Some(b) = (unsafe { builder.as_ref() }) else { return 0 };
    let op: Value = text(op_json).and_then(|t| serde_json::from_str(&t).ok()).unwrap_or(Value::Null);
    let drawing = b.drawing.clone();
    b.inner.spawn(move |_, _| {
        let mut guard = drawing.lock().unwrap_or_else(|e| e.into_inner());
        let Drawing { router, drawn } = &mut *guard;
        let mut copy = drawn.clone();
        edit(&mut copy, router, &op)?;
        let error = close_if_needed(&mut copy, router).err().map(|f| f.message);
        *drawn = copy;
        Ok(json!({"state": state(drawn), "error": error}))
    })
}

/// The drawing's heights every 10 m, a job: done with `{heights, lapGainM, profile}` (the profile a ride_core route,
/// or null), for the drawing as it stood when asked.
///
/// # Safety
/// `builder` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_builder_heights(builder: *const RideRouteBuilder) -> u64 {
    let Some(b) = (unsafe { builder.as_ref() }) else { return 0 };
    let drawing = b.drawing.clone();
    b.inner.spawn(move |_, _| {
        let mut guard = drawing.lock().unwrap_or_else(|e| e.into_inner());
        let drawn = guard.drawn.clone();
        if drawn.legs().is_empty() {
            return Ok(json!({"heights": [], "lapGainM": null, "profile": null}));
        }
        let heights = guard.router.heights(&drawn.resampled())?;
        let profile = drawn.profile(&heights).map(|r| serde_json::from_str::<Value>(&ride_core::route_json::route_to_json(&r)).unwrap_or(Value::Null));
        Ok(json!({"heights": heights, "lapGainM": drawn.lap_gain_m(&heights), "profile": profile}))
    })
}

/// A tile of the builder's map ready to paint, a job: done with `{sea, zoom, shapes, places}`. Shapes in drawing order:
/// `{fill: paint, rings}` or `{line: paint, width, dashed, runs}`, paths as flat `[u, v, …]` over the tile's unit
/// square (v down) and `width` in points at zoom 14; places `{name, rank, u, v}` (rank 0 for cities, 3 for hamlets).
/// Paints: land, field, wood, park, rock, sand, snow, water, wetland, town, building, road, motorway, cycleway.
///
/// # Safety
/// `builder` must be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_builder_map_tile(builder: *const RideRouteBuilder, z: i32, x: i32, y: i32) -> u64 {
    let Some(b) = (unsafe { builder.as_ref() }) else { return 0 };
    let (drawing, inner) = (b.drawing.clone(), b.inner.clone());
    b.inner.spawn(move |_, transport| {
        let tile = MapTile::new(z.into(), x.into(), y.into());
        let template = drawing.lock().unwrap_or_else(|e| e.into_inner()).router.map_request(tile)?;
        let layers: HashSet<&str> = MAP_LAYERS.into_iter().collect();
        let vt = inner.source(transport).vector_tile(&tile, &template, Some(&layers))?;
        Ok(paint(vt.as_ref(), z.into()))
    })
}

/// Builds the drawing into an island named `name` (or after the town it starts from), keeping its points to reopen;
/// a job of the imports, as `ride_imports_build_gpx`.
///
/// # Safety
/// `imports` and `builder` must be live, `name` NULL or NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ride_imports_build_drawn(imports: *const RideImports, builder: *const RideRouteBuilder, name: *const c_char) -> u64 {
    let (Some(imports), Some(b)) = (unsafe { imports.as_ref() }, unsafe { builder.as_ref() }) else { return 0 };
    let name = text(name).unwrap_or_default();
    let drawn = b.drawing.lock().unwrap_or_else(|e| e.into_inner()).drawn.clone();
    if !drawn.can_build() {
        return build(&imports.inner, Err(BuildError::Offline.into()), None, None);
    }
    build(&imports.inner, Ok(drawn.track(&name)), None, Some(drawn.plan(&name)))
}

// MARK: Painting the map

fn round(v: f64) -> f64 {
    (v * 100_000.0).round() / 100_000.0
}

fn path(run: &[(f64, f64)], extent: f64) -> Value {
    Value::Array(run.iter().flat_map(|p| [json!(round(p.0 / extent)), json!(round(p.1 / extent))]).collect())
}

fn fills(layer: Option<&Layer>, out: &mut Vec<Value>, paint: impl Fn(&str) -> Option<&'static str>) {
    let Some(layer) = layer else { return };
    for f in layer.features.iter().filter(|f| f.kind == Kind::Polygon) {
        let Some(p) = paint(f.string("class").unwrap_or("")) else { continue };
        let rings: Vec<Value> = f.geometry.iter().filter(|r| r.len() > 2).map(|r| path(r, layer.extent)).collect();
        if !rings.is_empty() {
            out.push(json!({"fill": p, "rings": rings}));
        }
    }
}

fn lines(layer: Option<&Layer>, out: &mut Vec<Value>, style: impl Fn(&str) -> Option<(&'static str, f64, bool)>) {
    let Some(layer) = layer else { return };
    for f in layer.features.iter().filter(|f| f.kind == Kind::Line) {
        let class = f.string("class").unwrap_or("");
        let Some((paint, width, dashed)) = style(class) else { continue };
        // Paths only where bikes ride them, as the router does.
        if class == "path" && f.string("subclass") != Some("cycleway") && !matches!(f.string("bicycle"), Some("yes" | "designated")) {
            continue;
        }
        let runs: Vec<Value> = f.geometry.iter().filter(|r| r.len() > 1).map(|r| path(r, layer.extent)).collect();
        if !runs.is_empty() {
            out.push(json!({"line": paint, "width": width, "dashed": dashed, "runs": runs}));
        }
    }
}

/// Land, fields and woods, towns, water, then the roads by class (cycleways in the cycle lane's red, motorways, which
/// aren't ridden, in asphalt grey); a tile the server doesn't have is open sea.
pub(crate) fn paint(tile: Option<&VectorTile>, zoom: i64) -> Value {
    let Some(tile) = tile else { return json!({"sea": true, "zoom": zoom, "shapes": [], "places": []}) };
    let layer = |name: &str| tile.layers.get(name);
    let mut shapes = vec![];
    fills(layer("landcover"), &mut shapes, |c| match c {
        "wood" | "forest" => Some("wood"),
        "farmland" => Some("field"),
        "grass" | "meadow" => Some("land"),
        "wetland" => Some("wetland"),
        "rock" => Some("rock"),
        "sand" | "beach" => Some("sand"),
        "ice" | "glacier" => Some("snow"),
        _ => None,
    });
    fills(layer("park"), &mut shapes, |_| Some("park"));
    fills(layer("landuse"), &mut shapes, |c| {
        ["residential", "commercial", "industrial", "retail", "suburb", "quarter", "neighbourhood", "village"].contains(&c).then_some("town")
    });
    fills(layer("water"), &mut shapes, |_| Some("water"));
    lines(layer("waterway"), &mut shapes, |c| Some(("water", if c == "river" { 2.5 } else { 1.0 }, false)));
    if zoom >= 14 {
        fills(layer("building"), &mut shapes, |_| Some("building"));
    }
    lines(layer("transportation"), &mut shapes, |c| match c {
        "motorway" => Some(("motorway", 3.5, false)),
        "trunk" | "primary" => Some(("road", 3.0, false)),
        "secondary" => Some(("road", 2.6, false)),
        "tertiary" => Some(("road", 2.2, false)),
        "minor" => Some(("road", 1.6, false)),
        "service" | "track" => Some(("road", 1.0, c == "track")),
        "path" => Some(("cycleway", 1.0, true)),
        _ => None,
    });
    json!({"sea": false, "zoom": zoom, "shapes": shapes, "places": places(layer("place"), zoom)})
}

/// Villages from zoom 11, hamlets and suburbs from 13, so the map isn't buried in names.
fn places(layer: Option<&Layer>, zoom: i64) -> Vec<Value> {
    let Some(layer) = layer else { return vec![] };
    let deepest = if zoom >= 13 { 3 } else if zoom >= 11 { 2 } else if zoom >= 8 { 1 } else { 0 };
    let rank = |c: &str| match c {
        "city" => Some(0),
        "town" => Some(1),
        "village" => Some(2),
        "suburb" | "hamlet" => Some(3),
        _ => None,
    };
    layer
        .features
        .iter()
        .filter(|f| f.kind == Kind::Point)
        .filter_map(|f| {
            let (name, r) = (f.string("name")?, rank(f.string("class").unwrap_or(""))?);
            let p = *f.geometry.first()?.first()?;
            let inside = (0.0..=layer.extent).contains(&p.0) && (0.0..=layer.extent).contains(&p.1);
            (r <= deepest && inside).then(|| json!({"name": name, "rank": r, "u": p.0 / layer.extent, "v": p.1 / layer.extent}))
        })
        .collect()
}
