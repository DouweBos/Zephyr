# Equipment

The Garage's frames and wheels as the ride's physics rides them (a drag area and a mass each), the upgrade stages a frame earns from the kilometres ridden on it, and drops, the currency Zephyr Ride rides earn to buy frames, wheels and kit in the Garage's shop. The server owns all of it; the ride engine only rides the numbers it's handed.

**Level:** engine<br>
**Used by:** [Garage](../composites/garage.md), [Ride simulation](ride-simulation.md), [Progression](progression.md), [Zephyr Ride](../composites/zephyr-ride.md)

## Model

Status: observed

- **Bikes ride differently.** Each frame and wheelset has a drag area change against the standard bike (ΔCdA, m²) and a mass (kg). The ride's physics rides the rider's own CdA (0.32 m² on the hoods, [Ride simulation](ride-simulation.md)) plus the frame's and the wheels' ΔCdA, and the rider's mass plus the frame's and the wheels' kg in place of the standard 8 kg. The standard bike, the Allround frame on Carbon 50 wheels, is exactly the old one (ΔCdA 0, 8.0 kg), so the world's riders and the pacers, who all ride it, are unchanged (confirmed by the maintainer, 2026-12-31; values unreviewed).
- **Modest differences.** The fastest flat setup (Gale at stage 5 on Deep 80s) is 0.018 m² slipperier than the standard bike, about 15 W at 40 km/h and 1.8% more speed at 250 W on the flat for a 75 kg rider; the lightest (Ascent at stage 5 on Climb 30s, 6.86 kg) is 1.1 kg lighter, about 1.2% more speed up an 8% climb at 4 W/kg and 0.3% less on the flat. Climbing bikes are lighter and a little draggier, aero bikes slipperier and heavier. The order of size follows published wind-tunnel savings for aero frames (several watts at 40 km/h) and deep wheels (a few watts) and the 6.8 kg the UCI allows as a race bike's least weight (unreviewed).
- **The trainer feels the road, not the bike.** Only the world's speed changes: the trainer is told the same CdA as before, so equipment never changes resistance in SIM or a target in ERG (convention: Zephyr, as Zwift's bikes do). The bike's mass is part of the mass virtual shifting works from, as it is of the world's.
- **Stars.** The Garage shows each item's aero and weight as one to five stars in half stars, a straight line over each kind's range: frames from ΔCdA +0.004 (1) to −0.012 m² (5) and from 7.0 (1) to 5.6 kg (5); wheels from +0.003 (1) to −0.006 m² (5) and from 1.9 (1) to 1.2 kg (5). The server answers the stars with the numbers, so every client shows the same (convention: Zephyr).
- **Upgrade stages.** The Ascent and the Gale have five stages, stage 1 when bought. Each later stage comes from the kilometres ridden on that frame in Zephyr Ride: stage 2 at 50 km, 3 at 150, 4 at 300 and 5 at 500 (a Zwift-like ladder, unreviewed); each takes 0.06 kg off the Ascent or 0.001 m² off the Gale's ΔCdA. The Allround has none.
- **Drops.** Every Zephyr Ride ride earns 20 drops a kilometre and 2 a metre climbed (about 1,200 for an hour at 30 km/h with 300 m of climbing), from the distance and climbing the server holds for the ride; rides from other services earn none, as drops are spent in Zephyr Ride's world (convention: Zephyr, after Zwift's drops; unreviewed). Drops have no daily cap and never expire. The balance is what's earned less what's been spent.
- **The shop.** Frames, wheels and two shop-only kit designs (Hoops and Split) have a price in drops and a level they can be bought from; the standard frame and both standard wheelsets are free. A purchase is the rider's for good: bought items are kept per rider by the server, the one thing in progression that's stored, since nothing else records a choice to spend.
- **Judged from the server's records.** A ride uploaded from a device says which frame and wheels it rode (a claim, like its route); the server keeps the claim only for items the rider owned when the ride started, so only owned frames gather kilometres. Drops, kilometres and stages are worked out on the server from the stored rides and purchases, the same for every client; the devices show what it answered (convention: Zephyr, an online game; [Progression](progression.md)).
- **Events and races.** The bike counts there too, as in Zwift: equipment is part of the game, the gaps are small, and a race field is drawn round your category, not your bike (best guess; see Open questions).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Allround frame (standard, free) | ΔCdA 0, 6.50 kg | unreviewed |
| Ascent frame (climbing) | ΔCdA +0.002 m², 5.85 kg; 30,000 drops from level 6 | unreviewed |
| Gale frame (aero) | ΔCdA −0.008 m², 6.90 kg; 40,000 drops from level 10 | unreviewed |
| Gravel frame (gravel) | ΔCdA +0.020 m² (wider tyres, a taller front), 7.60 kg; gravel tyres (Crr by surface, [Ride simulation](ride-simulation.md)): about 0.75× the road tyres' on hardpack, fine and forest, 0.7× on chunky and sand, 1.25× on paved surfaces; 20,000 drops from level 3 (observed) | ΔCdA: 40 mm tyres about +0.012–0.013 m² over 25–28 mm [E1] [E3], a tread about +0.005 [E2]; the taller front not counted (see Open questions); tyre factors [Ride simulation](ride-simulation.md) [E3]; mass and price unreviewed |
| Alloy 30 wheels (free, 30 mm) | ΔCdA +0.003 m², 1.85 kg | unreviewed |
| Carbon 50 wheels (standard, free, 50 mm) | ΔCdA 0, 1.50 kg | unreviewed |
| Climb 30 wheels (30 mm) | ΔCdA +0.002 m², 1.25 kg; 18,000 drops from level 4 | unreviewed |
| Deep 80 wheels (80 mm) | ΔCdA −0.006 m², 1.70 kg; 25,000 drops from level 5 | unreviewed |
| Hoops and Split kits | 12,000 and 15,000 drops, from level 1 | unreviewed |
| Stage kilometres | 50, 150, 300, 500 km for stages 2–5 | unreviewed |
| Stage gain | Ascent −0.06 kg, Gale −0.001 m² a stage | unreviewed |
| Drops | 20 a km, 2 a metre climbed, Zephyr Ride rides only | unreviewed |
| Star ranges | frames +0.004 to −0.012 m², 7.0 to 5.6 kg; wheels +0.003 to −0.006 m², 1.9 to 1.2 kg | convention: Zephyr |

## Rules

Status: observed

- [Engine] Given the standard frame and wheels, when the shop is read, then they're free, owned, ΔCdA 0 and 8.0 kg together, the old standard bike. test `equipment.test.ts#theStandardBikeIsTheOldOneAndFree`
- [Engine] Given each item's numbers, when its stars are read, then they follow the kind's range in half stars. test `equipment.test.ts#starsFollowTheNumbersInHalfStars`
- [Engine] Given the best aero setup, when a ride rides 250 W on the flat, then it's 1–3% faster than the standard bike; the climbing setup is faster up 8%. test `sim_equipment.rs#the_best_aero_setup_is_a_few_percent_faster_on_the_flat`, test `sim_equipment.rs#the_climbing_setup_is_faster_uphill_and_slower_on_the_flat`
- [Engine] Given the Gravel frame, when a ride rides 250 W, then it's faster than the standard bike on hardpack and chunky gravel and slower on asphalt. test `sim_equipment.rs#the_gravel_bike_rolls_easier_on_gravel_and_harder_on_asphalt` (observed)
- [Engine] Given a ride's setup with a bike, when the ride starts, then its physics rides the bike's drag and mass, and the world's riders keep the standard bike. test `sim_equipment.rs#a_ride_rides_the_bike_it_was_set_up_with`
- [Engine] Given Zephyr Ride rides and rides from other services, when drops are read, then only Zephyr's earn, 20 a km and 2 a metre climbed, less what was spent. test `equipment.test.ts#dropsComeFromZephyrRidesDistanceAndClimbingLessSpending`
- [Engine] Given kilometres ridden on a staged frame, when its stage is read, then it follows the 50/150/300/500 km ladder with what the next stage gives. test `equipment.test.ts#stagesFollowTheKilometresRiddenOnThatFrame`
- [Engine] Given a ride on a frame the rider didn't own when it started, when kilometres are read, then it gathers none. test `equipment.test.ts#onlyFramesOwnedAtTheRidesStartGatherKilometres`
- [Engine] Given a ride that earns drops and reaches a stage, when its moment is read, then it carries both. test `equipment.test.ts#aRideMomentCarriesItsDropsAndANewStage`
- [Engine] Given a purchase, when the server takes it, then it needs the level and the drops, and an item is bought once. test `garage.test.ts#buys an item with enough drops and the level`, test `garage.test.ts#refuses an item below its level, without the drops or bought before`
- [Engine] Given a device's ride claiming a frame, when the server stores it, then the claim stays only for an item the rider owned. test `garage.test.ts#keeps a ride's bike only when the rider owned it`

## Evidence

Status: observed

Last reviewed: never

Only the Gravel frame's row has been reviewed (2027-01-02, [E1]–[E4]); every other value is unreviewed and listed in the README's TODO to review for the maintainer to tune.

- [E1] Swiss Side. Aero tip: gravel tyre width effect. https://www.swissside.com/blogs/aero-tips/swiss-side-aero-tip-aerodynamics-of-gravel-riding. Supports: in the wind tunnel, each 10 mm of gravel tyre width added about 3.6 W at 30 km/h and almost 12 W at 45 km/h (about 0.010 m² of CdA), consistent across two brands. Grade: practice (a wheel maker's tunnel data)
- [E2] Klötzer J (2023). Aerodynamic gravel bikes in the wind tunnel: are aero gravel bikes the future? TOUR, 2023-12-09. https://www.tour-magazin.de/en/aero-road-bike/aerodynamic-gravel-bikes-in-the-wind-tunnel-are-aero-gravel-bikes-the-future/. Supports: at 35 km/h slick tyres saved about 3 W over knobbly ones of the same width (about 0.005 m²), 40 to 34 mm about 2 W more; a typical gravel bike needs almost 40 W more than a fast aero road bike at 30 km/h, half of it air. Grade: practice (magazine tunnel test)
- [E3] Croxton J (2025). Lab tested: 40mm road tyres are faster for nearly everyone, and here's why. Cyclingnews, 2025-03-17. https://www.cyclingnews.com/features/lab-tested-40mm-road-tyres-are-faster-for-nearly-everyone-and-heres-why. Supports: a 40 mm tyre cost 5.7 W of drag at 9 m/s over a 28 mm one on the same rim (about 0.013 m², bike only), and rolled easier on cobbles and a little harder on tarmac. Grade: practice (magazine lab test)
- [E4] Bertucci WM, Rogier S, Reiser RF (2013). Evaluation of aerodynamic and rolling resistances in mountain-bike field conditions. J Sports Sci 31(14):1606–1613. https://doi.org/10.1080/02640414.2013.792945. Supports: seated mountain-bike riders' CdA 0.357 ± 0.023 m², above a road rider on the hoods, so a more upright front adds drag; knobby tyres roll about 21% harder than smooth ones. Grade: limited (field study, mountain bikes)

Disagreements and gaps: no source has been checked for the amateur hoods CdA the deltas add to, nor for any road frame's or wheel's wind-tunnel saving. The Gravel frame's ΔCdA was raised from +0.010 to +0.020 m², as the tyres alone cost more than 0.010 [E1] [E3]; no study isolates a gravel bike's taller front, and its 7.60 kg sits past the frames' 7.0 kg one-star end.

## Open questions

- Should the bike count in races and events, as in Zwift (built that way), or should events ride everyone on the standard bike so only legs count? Owner: the maintainer.
- Are the stage ladder, the drop rates and the prices about right (a 40,000-drop frame is about 33 hours of riding)? Owner: the maintainer.
- The Gravel frame's ΔCdA: +0.020 m² counts the wider, treaded tyres [E1] [E2] [E3] but not a taller, wider front; an upright position could add another 0.01–0.03 m² [E4]. At +0.020 the gravel bike is only about 0.6% faster than the road bike on hardpack at 250 W (about 2% on fine, 7% on chunky). Keep +0.020, or count the position too and accept it losing on hardpack? Owner: the maintainer.

## Implementations

- `engine/src/progress/equipment.ts`, `engine/src/progress/snapshot.ts` (the shop in GET /api/achievements' Garage part)
- `backend/src/garage.ts` (POST /api/garage/buy, the purchases, the ride's bike kept or dropped), `backend/migrations/0011_garage.sql`, `api/src/garage.ts`
- `ride-engine/crates/sim/src/physics.rs`, `ride-engine/crates/sim/src/ride/mod.rs`, `ride-engine/crates/ride_core/src/live/host/setup.rs`
- `Packages/ZephyrKit/Sources/ZephyrKit/Progress/GarageShop.swift`
