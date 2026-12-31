//! Free rides on Aeolia: the road grows the way the rider turns, and the next ride carries on where the last stopped
//! (ZephyrKit's former `WorldTests.freeRidingTurnsTheWayYouAsk` and `FreeRideSpotTests`).
use crate::fixtures::aeolia;
use world::free_ride::{FreeRide, Spot, LOOKAHEAD_M};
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
    let spot = ride.spot(stop);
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
