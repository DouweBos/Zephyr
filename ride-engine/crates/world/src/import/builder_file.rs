//! The island file an imported route is kept in, and the climbs found on its road (ZephyrKit
//! `IslandBuilder+File`, `ImportedClimbs`).

use super::builder::{id, Bounds};
use super::climb_names;
use super::geo::GeoFrame;
use super::gpx::{mean, GpxTrack};
use super::map_features::{MapFeatures, Snapped};
use super::source::ATTRIBUTION;
use crate::climb_data::{ClimbFile, ClimbStats, CoverGrid, HeightGrid, Line, NamedClimb, Origin};
use crate::road::{sample, RoadClass, RoadSample};
use crate::route::{Climb, SPACING};
use base64::Engine;
use std::io::Write;

/// OpenMapTiles' classes as the world's: main roads are country roads, the rest lanes; a road with a long climb
/// on it is a pass.
pub fn road_class(classes: &[Option<String>], climbs: &[Climb]) -> RoadClass {
    let (mut country, mut lane) = (0, 0);
    for cls in classes.iter().flatten() {
        if ["trunk", "primary", "secondary", "tertiary", "busway"].contains(&cls.as_str()) { country += 1 } else { lane += 1 }
    }
    // Swift picks between equal counts by its dictionary's order; country here.
    let main = if lane > country { RoadClass::Lane } else { RoadClass::Country };
    let alpine = climbs.iter().any(|c| c.length_m >= 4000.0 && c.average_grade >= 0.05);
    if main == RoadClass::Country && alpine { RoadClass::Pass } else { main }
}

/// Unpaved stretches of 30 m or more, as gravel.
pub fn surfaces(unpaved: &[bool]) -> Vec<(f64, f64, String)> {
    let (mut out, mut start) = (vec![], None);
    for (i, rough) in unpaved.iter().copied().chain(std::iter::once(false)).enumerate() {
        if rough && start.is_none() {
            start = Some(i);
        }
        if !rough {
            if let Some(s) = start.take() {
                if (i - s) as f64 * SPACING >= 30.0 {
                    out.push((s as f64 * SPACING, i as f64 * SPACING, "gravel".to_string()));
                }
            }
        }
    }
    out
}

/// Length, climbing and the steepest 100 m.
pub fn stats(heights: &[f64], source: &str) -> ClimbStats {
    let length = heights.len().saturating_sub(1).max(1) as f64 * SPACING;
    let (mut gain, mut rising) = (0.0, 0.0);
    for w in heights.windows(2) {
        if w[1] > w[0] {
            gain += w[1] - w[0];
            rising += SPACING;
        }
    }
    let grades = mean(&heights.windows(2).map(|w| (w[1] - w[0]) / SPACING).collect::<Vec<_>>(), 5);
    let steepest = grades.iter().copied().reduce(|m, g| if g > m { g } else { m }).unwrap_or(0.0);
    ClimbStats {
        length_km: (length / 10.0).round() / 100.0,
        gain_m: gain.round(),
        average_pct: if rising > 0.0 { (gain / rising * 1000.0).round() / 10.0 } else { 0.0 },
        max_pct: (steepest * 1000.0).round() / 10.0,
        source: Some(source.to_string()),
    }
}

/// Decimetres, each row delta-coded from its left neighbour and deflated, as `make_climbs.py` packs them.
pub fn pack_heights(heights: &[f64], nx: usize) -> String {
    let mut bytes = Vec::with_capacity(heights.len() * 2);
    for (k, h) in heights.iter().enumerate() {
        let dm = (h * 10.0).round() as i32;
        let previous = if k % nx == 0 { 0 } else { (heights[k - 1] * 10.0).round() as i32 };
        let delta = (dm - previous).clamp(i16::MIN as i32, i16::MAX as i32) as i16;
        bytes.extend_from_slice(&delta.to_le_bytes());
    }
    pack(&bytes)
}

/// Raw deflate, base64: what Foundation's `.zlib` compression writes.
pub fn pack(data: &[u8]) -> String {
    let mut e = flate2::write::DeflateEncoder::new(vec![], flate2::Compression::default());
    let _ = e.write_all(data);
    base64::engine::general_purpose::STANDARD.encode(e.finish().unwrap_or_default())
}

#[allow(clippy::too_many_arguments)]
pub fn file(track: &GpxTrack, fallback: Option<&str>, frame: &GeoFrame, line: &Snapped, heights: &[f64], is_loop: bool,
            grid: &(usize, usize, Vec<f64>), cover: &(usize, usize, Vec<u8>), steps: (f64, f64), bounds: Bounds,
            map: &MapFeatures) -> ClimbFile {
    let stats = stats(heights, "GPX file");
    let samples: Vec<RoadSample> = line.line.iter().zip(heights).map(|(p, &h)| sample(p.0, p.1, h)).collect();
    let climbs = detect(&samples);
    let tops: Vec<(f64, f64)> = climbs
        .iter()
        .map(|c| &samples[((c.end_m() / SPACING).round() as usize).min(samples.len() - 1)])
        .map(|s| (s.x, s.y))
        .collect();
    // A named route's only climb is the route ("Col du Tourmalet"); otherwise each takes the map's name at its top.
    let names = if track.name.is_some() && climbs.len() == 1 { vec![None] } else { map.climb_names(&tops) };
    let named: Vec<NamedClimb> = climbs
        .iter()
        .zip(names)
        .filter_map(|(c, name)| name.map(|name| NamedClimb { top: (c.end_m() * 10.0).round() / 10.0, name }))
        .collect();
    let place = map.place(line.line[0]);
    let round1 = |v: f64| (v * 10.0).round() / 10.0;
    let name = track
        .name
        .clone()
        .or(fallback.map(String::from))
        .unwrap_or_else(|| climb_names::route(place.as_deref(), is_loop));
    ClimbFile {
        id: id(track),
        name,
        side: place.as_ref().map_or("from the start".to_string(), |p| format!("from {p}")),
        country: String::new(),
        published: stats.clone(),
        simulated: stats,
        origin: Some(Origin { lat: frame.lat0, lon: frame.lon0 }),
        attribution: ATTRIBUTION.iter().map(|s| s.to_string()).collect(),
        surfaces: surfaces(&line.unpaved),
        road: Line {
            x: line.line.iter().map(|p| round1(p.0)).collect(),
            y: line.line.iter().map(|p| round1(p.1)).collect(),
            h: heights.iter().map(|h| (h * 100.0).round() / 100.0).collect(),
        },
        grid: HeightGrid { min_x: bounds.0, min_y: bounds.1, step: steps.0, nx: grid.0, ny: grid.1, decimetres: pack_heights(&grid.2, grid.0) },
        cover: CoverGrid { min_x: bounds.0, min_y: bounds.1, step: steps.1, nx: cover.0, ny: cover.1, classes: pack(&cover.2) },
        source: Some("gpx".to_string()),
        is_loop: Some(is_loop),
        road_class: Some(road_class(&line.classes, &climbs).name().to_string()),
        climbs: Some(named),
        drawn: None,
    }
}

/// A climb averages this grade or more over at least `MIN_LENGTH_M`, gaining `MIN_GAIN_M`, merged across
/// flattenings shorter than `MERGE_M`.
pub const MIN_GRADE: f64 = 0.03;
pub const MIN_LENGTH_M: f64 = 500.0;
pub const MIN_GAIN_M: f64 = 25.0;
pub const MERGE_M: f64 = 200.0;
/// A climb found on the world's road takes the map's name whose top lies within this of its own.
pub const NAMED_TOP_M: f64 = 300.0;

/// "Col du Tourmalet climb 2", or just the route's name for its only climb, where the map named none.
pub fn climb_name(index: usize, count: usize, route: &str) -> String {
    if count == 1 { route.to_string() } else { format!("{route} climb {}", index + 1) }
}

/// Climbs found on an imported road by its gradient.
pub fn detect(samples: &[RoadSample]) -> Vec<Climb> {
    if samples.len() <= 2 {
        return vec![];
    }
    let grades = mean(&samples.windows(2).map(|w| (w[1].elevation_m - w[0].elevation_m) / SPACING).collect::<Vec<_>>(), 5);
    let (mut runs, mut start): (Vec<(usize, usize)>, Option<usize>) = (vec![], None);
    for (i, g) in grades.iter().copied().chain(std::iter::once(0.0)).enumerate() {
        if g >= MIN_GRADE && start.is_none() {
            start = Some(i);
        }
        if g < MIN_GRADE * 0.6 {
            if let Some(s) = start.take() {
                runs.push((s, i));
            }
        }
    }
    // Short flattenings don't end a climb.
    let mut merged: Vec<(usize, usize)> = vec![];
    for run in runs {
        match merged.last_mut() {
            Some(last) if (run.0 - last.1) as f64 * SPACING < MERGE_M && samples[run.0].elevation_m >= samples[last.0].elevation_m => {
                last.1 = run.1
            }
            _ => merged.push(run),
        }
    }
    merged
        .into_iter()
        .filter_map(|(s, e)| {
            let e = e.min(samples.len() - 1);
            let length = (e as f64 - s as f64) * SPACING;
            let gain = samples[e].elevation_m - samples[s].elevation_m;
            if length < MIN_LENGTH_M || gain < MIN_GAIN_M || gain / length < MIN_GRADE {
                return None;
            }
            let steepest = grades[s..e.min(grades.len()).max(s)].iter().copied().reduce(|m, g| if g > m { g } else { m }).unwrap_or(0.0);
            Some(Climb { start_m: s as f64 * SPACING, length_m: length, average_grade: gain / length, max_grade: steepest })
        })
        .collect()
}
