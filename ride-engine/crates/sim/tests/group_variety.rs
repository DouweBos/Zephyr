//! The group scaled to you, varied by seed, coming and going and attacking in free rides, ported from ZephyrKit's
//! `GroupRideVarietyTests`.

mod common;
mod group_rig;

use group_rig::{Rig, route};
use sim::group::{self, GroupRide, MAX_BOTS, MAX_LANE_SPEED, Move, Role};
use sim::surface::{RoadSurface, SegmentKind};
use std::collections::{BTreeMap, BTreeSet};

#[test]
fn the_group_is_drawn_round_your_strength() {
    for (kg, ftp) in [(70.0, 400.0), (78.0, 150.0), (60.0, 240.0)] {
        let g = GroupRide::new(3, kg, ftp, 0.0, true, None);
        let yours = ftp / kg;
        let mut shares: Vec<f64> = g.bots().iter().filter(|b| b.role == Role::Group).map(|b| b.ftp / b.kg / yours).collect();
        shares.sort_by(|a, b| a.partial_cmp(b).unwrap());
        assert!(shares.iter().any(|s| *s > 1.05) && shares.iter().any(|s| *s < 0.95), "{shares:?}");
        assert!((shares[shares.len() / 2] - 1.0).abs() < 0.15, "{shares:?}");
    }
}

#[test]
fn groups_vary_by_seed() {
    let groups: Vec<_> = (1..=20).map(|s| GroupRide::new(s, 72.0, 260.0, 0.0, true, None)).collect();
    let sizes: BTreeSet<_> = groups.iter().map(|g| g.bots().iter().filter(|b| b.role == Role::Group && b.is_on_road).count()).collect();
    assert!(sizes.len() >= 3);
    assert!(groups.iter().all(|g| g.bots().len() <= MAX_BOTS));
    assert!(groups.iter().all(|g| g.bots().iter().any(|b| b.role == Role::Solo)));
    let rosters: BTreeSet<Vec<String>> = groups.iter().map(|g| g.bots().iter().map(|b| b.name.clone()).collect()).collect();
    assert_eq!(rosters.len(), groups.len());
}

#[test]
fn riders_join_and_leave_at_junctions() {
    let r = route("polder-loop");
    assert!(!r.junctions_m.is_empty());
    let (mut joined, mut left, mut off_junction) = (0, 0, vec![]);
    for seed in 1..=6 {
        let mut rig = Rig::new(&r, 0.0, seed);
        let mut was: Vec<bool> = rig.group.bots().iter().map(|b| b.is_on_road).collect();
        let (length, junctions) = (r.length_m(), r.junctions_m.clone());
        rig.ride(2000.0, 0.1, |g| {
            for (k, bot) in g.bots().iter().enumerate() {
                if bot.is_on_road == was[k] {
                    continue;
                }
                if bot.is_on_road { joined += 1 } else { left += 1 }
                // At a junction either way.
                let into = bot.distance % length;
                if !(junctions.iter().any(|j| (j - into).abs() < 25.0) || (into - length).abs() < 25.0 || into < 25.0) {
                    off_junction.push(into);
                }
            }
            was = g.bots().iter().map(|b| b.is_on_road).collect();
        }, |_| 210.0);
    }
    assert!(off_junction.is_empty(), "{off_junction:?}");
    assert!(joined >= 3, "{joined}");
    assert!(left >= 1, "{left}");
}

#[test]
fn solo_riders_pass_and_get_passed() {
    let mut rig = Rig::new(&route("polder-loop"), 0.0, 7);
    let before: BTreeMap<i64, f64> =
        rig.group.bots().iter().filter(|b| b.role == Role::Solo).map(|b| (b.id, b.distance - rig.distance)).collect();
    rig.ride(1500.0, 0.1, |_| {}, |_| 200.0);
    let swapped = rig.group.bots().iter().filter(|b| b.role == Role::Solo).filter(|b| {
        let was = before.get(&b.id).copied().unwrap_or(0.0);
        was.is_sign_negative() != (b.distance - rig.distance).is_sign_negative()
    });
    assert!(swapped.count() > 0);
}

fn longest_climb(r: &sim::route::Route) -> &sim::route::Climb {
    r.climbs.iter().fold(None::<&sim::route::Climb>, |best, c| match best {
        Some(b) if b.length_m >= c.length_m => Some(b),
        _ => Some(c),
    }).unwrap()
}

#[test]
fn strong_riders_attack_climbs_in_free_rides_but_not_in_workouts() {
    let r = route("col-du-vent");
    let start = longest_climb(&r).start_m;
    let attacks = |workout: bool| {
        let mut count = 0;
        for seed in 1..=6 {
            let mut rig = Rig::with(&r, start, seed, 72.0, 230.0, None);
            rig.group.rides_your_workout = workout;
            rig.ride(900.0, 0.1, |g| {
                if g.bots().iter().any(|b| matches!(b.mv, Move::Attack(_))) {
                    count += 1;
                }
            }, |_| 210.0);
        }
        count
    };
    assert!(attacks(false) > 0);
    assert_eq!(attacks(true), 0);
}

#[test]
fn a_breakaway_goes_up_the_road_and_sprints_go_for_the_line() {
    let r = route("polder-loop");
    let mut rig = Rig::new(&r, 0.0, 7);
    let (mut furthest, mut sprinted) = (0.0f64, BTreeSet::new());
    rig.ride(1200.0, 0.1, |g| {
        for bot in g.bots().iter().filter(|b| b.is_on_road) {
            if matches!(bot.mv, Move::Breakaway(_)) {
                furthest = furthest.max(bot.distance - g.you().distance);
            }
            if matches!(bot.mv, Move::Sprint(_)) {
                sprinted.insert(bot.id);
            }
        }
    }, |_| 200.0);
    assert!(furthest > 30.0, "{furthest}");
    assert!(!sprinted.is_empty() || !r.segments.iter().any(|s| s.segment.kind == SegmentKind::Sprint));
}

// ZephyrKit's version also checked `GroupRide.band` on Pinewood Gravel directly; the band is private to the sim crate,
// so this keeps the ridden half: two abreast on the road, single file on the boardwalk.
#[test]
fn two_abreast_on_the_road_single_file_on_boardwalks() {
    let polder = route("polder-classic");
    let boards = polder.surfaces.iter().find(|s| s.surface == RoadSurface::Boardwalk).unwrap().clone();
    let mut rig = Rig::new(&polder, boards.start_m - 1500.0, 7);
    let (mut wide, mut all_road, mut single, mut all_boards) = (0, 0, 0, 0);
    let p = polder.clone();
    rig.ride(260.0, 0.05, |g| {
        let you = g.you().distance;
        let lanes: Vec<f64> = g.riders.iter()
            .filter(|r| r.is_on_road && r.role == Role::Group && (r.distance - you).abs() < 15.0 && !r.is_away())
            .map(|r| r.lane - p.lane_shift(r.distance))
            .collect();
        let spread = lanes.iter().cloned().fold(f64::MIN, f64::max) - lanes.iter().cloned().fold(f64::MAX, f64::min);
        let spread = if lanes.is_empty() { 0.0 } else { spread };
        if you > boards.start_m - 900.0 && you < boards.start_m - 300.0 {
            all_road += 1;
            if spread > 0.7 { wide += 1 }
        }
        // A couple of hundred metres on, the group has filed in; only someone moving up the line rides out beside it.
        if you > boards.start_m + 250.0 && you < boards.end_m - 60.0 {
            all_boards += 1;
            if spread < 0.45 { single += 1 }
        }
    }, |_| 200.0);
    assert!(all_road > 0 && wide as f64 > all_road as f64 * 0.6, "{wide}/{all_road}");
    assert!(all_boards > 0 && single as f64 > all_boards as f64 * 0.7, "{single}/{all_boards}");
}

#[test]
fn lane_changes_are_gentle_and_the_pack_doesnt_surge() {
    let mut rig = Rig::new(&route("polder-loop"), 0.0, 7);
    rig.go(60.0, |_| 200.0);
    let mut last = rig.group.riders.clone();
    let (mut fastest, mut surges) = (0.0f64, 0);
    rig.ride(120.0, 0.05, |g| {
        for (now, then) in g.riders.iter().zip(&last) {
            if !(now.is_on_road && then.is_on_road && !now.is_you()) {
                continue;
            }
            fastest = fastest.max((now.lane - then.lane).abs() / 0.05);
            // Riding steadily in the group nobody's speed jumps by over 1 m/s² against yours.
            if now.role == Role::Group && (now.distance - g.you().distance).abs() < 20.0 && !now.is_away()
                && ((now.speed - then.speed) - (g.you().speed - last[0].speed)).abs() / 0.05 > 1.0
            {
                surges += 1;
            }
        }
        last = g.riders.clone();
    }, |_| 200.0);
    assert!(fastest <= MAX_LANE_SPEED * 1.5 + 0.01, "{fastest}");
    assert!(surges < 20, "{surges}");
}

#[test]
fn riders_coast_down_descents() {
    let r = route("col-du-vent");
    let mut rig = Rig::new(&r, longest_climb(&r).end_m() + 200.0, 7);
    let (mut coasting, mut riding) = (0, 0);
    let p = r.clone();
    rig.ride(240.0, 0.1, |g| {
        if p.grade(g.you().distance) >= -0.04 {
            return;
        }
        for bot in g.bots().iter().filter(|b| b.is_on_road && b.role == Role::Group && (b.distance - g.you().distance).abs() < 30.0) {
            if bot.cadence() == 0.0 { coasting += 1 } else { riding += 1 }
        }
    }, |grade| if grade < -0.03 { 0.0 } else { 200.0 });
    assert!(coasting > riding, "{coasting} {riding}");
}

#[test]
fn reserve_comes_back_faster_the_easier_they_ride() {
    // Skiba's time constant: 862 s at FTP, 517 s 100 W under it.
    assert!((group::recovery_tau(0.0) - 862.0).abs() < 1.0);
    assert!((group::recovery_tau(100.0) - 517.0).abs() < 1.0);
    let (mut easy, mut steady) = (6000.0, 6000.0);
    for _ in 0..1200 {
        easy = group::reserve(easy, 120.0, 260.0, 0.05);
        steady = group::reserve(steady, 230.0, 260.0, 0.05);
    }
    assert!(easy > steady + 200.0);
    assert_eq!(group::reserve(6000.0, 360.0, 260.0, 1.0), 5900.0);
}
