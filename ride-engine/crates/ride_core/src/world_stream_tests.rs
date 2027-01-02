use super::*;
use std::path::PathBuf;

fn source() -> WorldSource {
    let res = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    WorldSource { design: res.join("Aeolia/aeolia.json"), climbs: res.join("Climbs"), islands: vec![], level: None, streamed: None }
}

#[test]
fn tiles_ahead_stay_inside_the_near_ring() {
    let w = source().world().unwrap();
    let wanted = TileKey::wanted_ahead(&w, 100.0, -3600.0, (100.0 + 900.0, -3600.0));
    let plain = TileKey::wanted(&w, 100.0, -3600.0);
    let near = |set: &BTreeSet<TileKey>| set.iter().filter(|k| k.level == 0).count();
    assert!(near(&wanted) > near(&plain));
    // Each tile ahead takes the place of the level 1 tile over the same ground, never doubling it.
    for key in wanted.iter().filter(|k| k.level == 0) {
        assert!(!wanted.contains(&TileKey::new(1, key.x, key.y)));
    }
    assert_eq!(TileKey::wanted_ahead(&w, 100.0, -3600.0, (100.0, -3600.0)), plain);
}

#[test]
fn a_tile_left_behind_stays_until_its_ground_is_covered() {
    // Down the Downs Road towards Windmill Corner, one near tile on: the level 1 tile there gives way to level 0.
    let w = source().world().unwrap();
    let (before, after) = (TileKey::wanted(&w, -5900.0, 2750.0), TileKey::wanted(&w, -5900.0 - 256.0, 2750.0));
    let leaving: Vec<TileKey> = before.difference(&after).copied().collect();
    assert!(leaving.iter().any(|k| k.level == 1));
    let delivered: HashSet<TileKey> = before.iter().copied().collect();
    for key in leaving.iter().filter(|k| after.iter().any(|a| a.overlaps(k))) {
        assert!(!key.can_drop(&after, &delivered), "{key:?} would leave a hole");
    }
    let all: HashSet<TileKey> = before.union(&after).copied().collect();
    assert!(leaving.iter().all(|k| k.can_drop(&after, &all)));
    assert!(!after.iter().any(|k| k.can_drop(&after, &all)));
}

#[test]
fn speed_is_smoothed_and_a_jump_is_not_speed() {
    let mut stream = WorldStream::new(WorldSource::default());
    let t0 = Instant::now();
    for k in 0..120 {
        stream.track(400.0 * k as f64 / 60.0, -3600.0, t0 + Duration::from_secs_f64(k as f64 / 60.0));
    }
    assert!((stream.velocity.0 - 400.0).abs() < 40.0 && stream.velocity.1.abs() < 1.0, "{:?}", stream.velocity);
    stream.track(20_000.0, -3600.0, t0 + Duration::from_secs_f64(121.0 / 60.0));
    assert_eq!(stream.velocity, (0.0, 0.0));
}

#[test]
fn a_design_that_isnt_there_says_so() {
    let mut stream = WorldStream::new(WorldSource { design: "/nowhere/aeolia.json".into(), ..source() });
    let started = Instant::now();
    while stream.error.is_none() && started.elapsed() < Duration::from_secs(10) {
        stream.update(Some((0.0, 0.0)), Duration::ZERO, &mut |_| {});
        std::thread::sleep(Duration::from_millis(5));
    }
    assert!(stream.error.as_deref().is_some_and(|e| e.contains("/nowhere")), "{:?}", stream.error);
}

/// How far ahead along the way level 0's ground is in, at worst, riding `speed` m/s east from (x, y) for `seconds`
/// of 60 Hz frames, the stream given the app's 4 ms a frame.
fn ready_ahead(speed: f64, seconds: f64) -> f64 {
    let mut src = source();
    src.level = Some(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../world/level/aeolia"));
    let mut stream = WorldStream::new(src);
    let (x0, y) = (-2000.0, -3600.0);
    let started = Instant::now();
    // The first view, as the loading card waits for it.
    while stream.progress() < 1.0 && started.elapsed() < Duration::from_secs(120) {
        stream.update(Some((x0, y)), Duration::from_millis(12), &mut |_| {});
        std::thread::sleep(Duration::from_millis(16));
    }
    let mut worst = f64::INFINITY;
    let frames = (seconds * 60.0) as usize;
    for k in 0..frames {
        let frame = Instant::now();
        let x = x0 + speed * k as f64 / 60.0;
        stream.update(Some((x, y)), Duration::from_millis(4), &mut |_| {});
        let ahead = (0..200).map(|s| s as f64 * 4.0).find(|d| !stream.sent.contains(&TileKey::new(0, ((x + d) / 256.0).floor() as i64, (y / 256.0).floor() as i64))).unwrap_or(800.0);
        worst = worst.min(ahead);
        std::thread::sleep(Duration::from_secs_f64(1.0 / 60.0).saturating_sub(frame.elapsed()));
    }
    worst
}

#[test]
#[ignore = "measures the stream against the clock: cargo test -p ride_core --release ready_ahead -- --ignored --nocapture"]
fn level_zero_is_in_well_ahead_at_riding_and_test_speeds() {
    for speed in [10.0, 150.0] {
        let worst = ready_ahead(speed, 8.0);
        println!("{speed} m/s: level 0 in at least {worst} m ahead");
        assert!(worst >= 200.0, "{speed} m/s: only {worst} m");
    }
}

#[test]
fn the_level_alone_holds_every_tile_wanted_on_summit_isle() {
    // A tile the level doesn't hold can't be built from it alone: the stream's builders would fail on it.
    let mut src = source();
    src.level = Some(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../world/level/aeolia"));
    let w = src.world().unwrap();
    let level = w.level.as_ref().expect("built from the level");
    for j in w.map.junctions.iter().filter(|j| j.id.starts_with("gate-") || j.id == "summit-isle" || j.id == "gate-plaza") {
        let missing: Vec<_> = TileKey::wanted(&w, j.x, j.y).into_iter().filter(|k| !level.covers(*k)).collect();
        assert!(missing.is_empty(), "{}: the level lacks {missing:?}", j.id);
    }
}

#[test]
fn a_shorter_draw_distance_leads_less_far_ahead() {
    let (full, saver) = (super::lead((10.0, 0.0), None, 1.0), super::lead((10.0, 0.0), None, 0.6));
    assert_eq!(full, meshes::TileKey::lead((10.0, 0.0), None));
    assert!((saver.0 - full.0 * 0.6).abs() < 1e-9 && saver.1 == 0.0, "{saver:?}");
}
