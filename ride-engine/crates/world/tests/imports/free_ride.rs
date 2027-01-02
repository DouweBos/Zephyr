//! Free rides on Aeolia: the road grows the way the rider turns, and the next ride carries on where the last stopped
//! (ZephyrKit's former `WorldTests.freeRidingTurnsTheWayYouAsk` and `FreeRideSpotTests`).
use crate::fixtures::aeolia;
use world::free_ride::{FreeRide, Growth, Spot, LOOKAHEAD_M};
use world::road::Traversal;
use world::world_map::Turn;

#[test]
fn free_riding_turns_the_way_you_ask() {
    let world = aeolia();
    let canal = world.roads.iter().find(|r| r.name == "Canal Road").unwrap();
    // Riding Canal Road to Polder Cross: left heads north up Polder Lane, right goes south down Sluice Road.
    let mut ride = FreeRide::new(world, Traversal { road: canal.id, forward: true });
    ride.turn = Turn::Right;
    assert!(ride.extend_if_needed(world, ride.route.length_m() - 100.0));
    let next = *ride.traversals.last().unwrap();
    assert_eq!(world.roads[next.road].name, "Sluice Road");
    assert_eq!(ride.turn, Turn::Straight);
    // The road only grows near its end, and what was ridden stays put.
    let before = ride.route.points[..50].to_vec();
    assert!(!ride.extend_if_needed(world, 0.0));
    ride.extend_if_needed(world, ride.route.length_m() - 10.0);
    assert_eq!(ride.route.points[..50], before[..]);
    assert!(!ride.route.is_loop);
}

#[test]
fn a_free_ride_carries_on_where_the_last_one_ended() {
    let world = aeolia();
    // Ride two roads out of Market Square and stop part-way along the second.
    let mut ride = Spot::market_square(world).free_ride(world).0;
    ride.extend_if_needed(world, ride.route.length_m() - 100.0);
    let stop = ride.route.junctions_m[0] + 300.0;
    let spot = ride.spot(world, stop);
    assert!(spot.traversal == ride.traversals[1] && (spot.metres - 300.0).abs() < 0.001);
    // The next one starts on that road, that way, that far along: the same point on the island.
    let (next, start_m) = spot.free_ride(world);
    assert!(next.traversals == [ride.traversals[1]] && (start_m - 300.0).abs() < 0.001);
    let (was, now) = (ride.route.position(stop), next.route.position(start_m));
    assert!((was.x - now.x).hypot(was.y - now.y) < 15.0);
    // Market Square stays where it was: the start of Market Lane.
    let market = Spot::market_square(world);
    assert!(market.metres == 0.0 && market.road_name(world) == Some("Market Lane"));
    // A spot right at a junction starts short of it, so the turn can still be picked.
    let (late, late_m) = Spot::new(spot.traversal, 1e6).free_ride(world);
    assert!(late_m < late.route.length_m() - LOOKAHEAD_M);
}

#[test]
fn turn_cards_show_each_way_on_and_the_one_chosen() {
    let world = aeolia();
    let canal = world.roads.iter().find(|r| r.name == "Canal Road").unwrap();
    let mut ride = FreeRide::new(world, Traversal { road: canal.id, forward: true });
    let near = ride.route.length_m() - 600.0;
    let choice = ride.turn_choice(world, near).unwrap();
    // At Polder Cross, left to right: Polder Lane north, Sluice Road south; straight on by default.
    assert_eq!(choice.junction.name, "Polder Cross");
    let roads: Vec<&str> = choice.branches.iter().map(|b| b.road.as_str()).collect();
    assert_eq!(roads.first(), Some(&"Polder Lane"));
    assert_eq!(roads.last(), Some(&"Sluice Road"));
    assert!(!choice.locked && (choice.to_junction_m - 600.0).abs() < 0.001);
    assert_eq!(choice.branches[choice.chosen].traversal, world.next(*ride.traversals.last().unwrap(), Turn::Straight));
    // Choosing a card's turn chooses that card, and its shape bends the way its arrow does.
    let right = choice.branches.last().unwrap().clone();
    assert!(right.angle < 0.0 && right.shape[0] == [0.0, 0.0] && right.shape.last().unwrap()[0] > 0.0);
    assert!(choice.branches[0].shape.last().unwrap()[0] < 0.0);
    ride.turn = right.turn;
    let chosen = ride.turn_choice(world, near).unwrap();
    assert_eq!(chosen.branches[chosen.chosen].road, "Sluice Road");
    // Within sight the way on is laid: the same junction, locked as chosen, until the rider passes it.
    assert!(ride.extend_if_needed(world, ride.route.length_m() - 100.0));
    let junction_m = ride.route.junctions_m[0];
    let locked = ride.turn_choice(world, junction_m - 100.0).unwrap();
    assert!(locked.locked && locked.junction.name == "Polder Cross" && locked.branches[locked.chosen].road == "Sluice Road");
    assert!((locked.to_junction_m - 100.0).abs() < 0.001);
    let past = ride.turn_choice(world, junction_m + 10.0).unwrap();
    assert!(!past.locked && past.junction.name != "Polder Cross");
}

#[test]
fn every_card_takes_its_own_way_on() {
    let world = aeolia();
    for road in &world.roads {
        for forward in [true, false] {
            let arriving = Traversal { road: road.id, forward };
            let branches = world::free_ride::branches(world, arriving);
            assert!(!branches.is_empty());
            for (i, b) in branches.iter().enumerate() {
                // Its turn takes it, no two cards take the same road, and they run left to right.
                assert_eq!(world.next(arriving, b.turn), b.traversal, "{} at the end of {}", b.road, road.name);
                assert!(branches[i + 1..].iter().all(|o| o.traversal != b.traversal && o.angle <= b.angle));
                assert!(!b.shape.is_empty());
            }
        }
    }
}

#[test]
fn a_free_ride_goes_through_summit_isles_gates_like_any_other_way_on() {
    let world = aeolia();
    let lane = world.roads.iter().find(|r| r.to == "gate-alpe-dhuez").expect("the Alpe's gate lane");
    // Down the lane to the gate: its card is the gate, towards the climb on its far side.
    let mut ride = FreeRide::new(world, Traversal { road: lane.id, forward: true });
    let choice = ride.turn_choice(world, 0.0).expect("the gate ahead");
    let gate = &choice.branches[choice.chosen];
    assert_eq!((gate.road.as_str(), gate.towards.as_deref()), ("Alpe d'Huez gate", Some("Alpe d'Huez")), "{:?}", choice.branches);
    assert!(gate.segment.is_some() && !gate.shape.is_empty(), "{gate:?}");
    assert!(choice.branches.iter().all(|b| !b.road.ends_with("Spur")), "a spur is no way on");
    // Through it: the road grows through the portal onto the climb, the gate a level 10 m of it.
    assert!(ride.extend_if_needed(world, ride.route.length_m() - 100.0));
    assert!(ride.extend_if_needed(world, ride.route.length_m() - 100.0));
    let climb = world.roads[ride.traversals[2].road].clone();
    assert_eq!((climb.from.as_str(), climb.to.as_str()), ("alpe-dhuez-foot", "alpe-dhuez-top"));
    assert_eq!(ride.route.portals_m, [lane.length_m()]);
    assert!(ride.turn_road(world).iter().all(|s| (s.x - climb.samples[0].x).hypot(s.y - climb.samples[0].y) < 20_000.0));
    // Stopped in the gate, the next ride starts on the climb.
    let spot = ride.spot(world, lane.length_m() + 5.0);
    assert_eq!(spot.traversal, ride.traversals[2]);
    // Over the top, on past the summit arch and back through the return gate to the plaza.
    for _ in 0..3 {
        ride.extend_if_needed(world, ride.route.length_m() - 100.0);
    }
    let back = ride.traversals.iter().position(|t| world.portal(t.road).is_some_and(|p| p.to == "gate-alpe-dhuez")).expect("the return gate");
    assert_eq!(world.roads[ride.traversals[back + 1].road].id, lane.id, "back up the lane to the plaza");
}

#[test]
fn offline_a_way_on_into_missing_ground_turns_the_rider_round() {
    let world = aeolia();
    let canal = world.roads.iter().find(|r| r.name == "Canal Road").unwrap();
    let sluice = world.roads.iter().find(|r| r.name == "Sluice Road").unwrap().id;
    let arriving = Traversal { road: canal.id, forward: true };
    // Right at Polder Cross is Sluice Road, whose ground isn't on the device: the ride turns back up Canal Road.
    let mut ride = FreeRide::new(world, arriving);
    ride.turn = Turn::Right;
    let near = ride.route.length_m() - 100.0;
    assert_eq!(ride.extend_within(world, near, |t| t.road != sluice), Growth::TurnedRound);
    assert_eq!(ride.traversals, [arriving, Traversal { road: canal.id, forward: false }]);
    assert_eq!(ride.turn, Turn::Straight);
    // Every way on at the junction is fetched ahead; with Sluice Road there, the ride takes it.
    let mut ride = FreeRide::new(world, arriving);
    assert!(ride.ways_ahead(world).iter().any(|t| t.road == sluice) && ride.ways_ahead(world).len() >= 2);
    ride.turn = Turn::Right;
    assert_eq!(ride.extend_within(world, near, |_| true), Growth::Grew);
    assert_eq!(ride.traversals.last().unwrap().road, sluice);
    assert_eq!(ride.extend_within(world, 0.0, |_| false), Growth::Same);
}
