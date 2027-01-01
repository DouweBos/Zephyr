//! Landmarks stand in the far tiles as well as the near ones, so a rider sees them from kilometres off.
mod common;
use common::world;
use meshes::scenery::TileScenery;
use meshes::{tiles, TileKey};
use world::landmarks::LandmarkKind;

#[test]
fn a_far_tile_carries_the_landmarks_its_near_tiles_place() {
    let w = world();
    let marks: Vec<_> = w.landmarks().iter().filter(|m| matches!(m.kind, LandmarkKind::Lighthouse | LandmarkKind::Windmill | LandmarkKind::Belfry)).cloned().collect();
    assert!(!marks.is_empty());
    for mark in marks.iter().take(6) {
        let near = TileKey::new(1, (mark.x / 256.0).floor() as i64, (mark.y / 256.0).floor() as i64);
        let far = TileKey::new(2, (mark.x / 1024.0).floor() as i64, (mark.y / 1024.0).floor() as i64);
        let wanted: Vec<_> = tiles::placed(near, w).instances.into_iter().filter(|i| tiles::is_landmark(i.kind, i.variant)).collect();
        let mut skyline = TileScenery::default();
        tiles::skyline(far, w, &mut skyline);
        for i in &wanted {
            assert!(skyline.instances.contains(i), "{:?} at {:?} missing from the far tile {far:?}", i.kind, i.transform.cols[3]);
        }
        assert!(!wanted.is_empty(), "{:?} placed nowhere near", mark.kind);
    }
}

#[test]
fn banners_and_boards_stay_in_the_near_tiles() {
    use meshes::scenery::SceneryKind::*;
    for kind in [SprintBanner, ClimbBanner, SegmentBoard, KmMarker, House, Broadleaf, Rock] {
        assert!(!tiles::is_landmark(kind, 0), "{kind:?}");
    }
    assert!(tiles::is_landmark(Windmill, 0) && tiles::is_landmark(Lighthouse, 0) && tiles::is_landmark(ClimbFeature, 0));
    assert!(!tiles::is_landmark(ClimbFeature, 1), "a climb's terrace is no landmark");
}
