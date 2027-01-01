use super::*;
use ride_core::meshes::{link, tiles::TileGeometry};

/// A built tile's message, empty but for its key.
fn built(key: TileKey) -> Vec<u8> {
    link::tile(&TileGeometry { key: Some(key), ..Default::default() })
}

/// Builds every job `plan` hands out at once, as the workers would, and applies them all.
fn deliver(stream: &mut WebStream, jobs: &[TileKey]) {
    for &key in jobs {
        stream.arrived(built(key));
    }
    stream.apply(f64::INFINITY, &|| 0.0, &mut |_| {});
}

#[test]
fn jobs_go_out_nearest_level_first_up_to_the_free_workers_and_never_twice() {
    let mut stream = WebStream::new(Sight::default());
    let first = stream.plan((100.0, 100.0), 0.0, 4, &mut |_| {});
    assert_eq!(first.len(), 4);
    assert!(first.iter().all(|k| k.level == 0), "{first:?}");
    // The tile under the camera comes first.
    assert_eq!(first[0], TileKey::new(0, 0, 0));
    let second = stream.plan((100.0, 100.0), 0.1, 1000, &mut |_| {});
    assert!(second.iter().all(|k| !first.contains(k)));
    assert_eq!(stream.progress(), 0.0);
    deliver(&mut stream, &[first, second].concat());
    assert_eq!(stream.plan((100.0, 100.0), 0.2, 100, &mut |_| {}), vec![]);
    assert_eq!(stream.progress(), 1.0);
}

#[test]
fn a_tile_no_longer_wanted_is_dropped_unapplied_and_a_failed_one_asked_for_again() {
    let mut stream = WebStream::new(Sight::default());
    let jobs = stream.plan((100.0, 100.0), 0.0, 100, &mut |_| {});
    // The camera jumps 20 km away before anything is built.
    let there = stream.plan((20_000.0, 100.0), 0.1, 100, &mut |_| {});
    let mut applied = 0;
    for &key in &jobs {
        stream.arrived(built(key));
    }
    stream.apply(f64::INFINITY, &|| 0.0, &mut |_| applied += 1);
    assert_eq!(applied, 0);
    stream.failed(there[0], "out of memory".into());
    assert_eq!(stream.error.as_deref(), Some("out of memory"));
    assert_eq!(stream.plan((20_000.0, 100.0), 0.2, 1, &mut |_| {}), vec![there[0]]);
}

#[test]
fn the_budget_holds_back_the_rest_for_the_next_frame_after_one_message() {
    let mut stream = WebStream::new(Sight::default());
    let jobs = stream.plan((100.0, 100.0), 0.0, 3, &mut |_| {});
    for &key in &jobs {
        stream.arrived(built(key));
    }
    let mut applied = 0;
    stream.apply(0.0, &|| 1.0, &mut |_| applied += 1);
    assert_eq!(applied, 1);
    stream.apply(f64::INFINITY, &|| 1.0, &mut |_| applied += 1);
    assert_eq!(applied, 3);
}

#[test]
fn tiles_left_behind_go_only_once_their_ground_is_covered() {
    let mut stream = WebStream::new(Sight::default());
    let jobs = stream.plan((100.0, 100.0), 0.0, 1000, &mut |_| {});
    deliver(&mut stream, &jobs);
    // A jump far along: nothing over the old ground is wanted any more, so the old tiles go at once.
    let mut removed = vec![];
    let ahead = stream.plan((100.0, 9000.0), 10.0, 1000, &mut |m| removed.push(m));
    assert!(!removed.is_empty() && !ahead.is_empty());
    // One near tile on: the level 1 tile there gives way to level 0 and stays until that's in.
    let mut stream = WebStream::new(Sight::default());
    let jobs = stream.plan((100.0, 100.0), 0.0, 1000, &mut |_| {});
    deliver(&mut stream, &jobs);
    let mut removed = vec![];
    let next = stream.plan((100.0 + 256.0, 100.0), 10.0, 1000, &mut |m| removed.push(m));
    let level = |m: &zwl::Message| matches!(m, zwl::Message::TileRemove(k) if k.level == 1);
    assert!(!removed.iter().any(level), "{removed:?}");
    deliver(&mut stream, &next);
    let mut removed = vec![];
    stream.plan((100.0 + 256.0, 100.0), 10.1, 1000, &mut |m| removed.push(m));
    assert!(removed.iter().any(level), "{removed:?}");
}

#[test]
fn speed_is_smoothed_and_a_jump_is_not_speed() {
    let mut stream = WebStream::new(Sight::default());
    for k in 0..120 {
        stream.track(400.0 * k as f64 / 60.0, -3600.0, k as f64 / 60.0);
    }
    assert!((stream.velocity.0 - 400.0).abs() < 40.0 && stream.velocity.1.abs() < 1.0, "{:?}", stream.velocity);
    stream.track(20_000.0, -3600.0, 121.0 / 60.0);
    assert_eq!(stream.velocity, (0.0, 0.0));
}

#[test]
fn far_tiles_are_only_the_island_the_camera_is_on_and_the_far_side_of_a_gate_is_wanted_too() {
    // Aeolia's far tile at the origin, a climb island's 40 km north.
    let (aeolia, island) = (TileKey::new(3, 2, 0), TileKey::new(3, 4, 10));
    let sight = Sight { islands: vec![(0, [8_000.0, 40_960.0, 20_000.0, 45_000.0])], far: vec![(aeolia, vec![]), (island, vec![0])] };
    let mut stream = WebStream::new(sight);
    stream.plan((100.0, 100.0), 0.0, 0, &mut |_| {});
    assert!(stream.wanted.contains(&aeolia) && !stream.wanted.contains(&island));
    // Nearing a gate to the island: its far tile is wanted before the cut, its road's too.
    stream.plan_toward((100.0, 100.0), Some((10_000.0, 41_000.0)), 0.1, 0, &mut |_| {});
    assert!(stream.wanted.contains(&aeolia) && stream.wanted.contains(&island) && stream.wanted.contains(&TileKey::new(0, 39, 160)));
    // Through it: the island's alone.
    stream.plan((10_000.0, 41_000.0), 5.0, 0, &mut |_| {});
    assert!(!stream.wanted.contains(&aeolia) && !stream.wanted.contains(&TileKey::new(0, 0, 0)));
}
