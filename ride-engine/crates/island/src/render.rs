//! Draws a design as a PNG for agents and scripts: relief shaded over land cover, water, the regions' outlines,
//! roads by class, junctions with their names, landmarks and the bridges' lines out to the climb islands.
use crate::canvas::{Canvas, Rgba};
use crate::edit::R;
use crate::editor::Editor;
use crate::json::Json;
use crate::preview::{Preview, make};
use rayon::prelude::*;
use world::design::Biome;
use world::land::{Extent, SEA_LEVEL, STEP};
use world::road::RoadClass;
use world::route::SPACING;

struct View {
    min_x: f64,
    max_x: f64,
    min_y: f64,
    max_y: f64,
    width: usize,
}

impl View {
    fn height(&self) -> usize {
        1usize.max((self.width as f64 * (self.max_y - self.min_y) / (self.max_x - self.min_x)) as usize)
    }
    fn mpp(&self) -> f64 {
        (self.max_x - self.min_x) / self.width as f64
    }
    /// Pixels from the bottom left, as the map's y runs up.
    fn pixel(&self, x: f64, y: f64) -> (f64, f64) {
        ((x - self.min_x) / self.mpp(), (y - self.min_y) / self.mpp())
    }
}

fn view(args: &Json, e: Extent) -> View {
    let width = 4000i64.min(64i64.max(args.get("size").and_then(|s| s.as_num()).unwrap_or(800.0) as i64)) as usize;
    let Some(center) = args.get("center").and_then(|c| c.numbers_of()).filter(|c| c.len() == 2) else {
        return View { min_x: e.min_x, max_x: e.max_x, min_y: e.min_y, max_y: e.max_y, width };
    };
    let span = 0.2f64.max(args.get("span").and_then(|s| s.as_num()).unwrap_or(4.0)) * 1000.0;
    let aspect = (e.max_y - e.min_y) / (e.max_x - e.min_x);
    View {
        min_x: center[0] * 1000.0 - span / 2.0,
        max_x: center[0] * 1000.0 + span / 2.0,
        min_y: center[1] * 1000.0 - span * aspect / 2.0,
        max_y: center[1] * 1000.0 + span * aspect / 2.0,
        width,
    }
}

pub fn render(editor: &Editor, args: &Json) -> R<(Vec<u8>, Json)> {
    let extent = crate::lookup::extent(&editor.document);
    let view = view(args, extent);
    let fast = args.get("fast").and_then(|f| f.as_bool()) == Some(true);
    // A draft's grid covers the view and a margin for shading, at the pixel's size (40 m at the finest).
    let step = (view.mpp() * 1.5).clamp(STEP, 400.0);
    let preview = if fast {
        let m = 1500.0;
        let area = Extent { min_x: (view.min_x - m).max(extent.min_x), min_y: (view.min_y - m).max(extent.min_y), max_x: (view.max_x + m).min(extent.max_x), max_y: (view.max_y + m).min(extent.max_y) };
        crate::preview::draft(&editor.document, area, step)?
    } else {
        make(&editor.document)?
    };
    let (w, h) = (view.width, view.height());
    let mut canvas = Canvas::new(w, h);
    ground(&preview, &view, &mut canvas);
    rivers(&preview, &view, args.str_at("labels") == Some("levels"), &mut canvas);
    if let Some(step) = args.get("contours").and_then(|v| v.as_num()).filter(|s| *s > 0.0) {
        contours(&preview, &view, step, &mut canvas);
    }
    let (labels, dropped) = overlay(&preview, &view, args.str_at("highlight"), &mut canvas);
    let mut image = image::RgbaImage::new(w as u32, h as u32);
    for (k, px) in image.pixels_mut().enumerate() {
        let c = canvas.pixels[k];
        let b = |v: f64| (v * 255.0).clamp(0.0, 255.0) as u8;
        *px = image::Rgba([b(c[0]), b(c[1]), b(c[2]), 255]);
    }
    let mut png = vec![];
    image.write_to(&mut std::io::Cursor::new(&mut png), image::ImageFormat::Png).map_err(|_| "couldn't write a PNG".to_string())?;
    let info = Json::object(vec![
        ("ok", Json::bool(true)),
        ("width", Json::num(w as f64)),
        ("height", Json::num(h as f64)),
        ("view", Json::numbers(&[view.min_x / 1000.0, view.min_y / 1000.0, view.max_x / 1000.0, view.max_y / 1000.0])),
        ("metresPerPixel", Json::num((view.mpp() * 10.0).round() / 10.0)),
        ("labels", Json::num(labels as f64)),
        ("labelsDropped", Json::num(dropped as f64)),
    ]);
    let mut info = info;
    if fast {
        info.put("draft", Json::num(step.round()));
    }
    Ok((png, info))
}

type Rgb = [f64; 3];

fn biome_color(b: Biome) -> Rgb {
    match b {
        Biome::Meadow => [0.56, 0.68, 0.34],
        Biome::Polder => [0.46, 0.66, 0.30],
        Biome::Dunes => [0.86, 0.80, 0.58],
        Biome::Marsh => [0.47, 0.55, 0.38],
        Biome::Fields => [0.62, 0.66, 0.36],
        Biome::Heath => [0.55, 0.47, 0.45],
        Biome::Vineyard => [0.62, 0.58, 0.36],
        Biome::Forest => [0.30, 0.46, 0.25],
        Biome::Alpine => [0.58, 0.62, 0.42],
    }
}

fn mix(a: Rgb, b: Rgb, t: f64) -> Rgb {
    [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]
}

fn smooth(a: f64, b: f64, x: f64) -> f64 {
    let t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

fn ground(p: &Preview, view: &View, canvas: &mut Canvas) {
    let (w, mpp) = (view.width, view.mpp());
    let (sea, shallow, water) = ([0.20, 0.45, 0.62], [0.36, 0.62, 0.72], [0.26, 0.56, 0.72]);
    let (rock, snow, woods) = ([0.55, 0.53, 0.50], [0.95, 0.96, 0.97], [0.22, 0.38, 0.20]);
    let dyke = [0.33, 0.45, 0.22];
    let l = [-0.6f64, 0.55, 0.6];
    let ln = (l[0] * l[0] + l[1] * l[1] + l[2] * l[2]).sqrt();
    let light = [l[0] / ln, l[1] / ln, l[2] / ln];
    let tint = crate::render_climate::Tint::new(&p.design);
    canvas.pixels.par_chunks_mut(w).enumerate().for_each(|(row, line)| {
        // Row 0 is the image's top.
        let y = view.max_y - (row as f64 + 0.5) * mpp;
        for (column, out) in line.iter_mut().enumerate() {
            let x = view.min_x + (column as f64 + 0.5) * mpp;
            let g = crate::render_shore::drawn(p, x, y);
            let c = match p.water_level(x, y) {
                Some(level) if level >= g - 0.05 && g > SEA_LEVEL - 0.5 => water,
                _ if g < SEA_LEVEL => mix(shallow, sea, (-g / 25.0).min(1.0)),
                // A dyke's crest, as a darker band beside its water.
                _ if p.land.crest_at(x, y).is_some() => dyke,
                _ => {
                    let (biome, forest) = p.cover(x, y);
                    let mut c = biome_color(biome);
                    if let Some(t) = &tint {
                        c = t.at(c, biome, x, y);
                    }
                    c = mix(c, woods, forest.min(1.0) * 0.6);
                    c = mix(c, rock, smooth(900.0, 1150.0, g) * 0.7);
                    c = mix(c, snow, smooth(1200.0, 1350.0, g));
                    // Relief reads at every zoom: slopes measured over a wider step, exaggerated when zoomed out.
                    let step = mpp.max(15.0) * 1.5;
                    let ez = (mpp / 8.0).clamp(1.0, 4.0);
                    let gx = (crate::render_shore::drawn(p, x + step, y) - crate::render_shore::drawn(p, x - step, y)) * ez / (2.0 * step);
                    let gy = (crate::render_shore::drawn(p, x, y + step) - crate::render_shore::drawn(p, x, y - step)) * ez / (2.0 * step);
                    let n = [-gx, 1.0, -gy];
                    let len = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
                    let shade = 0f64.max((n[0] * light[0] + n[1] * light[1] + n[2] * light[2]) / len);
                    let mut k = 0.35 + 0.85 * shade;
                    c = mix(c, [0.93, 0.90, 0.82], smooth(150.0, 1100.0, g) * 0.22);
                    // Contours every 100 m, stronger every 500 m.
                    let (ex, ey) = (crate::render_shore::drawn(p, x + mpp, y), crate::render_shore::drawn(p, x, y + mpp));
                    let band = |h: f64, m: f64| (h / m).floor();
                    if g > 3.0 && (band(g, 500.0) != band(ex, 500.0) || band(g, 500.0) != band(ey, 500.0)) {
                        k *= 0.62;
                    } else if g > 3.0 && (band(g, 100.0) != band(ex, 100.0) || band(g, 100.0) != band(ey, 100.0)) {
                        k *= 0.82;
                    }
                    [c[0] * k, c[1] * k, c[2] * k]
                }
            };
            *out = c;
        }
    });
}

/// A dark line wherever the ground crosses a multiple of `step` metres, every fifth darker.
fn contours(p: &Preview, view: &View, step: f64, canvas: &mut Canvas) {
    let (w, mpp) = (view.width, view.mpp());
    canvas.pixels.par_chunks_mut(w).enumerate().for_each(|(row, line)| {
        let y = view.max_y - (row as f64 + 0.5) * mpp;
        for (column, out) in line.iter_mut().enumerate() {
            let x = view.min_x + (column as f64 + 0.5) * mpp;
            let g = crate::render_shore::drawn(p, x, y);
            if g < SEA_LEVEL {
                continue;
            }
            let band = (g / step).floor();
            let crosses = [(mpp, 0.0), (0.0, mpp)].iter().find_map(|&(dx, dy)| {
                let n = (crate::render_shore::drawn(p, x + dx, y + dy) / step).floor();
                (n != band).then_some(n.max(band))
            });
            if let Some(n) = crosses {
                let k = if (n as i64).rem_euclid(5) == 0 { 0.35 } else { 0.65 };
                *out = [out[0] * k, out[1] * k, out[2] * k];
            }
        }
    });
}

fn road_style(c: RoadClass) -> (Rgba, f64) {
    match c {
        RoadClass::Boulevard | RoadClass::Main | RoadClass::Gate => ([0.25, 0.25, 0.27, 1.0], 2.4),
        RoadClass::Country | RoadClass::Polder => ([0.35, 0.33, 0.30, 1.0], 2.0),
        RoadClass::Lane => ([0.40, 0.30, 0.18, 1.0], 1.4),
        RoadClass::Pass => ([0.55, 0.24, 0.16, 1.0], 2.0),
        RoadClass::Coast => ([0.20, 0.30, 0.45, 1.0], 2.0),
        RoadClass::Dyke => ([0.30, 0.45, 0.22, 1.0], 1.6),
        RoadClass::Doubletrack | RoadClass::NarrowTrack => ([0.55, 0.45, 0.30, 1.0], 1.2),
    }
}

/// Each river's structures as bars across it, and with `levels` each point's water level.
fn rivers(p: &Preview, view: &View, levels: bool, c: &mut Canvas) {
    let scale = 1f64.max(view.width as f64 / 900.0);
    for w in &p.land.waters {
        let pts = &w.line.points;
        for s in &w.extras.structures {
            let k = (s.at.floor() as usize).min(pts.len().saturating_sub(2));
            let t = s.at - k as f64;
            let (x, y) = (pts[k].x + (pts[k + 1].x - pts[k].x) * t, pts[k].y + (pts[k + 1].y - pts[k].y) * t);
            let (tx, ty) = w.tangent(k);
            let half = w.width(k, t) / 2.0 + 6.0;
            let (a, b) = (view.pixel(x - ty * half, y + tx * half), view.pixel(x + ty * half, y - tx * half));
            c.stroke(&[a, b], 2.5 * scale, [0.15, 0.13, 0.12, 1.0], None, false);
        }
        if levels {
            for (q, level) in pts.iter().zip(&w.levels) {
                let (x, y) = view.pixel(q.x, q.y);
                c.disc(x, y, 2.0 * scale, [0.1, 0.25, 0.45, 1.0]);
                c.label(&format!("{level:.1}"), x + 4.0 * scale, y - 4.0 * scale, 9.0 * scale, [0.05, 0.15, 0.35, 1.0]);
            }
        }
    }
}

const LIT: Rgba = [0.95, 0.35, 0.1, 1.0];

/// Draws roads, landmarks and junctions; answers the labels drawn and those dropped for overlapping.
fn overlay(p: &Preview, view: &View, highlight: Option<&str>, c: &mut Canvas) -> (usize, usize) {
    let scale = 1f64.max(view.width as f64 / 900.0);
    let px = |q: (f64, f64)| view.pixel(q.0, q.1);
    // Regions, faintly.
    for region in p.regions().iter().filter(|r| r.len() > 2) {
        let pts: Vec<_> = region.iter().map(|q| px(*q)).collect();
        c.stroke(&pts, 0.8 * scale, [0.0, 0.0, 0.0, 0.25], Some((4.0 * scale, 3.0 * scale)), true);
    }
    // Bridges out to the climb islands.
    for (from, to) in p.bridges() {
        c.stroke(&[px(from), px(to)], 1.6 * scale, [0.95, 0.95, 0.92, 0.9], None, false);
    }
    let route = highlight.and_then(|id| p.profile_route(id, SPACING));
    for road in &p.roads {
        let (color, width) = road_style(road.road_class);
        let lit = Some(road.name.as_str()) == highlight;
        // Zoomed in, roads take their own width.
        let w = ((if lit { width * 1.8 } else { width }) * scale).max(road.half_width * 2.0 / view.mpp());
        let pts: Vec<_> = road.samples.iter().map(|s| px((s.x, s.y))).collect();
        c.stroke(&pts, w, if lit { LIT } else { color }, None, false);
        // Gravel stretches: a pale casing with brown dashes, so unpaved reads apart from asphalt.
        if !lit {
            let mut along = vec![0.0f64];
            for s in road.samples.windows(2) {
                along.push(along.last().unwrap() + ((s[1].x - s[0].x).powi(2) + (s[1].y - s[0].y).powi(2)).sqrt() * 1000.0);
            }
            for st in road.surfaces.iter().filter(|st| st.surface == world::surface::RoadSurface::Gravel) {
                let (total, metres) = (along.last().copied().unwrap_or(1.0).max(1e-9), ((road.samples.len().max(2) - 1) as f64 * SPACING).max(1.0));
                let (f0, f1) = (st.start_m / metres, st.end_m / metres);
                let seg: Vec<_> = pts.iter().zip(&along).filter(|(_, d)| **d / total >= f0 - 0.002 && **d / total <= f1 + 0.002).map(|(q, _)| *q).collect();
                if seg.len() > 1 {
                    c.stroke(&seg, w + 1.2 * scale, [0.97, 0.93, 0.80, 1.0], None, false);
                    c.stroke(&seg, w * 0.9, [0.55, 0.36, 0.16, 1.0], Some((4.0 * scale, 2.5 * scale)), false);
                }
            }
        }
        if view.mpp() < 12.0 {
            // Its drawn corners, as handles.
            for q in p.corners(&road.name) {
                let (x, y) = px(q);
                c.disc(x, y, 2.0 * scale, [1.0, 1.0, 1.0, 0.9]);
            }
        }
    }
    if let Some(route) = route {
        let pts: Vec<_> = route.iter().map(|q| px((q.x, q.y))).collect();
        c.stroke(&pts, 3.5 * scale, LIT, None, false);
    }
    // Labels by priority, none over another: towns, then landmarks (zoomed in), then other junctions (closer still).
    let mut labels: Vec<(u8, String, f64, f64, f64, Rgba)> = Vec::new();
    for mark in p.landmarks() {
        let (x, y) = px((mark.x, mark.y));
        let r = 3.0 * scale;
        let color = if mark.kind == "boat" { [1.0, 1.0, 1.0, 1.0] } else { [0.75, 0.15, 0.2, 1.0] };
        c.square(x, y, r, color);
        if view.mpp() < 8.0 {
            labels.push((1, mark.name.clone(), x + r + 2.0, y - r, 9.0 * scale, [0.45, 0.05, 0.1, 1.0]));
        }
    }
    for j in &p.junctions {
        let (x, y) = px((j.x, j.y));
        let town = p.has_town(&j.id);
        let r = if town { 4.0 } else { 2.5 } * scale;
        c.disc(x, y, r + 1.0, [1.0, 1.0, 1.0, 1.0]);
        c.disc(x, y, r, [0.1, 0.1, 0.12, 1.0]);
        if town || view.mpp() <= 6.0 {
            labels.push((if town { 0 } else { 2 }, j.name.clone(), x + r + 3.0, y + 2.0, if town { 11.0 } else { 9.0 } * scale, [0.05, 0.05, 0.08, 1.0]));
        }
    }
    labels.sort_by_key(|l| l.0);
    let mut taken: Vec<[f64; 4]> = vec![];
    let mut dropped = 0;
    for (_, name, lx, ly, size, color) in labels {
        let rect = [lx, ly - size, lx + name.chars().count() as f64 * size * 0.56, ly + size * 0.25];
        if taken.iter().any(|t| rect[0] < t[2] && t[0] < rect[2] && rect[1] < t[3] && t[1] < rect[3]) {
            dropped += 1;
            continue;
        }
        taken.push(rect);
        c.label(&name, lx, ly, size, color);
    }
    (taken.len(), dropped)
}
