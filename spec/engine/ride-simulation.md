# Ride simulation

How Zephyr Ride turns watts into speed on a road, rides a group of riders round you with the draft each gives the others, generates its island and the roads and routes across it, tells the trainer what gradient to simulate, and fits a workout to a route. Everything runs on the device in ZephyrKit, offline.

**Level:** engine<br>
**Used by:** [Zephyr Ride](../composites/zephyr-ride.md)

## Model

Status: observed

- **Speed from power:** the standard steady-state cycling power equation: rolling resistance + gravity on the gradient + aerodynamic drag + drivetrain loss, solved for speed each tick, with the rider's and bike's mass (plus about 1 kg for the wheels' rotation, convention: Zephyr) as inertia so speed changes take time (coefficients unreviewed).
- **Drafting:** a rider's slipstream takes a share of the air drag off whoever rides behind it: about 38% on the wheel (0.3 m between wheels) and 28% at 1.4 m [E2], falling exponentially with the gap and gone past 12 m centre to centre; Blocken's CFD gives a little less on the wheel (27% upright) [E3]. The share falls off fast as the follower moves to one side of the wheel [E6]. In a line each wake takes its share of what the others leave, 1 − Π(1 − sᵢ), which gives about 40, 53 and 59% to riders two, three and four of a tight line, close to the 45, 55 and 57% measured in a team pursuit [E4], capped at 90% for the middle of a big bunch [E5]. The rider in front gets up to 3% from a wheel right behind them [E3]. Only air drag shrinks, so a draft matters most on the flat and fast, and little up a steep climb (Status: observed).
- **The group:** seven bots with seeded weights (58–86 kg), FTPs (2.6–4.3 W/kg) and habits ride the same power model with their own draft. Within 150 m of you they ride with you, each settling at their own spot round you (one on the wheel ahead, others ahead and behind), the group stretching out on climbs; they answer a change in your speed after 0.4–1.2 s. Each bot can surge to 160% of FTP while their W′ lasts (18 kJ, won back at 40% of the power they ride under FTP), then only holds 95% of FTP, so the weaker ones are dropped on climbs and attacks; further off, they ride their own pace (55–75% of FTP on the flat, harder uphill, easing downhill and coasting down steep descents) until the road brings them back within reach. Riders keep to the right-hand half of the road, steer onto a wheel in front, out round one they're closing on and never into someone alongside; nobody rides through a wheel in front. You steer onto the wheel ahead as well, as in Zwift. The same seed gives the same ride (convention: Zephyr).
- **The island:** Aeolia, a height field from fixed-seed noise: an island about 25 by 21 km with a wandering coastline, polders in the west at 5.5 m behind their dykes, rolling hills (about 20–210 m) in the middle and a mountain massif in the north-east rising past 1,000 m with ridged crests (convention: Zephyr).
- **Roads:** 21 roads drawn between 13 junctions as Catmull-Rom splines through hand-placed bends, sampled evenly every 10 m. A road's height is the ground under it smoothed over ±200 m, pinned to its junctions' heights (each the average ground round the junction) and held under 10% by clamping passes that ease each change of grade. Pass roads climb at an even grade through hairpins instead. The ground is levelled to the road out to 9 m either side and eases back to the hillside like a cutting or a bank (convention: Zephyr).
- **Routes:** twelve named loops, each a list of junctions joined by the roads between them, resampled evenly so the loop closes on itself; laps follow on. Climbs are stretches averaging 3% or more over at least 400 m (convention: Zephyr).
- **Free ride:** an open route that starts on a road and grows 400 m before each junction by the rider's turn: the departure turning sharpest left, the one most nearly straight on, or the sharpest right; turning back is only for dead ends. What's been ridden never changes (convention: Zephyr).
- **Trainer:** in free ride the trainer gets FTMS indoor bike simulation (grade, wind 0, Crr, CdA), with the grade scaled by a trainer difficulty of 50% by default (convention: Zwift's default) and the wind resistance cut by the rider's draft (rounded to 5%), so a wheel feels easier under the legs as it does on the road; in a workout it stays in ERG (unreviewed).
- **Route workouts:** the workout's intervals are laid along the route by the distance the rider will cover at each step's target power. The route and starting point are chosen to maximise the share of hard-interval time on climbs of at least 3% (convention: Zephyr).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| CdA | 0.32 m² (hoods) | unreviewed |
| Crr | 0.004 (road tyres on asphalt) | unreviewed |
| Drivetrain efficiency | 97.5% | unreviewed |
| Bike mass | 8 kg (rider mass from the profile) | unreviewed |
| Air density | 1.225 kg/m³ | unreviewed |
| Draft on the wheel | 41% at touching wheels, 38% at 0.3 m, 28% at 1.4 m; falls by e every 3.6 m of gap | [E2], [E3] |
| Draft reach | 12 m centre to centre (a 1.7 m bike) | convention: Zephyr |
| Off the wheel | Gaussian, σ 0.3 m of lateral offset | [E6] (shape: convention: Zephyr) |
| Several wakes | 1 − Π(1 − sᵢ), at most 90% | [E4], [E5] |
| Front rider's gain | up to 3%, falling by e every 0.8 m | [E3] |
| Group | 7 bots, 58–86 kg, FTP 2.6–4.3 W/kg, solo pace 55–75% FTP | convention: Zephyr |
| Bot reserve | W′ 18 kJ; surges to 160% FTP, 95% once empty; recovers at 40% of the power under FTP | unreviewed |
| Riding together | within 150 m; spots 3–13 m ahead and behind, 1.5× apart on 8% | convention: Zephyr |
| Lanes | 1.2–4.3 m right of the centre line, 0.7 m shoulder to shoulder | convention: Zephyr |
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
- [Engine] Given one rider ahead, when the gap between wheels grows, then the draft falls from about 38% at 0.3 m to 28% at 1.4 m and to nothing past reach. test `GroupRideTests.swift#savingFallsWithTheGapBehindOneRider`
- [Engine] Given a rider riding beside the wheel, when the offset grows, then the draft falls away quickly. test `GroupRideTests.swift#ridingOffTheWheelLosesTheDraft`
- [Engine] Given a tight line of four, when their drafts are worked out, then each further back saves more, the front rider a little. test `GroupRideTests.swift#aLineSavesMoreTheFurtherBackYouRide`
- [Engine] Given a draft, when the power model runs, then the same speed needs less power on the flat and about the same up a steep climb. test `GroupRideTests.swift#aDraftNeedsLessPowerForTheSameSpeed`
- [Engine] Given a group ride, when it's ridden twice from the same seed, then it's the same ride. test `GroupRideTests.swift#theSameSeedRidesTheSameRide`
- [Engine] Given a steady rider, when they ride with the group, then most of the group stays with them and they ride in its draft; the bots draft each other. test `GroupRideTests.swift#aSteadyRiderRidesInTheGroupAndDrafts`, test `GroupRideTests.swift#botsDraftEachOther`
- [Engine] Given an attack up a climb, when the group answers, then the weaker riders are dropped and the group strings out. test `GroupRideTests.swift#anAttackOnAClimbDropsTheWeakerRiders`
- [Engine] Given an easy rider, when the group rides its own pace, then stronger riders ride away. test `GroupRideTests.swift#strongerRidersRideAwayFromAnEasyOne`
- [Engine] Given riders dropped by a surge, when the pace eases, then they come back to the group. test `GroupRideTests.swift#droppedRidersRegroupWhenThePaceEases`
- [Engine] Given a group ride, when it runs, then no two riders overlap and everyone stays on their half of the road. test `GroupRideTests.swift#ridersNeverRideThroughEachOther`
- [Engine] Given the group, when the rider list is read, then it runs front to back with you in it, gaps in seconds at your speed. test `GroupRideTests.swift#theRiderListRunsFrontToBackWithYouInIt`
- [Engine] Given an open road, when a group starts, then every rider starts on the road. test `GroupRideTests.swift#anOpenRoadStartsTheGroupOnTheRoad`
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

Last reviewed: 2026-12-27

This review covered drafting and the group only; the rest of the model is still unreviewed.

- [E2] Kyle CR (1979). Reduction of wind resistance and power output of racing cyclists and runners travelling in groups. Ergonomics 22(4):387–397. https://doi.org/10.1080/00140137908924623. Supports: a trailing cyclist's drag falls by about 38% at 0.3 m, about 28% at 1.4 m (as cited by later reviews), power over 30% lower at racing speed. Grade: moderate
- [E3] Blocken B, Defraeye T, Koninckx E, Carmeliet J, Hespel P (2013). CFD simulations of the aerodynamic drag of two drafting cyclists. Computers & Fluids 71:435–445. https://doi.org/10.1016/j.compfluid.2012.11.012. Supports: trailing rider 27.1% (upright) to 13.8% (time trial) less drag at 0.01 m, falling with separation; the leading rider 0.8–2.6% less. Grade: moderate
- [E4] Barry N, Burton D, Sheridan J, Thompson M, Brown NAT (2015). Aerodynamic drag interactions between cyclists in a team pursuit. Sports Engineering 18:93–103. https://doi.org/10.1007/s12283-015-0172-8. Supports: positions 1–4 of a line save 5, 45, 55 and 57%. Grade: moderate
- [E5] Blocken B, van Druenen T, Toparlar Y, Malizia F, Mannion P, Andrianne T, Marchal T, Maas GJ, Diepens J (2018). Aerodynamic drag in cycling pelotons: new insights by CFD simulation and wind tunnel testing. J Wind Eng Ind Aerodyn 179:319–337. https://doi.org/10.1016/j.jweia.2018.06.011. Supports: riders in the middle and rear of a 121-rider peloton see 5–10% of a lone rider's drag. Grade: moderate
- [E6] Zdravkovich MM, Ashcroft MW, Chisholm SJ, Hicks N (1996). Effect of cyclist's posture and vicinity of another cyclist on aerodynamic drag. In: Haake S (ed.), The Engineering of Sport, Balkema, 21–28; with Barry et al.'s full-scale wind-tunnel tests (2014). Supports: the drafting benefit is lost quickly with lateral offset. Grade: limited (the Gaussian's width is ours)
- The literature leaves open: drafting on climbs (Blocken's uphill study finds it still worth a few percent at 7.5% and 25 km/h, which the model gives through speed alone), crosswinds (echelons), and the bunch's drag between a line of four and a peloton.
- Claims for the first review: the power-equation coefficients (Martin et al. 1998 validated the model on the road), typical CdA and Crr for amateurs, how much grade scaling indoor riders prefer.

## Open questions

- Junction crests: grade can change by up to 2.5% per 10 m where two roads meet at different grades. Round the profile over the junction, or leave the honest crest? Owner: Douwe.
- Should a heavier rider's speed on climbs use the profile weight (fair to physics) or a fixed weight (fair between riders)? Physics proposed; the bots ride by their own weights too. Owner: Douwe.
- Should the group be scaled to the rider (bots' FTPs round yours) rather than a fixed 2.6–4.3 W/kg spread, so a very strong or very new rider still has company? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RidePhysics.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/Drafting.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/GroupRide.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/GroupRider.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/Route.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RouteLibrary.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RouteWorkout.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/IslandTerrain.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadNetwork.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/WorldMap.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Noise.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/FTMS.swift`
