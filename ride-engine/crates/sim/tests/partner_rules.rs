//! Pace partners in a group ride: holding their W/kg, towing the group, waiting for a dropped rider and changing
//! mid-ride, ported from ZephyrKit's `PacePartnerTests` and `PacePartnerChangeTests`.

mod common;
mod group_rig;

use group_rig::{Rig, ansel, route};
use sim::group::{MAX_BOTS, Role};
use sim::partner::{Pace, PacePartner};

// GroupRide's catch-up constants, private to the sim crate.
const CATCH_UP_GAP_S: f64 = 5.0;
const CATCH_UP_SHARE: f64 = 0.85;
const LONGEST_PARTNER_WAIT_S: f64 = 45.0;

fn mean(v: &[f64]) -> f64 {
    v.iter().sum::<f64>() / v.len().max(1) as f64
}

#[test]
fn the_partner_holds_their_watts_per_kg_on_any_road() {
    let r = route("col-du-vent");
    let mut rig = Rig::with(&r, 0.0, 7, 72.0, 260.0, Some(&ansel(2.2)));
    let (mut flat, mut climbing) = (vec![], vec![]);
    let p = r.clone();
    // Riding a touch harder than them, so they never ease up to wait for you.
    rig.ride(1200.0, 0.1, |g| {
        let Some(held) = g.pace_partner() else { return };
        if g.time <= 30.0 {
            return;
        }
        let grade = p.smoothed_grade(held.distance, 30.0);
        if grade.abs() < 0.01 { flat.push(held.watts_per_kg()) }
        if grade > 0.05 { climbing.push(held.watts_per_kg()) }
    }, |grade| 2.2 * 72.0 * PacePartner::shape(grade) * 1.05);
    assert!((mean(&flat) - 2.2).abs() < 0.1, "{}", mean(&flat));
    assert!(climbing.iter().all(|w| *w > 2.1 && *w < 2.2 * 1.08 + 0.1), "{climbing:?}");
}

#[test]
fn the_group_rides_with_the_partner_and_you_draft_them() {
    let mut rig = Rig::with(&route("polder-loop"), 0.0, 7, 72.0, 260.0, Some(&ansel(2.4)));
    let (mut drafted, mut samples) = (0.0, 0.0);
    // Away with them at their power, then on their wheel for less: the partner leads, you ride in their draft.
    rig.go(15.0, |_| 2.4 * 72.0);
    rig.ride(300.0, 0.05, |g| {
        drafted += g.you().draft;
        samples += 1.0;
    }, |_| 2.4 * 72.0 * 0.85);
    let held = rig.group.pace_partner().unwrap().clone();
    let status = rig.group.partner_status().unwrap();
    assert!(drafted / samples > 0.12, "{}", drafted / samples);
    assert!(status.is_with() && status.name == "Ansel Hart" && status.watts_per_kg == 2.4);
    let round = |d: f64, g: &sim::group::GroupRide| g.bots().iter().filter(|b| b.role == Role::Group && (b.distance - d).abs() < 30.0).count();
    assert!(round(held.distance, &rig.group) >= 3);
    // Ease off and the partner rides on with their group.
    rig.go(300.0, |_| 80.0);
    let ahead = rig.group.pace_partner().unwrap().clone();
    assert!(ahead.distance - rig.distance > 100.0);
    assert!(!rig.group.partner_status().map(|s| s.is_with()).unwrap_or(true));
    assert!(round(ahead.distance, &rig.group) >= 3);
}

#[test]
fn a_dropped_riders_partner_eases_until_theyre_back_but_their_power_is_their_own() {
    let mut rig = Rig::with(&route("polder-loop"), 0.0, 7, 72.0, 260.0, Some(&ansel(2.4)));
    rig.go(30.0, |_| 2.4 * 72.0);
    // Sitting up: dropped past 5 s, the partner eases to 85% of their W/kg.
    let mut waited_at = None;
    rig.ride(60.0, 0.05, |g| if waited_at.is_none() && g.partner_waits { waited_at = Some(g.time) }, |_| 90.0);
    let dropped = rig.group.partner_status().unwrap();
    assert!(dropped.gap_seconds > CATCH_UP_GAP_S && dropped.is_waiting && rig.group.partner_waits);
    assert!(rig.group.time - waited_at.unwrap() < LONGEST_PARTNER_WAIT_S - 10.0);
    let mut held = vec![];
    rig.ride(10.0, 0.05, |g| held.push(g.pace_partner().map(|p| p.power).unwrap_or(0.0)), |_| 90.0);
    assert!((mean(&held) - 2.4 * 72.0 * CATCH_UP_SHARE).abs() < 12.0, "{}", mean(&held));
    // Riding hard closes it, and they're back to their W/kg once you're in their group.
    let (mut powers, back) = (vec![], std::cell::Cell::new(false));
    rig.ride(400.0, 0.05, |g| {
        powers.push(g.you().power);
        back.set(back.get() || g.partner_status().map(|s| s.is_with()) == Some(true));
    }, |_| if back.get() { 2.4 * 72.0 } else { 260.0 });
    assert!(back.get());
    assert!(!rig.group.partner_waits);
    // Honest: the ride never adds a watt to yours.
    assert!(powers.iter().all(|p| (p - 2.4 * 72.0).abs() < 0.001 || (p - 260.0).abs() < 0.001));
}

#[test]
fn a_partner_waits_at_most_forty_five_seconds_then_rides_on() {
    let mut rig = Rig::with(&route("polder-loop"), 0.0, 7, 72.0, 260.0, Some(&ansel(2.4)));
    rig.go(30.0, |_| 2.4 * 72.0);
    let (mut waited_at, mut rode_on_at) = (None, None);
    rig.ride(150.0, 0.05, |g| {
        if waited_at.is_none() && g.partner_waits { waited_at = Some(g.time) }
        if waited_at.is_some() && rode_on_at.is_none() && !g.partner_waits { rode_on_at = Some(g.time) }
    }, |_| 90.0);
    let waited = rode_on_at.unwrap() - waited_at.unwrap();
    assert!((waited - LONGEST_PARTNER_WAIT_S).abs() <= 1.05, "{waited}");
    // Still dropped, they ride on at their pace and don't ease again.
    assert!(rig.group.partner_status().map(|s| s.is_with()) == Some(false) && !rig.group.partner_waits);
    let mut held = vec![];
    rig.ride(20.0, 0.05, |g| held.push(g.pace_partner().map(|p| p.power).unwrap_or(0.0)), |_| 90.0);
    assert!(mean(&held) > 2.4 * 72.0 * 0.95, "{}", mean(&held));
    assert!(!rig.group.partner_waits);
}

#[test]
fn changing_partner_puts_the_new_one_on_the_wheel_ahead_and_the_group_behind_them() {
    let r = route("polder-loop");
    let mut rig = Rig::with(&r, 0.0, 7, 72.0, 260.0, Some(&ansel(2.4)));
    rig.go(60.0, |_| 170.0);
    let tempo = PacePartner::partners(260.0, 72.0).into_iter().find(|p| p.pace == Pace::Tempo).unwrap();
    let count = rig.group.riders.len();
    rig.group.change_partner(&tempo);
    let now = rig.group.pace_partner().unwrap().clone();
    assert_eq!(rig.group.riders.len(), count);
    assert!(now.name == tempo.name && now.hold_watts_per_kg == Some(tempo.watts_per_kg) && now.partner_pace == Some(Pace::Tempo));
    assert!(now.distance > rig.distance && now.distance - rig.distance < 5.0);
    let w = tempo.watts_per_kg * 72.0;
    rig.go(120.0, move |_| w);
    assert!(rig.group.partner_status().map(|s| s.is_with()) == Some(true));

    // From the group alone: a partner joins the ride and the group drops in behind them.
    let mut alone = Rig::new(&r, 0.0, 7);
    alone.go(60.0, |_| 170.0);
    alone.group.change_partner(&tempo);
    let joined = alone.group.pace_partner().unwrap().clone();
    assert_eq!(Some(joined.id as usize), alone.group.riders.iter().position(|r| r.id == joined.id));
    assert!(alone.group.bots().iter().filter(|b| b.role == Role::Group && b.is_on_road).all(|b| b.rank < 0 && ![-1, -2].contains(&b.rank)));
    assert!(alone.group.bots().len() <= MAX_BOTS);
}
