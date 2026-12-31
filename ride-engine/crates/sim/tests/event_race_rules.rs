//! A race's rules, ported from ZephyrKit's `EventRaceTests` and `EventRaceCardTests` when the ride moved to Rust.

mod common;
#[path = "common/race.rs"]
mod race;

use race::{Race, bunch_watts, event, route};
use sim::events::layout::Arch;
use sim::events::{EventCourseLayout, EventKind, Finish, Jersey, RaceCategory, load};
use sim::group::{GroupRide, MAX_BOTS, PEN_ROW_M, Role, pen_ahead_m};
use sim::workout::activity::normalized_power;
use std::collections::BTreeSet;
use std::sync::OnceLock;

// `ROLL_OUT_SHARE` and `DRAWN_KEEP_M` are private to the group; their values as events.md gives them.
const ROLL_OUT_SHARE: f64 = 0.8;
const DRAWN_KEEP_M: f64 = 250.0;

fn bunch_race() -> &'static Race {
    static RACE: OnceLock<Race> = OnceLock::new();
    RACE.get_or_init(|| {
        let mut race = Race::crit(2, 30);
        race.ride(5400.0, 90.0, bunch_watts);
        race
    })
}

#[test]
fn the_same_seed_runs_the_same_race() {
    let mut again = Race::crit(2, 30);
    again.ride(5400.0, 90.0, bunch_watts);
    let (a, b) = (again.group.run.as_ref().unwrap(), bunch_race().group.run.as_ref().unwrap());
    assert_eq!(a.finish_order, b.finish_order);
    assert_eq!(a.sprint_points, b.sprint_points);
}

#[test]
fn the_field_is_drawn_round_your_category() {
    let field = Race::crit(2, 40).group;
    assert_eq!(field.bots().len(), 40);
    assert_eq!(field.you().category, Some(RaceCategory::C));
    let own = field.bots().iter().filter(|b| b.category == Some(RaceCategory::C)).count();
    assert!((22..=34).contains(&own), "{own} in your category");
    assert!(field.bots().iter().all(|b| matches!(b.category, Some(RaceCategory::B | RaceCategory::C | RaceCategory::D))));
    // The worlds draw fifteen of them.
    assert_eq!(field.drawn().len(), MAX_BOTS);
    // The pen lines up round you: as many ahead as behind, rows across the road, nobody far off.
    let you = field.you().distance;
    let ahead = field.bots().iter().filter(|b| b.distance > you).count() as i64;
    let behind = field.bots().iter().filter(|b| b.distance < you).count() as i64;
    assert!((ahead - behind).abs() <= 4, "{ahead} ahead, {behind} behind");
    assert!(field.bots().iter().all(|b| (b.distance - you).abs() <= 8.0 * PEN_ROW_M));
    let lanes: BTreeSet<i64> = field.bots().iter().map(|b| (b.lane * 1000.0).round() as i64).collect();
    assert!(lanes.len() >= 3);
}

#[test]
fn the_roll_out_is_neutral_and_the_bunch_races_at_about_ftp() {
    let race = bunch_race();
    let run = race.group.run.as_ref().unwrap();
    let ceiling = (run.field_wkg() * ROLL_OUT_SHARE).max(230.0 * 0.97 / 72.0) + 0.001;
    assert!(race.pace.iter().take(20).all(|&p| p <= ceiling));
    let max = race.pace.iter().copied().fold(0.0, f64::max);
    let min_after = race.pace.iter().skip(120).copied().fold(f64::INFINITY, f64::min);
    assert!(max > min_after * 1.2, "surges: max {max}, min {min_after}");
    // The riders who finished in the bunch rode it near FTP by NP: what a half-hour race costs [Events E1].
    let mut intensity: Vec<f64> = race
        .group
        .bots()
        .iter()
        .filter(|b| b.role == Role::Group && run.finish_times.contains_key(&b.id))
        .filter_map(|b| normalized_power(race.power.get(&b.id).map(Vec::as_slice).unwrap_or(&[])).map(|np| np / b.ftp))
        .collect();
    intensity.sort_by(f64::total_cmp);
    let median = intensity[intensity.len() / 2];
    assert!(median > 0.9 && median < 1.12, "median NP/FTP {median}");
}

#[test]
fn a_summit_finish_ends_at_the_top_of_the_climb() {
    let alpe = route("alpe-dhuez");
    let top = alpe.summit_m().unwrap();
    let ev = event("summit", EventKind::Race, "alpe-dhuez", 1, 20, Some(Finish::Summit));
    assert!(ev.is_summit_finish() && (ev.distance_m(&alpe) - top).abs() < 1.0);
    // Joined as the app joins it: the pen behind the route's start, so the line is at the top.
    let pen = pen_ahead_m(ev.field_size);
    let group = GroupRide::for_event(&ev, &alpe, None, 72.0, 230.0, -pen, 5);
    let run = group.run.as_ref().unwrap();
    assert!(run.is_summit_finish && (run.finish_m - top).abs() < 1.0);
    // Its load: the climb raced to the top by the duration curve, about an hour for a C rider.
    let est = load::estimate(&ev, &alpe, None, 230.0, 72.0).unwrap();
    assert!(est.minutes > 45 && est.minutes < 100, "{} minutes", est.minutes);
    assert!((est.intensity_factor - load::race_intensity(est.minutes as f64)).abs() < 0.01);
    // A longer race is paced easier than a crit.
    assert!(run.pace_scale() < 1.0);
}

#[test]
fn attacking_in_the_roll_out_does_not_go_clear() {
    let mut held = Race::crit(1, 30);
    let roll_out = held.group.run.as_ref().unwrap().roll_out_m;
    while held.distance < roll_out {
        let grade = held.route.grade(held.distance);
        held.group.step(&held.route, held.distance, held.speed, 400.0, 0.1);
        held.speed = held.physics.advance(held.speed, 400.0, grade, held.group.you().draft, 0.1);
        held.distance += held.speed * 0.1;
    }
    // Without the hold the front would sit at 2 W/kg and you'd be away by the flag.
    let front = held.group.pace_partner().unwrap();
    assert!(held.distance - front.distance < held.speed * 5.0);
}

#[test]
fn the_weaker_riders_are_dropped_and_the_finish_ranks_everyone() {
    let race = bunch_race();
    let run = race.group.run.as_ref().unwrap();
    let winner_time = run.finish_times[&run.finish_order[0]];
    let mut weakest: Vec<_> = race.group.bots().iter().filter(|b| b.role == Role::Group).collect();
    weakest.sort_by(|a, b| (a.ftp / a.kg).total_cmp(&(b.ftp / b.kg)));
    assert!(weakest.iter().take(3).any(|b| run.finish_times.get(&b.id).is_none_or(|&t| t > winner_time + 20.0)));
    let result = race.group.event_result("test", None, 10).unwrap();
    assert!(result.place.is_some() && result.field_size == 31);
    assert!(result.rows.first().map(|r| r.place) == Some(1) && result.rows.iter().any(|r| r.is_you));
    assert!(result.category_place.unwrap() <= result.place.unwrap());
    // The front rider leaves the line to the sprinters.
    assert_ne!(run.finish_order.first().copied(), race.group.pace_partner().map(|p| p.id));
}

#[test]
fn sprint_and_kom_lines_score_points_lap_by_lap() {
    use sim::surface::SegmentKind;
    let run = bunch_race().group.run.as_ref().unwrap();
    assert!(run.lines.iter().any(|l| l.kind == SegmentKind::Sprint) && run.lines.iter().any(|l| l.kind == SegmentKind::Climb));
    for line in &run.lines {
        let got: Vec<i64> = line.top.iter().map(|s| s.points).take(6).collect();
        assert_eq!(got, sim::events::result::LINE_POINTS[..line.top.len().min(6)].to_vec(), "{}", line.name);
    }
    assert!(run.lines.iter().map(|l| l.lap).collect::<BTreeSet<_>>().len() >= 2);
}

#[test]
fn the_fields_most_points_take_the_jersey() {
    let mut group = bunch_race().group.clone();
    // The most anyone else scored: you may have scored the most yourself.
    let most = group.run.as_ref().unwrap().sprint_points.iter().filter(|(id, _)| **id != 0).map(|(_, p)| *p).max().unwrap();
    let jerseys = |g: &GroupRide| g.event_result("test", None, 10).unwrap().jerseys.unwrap();
    group.run.as_mut().unwrap().sprint_points.insert(0, most + 1);
    group.run.as_mut().unwrap().kom_points.insert(0, 0);
    assert_eq!(jerseys(&group), vec![Jersey::Sprint]);
    // Tied on the most points, it's shared; one short, it isn't yours.
    group.run.as_mut().unwrap().sprint_points.insert(0, most);
    assert_eq!(jerseys(&group), if most > 0 { vec![Jersey::Sprint] } else { vec![] });
    group.run.as_mut().unwrap().sprint_points.insert(0, (most - 1).max(0));
    assert_eq!(jerseys(&group), vec![]);
}

#[test]
fn sitting_up_loses_the_bunch() {
    let mut race = Race::crit(1, 30);
    race.ride(300.0, 90.0, |_| 120.0);
    assert!(race.dropped.last().copied().unwrap_or(0.0) > 10.0, "{:?}", race.dropped.last());
    assert!(!race.group.race_position().unwrap().is_in_bunch());
}

#[test]
fn the_worlds_keep_drawing_the_riders_nearest_you() {
    let mut race = Race::crit(1, 40);
    race.ride(400.0, 90.0, |_| 120.0);
    let you = race.group.you().distance;
    let drawn = race.group.drawn();
    let mut gaps: Vec<f64> = race.group.bots().iter().filter(|b| b.is_on_road).map(|b| (b.distance - you).abs()).collect();
    gaps.sort_by(f64::total_cmp);
    let nearest = gaps[MAX_BOTS - 1];
    assert_eq!(drawn.len(), MAX_BOTS);
    assert!(drawn.iter().all(|b| (b.distance - you).abs() <= DRAWN_KEEP_M.max(nearest) + 1.0));
}

#[test]
fn arches_stand_at_the_start_and_finish_with_a_races_pen_behind_the_start() {
    // A summit finish: its own arch at the top, the start's at the foot, the pen behind the start as deep as the field.
    let alpe = route("alpe-dhuez");
    let summit = event("s", EventKind::Race, "alpe-dhuez", 1, 24, Some(Finish::Summit));
    let race = GroupRide::for_event(&summit, &alpe, None, 72.0, 230.0, -pen_ahead_m(24), 7);
    let run = race.run.as_ref().unwrap();
    let layout = EventCourseLayout::new(run, &alpe, race.riders.len() as i64);
    assert_eq!(layout.gates.iter().map(|g| g.arch).collect::<Vec<_>>(), vec![Arch::Start, Arch::Finish]);
    assert!(layout.gates.last().unwrap().metres == run.finish_m && layout.gates[0].metres == run.start_m);
    let pen = layout.pen.unwrap();
    assert!(pen.1 == run.start_m && race.riders.iter().all(|r| r.distance >= pen.0));
    // A loop crit shares one arch; a group ride has no pen.
    let crit = route("harbour-crit");
    let lp = event("c", EventKind::Race, "harbour-crit", 2, 24, None);
    let crit_run = GroupRide::for_event(&lp, &crit, None, 72.0, 230.0, 0.0, 7).run.unwrap();
    let arches: Vec<Arch> = EventCourseLayout::new(&crit_run, &crit, 24).gates.iter().map(|g| g.arch).collect();
    assert_eq!(arches, vec![Arch::StartFinish]);
    let lr = route("harbour-loop");
    let social = event("g", EventKind::GroupRide, "harbour-loop", 1, 12, None);
    let group_run = GroupRide::for_event(&social, &lr, None, 72.0, 230.0, 0.0, 7).run.unwrap();
    assert!(EventCourseLayout::new(&group_run, &lr, 12).pen.is_none());
}

// ZephyrKit's `EventRaceCardTests`: what the race card reads beyond your place.

#[test]
fn the_riders_either_side_and_the_time_to_the_line() {
    let mut race = Race::crit(2, 24);
    race.ride(420.0, 90.0, bunch_watts);
    let position = race.group.race_position().unwrap();
    let order = race.group.race_order();
    let mine = order.iter().position(|r| r.is_you()).unwrap();
    // The named riders next to you in race order, ahead by a few seconds at most and behind likewise.
    let (ahead, behind) = (position.ahead.clone().unwrap(), position.behind.clone().unwrap());
    assert!(ahead.name == order[mine - 1].name && behind.name == order[mine + 1].name);
    assert!(ahead.gap_seconds >= 0.0 && behind.gap_seconds <= 0.0);
    // The time to the line is the distance to go at your pace so far (you started at 0).
    let eta = position.eta_seconds.unwrap();
    let pace = race.group.you().distance / race.group.time;
    assert!((eta - position.metres_to_go / pace).abs() < 1.0, "eta {eta}");
    // Over the line there's no time to go; the riders either side are timed over it.
    race.ride(5400.0, 20.0, bunch_watts);
    let done = race.group.race_position().unwrap();
    assert!(done.finished && done.eta_seconds.is_none());
    let run = race.group.run.as_ref().unwrap();
    if let (Some(first), Some(&yours)) = (&done.ahead, run.finish_times.get(&0)) {
        let id = race.group.riders.iter().find(|r| r.name == first.name).unwrap().id;
        assert!((first.gap_seconds - (yours - run.finish_times[&id])).abs() < 0.01);
    }
}

#[test]
fn rivals_are_offered_by_strength_and_race_on_the_card_and_in_the_result() {
    let mut race = Race::crit(1, 30);
    let picks = race.group.rival_picks(4).unwrap();
    let yours = 230.0 / 72.0;
    assert!((picks.your_watts_per_kg - yours).abs() < 0.001 && picks.rivals.is_empty());
    assert!(!picks.around.is_empty() && !picks.easier.is_empty() && !picks.faster.is_empty());
    assert!(picks.around.iter().all(|p| (p.watts_per_kg / yours - 1.0).abs() <= 0.05 + 1e-9));
    assert!(picks.easier.iter().all(|p| p.watts_per_kg < yours) && picks.faster.iter().all(|p| p.watts_per_kg > yours));
    // Nearest your strength first in each band.
    assert!(picks.faster.windows(2).all(|w| w[0].watts_per_kg <= w[1].watts_per_kg));
    assert!(picks.easier.windows(2).all(|w| w[0].watts_per_kg >= w[1].watts_per_kg));
    // Pick one from around you and one faster, let one go again: the same seed offers the same riders.
    let (close, strong, easy) = (picks.around[0].id, picks.faster[0].id, picks.easier[0].id);
    for id in [close, strong, easy, easy, 0] {
        race.group.toggle_rival(id);
    }
    assert_eq!(race.group.rival_ids(), BTreeSet::from([close, strong]));
    assert_eq!(Race::crit(1, 30).group.rival_picks(4).unwrap().around[0].id, close);
    let mut picked: Vec<i64> = race.group.rival_picks(4).unwrap().rivals.iter().map(|r| r.id).collect();
    picked.sort();
    let mut want = vec![close, strong];
    want.sort();
    assert_eq!(picked, want);
    // On the card: their places and gaps, lit in the rider list.
    race.ride(300.0, 90.0, bunch_watts);
    let gaps = race.group.race_position().unwrap().rivals.unwrap();
    let order = race.group.race_order();
    assert_eq!(gaps.len(), 2);
    for gap in &gaps {
        assert_eq!(order[gap.place as usize - 1].id, gap.id);
    }
    let mut lit: Vec<i64> = race.group.standings(40).iter().filter(|s| s.is_rival).map(|s| s.id).collect();
    lit.sort();
    assert_eq!(lit, want);
    // In the result: who you beat over the line.
    race.ride(5400.0, 400.0, bunch_watts);
    let result = race.group.event_result("test", None, 10).unwrap();
    let rivals = result.rivals.unwrap();
    let your_place = result.place.unwrap();
    assert_eq!(rivals.len(), 2);
    for rival in rivals {
        assert_eq!(rival.beaten, rival.place.is_none_or(|p| your_place < p), "{}", rival.name);
    }
}

#[test]
fn rivals_are_for_races_only() {
    let crit = route("harbour-crit");
    let ev = event("test", EventKind::GroupRide, "harbour-crit", 6, 20, None);
    let mut group = GroupRide::for_event(&ev, &crit, None, 72.0, 240.0, 0.0, 7);
    assert!(group.rival_picks(4).is_none());
    group.toggle_rival(1);
    assert!(group.rival_ids().is_empty());
}

#[test]
fn the_roll_out_holds_its_speed_on_the_flat_and_keeps_moving_up_a_climb() {
    // On the flat the front rolls out at about 30 km/h.
    let mut flat = Race::new("polder-loop", 1, 30, 11, 230.0, None);
    flat.ride(60.0, 90.0, |_| 150.0);
    let front = flat.group.pace_partner().expect("a front rider");
    assert!((front.speed - 30.0 / 3.6).abs() < 1.5, "roll-out speed {}", front.speed);
    // Starting on the Alpe's slopes it rides well over the old 2 W/kg, under the field's threshold.
    let alpe = route("alpe-dhuez");
    let foot = alpe.segments.iter().find(|s| s.segment.kind == sim::surface::SegmentKind::Climb).expect("a climb").start_m + 600.0;
    let ev = event("climb", EventKind::Race, "alpe-dhuez", 1, 20, None);
    let mut group = GroupRide::for_event(&ev, &alpe, None, 72.0, 230.0, foot, 3);
    let physics = sim::physics::RidePhysics::new(72.0);
    let (mut distance, mut speed) = (foot, 0.0);
    for _ in 0..600 {
        group.step(&alpe, distance, speed, 150.0, 0.1);
        speed = physics.advance(speed, 150.0, alpe.grade(distance), group.you().draft, 0.1);
        distance += speed * 0.1;
    }
    let climber = group.pace_partner().expect("a front rider");
    let run = group.run.as_ref().expect("a race");
    assert!(climber.power / climber.kg > 2.1, "{} W/kg", climber.power / climber.kg);
    assert!(climber.power / climber.kg <= run.field_wkg() * ROLL_OUT_SHARE * 1.05);
}
