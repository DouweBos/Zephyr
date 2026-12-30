//! Stacked switchbacks lie closer together than one zoom-12 terrain pixel, so a road with hairpins also takes the
//! zoom-13 terrain along it: recorded round the first five lacets of the Alpe d'Huez (ZephyrKit's former
//! `HairpinTerrainTests`).
use crate::fixtures::{builder, builder_with, folder, gpx, tile_parts, FixtureTransport};
use std::collections::{BTreeSet, HashMap};
use std::sync::Arc;
use world::climb_data::ClimbData;
use world::import::builder::{hairpins, outbound, terrain_heights};
use world::import::geo::{GeoFrame, MapTile};
use world::import::gpx::GpxTrack;
use world::import::map_features::TerrainSampler;
use world::import::terrain::TerrainTile;

fn bends(track: &GpxTrack) -> usize {
    let line = outbound(track.resampled(10.0, 0.0), track.is_loop()).0;
    let points = hairpins(&line.iter().map(|p| (p.0, p.1)).collect::<Vec<_>>());
    // Neighbouring points of one bend count once.
    points.windows(2).filter(|w| w[1] - w[0] > 3).count() + usize::from(!points.is_empty())
}

fn zooms(t: &FixtureTransport) -> BTreeSet<String> {
    t.requests().iter().filter(|u| u.ends_with(".png")).map(|u| tile_parts(u)[0].to_string()).collect()
}

#[test]
fn hairpins_take_the_finer_terrain_along_the_road() {
    let (lacets, mur) = (gpx("hairpins"), gpx("out-and-back"));
    assert_eq!(bends(&lacets), 5);
    assert_eq!(bends(&mur), 0);

    let (fine, plain) = (Arc::new(FixtureTransport::default()), Arc::new(FixtureTransport::default()));
    let built = builder_with(fine.clone(), None).build(&lacets, None, None, &mut |_| {}).unwrap();
    builder_with(plain.clone(), None).build(&mur, None, None, &mut |_| {}).unwrap();
    assert_eq!(zooms(&fine), ["12", "13"].map(String::from).into());
    assert_eq!(zooms(&plain), ["12"].map(String::from).into());

    // The road's profile through the lacets follows the zoom-14 terrain more closely than zoom 12 alone does.
    let mut coarse = builder();
    coarse.options.hairpin_zoom = coarse.options.terrain_zoom;
    let rough = coarse.build(&lacets, None, None, &mut |_| {}).unwrap();
    let truth = zoom14(lacets.frame());
    let road: Vec<Option<f64>> = built.climb.road.iter().map(|s| truth.height(s.x, s.y)).collect();
    let expected = terrain_heights(&road);
    let error = |c: &ClimbData| c.road.iter().zip(&expected).map(|(s, e)| (s.elevation_m - e).abs()).sum::<f64>() / expected.len() as f64;
    assert_eq!(built.climb.road.len(), rough.climb.road.len());
    assert!(error(&built.climb) < error(&rough.climb) * 0.85, "{} vs {}", error(&built.climb), error(&rough.climb));
    // And the ground under the road with it.
    let ground = |c: &ClimbData| {
        c.road.iter().map(|s| (c.height(s.x, s.y).unwrap_or(0.0) - truth.height(s.x, s.y).unwrap_or(0.0)).abs()).sum::<f64>()
            / c.road.len() as f64
    };
    assert!(ground(&built.climb) < ground(&rough.climb));
}

/// The zoom-14 terrain recorded along the lacets, as the truth the finer profile is held to.
fn zoom14(frame: GeoFrame) -> TerrainSampler {
    let dir = folder().join("tiles/terrarium/14");
    let mut tiles = HashMap::new();
    for x in std::fs::read_dir(&dir).unwrap() {
        let x = x.unwrap();
        let xi: i64 = x.file_name().to_str().unwrap().parse().unwrap();
        for y in std::fs::read_dir(x.path()).unwrap() {
            let y = y.unwrap();
            let yi: i64 = y.file_name().to_str().unwrap().trim_end_matches(".png").parse().unwrap();
            let tile = MapTile::new(14, xi, yi);
            tiles.insert(tile, TerrainTile::new(tile, &std::fs::read(y.path()).unwrap()).unwrap());
        }
    }
    TerrainSampler { frame, tiles, zoom: 14, fine: HashMap::new(), fine_zoom: 14 }
}
