//! Summit Isle's Gate Plaza: a lane out to each classic climb's gate, a portal from each gate to its climb's foot, and
//! a run-out past each summit to the return gate whose portal leads back (spec/composites/climb-islands.md).

use crate::climb_island::{lay, ClimbIsland};
use crate::design::HubPlan;
use crate::road::{sample, Junction, Road, RoadClass, ROAD_HALF_WIDTH};
use crate::surface::{RoadSurface, SurfaceStretch};
use crate::route::SPACING;
use std::f64::consts::PI;

/// From the plaza's middle out to a gate.
pub const LANE_M: f64 = 140.0;
/// From a climb's top on to its return gate, past the summit arch.
pub const RUN_OUT_M: f64 = 40.0;
/// A portal counts as this much ridden road, level: the gate itself.
pub const GATE_M: f64 = SPACING;
/// Paving on past where each gate's road ends, no route's, so the ground and grass keep off the threshold riders carry
/// on over: the gate stands half `GATE_M` out on it, and it runs on 15 m past the gate.
pub const SPUR_M: f64 = 2.0 * SPACING;
/// Past the paving a gravel track runs on, bending away, to a viewpoint, so the spur ends somewhere rather than in
/// a field.
pub const TRACK_M: f64 = 3.0 * SPACING;
/// The paving through a gate, either side of it: the same at both ends of a way through (`RoadClass::Gate`) over the
/// gate's 10 m and the road mesh's blend, then tapering into the road beyond.
pub const GATE_PAVED_M: f64 = 20.0;
/// How much the track turns each sample, radians, one way or the other spur by spur.
const TRACK_BEND: f64 = 0.22;

/// A way through a gate: from the gate a rider rides into to the gate they come out of, far away.
#[derive(Clone, Debug, PartialEq)]
pub struct Portal {
    /// Numbered on from the world's roads (`WorldMap::portal`).
    pub id: usize,
    pub name: String,
    pub from: String,
    pub to: String,
}

/// Whether a road is paving on past a gate (`SPUR_M`), which no way on takes.
pub fn is_spur(road: &Road) -> bool {
    road.to.ends_with("-spur") || road.from.ends_with("-spur")
}

pub fn gate(climb: &str) -> String {
    format!("gate-{climb}")
}

pub fn summit_gate(climb: &str) -> String {
    format!("{climb}-summit-gate")
}

/// What the hub adds to a world: the gates' junctions, the lanes and run-outs, and the portals (ids set later).
#[derive(Default)]
pub struct Built {
    pub junctions: Vec<Junction>,
    pub roads: Vec<Road>,
    pub portals: Vec<Portal>,
}

/// Lays the gate's paving over `from_m` to `to_m` of `road`: asphalt at a main road's width, drawn as the gate's
/// (`RoadClass::Gate`), the stretches either side cut back to make room.
pub fn pave_gate(road: &mut Road, from_m: f64, to_m: f64) {
    let (from_m, to_m) = (from_m.max(0.0), to_m.min(road.length_m()));
    let mut out = vec![];
    for s in road.surfaces.drain(..) {
        if s.start_m < from_m {
            out.push(SurfaceStretch { end_m: s.end_m.min(from_m), ..s.clone() });
        }
        if s.end_m > to_m {
            out.push(SurfaceStretch { start_m: s.start_m.max(to_m), ..s });
        }
    }
    let gate = SurfaceStretch { gate: true, ..SurfaceStretch::new(from_m, to_m, RoadSurface::Asphalt, None, ROAD_HALF_WIDTH) };
    out.push(gate);
    out.retain(|s| s.end_m - s.start_m > 1e-6);
    out.sort_by(|a, b| a.start_m.total_cmp(&b.start_m));
    road.surfaces = out;
}

/// The hub's gates for those of its climbs the world has an island and a climb road for, in the hub's order, the
/// lanes spread evenly round the plaza away from the road that arrives there; roads numbered on from `first_id`.
pub fn build(hub: &HubPlan, junctions: &[Junction], roads: &mut [Road], islands: &[ClimbIsland], first_id: usize) -> Built {
    let mut out = Built::default();
    let Some(plaza) = junctions.iter().find(|j| j.id == hub.plaza) else { return out };
    let away = roads
        .iter()
        .find_map(|r| {
            let s = &r.samples;
            let k = s.len().min(4) - 1;
            if r.from == plaza.id {
                Some((s[k].y - s[0].y).atan2(s[k].x - s[0].x))
            } else if r.to == plaza.id {
                let n = s.len() - 1;
                Some((s[n - k].y - s[n].y).atan2(s[n - k].x - s[n].x))
            } else {
                None
            }
        })
        .unwrap_or(PI / 2.0);
    let gated: Vec<(&ClimbIsland, Road)> = hub
        .climbs
        .iter()
        .filter_map(|id| {
            let island = islands.iter().find(|i| &i.id == id)?;
            let climb = roads.iter_mut().find(|r| r.from == island.foot_junction() && r.to == island.top_junction())?;
            // Riders come out of the foot gate onto the plaza gate's paving, which then tapers into the climb.
            pave_gate(climb, 0.0, GATE_PAVED_M);
            Some((island, climb.clone()))
        })
        .collect();
    let count = gated.len();
    let steps = (LANE_M / SPACING).round() as usize;
    let mut spurs: Vec<(String, String, (f64, f64, f64), f64, RoadClass, bool)> = vec![];
    for (k, (island, climb)) in gated.into_iter().enumerate() {
        let angle = away + 2.0 * PI * (k + 1) as f64 / (count + 1) as f64;
        let (dx, dy) = (angle.cos(), angle.sin());
        let gate_id = gate(&island.id);
        let at = |m: f64| sample(plaza.x + dx * m, plaza.y + dy * m, plaza.elevation_m);
        let end = at(LANE_M);
        out.junctions.push(Junction { id: gate_id.clone(), name: format!("{} gate", island.climb.name), x: end.x, y: end.y, elevation_m: end.elevation_m });
        let mut lane = Road::new(
            first_id + out.roads.len(),
            format!("{} Gate Lane", island.climb.name),
            plaza.id.clone(),
            gate_id.clone(),
            (0..=steps).map(|i| at(i as f64 * SPACING)).collect(),
        );
        lay(&mut lane, &[], RoadClass::Boulevard);
        pave_gate(&mut lane, LANE_M - GATE_PAVED_M, LANE_M);
        out.roads.push(lane);
        // Straight on past the top at its height, so the summit arch stands before the return gate.
        let s = &climb.samples;
        let (top, before) = (s[s.len() - 1], s[s.len().saturating_sub(4)]);
        let heading = (top.y - before.y).atan2(top.x - before.x);
        let run = (RUN_OUT_M / SPACING).round() as usize;
        let samples: Vec<_> =
            (0..=run).map(|i| sample(top.x + heading.cos() * i as f64 * SPACING, top.y + heading.sin() * i as f64 * SPACING, top.elevation_m)).collect();
        let last = samples[samples.len() - 1];
        let summit_id = summit_gate(&island.id);
        out.junctions.push(Junction { id: summit_id.clone(), name: format!("{} summit gate", island.climb.name), x: last.x, y: last.y, elevation_m: last.elevation_m });
        let mut run_out = Road::new(first_id + out.roads.len(), format!("{} summit", island.climb.name), island.top_junction(), summit_id.clone(), samples);
        lay(&mut run_out, &[], climb.road_class);
        pave_gate(&mut run_out, RUN_OUT_M - GATE_PAVED_M, RUN_OUT_M);
        out.roads.push(run_out);
        let f = s[0];
        spurs.push((gate_id.clone(), format!("{} Gate", island.climb.name), (end.x, end.y, end.elevation_m), angle, RoadClass::Boulevard, false));
        spurs.push((summit_id.clone(), format!("{} Summit Gate", island.climb.name), (last.x, last.y, last.elevation_m), heading, climb.road_class, false));
        // Square to the climb as it's drawn, as its foot gate stands (`meshes::place::portals`).
        let d = crate::road_curve::dense(s, crate::road_curve::ROUTE_STEPS);
        let foot_heading = (d[0].y - d[2.min(d.len() - 1)].y).atan2(d[0].x - d[2.min(d.len() - 1)].x);
        spurs.push((island.foot_junction(), format!("{} Foot Gate", island.climb.name), (f.x, f.y, f.elevation_m), foot_heading, climb.road_class, true));
        out.portals.push(Portal { id: 0, name: format!("{} gate", island.climb.name), from: gate_id.clone(), to: island.foot_junction() });
        out.portals.push(Portal { id: 0, name: format!("{} return gate", island.climb.name), from: summit_id, to: gate_id });
    }
    // After the lanes and run-outs, so their ids stay put. A foot's spur runs in to it, so the climb is still the only
    // road out of its foot.
    let paved = (SPUR_M / SPACING).round() as usize;
    let run = paved + (TRACK_M / SPACING).round() as usize;
    for (k, (gate, name, (x, y, h), heading, class, inward)) in spurs.into_iter().enumerate() {
        let id = format!("{gate}-spur");
        let bend = if k % 2 == 0 { TRACK_BEND } else { -TRACK_BEND };
        let mut samples = vec![sample(x, y, h)];
        let mut way = heading;
        for i in 1..=run {
            if i > paved {
                way += bend;
            }
            let last = samples[i - 1];
            samples.push(sample(last.x + way.cos() * SPACING, last.y + way.sin() * SPACING, h));
        }
        let far = samples[run];
        out.junctions.push(Junction { id: id.clone(), name: format!("{name} spur"), x: far.x, y: far.y, elevation_m: h });
        let (from, to) = if inward {
            samples.reverse();
            (id, gate)
        } else {
            (gate, id)
        };
        let mut spur = Road::new(first_id + out.roads.len(), format!("{name} Spur"), from, to, samples);
        let track = if inward { (0.0, TRACK_M) } else { (SPUR_M, SPUR_M + TRACK_M) };
        lay(&mut spur, &[SurfaceStretch::new(track.0, track.1, RoadSurface::Gravel, None, class.half_width())], class);
        // Its paving is the gate's, as the way through is on both sides.
        let paving = if inward { (TRACK_M, TRACK_M + SPUR_M) } else { (0.0, SPUR_M) };
        pave_gate(&mut spur, paving.0, paving.1);
        out.roads.push(spur);
    }
    out
}

/// A classic climb as Summit Isle's gates list it (`GET /api/world/climbs`, `ride_engine_climbs` offline).
#[derive(Clone, Debug, PartialEq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Listed {
    #[serde(rename = "segmentID")]
    pub segment_id: String,
    #[serde(rename = "routeID")]
    pub route_id: String,
    pub name: String,
    pub side: String,
    pub country: String,
    pub length_km: f64,
    pub gain_m: f64,
    pub average_pct: f64,
    pub max_pct: f64,
}

/// The classic climbs in the hub's order (the world moors them so), with their published figures.
pub fn listed(islands: &[ClimbIsland]) -> Vec<Listed> {
    islands
        .iter()
        .filter(|i| !i.climb.is_imported)
        .map(|i| {
            let p = &i.climb.published;
            Listed {
                segment_id: i.id.clone(),
                route_id: i.id.clone(),
                name: i.climb.name.clone(),
                side: i.climb.side.clone(),
                country: i.climb.country.clone(),
                length_km: p.length_km,
                gain_m: p.gain_m,
                average_pct: p.average_pct,
                max_pct: p.max_pct,
            }
        })
        .collect()
}
