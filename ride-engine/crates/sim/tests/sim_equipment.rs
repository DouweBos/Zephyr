//! The Garage's frames and wheels in the ride's physics (spec/engine/equipment.md): modest gaps, climbing bikes
//! lighter, aero bikes slipperier, and only your own bike changes.

use sim::physics::{Bike, RidePhysics};
use sim::surface::{RoadSurface, Tyres};
use sim::ride::{RideSession, RideSetup};
use sim::route::{RoadSample, Route, RouteStyle};
use sim::trainer::TrainerFeel;

/// The server's numbers for the standard bike and the two extremes (engine/src/progress/equipment.ts).
const STANDARD: Bike = Bike { cda_delta: 0.0, kg: 8.0, tyres: Tyres::Road };
/// Gale at stage 5 on Deep 80s.
const AERO: Bike = Bike { cda_delta: -0.012 - 0.006, kg: 6.9 - 0.0 + 1.7, tyres: Tyres::Road };
/// Ascent at stage 5 on Climb 30s.
const CLIMB: Bike = Bike { cda_delta: 0.002 + 0.002, kg: 5.61 + 1.25, tyres: Tyres::Road };

fn speed(bike: Bike, watts: f64, grade: f64) -> f64 {
    RidePhysics::new(75.0).with_bike(bike).steady_speed(watts, grade, 0.0)
}

#[test]
fn the_best_aero_setup_is_a_few_percent_faster_on_the_flat() {
    let gain = speed(AERO, 250.0, 0.0) / speed(STANDARD, 250.0, 0.0) - 1.0;
    assert!((0.01..0.03).contains(&gain), "aero gains {:.2}% at 250 W on the flat", gain * 100.0);
    assert_eq!(RidePhysics::new(75.0).with_bike(STANDARD), RidePhysics::new(75.0), "the standard bike is the old one");
}

#[test]
fn the_climbing_setup_is_faster_uphill_and_slower_on_the_flat() {
    let up = speed(CLIMB, 300.0, 0.08) / speed(STANDARD, 300.0, 0.08) - 1.0;
    assert!((0.005..0.025).contains(&up), "the climbing bike gains {:.2}% up 8%", up * 100.0);
    assert!(speed(CLIMB, 250.0, 0.0) < speed(STANDARD, 250.0, 0.0));
    assert!(speed(AERO, 300.0, 0.08) < speed(CLIMB, 300.0, 0.08), "the aero bike is the slower climber");
    // Nonsense from a client never makes a rocket: the standard bike stands in.
    assert_eq!(RidePhysics::new(75.0).with_bike(Bike { cda_delta: -0.3, kg: 0.5, tyres: Tyres::Road }), RidePhysics::new(75.0));
}

#[test]
fn a_ride_rides_the_bike_it_was_set_up_with() {
    let samples: Vec<RoadSample> = (0..=100).map(|k| RoadSample { x: k as f64 * 50.0, y: 0.0, elevation_m: 2.0 }).collect();
    let route = Route::new("flat", "Flat", RouteStyle::default(), &samples, false);
    let mut ride = RideSession::new(RideSetup {
        route,
        start_m: 0.0,
        ftp: 250.0,
        kg: 75.0,
        threshold_hr: 170.0,
        day: 9000,
        workout: None,
        pacer: None,
        second_of_day: 43_200.0,
        event: None,
        event_session_id: None,
        feel: TrainerFeel::default(),
    });
    ride.equip(AERO);
    assert!((ride.physics.cda - (0.32 - 0.018)).abs() < 1e-9);
    assert!((ride.physics.mass_kg() - (75.0 + 8.6)).abs() < 1e-9);
    assert_eq!(RidePhysics::new(75.0).cda, RidePhysics::STANDARD_CDA, "everyone else keeps the standard bike");
}

/// The Gravel frame on Carbon 50s, as the server sells it: more drag, a little heavier, wide tyres.
const GRAVEL: Bike = Bike { cda_delta: 0.020, kg: 7.6 + 1.5, tyres: Tyres::Gravel };

#[test]
fn the_gravel_bike_rolls_easier_on_gravel_and_harder_on_asphalt() {
    let on = |bike: Bike, surface: RoadSurface| {
        let mut p = RidePhysics::new(75.0).with_bike(bike);
        p.roll(surface);
        p.steady_speed(250.0, 0.0, 0.0)
    };
    for s in [RoadSurface::Hardpack, RoadSurface::Gravel, RoadSurface::Forest, RoadSurface::Chunky, RoadSurface::Sand] {
        assert!(on(GRAVEL, s) > on(STANDARD, s), "{s:?}: {} vs {}", on(GRAVEL, s), on(STANDARD, s));
    }
    assert!(on(GRAVEL, RoadSurface::Asphalt) < on(STANDARD, RoadSurface::Asphalt));
    // The rough grades gain most: chunky by more than hardpack.
    let gain = |s| on(GRAVEL, s) / on(STANDARD, s);
    assert!(gain(RoadSurface::Chunky) > gain(RoadSurface::Hardpack));
}
