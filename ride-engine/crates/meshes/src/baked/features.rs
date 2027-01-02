//! What a baked level keeps of the world besides its tiles (spec/composites/island-level.md): the towns, landmarks,
//! climb islands' bridges and glaciers (`places.json`), the rivers and lakes (`water.json`) and the land cover picture,
//! written from the generator by a bake and read back as the world's own types.

use crate::World;
use level::places::{ClimbIsland, Lake, Landmark, River, Town};
use level::{LandCover, PlacesFile, WaterFile};
use world::climb_island::Placement;
use world::design::{BridgeKind, TownKind};
use world::landmarks::LandmarkKind;
use world::towns;

/// The places as the generator laid them.
pub fn places_file(w: &World) -> PlacesFile {
    PlacesFile {
        towns: w.map.towns.iter().map(|t| Town { junction: t.junction.clone(), kind: t.kind.name().into(), style: (t.style != Default::default()).then(|| t.style.name().into()) }).collect(),
        landmarks: w
            .landmarks()
            .iter()
            .map(|m| Landmark {
                kind: m.kind.name().into(),
                name: m.name.clone(),
                x: m.x,
                y: m.y,
                heading: m.heading,
                span_m: m.span_m,
                metres_to_go: m.metres_to_go,
                grade: m.grade,
            })
            .collect(),
        // Bridged or moored behind Summit Isle's gates, in the world's order; imported islands aren't the level's.
        climbs: w
            .map
            .islands
            .iter()
            .filter(|i| !i.climb.is_imported)
            .map(|i| i.placement.clone())
            .map(|p| ClimbIsland {
                id: p.id,
                bridgehead: p.bridgehead,
                bridge: p.bridge.name().into(),
                bridge_name: p.bridge_name,
                foot: [p.foot.0, p.foot.1],
                heading: p.heading,
                foot_elevation_m: p.foot_elevation_m,
            })
            .collect(),
        glaciers: crate::glaciers::tongues(w).iter().cloned().collect(),
    }
}

pub fn towns(p: &PlacesFile) -> Result<Vec<towns::Town>, String> {
    p.towns
        .iter()
        .map(|t| Ok(towns::Town { junction: t.junction.clone(), kind: TownKind::named(&t.kind).ok_or(format!("no town kind {}", t.kind))?, style: t.style.as_deref().map_or(Ok(Default::default()), |s| world::design::TownStyle::named(s).ok_or(format!("no town style {s}")))? }))
        .collect()
}

pub fn landmarks(p: &PlacesFile) -> Vec<world::landmarks::Landmark> {
    p.landmarks
        .iter()
        .filter_map(|m| {
            Some(world::landmarks::Landmark {
                kind: LandmarkKind::named(&m.kind)?,
                name: m.name.clone(),
                x: m.x,
                y: m.y,
                heading: m.heading,
                span_m: m.span_m,
                metres_to_go: m.metres_to_go,
                grade: m.grade,
            })
        })
        .collect()
}

/// The climb islands as the world laid them: bridged, or moored behind Summit Isle's gates.
pub fn climb_placements(p: &PlacesFile) -> Result<Vec<Placement>, String> {
    p.climbs
        .iter()
        .map(|c| {
            Ok(Placement {
                id: c.id.clone(),
                bridgehead: c.bridgehead.clone(),
                bridge: BridgeKind::named(&c.bridge).ok_or(format!("no bridge kind {}", c.bridge))?,
                bridge_name: c.bridge_name.clone(),
                foot: (c.foot[0], c.foot[1]),
                heading: c.heading,
                foot_elevation_m: c.foot_elevation_m,
                fades_behind: true,
            })
        })
        .collect()
}

/// The design's rivers and lakes, as written.
pub fn water_file(w: &World) -> WaterFile {
    let design = &w.map.land().design;
    WaterFile { rivers: design.rivers.iter().map(river_row).collect(), lakes: design.lakes.iter().map(lake_row).collect() }
}

fn river_row(r: &world::design::River) -> River {
    let e = &r.extras;
    River {
        name: r.name.clone(),
        canal: r.canal,
        valley: r.valley.clone(),
        line: r.line.clone(),
        banks: e.banks.map(|b| level::places::Banks {
            freeboard: b.freeboard,
            crest: b.crest,
            slope: b.slope,
            inner: b.inner,
            sides: b.sides.name().into(),
        }),
        flow: e.flow,
        structures: e
            .structures
            .iter()
            .map(|s| level::places::Structure { at: s.at, kind: s.kind.name().into(), name: s.name.clone(), chamber: s.chamber })
            .collect(),
    }
}

fn lake_row(l: &world::design::Lake) -> Lake {
    Lake { name: l.name.clone(), level: l.level, polygon: l.polygon.clone(), outflow: l.outflow.clone(), natural: l.natural }
}

pub fn rivers(f: &WaterFile) -> Vec<world::design::River> {
    use world::river::{Banks, RiverExtras, Sides, Structure, StructureKind};
    f.rivers
        .iter()
        .map(|r| world::design::River {
            name: r.name.clone(),
            canal: r.canal,
            valley: r.valley.clone(),
            line: r.line.clone(),
            extras: RiverExtras {
                banks: r.banks.as_ref().map(|b| Banks {
                    freeboard: b.freeboard,
                    crest: b.crest,
                    slope: b.slope,
                    inner: b.inner,
                    sides: Sides::named(&b.sides).unwrap_or(Sides::Both),
                }),
                flow: r.flow,
                structures: r
                    .structures
                    .iter()
                    .filter_map(|s| {
                        let kind = StructureKind::named(&s.kind)?;
                        Some(Structure { at: s.at, kind, name: s.name.clone(), chamber: s.chamber })
                    })
                    .collect(),
            },
        })
        .collect()
}

pub fn lakes(f: &WaterFile) -> Vec<world::design::Lake> {
    f.lakes
        .iter()
        .map(|l| world::design::Lake { name: l.name.clone(), level: l.level, polygon: l.polygon.clone(), outflow: l.outflow.clone(), natural: l.natural })
        .collect()
}

/// The land cover picture as the generator painted it.
pub fn land_cover_file(w: &World) -> LandCover {
    let p = crate::land_cover::aeolia(w);
    LandCover { min_x: p.min_x, min_y: p.min_y, step: p.step, width: p.width, height: p.height, texels: p.texels.clone(), shore: p.shore.clone() }
}
