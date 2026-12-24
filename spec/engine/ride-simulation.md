# Ride simulation

How Zephyr Ride turns watts into speed on a road, generates its routes, tells the trainer what gradient to simulate, and fits a workout to a route. Everything runs on the device in ZephyrKit, offline.

**Level:** engine<br>
**Used by:** [Zephyr Ride](../composites/zephyr-ride.md)

## Model

Status: observed

- **Speed from power:** the standard steady-state cycling power equation: rolling resistance + gravity on the gradient + aerodynamic drag + drivetrain loss, solved for speed each tick, with the rider's and bike's mass (plus about 1 kg for the wheels' rotation) as inertia so speed changes take time (unreviewed).
- **Routes:** closed loops generated from a seed and a style (flats, coast, hills, alpine), a point every 10 m. The grade is a slow random roll plus climbs, each followed by a descent; the loop's leftover height and gap are spread back over it so it ends where it starts, and laps follow on. Climbs are stretches averaging 3% or more over at least 400 m (convention: Zephyr).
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
| Style terrain | flats 2–4% climbs, 0.04 a km; coast 4–8%, 0.3–1.2 km, 0.12 a km; hills 4–8%, 0.8–3.5 km, 0.18 a km; alpine 5.5–9%, 4–11 km, 0.06 a km | convention: Zephyr |
| Climb threshold for intervals | ≥ 3% average | unreviewed |

## Rules

Status: observed

- [Engine] Given 250 W on the flat for a 75 kg rider, when speed settles, then it's about 36–38 km/h; up 8% about 11 km/h. test `RideTests.swift#flatSpeedMatchesThePowerModel`
- [Engine] Given a change in power, when the ride advances, then speed builds towards the steady speed rather than jumping. test `RideTests.swift#speedBuildsTowardsTheSteadyState`
- [Engine] Given a seed and a style, when a route is generated twice, then the points are identical and the loop closes. test `RideTests.swift#aSeedMakesTheSameClosedRouteEveryTime`
- [Engine] Given the styles, when routes are generated, then flats climb least and alpine most, with long climbs on every alpine route. test `RideTests.swift#stylesClimbAsTheirNamesSay`
- [Engine] Given a route, when the trainer's grade is read, then it changes smoothly from one 10 m point to the next. test `RideTests.swift#gradeIsSmoothedOverTheRoadAhead`
- [Engine] Given a threshold workout and hilly routes, when it's matched, then most of the hard time falls on climbs. test `RideTests.swift#hardIntervalsLandOnClimbs`
- [Engine] Given a grade, when the trainer is sent it, then it's an FTMS indoor bike simulation command. test `RideTests.swift#simulationCommandEncodesFTMS`

## Evidence

Status: observed

Last reviewed: never

- Claims for the first review: the power-equation coefficients (Martin et al. 1998 validated the model on the road), typical CdA and Crr for amateurs, how much grade scaling indoor riders prefer.

## Open questions

- Should a heavier rider's speed on climbs use the profile weight (fair to physics) or a fixed weight (fair between riders)? Physics proposed, as there are no other riders. Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RidePhysics.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/Route.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RouteLibrary.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RouteWorkout.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/FTMS.swift`
