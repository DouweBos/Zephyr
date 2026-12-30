//! What the trainer hears and when ERG eases, ported from ZephyrKit's `TrainerDirectorTests`, `TestRideTests` and the
//! interval extension in `RideRemoteTests` before the Swift was deleted.

mod catalog_steps;
use catalog_steps::*;
use sim::surface::RoadSurface;
use sim::trainer::RoadFeel;
use sim::workout::{Control, ErgStatus, RideRecorder, Road, StepKind, TrainerCommand, TrainerDirector, TrainerHandover, WorkoutPlayer};

fn vo2_player() -> WorkoutPlayer {
    let mut player = WorkoutPlayer::new(&vo2_5x4(), 300.0, false);
    player.skip_interval();
    player
}

fn erg(c: Control) -> Option<i64> {
    if let Control::Erg(w) = c { Some(w) } else { None }
}

#[test]
fn erg_never_hears_the_road() {
    let player = vo2_player();
    let mut director = TrainerDirector::new();
    let mut sent = vec![];
    // Climbs, descents, cobbles and every draft: while ERG holds, only the target and the road feel go out.
    for g in 0..=24 {
        let grade = -0.1 + g as f64 * 0.01;
        for surface in RoadSurface::ALL {
            for draft in [0.0, 0.2, 0.45] {
                let control = TrainerDirector::control(Some(&player), Some(Road::new(grade, surface.crr(), draft)), false);
                sent.extend(director.commands(control, Some(RoadFeel::on(surface, 9.0, 1.0))));
            }
        }
    }
    let targets: Vec<_> = sent.iter().filter(|c| matches!(c, TrainerCommand::TargetPower(_))).collect();
    assert_eq!(targets, vec![&TrainerCommand::TargetPower(player.target_watts())]);
    assert!(!sent.iter().any(|c| matches!(c, TrainerCommand::Simulation { .. } | TrainerCommand::Draft(_))));
    assert!(sent.iter().any(|c| matches!(c, TrainerCommand::RoadFeel(f) if !f.is_off())));
}

#[test]
fn off_erg_all_out_and_eased_ride_the_road_in_the_world() {
    let mut player = vo2_player();
    let cobbles = RoadSurface::Cobbles.crr();
    let road = Road::new(0.06, cobbles, 0.31);
    let felt = Control::Road { grade: 0.03, crr: cobbles, draft: 0.3 };
    player.toggle_erg();
    assert_eq!(TrainerDirector::control(Some(&player), Some(road), false), felt);
    // Indoors there's no road: off ERG the trainer is released.
    assert_eq!(TrainerDirector::control(Some(&player), None, false), Control::Released);
    player.toggle_erg();
    let mut all_out = WorkoutPlayer::new(&test_ftp20(), 250.0, false);
    while all_out.current().map(|c| c.all_out) != Some(true) {
        all_out.skip_interval();
    }
    assert_eq!(all_out.erg_status(), ErgStatus::AllOut);
    assert_eq!(TrainerDirector::control(Some(&all_out), Some(road), false), felt);
    assert_eq!(TrainerDirector::control(Some(&player), Some(road), true), Control::Released);
}

#[test]
fn the_road_is_resent_only_when_it_changes() {
    use TrainerCommand::*;
    let road = |grade: f64, draft: f64| Control::Road { grade, crr: 0.004, draft };
    let mut d = TrainerDirector::new();
    assert_eq!(d.commands(road(0.02, 0.0), None), vec![Draft(0.0), Simulation { grade: 0.02, crr: 0.004 }]);
    assert!(d.commands(road(0.021, 0.0), None).is_empty());
    assert_eq!(d.commands(road(0.023, 0.0), None), vec![Simulation { grade: 0.023, crr: 0.004 }]);
    assert_eq!(d.commands(road(0.023, 0.2), None), vec![Draft(0.2)]);
    assert_eq!(d.commands(Control::Erg(250), None), vec![TargetPower(Some(250))]);
    assert!(d.commands(Control::Erg(250), None).is_empty());
    // Back on the road after ERG, the draft and grade are written again.
    assert_eq!(d.commands(road(0.023, 0.2), None), vec![Draft(0.2), Simulation { grade: 0.023, crr: 0.004 }]);
    assert_eq!(d.commands(Control::Released, None), vec![TargetPower(None)]);
    assert_eq!(d.commands(Control::Released, Some(sim::trainer::RoadFeel::OFF)), vec![RoadFeel(sim::trainer::RoadFeel::OFF)]);
}

#[test]
fn collapsing_cadence_eases_erg_until_the_legs_spin_again() {
    let mut player = vo2_player();
    let target = player.erg_watts().unwrap();
    for _ in 0..2 {
        player.observe(Some(200.0), Some(40.0));
        player.advance(1);
    }
    assert_eq!(player.erg_watts(), Some(target));
    player.observe(Some(150.0), Some(38.0));
    assert_eq!(player.erg_status(), ErgStatus::Eased);
    assert_eq!(player.erg_watts(), None);
    // The workout's target still shows while ERG is eased.
    assert_eq!(player.target_watts(), Some(target));
    player.observe(Some(150.0), Some(70.0));
    assert_eq!(player.erg_watts(), None);
    player.observe(Some(150.0), Some(72.0));
    assert_eq!(player.erg_watts(), Some(target));
}

#[test]
fn a_low_cadence_step_comes_back_to_erg_just_under_its_cadence() {
    let mut player = WorkoutPlayer::new(&torque_3x1(), 250.0, false);
    while player.current().and_then(|c| c.cadence) != Some(60) {
        player.skip_interval();
    }
    assert_eq!(player.resume_cadence(), 55.0);
    for _ in 0..3 {
        player.observe(Some(150.0), Some(35.0));
        player.advance(1);
    }
    assert_eq!(player.erg_status(), ErgStatus::Eased);
    // 54 rpm is short of it; 55 rpm held for 2 s brings ERG back.
    player.observe(Some(200.0), Some(54.0));
    player.observe(Some(200.0), Some(55.0));
    assert_eq!(player.erg_status(), ErgStatus::Eased);
    player.observe(Some(200.0), Some(55.0));
    assert_eq!(player.erg_status(), ErgStatus::Holding);
}

#[test]
fn a_step_without_a_cadence_comes_back_at_65() {
    let player = vo2_player();
    assert_eq!(player.current().unwrap().cadence, None);
    assert_eq!(player.resume_cadence(), WorkoutPlayer::RECOVER_CADENCE);
}

#[test]
fn a_ramp_test_is_never_eased() {
    let mut player = WorkoutPlayer::new(&test_ramp(), 250.0, true);
    while player.current().unwrap().kind != StepKind::Interval {
        player.skip_interval();
    }
    for _ in 0..5 {
        player.observe(Some(player.target_watts().unwrap_or(0) as f64), Some(40.0));
        player.advance(1);
    }
    assert_eq!(player.erg_status(), ErgStatus::Holding);
}

#[test]
fn switching_modes_ramps_over_five_seconds_without_a_spike() {
    // Into ERG from 150 W towards a 190 W target: a fifth of the way each second, never past the target.
    let mut handover = TrainerHandover::new(150.0);
    let mut watts = vec![];
    while !handover.is_done() {
        watts.extend(erg(handover.shape(Control::Erg(190))));
        handover.step();
    }
    watts.extend(erg(handover.shape(Control::Erg(190))));
    assert_eq!(watts, vec![150, 158, 166, 174, 182, 190]);
    assert_eq!(TrainerHandover::SECONDS, 5);
    // Onto the road up a 6% climb: the grade climbs from flat, the surface and draft go straight through.
    let climb = Control::Road { grade: 0.06, crr: 0.006, draft: 0.3 };
    let mut road = TrainerHandover::new(250.0);
    assert_eq!(road.shape(climb), Control::Road { grade: 0.0, crr: 0.006, draft: 0.3 });
    road.step();
    road.step();
    assert_eq!(road.shape(climb), Control::Road { grade: 0.024, crr: 0.006, draft: 0.3 });
    assert_eq!(road.shape(Control::Released), Control::Released);
    // A director fed the ramp writes each new target, so the trainer follows it second by second.
    let mut director = TrainerDirector::new();
    let mut ramp = TrainerHandover::new(160.0);
    let mut targets = 0;
    for _ in 0..=TrainerHandover::SECONDS {
        let control = ramp.shape(Control::Erg(200));
        targets += director.commands(control, None).iter().filter(|c| matches!(c, TrainerCommand::TargetPower(_))).count();
        ramp.step();
    }
    assert_eq!(targets as i64, TrainerHandover::SECONDS + 1);
}

#[test]
fn a_big_jump_into_a_target_hands_over_for_longer() {
    // A 120 W recovery spin into a 320 W VO2max target: 200 W of jump adds 4 s to the 5.
    let mut handover = TrainerHandover::new(120.0);
    let mut watts = vec![];
    while !handover.is_done() {
        watts.extend(erg(handover.shape(Control::Erg(320))));
        handover.step();
    }
    assert!(handover.length == 9 && watts.len() == 9);
    assert!(watts.windows(2).all(|w| w[1] > w[0] && w[1] - w[0] <= 23));
    assert_eq!(handover.shape(Control::Erg(320)), Control::Erg(320));
    // Never past 10 s however far the jump; under 50 W, and onto the road, it stays at 5 s.
    assert_eq!(TrainerHandover::seconds(100.0, 600.0), 10);
    assert_eq!(TrainerHandover::seconds(200.0, 240.0), 5);
    let mut road = TrainerHandover::new(100.0);
    road.shape(Control::Road { grade: 0.08, crr: 0.004, draft: 0.0 });
    assert_eq!(road.length, 5);
}

#[test]
fn a_ride_splits_into_laps_and_weighs_a_part_on_its_own() {
    let mut recorder = RideRecorder::new(0.0);
    for second in 0..600 {
        recorder.record(Some(if second < 300 { 120.0 } else { 280.0 }), Some(140.0), Some(90.0), None, &[]);
    }
    let laps = recorder.laps(&[300, 300, 900]);
    assert_eq!(laps.iter().map(|l| l.start_sec).collect::<Vec<_>>(), vec![0, 300]);
    assert_eq!(laps.iter().map(|l| l.duration_sec).collect::<Vec<_>>(), vec![300, 300]);
    assert_eq!(laps.iter().map(|l| l.avg_power).collect::<Vec<_>>(), vec![Some(120.0), Some(280.0)]);
    let hard = recorder.load(300, 600, 280.0, 170.0).unwrap_or(0.0);
    let easy = recorder.load(0, 300, 280.0, 170.0).unwrap_or(0.0);
    let whole = recorder.activity("", 280.0, 170.0).tss.unwrap_or(0.0);
    assert!(hard > easy * 3.0);
    // NP weighs the hard half more on its own than inside the whole, so the parts add up only roughly.
    assert!((hard + easy - whole).abs() < whole * 0.25);
}

#[test]
fn all_out_steps_release_the_trainer() {
    let mut player = WorkoutPlayer::new(&test_ftp20(), 250.0, false);
    assert!(player.target_watts().is_some());
    while player.current().map(|c| c.all_out) != Some(true) {
        player.skip_interval();
    }
    assert!(player.target_watts().is_none() && player.erg_watts().is_none());
    assert_eq!(player.current().unwrap().duration_sec, 1200);
    player.skip_interval();
    assert!(player.current().unwrap().kind == StepKind::Cooldown && player.target_watts().is_some());
}

#[test]
fn a_ramp_ends_when_the_rider_cracks() {
    let mut player = WorkoutPlayer::new(&test_ramp(), 250.0, true);
    assert!(player.ends_on_failure);
    while player.current().unwrap().kind != StepKind::Interval {
        player.skip_interval();
    }
    for _ in 0..30 {
        player.observe(Some(player.target_watts().unwrap_or(0) as f64), Some(90.0));
        player.advance(1);
    }
    assert!(!player.ended_on_failure);
    for _ in 0..15 {
        player.observe(Some(100.0), Some(85.0));
        player.advance(1);
    }
    assert!(player.ended_on_failure);
    assert_eq!(player.current().unwrap().kind, StepKind::Cooldown);
}

#[test]
fn extending_an_interval_holds_it_a_minute_longer_and_moves_the_rest_back() {
    let mut player = vo2_player();
    let (index, total) = (player.current_index().unwrap(), player.total_sec());
    let (left, next_start) = (player.time_left_in_interval(), player.intervals[index + 1].start_sec);
    player.extend_interval(WorkoutPlayer::EXTEND_SECONDS);
    assert_eq!(player.current_index(), Some(index));
    assert_eq!(player.time_left_in_interval(), left + WorkoutPlayer::EXTEND_SECONDS);
    assert_eq!(player.intervals[index + 1].start_sec, next_start + WorkoutPlayer::EXTEND_SECONDS);
    assert_eq!(player.total_sec(), total + WorkoutPlayer::EXTEND_SECONDS);
}
