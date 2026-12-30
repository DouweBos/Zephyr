use super::*;
use std::path::PathBuf;

fn source() -> WorldSource {
    let res = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    WorldSource { design: res.join("Aeolia/aeolia.json"), climbs: res.join("Climbs"), islands: vec![], level: None }
}

#[test]
fn tiles_ahead_stay_inside_the_near_ring() {
    let w = source().world().unwrap();
    let wanted = TileKey::wanted_ahead(&w, 100.0, -3600.0, (100.0 + MAX_LEAD, -3600.0));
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
