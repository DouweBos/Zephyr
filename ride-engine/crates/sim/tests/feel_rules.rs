//! How the trainer feels the road in SIM and the road feel's shake, ported from ZephyrKit's `TrainerFeelTests` and
//! `RoadFeelTests` before the Swift was deleted.

mod catalog_steps;
mod common;
use catalog_steps::vo2_5x4;
use sim::physics::RidePhysics;
use sim::surface::RoadSurface;
use sim::trainer::road_feel::tacx_neo;
use sim::trainer::{CadenceAverage, RoadFeel, TrainerFeel, VirtualGears};
use sim::workout::{Control, Road, TrainerCommand, TrainerDirector, WorkoutPlayer};

fn feel(difficulty: f64, descent_share: f64) -> TrainerFeel {
    TrainerFeel { difficulty, descent_share, ..TrainerFeel::STANDARD }
}

#[test]
fn difficulty_scales_climbs_from_none_to_the_full_grade() {
    assert_eq!(feel(0.0, 0.5).felt_grade(0.08), 0.0);
    assert_eq!(feel(0.25, 0.5).felt_grade(0.08), 0.02);
    assert_eq!(TrainerFeel::STANDARD.felt_grade(0.08), 0.04, "Zwift's default: half");
    assert_eq!(feel(1.0, 0.5).felt_grade(0.08), 0.08);
    assert_eq!(feel(3.0, 0.5).felt_grade(0.08), 0.08, "clamped to 100%");
}

#[test]
fn descent_feel_shares_the_descent_down_to_the_floor() {
    assert!((TrainerFeel::STANDARD.felt_grade(-0.04) - -0.01).abs() < 1e-9, "half again of half");
    assert_eq!(feel(0.5, 0.0).felt_grade(-0.04), 0.0, "descents felt flat");
    assert!((feel(1.0, 1.0).felt_grade(-0.015) - -0.015).abs() < 1e-9, "as steep as the road");
    assert_eq!(feel(1.0, 1.0).felt_grade(-0.12), TrainerFeel::DESCENT_FLOOR, "never past the floor");
}

#[test]
fn steady_climb_smooths_the_climbs_spikes() {
    let steady_feel = TrainerFeel { steady_climb: true, ..TrainerFeel::STANDARD };
    for id in ["koppenberg", "alpe-dhuez"] {
        let route = world::route_library::by_id(common::aeolia(), id).unwrap_or_else(|| panic!("no route {id}"));
        let climb = route.climbs.iter().fold(None::<&sim::route::Climb>, |best, c| match best {
            Some(b) if b.length_m >= c.length_m => Some(b),
            _ => Some(c),
        });
        let climb = climb.unwrap();
        let (mut plain, mut steady) = (vec![], vec![]);
        let mut d = climb.start_m;
        while d < climb.end_m() {
            plain.push(TrainerFeel::STANDARD.road_grade(&route, d));
            steady.push(steady_feel.road_grade(&route, d));
            d += 10.0;
        }
        let jumps = |g: &[f64]| g.windows(2).map(|w| (w[1] - w[0]).abs()).sum::<f64>();
        let max = |g: &[f64]| g.iter().copied().fold(f64::MIN, f64::max);
        let mean = |g: &[f64]| g.iter().sum::<f64>() / g.len() as f64;
        assert!(jumps(&steady) < jumps(&plain) * 0.7, "{id}: the resistance moves a third less, {} vs {}", jumps(&steady), jumps(&plain));
        assert!(max(&steady) < max(&plain), "{id}: the steepest spike is cut");
        assert!((mean(&steady) - mean(&plain)).abs() < 0.005, "{id}: the climb as a whole is as steep");
    }
}

#[test]
fn the_neutral_gear_is_plain_sim_at_any_cadence() {
    for cadence in [0.0, 60.0, 90.0, 120.0] {
        for felt in [-0.02, 0.0, 0.04, 0.1] {
            let grade = VirtualGears::trainer_grade(felt, VirtualGears::NEUTRAL, Some(cadence), 0.004, 0.2, 80.0);
            assert!((grade - felt).abs() < 1e-9);
        }
    }
}

#[test]
fn a_virtual_gear_asks_the_power_it_would_on_the_road() {
    let (mass, crr, felt, cadence) = (80.0, 0.004, 0.03, 90.0);
    let air = RidePhysics::new(0.0);
    let cw = 0.5 * air.air_density * air.cda;
    let neutral = VirtualGears::RATIOS[(VirtualGears::NEUTRAL - 1) as usize];
    let wheel = cadence / 60.0 * neutral * VirtualGears::WHEEL_CIRCUMFERENCE_M;
    let mut last = f64::NEG_INFINITY;
    for gear in 1..=VirtualGears::COUNT {
        let grade = VirtualGears::trainer_grade(felt, gear, Some(cadence), crr, 0.0, mass);
        assert!(grade > last, "each gear harder than the last");
        last = grade;
        if !(grade < VirtualGears::MAX_GRADE && grade > TrainerFeel::DESCENT_FLOOR) {
            continue;
        }
        let road = wheel * VirtualGears::RATIOS[(gear - 1) as usize] / neutral;
        let road_watts = (mass * RidePhysics::GRAVITY * (crr + felt) + cw * road * road) * road;
        let trainer_watts = (mass * RidePhysics::GRAVITY * (crr + grade) + cw * wheel * wheel) * wheel;
        assert!((trainer_watts - road_watts).abs() < 0.5, "gear {gear}: {trainer_watts} W vs {road_watts} W");
    }
    assert_eq!(VirtualGears::trainer_grade(0.1, 24, Some(110.0), crr, 0.0, mass), VirtualGears::MAX_GRADE);
    assert_eq!(VirtualGears::trainer_grade(-0.02, 1, Some(120.0), crr, 0.0, mass), TrainerFeel::DESCENT_FLOOR);
}

/// Walls to 22%: at full difficulty the wall is felt whole, the neutral gear passes it straight through, and no gear
/// asks the trainer past virtual shifting's 25% cap.
#[test]
fn virtual_shifting_at_22_percent_stays_under_its_cap() {
    let felt = feel(1.0, 0.5).felt_grade(0.22);
    assert!((felt - 0.22).abs() < 1e-12);
    assert!(VirtualGears::MAX_GRADE > 0.22);
    let neutral = VirtualGears::trainer_grade(felt, VirtualGears::NEUTRAL, Some(70.0), 0.004, 0.0, 80.0);
    assert!((neutral - 0.22).abs() < 1e-9);
    for gear in 1..=VirtualGears::COUNT {
        for cadence in [40.0, 70.0, 100.0] {
            let grade = VirtualGears::trainer_grade(felt, gear, Some(cadence), 0.004, 0.0, 80.0);
            assert!(grade <= VirtualGears::MAX_GRADE, "gear {gear} at {cadence} rpm asks {grade}");
        }
    }
}

#[test]
fn gears_shift_one_at_a_time_within_their_range() {
    let mut gears = VirtualGears::default();
    assert!(gears.gear == 12 && gears.ratio() == 2.40);
    gears.shift(1);
    assert_eq!(gears.gear, 13);
    gears.shift(30);
    assert_eq!(gears.gear, 24);
    gears.shift(-40);
    assert!(gears.gear == 1 && gears.ratio() == 0.75);
}

#[test]
fn erg_never_hears_any_feel_setting_or_gear() {
    let mut player = WorkoutPlayer::new(&vo2_5x4(), 300.0, false);
    player.skip_interval();
    let target = player.erg_watts().unwrap();
    let mut director = TrainerDirector::new();
    let mut sent = vec![];
    for difficulty in [0.0, 0.5, 1.0] {
        for share in [0.0, 1.0] {
            for steady_climb in [false, true] {
                for virtual_shifting in [false, true] {
                    let feel = TrainerFeel { steady_climb, virtual_shifting, ..feel(difficulty, share) };
                    for gear in [1, 12, 24] {
                        for grade in [-0.08, 0.0, 0.12] {
                            let road = Road { feel, gear, cadence: Some(95.0), ..Road::new(grade, RoadSurface::Cobbles.crr(), 0.4) };
                            let control = TrainerDirector::control(Some(&player), Some(road), false);
                            assert_eq!(control, Control::Erg(target));
                            sent.extend(director.commands(control, None));
                        }
                    }
                }
            }
        }
    }
    assert_eq!(sent, vec![TrainerCommand::TargetPower(Some(target))], "the target once; never a grade, Crr or draft");
}

#[test]
fn off_erg_the_feel_shapes_only_the_grade() {
    let gravel = RoadSurface::Gravel.crr();
    let feel = TrainerFeel { difficulty: 1.0, virtual_shifting: true, ..TrainerFeel::STANDARD };
    let road = Road { feel, gear: 18, cadence: Some(85.0), ..Road::new(0.05, gravel, 0.33) };
    let Control::Road { grade, crr, draft } = TrainerDirector::control(None, Some(road), false) else { panic!("expected the road") };
    assert!(grade > 0.05, "a harder gear than neutral feels steeper");
    assert_eq!(crr, gravel);
    assert_eq!(draft, 0.35);
    let mut plain = road;
    plain.feel.virtual_shifting = false;
    assert_eq!(TrainerDirector::control(None, Some(plain), false), Control::Road { grade: 0.05, crr: gravel, draft: 0.35 });
}

#[test]
fn a_high_gear_holds_its_grade_through_cadence_wobble() {
    let feel = TrainerFeel { virtual_shifting: true, ..TrainerFeel::STANDARD };
    // 88 rpm ± 3, as a steady rider's power meter reads it second to second.
    let wobble = [88.0, 91.0, 85.0, 89.0, 86.0, 90.0, 91.0, 85.0, 87.0, 88.0, 85.0, 91.0, 89.0, 86.0, 90.0, 85.0, 88.0, 91.0, 86.0, 89.0];
    let resends = |averaged: bool| {
        let (mut director, mut average, mut sent, mut grades) = (TrainerDirector::new(), CadenceAverage::default(), 0, vec![]);
        for cadence in wobble.iter().chain(&wobble).chain(&wobble).copied() {
            average.add(Some(cadence));
            let road = Road { feel, gear: 22, cadence: if averaged { average.value() } else { Some(cadence) }, ..Road::new(0.01, 0.004, 0.0) };
            let control = TrainerDirector::control(None, Some(road), false);
            if let Control::Road { grade, .. } = control {
                grades.push(grade);
            }
            sent += director.commands(control, None).iter().filter(|c| matches!(c, TrainerCommand::Simulation { .. })).count();
        }
        let tail = &grades[CadenceAverage::WINDOW_S..];
        (sent, tail.iter().copied().fold(f64::MIN, f64::max) - tail.iter().copied().fold(f64::MAX, f64::min))
    };
    let (raw, smoothed) = (resends(false), resends(true));
    assert!(raw.0 > wobble.len() * 2, "unsmoothed, the grade goes out most seconds: {}", raw.0);
    assert!(smoothed.0 * 2 < raw.0, "averaged, under half as often: {} vs {}", smoothed.0, raw.0);
    assert!(smoothed.1 < raw.1 / 2.0, "and swings under half as far: {} vs {}", smoothed.1, raw.1);
}

#[test]
fn the_cadence_average_covers_three_seconds_and_forgets_a_lost_sensor() {
    let mut average = CadenceAverage::default();
    assert_eq!(average.value(), None);
    for cadence in [60.0, 90.0, 90.0, 90.0] {
        average.add(Some(cadence));
    }
    assert_eq!(average.value(), Some(90.0), "the last 3 s only");
    average.add(None);
    assert_eq!(average.value(), None);
}

#[test]
fn road_feel_scales_with_surface_and_speed() {
    let on = |s, speed| RoadFeel::on(s, speed, 1.0);
    assert_eq!(on(RoadSurface::Cobbles, 0.5), RoadFeel::OFF);
    assert!(on(RoadSurface::Asphalt, 10.0).is_off());
    let (slow, fast) = (on(RoadSurface::Cobbles, 2.0), on(RoadSurface::Cobbles, 12.0));
    assert!(slow.intensity < fast.intensity);
    assert_eq!(fast.intensity, 55);
    assert!(on(RoadSurface::Gravel, 12.0).intensity < fast.intensity);
    assert!(on(RoadSurface::Worn, 12.0).intensity < on(RoadSurface::Bricks, 12.0).intensity);
    assert!(RoadSurface::ALL.iter().all(|&s| on(s, 20.0).intensity % 5 == 0 && on(s, 20.0).intensity <= 60));
}

#[test]
fn the_riders_strength_scales_the_feel_and_off_sends_none() {
    let cobbles = RoadSurface::Cobbles;
    assert_eq!(RoadFeel::on(cobbles, 12.0, 0.5).intensity, 30);
    assert_eq!(RoadFeel::on(cobbles, 12.0, 1.5).intensity, 85);
    assert_eq!(RoadFeel::on(cobbles, 12.0, 9.0).intensity, 85, "held at the largest strength");
    assert_eq!(RoadFeel::on(RoadSurface::Gravel, 12.0, 1.5).intensity % 5, 0);
    assert_eq!(RoadFeel::on(cobbles, 12.0, 0.0), RoadFeel::OFF);
    assert_eq!(TrainerFeel::STANDARD.road_feel_on(cobbles, 12.0), RoadFeel::on(cobbles, 12.0, 1.0));
    assert_eq!(TrainerFeel { road_feel: false, ..TrainerFeel::STANDARD }.road_feel_on(cobbles, 12.0), RoadFeel::OFF);
    assert_eq!(TrainerFeel { road_feel_strength: 0.25, ..TrainerFeel::STANDARD }.road_feel_on(cobbles, 12.0).intensity, 15);
}

#[test]
fn tacx_road_feel_encodes_page_fc() {
    // Hard cobblestones at 50%: A4 09 4F 05 | FC 00 00 00 00 03 32 00 | XOR of the twelve bytes before it.
    assert_eq!(
        tacx_neo::command(RoadFeel::new(RoadSurface::Cobbles, 50)),
        vec![0xA4, 0x09, 0x4F, 0x05, 0xFC, 0x00, 0x00, 0x00, 0x00, 0x03, 0x32, 0x00, 0x2A]
    );
    // A frame Tacx's own app sends, and a page 16 broadcast the trainer sends, checksums as captured.
    assert_eq!(tacx_neo::message(&[0xFC, 0x00, 0x01, 0x58, 0x00, 0x00, 0x00, 0x00], 5, true).last(), Some(&0x42));
    assert_eq!(tacx_neo::message(&[0x10, 0x19, 0xDC, 0x7E, 0x00, 0x00, 0xFF, 0x24], 5, false).last(), Some(&0x96));
    let off = tacx_neo::command(RoadFeel::OFF);
    assert!(off[9] == 0 && off[10] == 0);
    assert_eq!(tacx_neo::surface(RoadSurface::Gravel), 7);
    assert_eq!(tacx_neo::surface(RoadSurface::Boardwalk), 9);
    assert_eq!(tacx_neo::surface(RoadSurface::Bricks), 5);
    assert_eq!(tacx_neo::SERVICE, "6E40FEC1-B5A3-F393-E0A9-E50E24DCCA9E");
    assert_eq!(tacx_neo::WRITE_CHARACTERISTIC, "6E40FEC3-B5A3-F393-E0A9-E50E24DCCA9E");
}

#[test]
fn each_gravel_grade_feels_its_own_way() {
    use RoadSurface::*;
    let grades = [Hardpack, Gravel, Forest, Chunky, Sand];
    let feel = |s| (RoadFeel::on(s, 12.0, 1.0).intensity, tacx_neo::surface(s));
    // Hardpack hums as gravel, chunky shakes hardest short of cobbles, sand rides soft; the rougher ones are off-road.
    assert_eq!(grades.map(feel), [(20, 7), (25, 7), (25, 6), (40, 6), (10, 6)]);
    assert!(feel(Chunky).0 < feel(Cobbles).0);
    let mut distinct = grades.map(feel).to_vec();
    distinct.dedup();
    assert_eq!(distinct.len(), grades.len());
}
