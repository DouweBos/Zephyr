# Ride simulation

How Zephyr Ride turns watts into speed on a road, generates its island and the roads and routes across it, tells the trainer what gradient to simulate, and fits a workout to a route. Everything runs on the device in ZephyrKit, offline.

**Level:** engine<br>
**Used by:** [Zephyr Ride](../composites/zephyr-ride.md)

## Model

Status: observed

- **Speed from power:** the standard steady-state cycling power equation: rolling resistance + gravity on the gradient + aerodynamic drag + drivetrain loss, solved for speed each tick, with the rider's and bike's mass (plus about 1 kg for the wheels' rotation) as inertia so speed changes take time (unreviewed).
- **The island:** Aeolia, a height field from fixed-seed noise: an island about 25 by 21 km with a wandering coastline, polders in the west at 5.5 m behind their dykes, rolling hills (about 20–210 m) in the middle and a mountain massif in the north-east rising past 1,000 m with ridged crests (convention: Zephyr).
- **Roads:** 21 roads drawn between 13 junctions as Catmull-Rom splines through hand-placed bends, sampled evenly every 10 m. A road's height is the ground under it smoothed over ±200 m, pinned to its junctions' heights (each the average ground round the junction) and held under 10% by clamping passes that ease each change of grade. Pass roads climb at an even grade through hairpins instead. The ground is levelled to the road out to 9 m either side and eases back to the hillside like a cutting or a bank (convention: Zephyr).
- **Routes:** twelve named loops, each a list of junctions joined by the roads between them, resampled evenly so the loop closes on itself; laps follow on. Climbs are stretches averaging 3% or more over at least 400 m (convention: Zephyr).
- **Free ride:** an open route that starts on a road and grows 400 m before each junction by the rider's turn: the departure turning sharpest left, the one most nearly straight on, or the sharpest right; turning back is only for dead ends. What's been ridden never changes (convention: Zephyr).
- **Trainer:** in free ride the trainer gets FTMS indoor bike simulation (grade, wind 0, Crr, CdA), with the grade scaled by a trainer difficulty of 50% by default; in a workout it stays in ERG (unreviewed).
- **Route workouts:** the workout's intervals are laid along the route by the distance the rider will cover at each step's target power. The route and starting point are chosen to maximise the share of hard-interval time on climbs of at least 3% (unreviewed).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| CdA | 0.32 m² (hoods) | unreviewed |
| Crr | 0.004 (road tyres on asphalt) | unreviewed |
| Drivetrain efficiency | 97.5% | unreviewed |
| Bike mass | 8 kg (rider mass from the profile) | unreviewed |
| Air density | 1.225 kg/m³ | unreviewed |
| Trainer difficulty | 50% of the real grade | unreviewed |
| Grade smoothing | over the next 50 m | unreviewed |
| Climb | ≥ 3% average over ≥ 400 m | convention: Zephyr |
| Hard interval | target ≥ 88% FTP (sweet spot and up) or all out | convention: Zephyr |
| Steepest road | 10% | convention: Zephyr |
| Road height smoothing | ground averaged over ±20 points (±200 m) | convention: Zephyr |
| Pass roads | even grade, eased over the first and last 300 m; three sides of the Col du Vent (about 7–8%) | convention: Zephyr |
| Level shoulder | 9 m from the centre line, then a bank of 12 m plus 1.6 m per metre of height difference, up to 90 m | convention: Zephyr |
| Road width | 4.6 m each side: a 3 m lane and a 1.4 m red cycle lane | convention: Zephyr |
| Free-ride lookahead | the next road is added 400 m before the junction | convention: Zephyr |
| Climb threshold for intervals | ≥ 3% average | unreviewed |

## Rules

Status: observed

- [Engine] Given 250 W on the flat for a 75 kg rider, when speed settles, then it's about 36–38 km/h; up 8% about 11 km/h. test `RideTests.swift#flatSpeedMatchesThePowerModel`
- [Engine] Given a change in power, when the ride advances, then speed builds towards the steady speed rather than jumping. test `RideTests.swift#speedBuildsTowardsTheSteadyState`
- [Engine] Given the island, when it's generated twice, then its ground and roads are identical. test `WorldTests.swift#theIslandIsTheSameEveryTime`
- [Engine] Given the island, when it's sampled, then the polders sit at their level, the col above 700 m, and the sea beyond the coast. test `WorldTests.swift#theIslandHasPoldersHillsMountainsAndSea`
- [Engine] Given every road, when its grade is measured, then it's never steeper than 10% and never runs out to sea. test `WorldTests.swift#roadsStayRideable`
- [Engine] Given two roads, when they're compared, then they only meet at a junction they share. test `WorldTests.swift#roadsMeetOnlyAtJunctions`
- [Engine] Given a road, when the ground beside it is read, then it's level with the road. test `WorldTests.swift#theGroundIsLevelWithTheRoad`
- [Engine] Given every named route, when it's built, then it's a loop whose end meets its start in place and height. test `WorldTests.swift#everyRouteIsAClosedLoopThroughTheNetwork`
- [Engine] Given the styles, when routes are compared, then flats climb least and alpine most, with a climb of 5 km or more on every alpine route. test `WorldTests.swift#stylesClimbAsTheirNamesSay`
- [Engine] Given a free ride, when the rider nears a junction having picked a turn, then the road ahead grows that way, only near its end, and the road behind stays put. test `WorldTests.swift#freeRidingTurnsTheWayYouAsk`
- [Engine] Given every junction, when its roads are counted, then there are at least two, so free rides never dead-end. test `WorldTests.swift#everyJunctionHasAWayOn`
- [Engine] Given a route, when the trainer's grade is read, then it changes smoothly along a road and by less than 2.5% per 10 m over a crest at a junction. test `RideTests.swift#gradeIsSmoothedOverTheRoadAhead`
- [Engine] Given a threshold workout and hilly routes, when it's matched, then most of the hard time falls on climbs. test `RideTests.swift#hardIntervalsLandOnClimbs`
- [Engine] Given a grade, when the trainer is sent it, then it's an FTMS indoor bike simulation command. test `RideTests.swift#simulationCommandEncodesFTMS`

## Evidence

Status: observed

Last reviewed: never

- Claims for the first review: the power-equation coefficients (Martin et al. 1998 validated the model on the road), typical CdA and Crr for amateurs, how much grade scaling indoor riders prefer.

## Open questions

- Junction crests: grade can change by up to 2.5% per 10 m where two roads meet at different grades. Round the profile over the junction, or leave the honest crest? Owner: Douwe.
- Should a heavier rider's speed on climbs use the profile weight (fair to physics) or a fixed weight (fair between riders)? Physics proposed, as there are no other riders. Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RidePhysics.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/Route.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RouteLibrary.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RouteWorkout.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/IslandTerrain.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadNetwork.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/WorldMap.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Noise.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/FTMS.swift`
