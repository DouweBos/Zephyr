//! import-coast: a real coastline spliced into the design from GeoJSON, or from OpenStreetMap through a cache, turned,
//! moved and scaled, its points marked real, checked against landmarks that must stay on land.
use crate::edit::R;
use crate::json::Json;
use crate::map_apply::{coast_path, coast_rows, ends, num, splice};
use crate::map_roughen::{row, self_crossing};
use std::path::PathBuf;

type LonLat = (f64, f64);
const KINDS: [&str; 5] = ["cliff", "beach", "flat", "dune", "dyke"];

fn pair(a: &Json, k: &str) -> Option<(f64, f64)> {
    a.get(k)?.numbers_of().filter(|v| v.len() == 2).map(|v| (v[0], v[1]))
}

struct Landmark {
    name: String,
    at: LonLat,
}

fn landmarks(a: &Json) -> R<Vec<Landmark>> {
    let Some(items) = a.get("landmarks") else { return Ok(vec![]) };
    let items = items.as_array().ok_or("import-coast: landmarks is [{name, lon, lat}, …]")?;
    items
        .iter()
        .map(|l| match (l.str_at("name"), l.get("lon").and_then(Json::as_num), l.get("lat").and_then(Json::as_num)) {
            (Some(n), Some(lon), Some(lat)) => Ok(Landmark { name: n.into(), at: (lon, lat) }),
            _ => Err("import-coast: each landmark is {name, lon, lat}".into()),
        })
        .collect()
}

pub fn check(a: &Json) -> R<()> {
    let c = "import-coast";
    if a.str_at("source").is_none_or(|s| s.is_empty()) {
        return Err(format!("{c}: source is a GeoJSON file or osm:<south,west,north,east>"));
    }
    if let Some(bbox) = a.str_at("source").and_then(|s| s.strip_prefix("osm:")) {
        osm_box(bbox)?;
    }
    if a.str_at("window").is_none_or(|s| s.trim().is_empty()) {
        return Err(format!("{c}: window names the real place"));
    }
    if pair(a, "origin").is_none() || pair(a, "at").is_none() {
        return Err(format!("{c}: origin is [lon, lat] and at is [x, y] km"));
    }
    if num(a, "scale").is_some_and(|v| !(0.05..=20.0).contains(&v)) {
        return Err(format!("{c}: scale is 0.05 to 20"));
    }
    if num(a, "simplify").is_some_and(|v| !(0.0..=500.0).contains(&v)) {
        return Err(format!("{c}: simplify is 0 to 500 metres"));
    }
    if a.str_at("kind").is_some_and(|k| !KINDS.contains(&k)) || a.get("kind").is_some_and(|k| k.as_str().is_none()) {
        return Err(format!("{c}: kind is {}", KINDS.join(", ")));
    }
    landmarks(a).map(|_| ())
}

fn osm_box(text: &str) -> R<[f64; 4]> {
    let v: Vec<f64> = text.split(',').filter_map(|p| p.trim().parse().ok()).collect();
    match v[..] {
        [s, w, n, e] if s < n && w < e && (n - s) * (e - w) < 1.0 => Ok([s, w, n, e]),
        _ => Err(format!("import-coast: osm:{text} isn't south,west,north,east of under a square degree")),
    }
}

/// Overpass's `out geom` answer as GeoJSON line strings, each way cut to the runs of its points inside the box.
pub fn overpass_to_geojson(text: &str, bbox: [f64; 4]) -> R<String> {
    let v: serde_json::Value = serde_json::from_str(text).map_err(|e| format!("import-coast: Overpass's answer: {e}"))?;
    let inside = |lat: f64, lon: f64| lat >= bbox[0] && lat <= bbox[2] && lon >= bbox[1] && lon <= bbox[3];
    let mut features = Vec::new();
    for way in v["elements"].as_array().into_iter().flatten() {
        let mut run: Vec<serde_json::Value> = Vec::new();
        let pts = way["geometry"].as_array().cloned().unwrap_or_default();
        for p in pts.iter().map(|p| (p["lat"].as_f64().unwrap_or(0.0), p["lon"].as_f64().unwrap_or(0.0))).map(Some).chain([None]) {
            match p {
                Some((lat, lon)) if inside(lat, lon) => run.push(serde_json::json!([lon, lat])),
                _ => {
                    if run.len() >= 2 {
                        features.push(serde_json::json!({"type": "Feature", "properties": {"way": way["id"]}, "geometry": {"type": "LineString", "coordinates": run}}));
                    }
                    run = Vec::new();
                }
            }
        }
    }
    Ok(serde_json::to_string(&serde_json::json!({"type": "FeatureCollection", "features": features})).unwrap())
}

fn cache_dir(a: &Json) -> PathBuf {
    a.str_at("cache").map(PathBuf::from).unwrap_or_else(|| PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../tests/fixtures/coast"))
}

/// The GeoJSON a source names: a file, or OpenStreetMap's coastline in a box, fetched once into the cache.
fn geojson(a: &Json) -> R<String> {
    let source = a.str_at("source").unwrap_or_default();
    let Some(text) = source.strip_prefix("osm:") else {
        return std::fs::read_to_string(source).map_err(|e| format!("import-coast: can't read {source}: {e}"));
    };
    let bbox = osm_box(text)?;
    let dir = cache_dir(a);
    let stem = format!("osm-{}", bbox.map(|v| format!("{v}")).join("_"));
    let cached = dir.join(format!("{stem}.geojson"));
    if let Ok(t) = std::fs::read_to_string(&cached) {
        return Ok(t);
    }
    let raw = dir.join(format!("{stem}.overpass.json"));
    if !raw.exists() {
        std::fs::create_dir_all(&dir).map_err(|e| format!("import-coast: {e}"))?;
        let query = format!("data=[out:json][timeout:60];way[\"natural\"=\"coastline\"]({},{},{},{});out geom;", bbox[0], bbox[1], bbox[2], bbox[3]);
        let ok = std::process::Command::new("curl")
            .args(["-sf", "-m", "90", "-A", "zephyr-island", "--data-urlencode", &query, "https://overpass-api.de/api/interpreter", "-o"])
            .arg(&raw)
            .status()
            .is_ok_and(|s| s.success());
        if !ok {
            return Err(format!("import-coast: couldn't fetch {source} from OpenStreetMap; put a GeoJSON file at {}", cached.display()));
        }
    }
    let text = std::fs::read_to_string(&raw).map_err(|e| format!("import-coast: {e}"))?;
    let out = overpass_to_geojson(&text, bbox)?;
    std::fs::write(&cached, &out).map_err(|e| format!("import-coast: {e}"))?;
    let _ = std::fs::remove_file(&raw);
    Ok(out)
}

fn lines(text: &str) -> R<Vec<Vec<LonLat>>> {
    let v: serde_json::Value = serde_json::from_str(text).map_err(|e| format!("import-coast: not GeoJSON: {e}"))?;
    let features: Vec<serde_json::Value> = match v["type"].as_str() {
        Some("FeatureCollection") => v["features"].as_array().cloned().unwrap_or_default(),
        Some("Feature") => vec![v.clone()],
        _ => vec![serde_json::json!({"geometry": v})],
    };
    let coords = |c: &serde_json::Value| -> Vec<LonLat> { c.as_array().into_iter().flatten().filter_map(|p| Some((p[0].as_f64()?, p[1].as_f64()?))).collect() };
    let mut out = Vec::new();
    for f in &features {
        let g = &f["geometry"];
        let c = &g["coordinates"];
        match g["type"].as_str() {
            Some("LineString") => out.push(coords(c)),
            Some("MultiLineString") | Some("Polygon") => out.extend(c.as_array().into_iter().flatten().map(coords)),
            Some("MultiPolygon") => out.extend(c.as_array().into_iter().flatten().flat_map(|p| p.as_array().cloned().unwrap_or_default()).map(|r| coords(&r))),
            _ => {}
        }
    }
    Ok(out.into_iter().filter(|l| l.len() >= 2).collect())
}

/// Lines that share end points (OSM's ways) joined into the longest runs they make.
fn join(mut parts: Vec<Vec<LonLat>>) -> Vec<Vec<LonLat>> {
    let mut out = Vec::new();
    while let Some(mut line) = parts.pop() {
        loop {
            let (head, tail) = (line[0], *line.last().unwrap());
            if let Some(k) = parts.iter().position(|p| p[0] == tail) {
                let next = parts.remove(k);
                line.extend(&next[1..]);
            } else if let Some(k) = parts.iter().position(|p| *p.last().unwrap() == head) {
                let mut prev = parts.remove(k);
                prev.extend(&line[1..]);
                line = prev;
            } else {
                break;
            }
        }
        out.push(line);
    }
    out
}

/// Longitude and latitude to the design's km: an equirectangular patch round the origin, scaled, turned and moved.
fn place(a: &Json) -> impl Fn(LonLat) -> (f64, f64) {
    let (origin, at) = (pair(a, "origin").unwrap_or_default(), pair(a, "at").unwrap_or_default());
    let (scale, (s, c)) = (num(a, "scale").unwrap_or(1.0), num(a, "rotate").unwrap_or(0.0).to_radians().sin_cos());
    move |(lon, lat)| {
        let x = (lon - origin.0) * 111.320 * origin.1.to_radians().cos() * scale;
        let y = (lat - origin.1) * 110.574 * scale;
        (at.0 + x * c - y * s, at.1 + x * s + y * c)
    }
}

fn length(l: &[(f64, f64)]) -> f64 {
    l.windows(2).map(|w| (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1)).sum()
}

pub fn apply(a: &Json, doc: &mut Json) -> R<()> {
    let c = "import-coast";
    let path = coast_path(a, doc)?;
    let rows = coast_rows(doc, &path).to_vec();
    let (from, to) = ends(a, c, rows.len())?;
    let to_km = place(a);
    let runs: Vec<Vec<(f64, f64)>> = join(lines(&geojson(a)?)?).into_iter().map(|l| l.into_iter().map(&to_km).collect()).collect();
    let mut line = runs.into_iter().max_by(|p, q| length(p).total_cmp(&length(q))).ok_or(format!("{c}: the source has no coastline"))?;
    line = crate::map_trace::line(&line, num(a, "simplify").unwrap_or(20.0) / 1000.0);
    let at = |i: usize| rows[i].numbers_of().map(|v| (v[0], v[1])).unwrap_or_default();
    let d = |p: (f64, f64), q: (f64, f64)| (p.0 - q.0).hypot(p.1 - q.1);
    let (first, last) = (line[0], *line.last().unwrap());
    if d(at(from), last) + d(at(to), first) < d(at(from), first) + d(at(to), last) {
        line.reverse();
    }
    for p in &line {
        crate::lookup::check_point(doc, p.0, p.1).map_err(|e| format!("{c}: the real coast reaches {e}"))?;
    }
    let window = a.str_at("window").unwrap_or_default();
    let kind = a.str_at("kind").unwrap_or("beach");
    let new: Vec<Json> = line
        .iter()
        .map(|p| {
            let mut r = row(p.0, p.1, kind, Some(30.0));
            if let crate::json::Value::Array(items) = &mut r.value {
                items.push(Json::object(vec![("real", Json::str(window))]));
            }
            r
        })
        .collect();
    let next = splice(&rows, from, to, new);
    if self_crossing(&next) {
        return Err(format!("{c}: the real coast would cross the design's; check from, to, at and rotate"));
    }
    let ring: Vec<Vec<f64>> = next.iter().filter_map(|r| r.numbers_of()).map(|v| vec![v[0], v[1]]).collect();
    let lost: Vec<String> = landmarks(a)?
        .into_iter()
        .filter(|l| {
            let p = to_km(l.at);
            !crate::lookup::contains(&ring, p.0, p.1)
        })
        .map(|l| l.name)
        .collect();
    if !lost.is_empty() {
        return Err(format!("{c}: {} would end up in the sea; the splice drops real land, so check from, to and the window", lost.join(", ")));
    }
    doc.modify(&path, |v| {
        *v = Json::array(next);
        Ok(())
    })
}
