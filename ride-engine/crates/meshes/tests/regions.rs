//! Each of Aeolia's regions grows its own scenery in its own pattern, and the land cover Zephyr World paints its
//! ground from carries each region where that scenery grows (Swift `RegionSceneryTests`, `LandCoverTests`).

mod common;

use common::*;
use meshes::land_cover;
use meshes::link::{self, Message};
use meshes::scenery::{SceneryInstance, SceneryKind as K};
use meshes::TileKey;
use std::collections::{BTreeSet, HashMap};
use world::design::Biome;
use world::landmarks::LandmarkKind;
use world::route::SPACING;
use world::surface::RoadSurface;

/// The near tiles in a 768 m square round a point, kilometres as the design gives them.
fn around(km: (f64, f64)) -> Vec<SceneryInstance> {
    let (cx, cy) = ((km.0 * 1000.0 / 256.0).floor() as i64, (km.1 * 1000.0 / 256.0).floor() as i64);
    scatter_all((cx - 1..=cx + 1).flat_map(|x| (cy - 1..=cy + 1).map(move |y| TileKey::new(0, x, y))))
}

fn count(items: &[SceneryInstance], f: impl Fn(&SceneryInstance) -> bool) -> usize {
    items.iter().filter(|i| f(i)).count()
}

/// The middle of Saltmarsh Lane's boardwalk.
fn boardwalk_middle() -> (f64, f64) {
    let road = road("Saltmarsh Lane");
    let deck = road.surfaces.iter().find(|s| s.surface == RoadSurface::Boardwalk).expect("a boardwalk");
    let mid = road.samples[((deck.start_m + deck.end_m) / 2.0 / SPACING) as usize];
    (mid.x, mid.y)
}

#[test]
fn each_region_grows_its_own() {
    let vines = around((4.5, -5.5));
    assert!(count(&vines, |i| i.kind == K::VineBlock) > 100, "vine rows across the Vineyards");
    let dunes = around((-6.5, 7.6));
    assert!(count(&dunes, |i| i.kind == K::Tussock && i.variant == 1) > 200, "marram on the dunes");
    let heath = around((0.5, 4.6));
    let shrubs = count(&heath, |i| i.kind == K::Shrub);
    assert!(shrubs > 100, "heather and gorse on the Ridgeway");
    assert!(count(&heath, |i| i.kind == K::Broadleaf) < shrubs / 5, "open heath, few trees");
}

#[test]
fn the_saltmarsh_has_reeds_pools_and_marsh_grass() {
    let (x, y) = boardwalk_middle();
    let marsh = around((x / 1000.0, y / 1000.0));
    assert!(count(&marsh, |i| i.kind == K::Tussock && i.variant == 0) > 100, "reed beds");
    assert!(count(&marsh, |i| i.kind == K::Tussock && i.variant == 1) > 100, "marsh grass");
    assert!(marsh.iter().any(|i| i.kind == K::Pool), "pools of open water");
}

#[test]
fn the_downs_are_hedged_in_fields() {
    let downs = around((-3.5, 0.5));
    let hedges: Vec<_> = downs.iter().filter(|i| i.kind == K::Shrub).collect();
    assert!(hedges.len() > 150, "{} hedge shrubs", hedges.len());
    // Hedges line the field edges: most shrubs stand in a few long rows, not scattered.
    let mut rows: HashMap<i64, usize> = HashMap::new();
    for h in &hedges {
        *rows.entry((h.transform.cols[3].x as f64 / 5.0).round() as i64).or_default() += 1;
    }
    let lined: usize = rows.values().filter(|&&n| n >= 8).sum();
    assert!(lined as f64 > hedges.len() as f64 * 0.3, "{lined} of {} in rows", hedges.len());
}

#[test]
fn vines_stand_in_rows_on_posts_and_wires() {
    let block = meshes::models::region::vine_block();
    // Two posts and two wires a row, a stem and an arm per vine, and a head of leaf cards on each of the 32 vines.
    assert_eq!(block.iron.triangle_count(), 4 * 2 * 12);
    assert!(block.leaves.triangle_count() >= 32 * 4 * 6, "{} leaf triangles", block.leaves.triangle_count());
    let lowest = block.leaves.positions.iter().map(|p| p.y).fold(f32::INFINITY, f32::min);
    assert!(lowest > 0.4, "the stems stand bare under the leaves");
    // The rows fall on the world's 1.25 m lines, so the terrain's alleys run between them.
    let rows: BTreeSet<i64> =
        block.trunk.positions.iter().filter(|p| p.y > 1.5).map(|p| ((p.z + 1.25) / 2.5).round() as i64).collect();
    assert_eq!(rows.len(), 4);
}

#[test]
fn each_region_paints_its_ground() {
    let cover = land_cover::aeolia(world());
    assert!(cover.weight(Biome::Vineyard, 4500.0, -5500.0) > 0.6, "soil between the vines");
    assert!(cover.weight(Biome::Dunes, -6500.0, 7600.0) > 0.6, "sand on the dunes");
    assert!(cover.weight(Biome::Heath, 500.0, 4600.0) > 0.6, "heather on the Ridgeway");
    let (x, y) = boardwalk_middle();
    assert!(cover.weight(Biome::Marsh, x, y) > 0.6, "peat and reed round the boardwalk");
    assert!(cover.weight(Biome::Dunes, -3500.0, 500.0) < 0.1, "the Downs stay grass");
}

#[test]
fn it_goes_over_the_link_whole() {
    let cover = land_cover::aeolia(world());
    let message = link::land_cover(&cover);
    assert_eq!(message[0], Message::LandCover as u8);
    assert_eq!(message.len(), 5 + 20 + cover.width * cover.height * 8);
}

#[test]
fn the_sea_cliffs_are_marked_for_rock() {
    let cover = land_cover::aeolia(world());
    let marks = world().landmarks();
    let light = marks.iter().find(|m| m.kind == LandmarkKind::Lighthouse).expect("a lighthouse");
    assert!(cover.sea_cliff(light.x, light.y - 50.0) > 0.8, "the cliff under the lighthouse");
    assert_eq!(cover.sea_cliff(-10_900.0, -5600.0), 0.0, "the polder's dyke is no cliff");
    assert_eq!(cover.sea_cliff(0.0, -2500.0), 0.0, "Market Square is inland");
}

#[test]
fn the_stillmeres_shore_is_marked_along_lakeside_road() {
    let cover = land_cover::aeolia(world());
    let road = road("Lakeside Road");
    let middle = road.samples[road.samples.len() / 2];
    assert!(cover.lakeshore(middle.x, middle.y) > 0.9, "the road runs on the open shore");
    assert_eq!(cover.lakeshore(0.0, -2500.0), 0.0, "Market Square is nowhere near it");
}
