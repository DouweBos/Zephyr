# Ride simulation

How Zephyr Ride turns watts into speed on a road, rides a group of riders round you with the draft each gives the others, generates its island and the roads and routes across it and what each road is made of, tells the trainer what gradient and surface to simulate and how hard to shake the bike, and fits a workout to a route. Everything runs on the device in ZephyrKit, offline.

**Level:** engine<br>
**Used by:** [Zephyr Ride](../composites/zephyr-ride.md)

## Model

Status: observed

- **Speed from power:** the standard steady-state cycling power equation: rolling resistance + gravity on the gradient + aerodynamic drag + drivetrain loss, solved for speed each tick, with the rider's and bike's mass (plus about 1 kg for the wheels' rotation, convention: Zephyr) as inertia so speed changes take time (coefficients unreviewed).
- **Drafting:** a rider's slipstream takes a share of the air drag off whoever rides behind it: about 38% on the wheel (0.3 m between wheels) and 28% at 1.4 m [E2], falling exponentially with the gap and gone past 12 m centre to centre; Blocken's CFD gives a little less on the wheel (27% upright) [E3]. The share falls off fast as the follower moves to one side of the wheel [E6]. In a line each wake takes its share of what the others leave, 1 − Π(1 − sᵢ), which gives about 40, 53 and 59% to riders two, three and four of a tight line, close to the 45, 55 and 57% measured in a team pursuit [E4], capped at 90% for the middle of a big bunch [E5]. The rider in front gets up to 3% from a wheel right behind them [E3]. Only air drag shrinks, so a draft matters most on the flat and fast, and little up a steep climb (Status: observed).
- **The group:** seven bots with seeded weights (58–86 kg), FTPs (2.6–4.3 W/kg) and habits ride the same power model with their own draft. Within 150 m of you they ride with you, each settling at their own spot round you (one on the wheel ahead, others ahead and behind), the group stretching out on climbs; they answer a change in your speed after 0.4–1.2 s. Each bot can surge to 160% of FTP while their W′ lasts (18 kJ, won back at 40% of the power they ride under FTP), then only holds 95% of FTP, so the weaker ones are dropped on climbs and attacks; further off, they ride their own pace (55–75% of FTP on the flat, harder uphill, easing downhill and coasting down steep descents) until the road brings them back within reach. Riders keep to the right-hand half of the road, steer onto a wheel in front, out round one they're closing on and never into someone alongside; nobody rides through a wheel in front. You steer onto the wheel ahead as well, as in Zwift. The same seed gives the same ride (convention: Zephyr). In a workout the group rides your workout with you: riders in touch match your efforts without spending their reserve (or being capped by it), so intervals don't shed them and recoveries don't leave you behind; you keep their draft, which in ERG only moves you faster, never changes the resistance (convention: Zephyr, a pace-partner group rather than Zwift's ERG riders being dropped from a group).
- **The island:** Aeolia is built from an authored design, `aeolia.json` ([Aeolia world design](../composites/aeolia-world-design.md), Authored, not generated), not from noise alone. The ground is filled on a 40 m grid: each region (a polygon with a base height, a seeded fractal relief and its scale) blends into its neighbours over 700 m; ridges rise as cones from their crest lines, falling over their own reach, merged by a smooth maximum (k 60 m) with seeded wander and a ridged roughness; rivers carve valleys down to their bed (a level and width interpolated along the river) and lakes and flats level their ground; then the coast shapes its last kilometre by kind (beaches ease to 1.4 m over 900 m, harbour flats to 0.9 m over 500 m, dunes to 2.5 m over 250 m, cliffs hold their height to a 70 m drop, dykes leave the polder behind them as it is) and the seabed falls to −30 m over 1.6 km, 400 m under cliffs, blended along each stretch of coast so it has no seams. The coast wanders ±60 m by noise except along the dykes. Fine detail by ground cover (up to a few metres) is added per point, and river and canal beds are carved at full resolution. Last, the ground fits the roads: every road sample spreads its height over the ground round it, a Gaussian of σ 32 m (50–55 m on pass roads) on a 20 m grid, and the ground becomes the weighted mean of the roads' pull and its own height, weighted 2; so cuttings and banks ease into the hillside, the slope between hairpin legs runs smoothly, and a valley lies under a river road. Under a bridge the ground keeps its own height (convention: Zephyr).
- **Roads:** 37 roads (about 200 km) between 21 junctions, sampled evenly every 10 m. Each road is drawn from its design: straight legs between corners, each corner a true circular arc of its bend radius (24–30 m on polder roads, 60–180 m on lanes, 11–25 m in hairpins, up to 600 m on coast roads), the arc's tangent clamped to share each leg with the next corner; or a coast or river followed at a set distance (the coast inland from it, the river on either bank), resampled every 250 m. Lanes add a seeded wander (up to 10 m, eased out over 250 m at each end). Main roads are 4.6 m each side of the centre line (a 3 m lane and a red cycle lane); country lanes are 3 m each side with grass verges; gravel tracks narrow to 2.1 m and the boardwalk to 2.2 m whatever road they're laid on, easing over 40 m either side of a change. Where the road is narrower than a main road the group's lanes shift towards the centre by 95% of the difference, so everyone stays on a lane or a track. A road's height either follows the ground (smoothed over ±200 m, lifted on dykes, pulled to pinned heights with the pull fading over 400 m, held under 10% or the road's own cap by clamping passes, and rounded once more over ±60 m, which can't steepen it) or, on pass roads, climbs at an even grade between pinned heights, rounded over ±120 m, the last 150 m into each end at half the grade so crests and feet at junctions round over; junctions are at the average ground round them unless the design pins them. Where a road crosses a river, brook or canal it gets a bridge: the span is the water's width (more on a skewed crossing) plus 10 m either side, and the road rises in a smooth hump to clear the water by 3 m (1.8 m over canals and narrow brooks). The ground is levelled to the road out to 9 m either side of a main road (measured from where the verge begins, so closer in beside lanes and tracks) and eases back to the hillside; beside the boardwalk it sinks 85 cm under the marsh water (convention: Zephyr).
- **Surfaces:** each road is asphalt end to end except where something else is laid, the same every time: town centres paved for the last 150–260 m into Market Square, Havenmouth, Vintner's Cross and Fort Hill (cobbles) and Windmill Corner, Polder Cross, North Bay and Hawthorn Green (bricks); named sectors on set shares of their roads: the Chapel Wall (the cobbled top 38% of the island's steepest road), Fort Street (cobbled up out of Havenmouth's quay), the Cobbler's Wall (cobbled up the old land edge from the polder), the Harbour Setts on Vale Road, the Salters' Pavé on the Old Salt Road, the Marsh Boardwalk on Saltmarsh Lane, the Pinewood Gravel on Pine Road, the Ridgeway Strade and Beacon Track on the Ridgeway, and gravel on Downs Road; and rough asphalt patches of 150–450 m every 0.8–2.2 km on six quieter roads (the Long Dyke, Harbour, Dune, Bay, Cliff and East Coast roads), placed by a seeded generator per road. A route carries its roads' stretches in its own metres (convention: Zephyr).
- **Classic climb data:** real climbs are built ahead of time by `world/tools/make_climbs.py` and bundled, so rides stay offline. The road is the cheapest path through OpenStreetMap's roads between the climb's foot and top (via fixed points where the road forks), preferring ways carrying the climb's road number or name, resampled every 10 m [E17]; its surface comes from OSM's `surface` tags (setts and cobblestones as cobbles, gravel and compacted as gravel). Heights come from the Copernicus GLO-30 DEM [E18], a surface model, so the road's line takes a lower envelope over ±70 m to strip canopy, is smoothed twice over ±140 m, and is stretched to the climb's published height gain from the DEM's height at the foot; climbs that start in a town are trimmed to where the road first climbs 4% over 300 m. Round the road the ground is the DEM on a 30 m grid out to 2.6 km, with land cover (grass, forest, rock and scree, village, water and ice) from OSM landuse and natural tags on a 60 m grid. The built data is OSM-derived and so falls under ODbL's share-alike for the derived database: the JSON is published with the app's source under the same attribution (convention: Zephyr).
- **Rolling resistance by surface:** the surface under the rider sets Crr in the power model, so cobbles and gravel slow a steady power [E7] [E8] [E9]; the same Crr goes to the trainer in SIM, so the legs feel it too. Rough surfaces lose energy to vibration that grows with speed; Zephyr folds that into one Crr per surface, set for 25–30 km/h [E10] [E11] (unreviewed).
- **Road feel:** on a trainer that can shake the bike (Tacx NEO), the surface is sent as a vibration: the NEO's closest surface type (cobbles as hard cobblestones, gravel, bricks as brick road, the boardwalk as wooden boards, rough asphalt as off-road) at a strength by surface relative to cobbles from measured bike vibration (gravel and the boardwalk about half, bricks about a third, rough asphalt about a quarter) [E12] [E13] [E14], rising linearly with speed to its peak at 30 km/h [E15], in 5% steps, sent once a second only when it changes, and off when stopped, paused or on asphalt. Peaks stay at or under 55% of the trainer's range, as open implementations find 50% already intense (convention: Zephyr). FTMS has no vibration command, so other trainers feel the surface only through Crr.
- **Climb islands:** each classic climb is an island of its own in the sea off Aeolia, one continuous world: its real road and ground turned to set off away from Aeolia, its foot a few kilometres off the coast. Its gradients are real; its heights are shifted only where its foot must meet the sea (the Alpe d'Huez by −600 m, the Stelvio by −893 m; the Ventoux and the Koppenberg stay real). The DEM ground is kept within about 1.5 km of the road and falls to a 30 m seabed by 2.3 km, the shoreline wandering ±700 m by noise, and gives way to the sea behind the foot so the bridge arrives over water; where the stretched road sits above the DEM, the ground near it rises by the same amount, fading out by 900 m, so the road isn't banked up. Where an island and Aeolia overlap the higher ground wins (convention: Zephyr).
- **Bridges:** each island's bridge leaves an Aeolia bridgehead and curves to arrive in line with the climb's first metres, at an even grade between their heights: a viaduct off the cliffs at the Vent Shoulder to the Ventoux, a cable-stayed bridge from East Cross to the Alpe d'Huez, a girder bridge from North Bay's harbour to the Stelvio and a causeway over the Saltpans flats to the Koppenberg. A deck leaves the sea or valley under it alone; a causeway raises the ground to the road like any other. The climb runs from its foot junction to its top, a dead end where a free ride turns round (convention: Zephyr).
- **Routes:** 26 named loops from a 4 km crit round Havenmouth to the 93 km Tour of Aeolia, at least four per style ([Aeolia world design](../composites/aeolia-world-design.md), Route portfolio), each a list of junctions joined by the roads between them (where two roads join the same pair, the one the route hasn't ridden yet), resampled evenly so the loop closes on itself; laps follow on. Each classic climb is a route too, in its own Classic climbs style: from its bridgehead over the bridge, up the climb, back down and home. Climbs are stretches averaging 3% or more over at least 400 m (convention: Zephyr).
- **Landmarks:** placed the same every time, at a point, moored or by a road as the design says: the Seven Mills in a row along the Mill Canal and three lone mills (Polder Cross, the Sea Sluice, Windmill Corner), the lighthouse, the belfry church and market hall on Market Square, the chapel atop the Chapel Wall, the beacon atop Beacon Hill, the fort above Havenmouth, the refuge at the Col du Vent, and fishing boats moored in Havenmouth and North Bay. Each is placed by a road, a share of the way along it and to one side, facing the road, then pushed out until its footprint clears every road's verge; arches span the road at its width there (convention: Zephyr; [Aeolia world design](../composites/aeolia-world-design.md)). Each segment ([Segments](segments.md)) brings its own: an arch at the start and finish of every sprint (painted green) and climb (white with red dots), classic climbs included; a white line across the road at its start and a chequered one at its finish, as wide as the segment's road; and boards in the verge on the rider's right reading 1000, 500 and 200 m to go where the segment is long enough (more than 1.25 times the distance), reverse ways included (convention: Zephyr).
- **Towns:** eighteen junctions are towns by character ([Aeolia world design](../composites/aeolia-world-design.md)): three harbours (Havenmouth, its quay, North Bay) and the market town are terraced 200–230 m out along every street, eight villages 130 m, and six hamlets only scatter cottages and farms; houses stand here and there 420 m out (260 m round a hamlet). The col, the beacon and the lighthouse stand alone. Renderers choose the house types: terraced town houses, harbour warehouses, cottages, farmhouses (convention: Zephyr).
- **Free ride:** an open route that starts on a road and grows 400 m before each junction by the rider's turn: the departure turning sharpest left, the one most nearly straight on, or the sharpest right; turning back is only for dead ends. What's been ridden never changes (convention: Zephyr).
- **Trainer:** in free ride the trainer gets FTMS indoor bike simulation (grade, wind 0, the surface's Crr, CdA), resent when the grade moves 0.2% or the surface changes, with the grade scaled by a trainer difficulty of 50% by default (convention: Zwift's default) and the wind resistance cut by the rider's draft (rounded to 5%), so a wheel feels easier under the legs as it does on the road. In a workout ERG holds the target and the trainer never hears the road: no grade, Crr or draft is written while a target is held, however steep, rough or sheltered the road (`TrainerDirector`, one place deciding every write). The world stays honest: the avatar's speed still comes from the rider's power on the gradient and surface with their draft. Where the workout lets go of the target (ERG switched off, an all-out step, the cadence guard) the trainer rides the road in SIM instead of being released, so a sprint up a climb feels like the climb (convention: Zwift's free-ride blocks in workouts). The road feel keeps playing in ERG: it's a vibration, not a resistance (convention: Zephyr; unverified on a NEO whether page 0xFC disturbs FTMS ERG).
- **Cadence guard (ERG spiral):** a held target at a collapsing cadence asks for ever more torque until the rider stalls. Under 45 rpm for 3 s (stopping included) ERG eases off: the trainer rides the road in the world, or is released indoors, until cadence is back at 65 rpm for 2 s; the target keeps showing. Ramp tests are never eased, since they end on failure (convention: Zephyr, after the anti-spiral options in trainer apps; unreviewed).
- **Workout compliance:** each second's power is booked against the interval it was ridden in (so skips and intensity changes are judged as ridden). A work interval (interval or steady, ridden at least 30 s) is hit when its average lands within 10% of its average target; an all-out step needs 90% of the effort it was expected to take. The load ridden against the load planned reads as done as planned within 80–120% (convention: TrainingPeaks' compliance colours); the 10% interval band is convention: Zephyr. In ERG it mostly shows the rider kept pedalling; in SIM it's the real measure.
- **Route workouts:** the workout's intervals are laid along the route by the distance the rider will cover at each step's target power. A workout with at least 3 minutes of hard work (sweet spot and up, or all out) wants climbs: each route's best start is the one with the most hard-interval time on climbs of at least 3%, then the most on their steady stretches (at least 1 km whose grade, averaged over 200 m, stays at 3% or more and within a 3% band, so one power holds from bottom to top, as on the Ventoux's forest or the Stelvio's upper ramps), and routes rank by those shares, then by fitting in a lap (convention: Zephyr). Anything easier (recovery, endurance, short sprints) wants flat roads: routes with a wall, a climb averaging 4% or more or one with at least 100 m of cobbles on it (the Cobbler's Wall at 6%), are left out unless the rider picked the route, and the rest rank by climbing per kilometre (with all-out sprints in it, routes that start the most sprints on a sprint segment first: [Segments](segments.md)), over the ride or round the whole loop, whichever is more, so the power and the group stay even (convention: Zephyr; in ERG the gradient doesn't change the resistance, only speed, the group and how the ride looks). Up to three are offered, each with why it fits; the six Flats routes are all flat enough for an easy ride.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| CdA | 0.32 m² (hoods) | unreviewed |
| Crr, asphalt | 0.004 (25–28 mm road tyres) | [E7]; Zwift's pavement value too [E16] |
| Crr, boardwalk | 0.005 | unreviewed: smooth boards taken as asphalt, the joints left to the road feel; no measurement found |
| Crr, rough asphalt | 0.006 | inferred from [E10] [E11]: chip seal raises Crr |
| Crr, bricks | 0.006 | inferred from [E11]: klinkers about a quarter as rough as cobbles |
| Crr, cobbles | 0.011 | [E8] (0.0099–0.0113 at 3–5 bar on a bench that reads asphalt at 0.0057–0.0073) |
| Crr, gravel | 0.012 | inferred from [E9] (gravel about 3× asphalt) and [E16] |
| Village centres | cobbles or bricks for 150–260 m into eight junctions | convention: Zephyr |
| Rough patches | 150–450 m, every 0.8–2.2 km, on six roads, seed per road | convention: Zephyr |
| Classic climbs | Mont Ventoux (Bédoin), Alpe d'Huez, Passo dello Stelvio (Prato), Koppenberg | convention: Zephyr; figures [E19] |
| Climb road vs published | Ventoux 21.7 km, 1,617 m, 7.5%; Alpe 13.5 km, 1,120 m, 8.3%; Stelvio 25.1 km, 1,846 m, 7.4%; Koppenberg climb about 500 m at 12.6% | [E17] [E18] [E19]; checked within 5% length, 3% gain, 0.6 points average |
| Climb data grid | heights 30 m to 2.6 km round the road; cover 60 m | convention: Zephyr |
| Island land, shore | real ground to 1.5 km from the road, seabed (−30 m) by 2.3 km, shoreline ±700 m | convention: Zephyr |
| Island placement | feet at (13.6, 7.0), (15.4, −2.6), (−1.2, 13.2), (−9.0, −10.6) km; at least 1.2 km of sea to Aeolia, 3 km between islands | convention: Zephyr |
| Bridges | 5–7.5 km, at most 6% | convention: Zephyr |
| Climb and bridge road half-width | 3.0 m, two lanes with no cycle lanes | convention: Zephyr |
| Road feel peak | cobbles 55%, gravel 25%, boardwalk 25%, bricks 20%, rough asphalt 15% | ratios [E12] [E13] [E14]; scale convention: Zephyr |
| Road feel speed | 20% of the peak at walking pace, rising linearly to all of it at 30 km/h; off under 1 m/s | [E15]; floor convention: Zephyr |
| Road feel steps | 5%, at most once a second, only on change | convention: Zephyr (each extra page can feel like a resistance spike on a NEO) |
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
| Group in a workout | riders in touch keep a full reserve and no cap | convention: Zephyr |
| Riding together | within 150 m; spots 3–13 m ahead and behind, 1.5× apart on 8% | convention: Zephyr |
| Lanes | 1.2–4.3 m right of the centre line, 0.7 m shoulder to shoulder | convention: Zephyr |
| Trainer difficulty | 50% of the real grade | unreviewed |
| ERG in the world | target only; no grade, Crr or draft while it holds | convention: Zephyr |
| Off-target in a workout | SIM on the road in the world, released indoors | convention: Zwift's free-ride blocks |
| Interval hit | average within 90–110% of target; all out ≥ 90% of the expected effort; ≥ 30 s ridden | convention: Zephyr |
| Load as planned | 80–120% of planned TSS | convention: TrainingPeaks |
| Cadence guard | eases under 45 rpm for 3 s, back at 65 rpm for 2 s; never on ramp tests | convention: Zephyr; unreviewed |
| Grade smoothing | over the next 50 m | unreviewed |
| Climb | ≥ 3% average over ≥ 400 m | convention: Zephyr |
| Hard interval | target ≥ 88% FTP (sweet spot and up) or all out | convention: Zephyr |
| Workout that wants climbs | ≥ 3 min of hard intervals | convention: Zephyr |
| Easy ride's walls | no climb averaging ≥ 4%, no climb with ≥ 100 m of cobbles | convention: Zephyr (unreviewed: was 6%, tightened when the 5.3% cobbled Cobbler's Wall was offered for recovery) |
| Route suggestions | best three | convention: Zephyr |
| Steady stretch | ≥ 1 km of a climb, 200 m grade ≥ 3% and within a 3% band | convention: Zephyr |
| Steepest road | 10%; the Chapel Wall 14%, Fort Street 12% | convention: Zephyr |
| Wall smoothing | ground averaged over ±4 points (±40 m) on the Chapel Wall, ±6 on the Cobbler's Wall | convention: Zephyr |
| Island grid | 40 m, regions blended over 700 m, ridges merged by a smooth maximum of k 60 m, coast noise ±60 m (not on dykes) | convention: Zephyr |
| Bend radii | polder corners 24–30 m; lanes 60–180 m with up to 10 m of seeded wander; hairpins 11–25 m; coast and river roads 300–600 m | convention: Zephyr |
| Coast by kind | beaches to 1.4 m over 900 m; harbour flats to 0.9 m over 500 m; dunes to 2.5 m over 250 m; cliffs at their height to a 70 m drop; seabed −30 m by 1.6 km (400 m under cliffs) | convention: Zephyr |
| Ground fitted to roads | Gaussian σ 32 m (pass roads 50–55 m) on a 20 m grid, the ground weighted 2 against the roads | convention: Zephyr |
| Road height smoothing | ground averaged over ±20 points (±200 m), pins fading over 400 m, a last rounding over ±6 points | convention: Zephyr |
| Pass roads | even grade between pinned heights, rounded over ±120 m, half the grade over the last 150 m into each end; the Col du Vent's sides about 8.5–9.5% | convention: Zephyr |
| Bridges on Aeolia | wherever a road crosses water; span the water (skew allowed for) plus 10 m each side; clearance 3 m over rivers, 1.8 m over canals and brooks under 8 m wide | convention: Zephyr |
| Level shoulder | 9 m from the centre line, then a bank of 12 m plus 1.6 m per metre of height difference, up to 90 m | convention: Zephyr |
| Road width | main roads 4.6 m each side (a 3 m lane and a 1.4 m red cycle lane); country lanes 3 m; gravel tracks 2.1 m; the boardwalk 2.2 m; eased over ±40 m | convention: Zephyr |
| Lane shift | riders' lanes move towards the centre by 95% of how much narrower than a main road the road is | convention: Zephyr |
| Verge | begins 2.7 m past a main road's edge (its footpath), 0.3 m past a lane's, 1.8 m past a village lane's kerb, 0.5 m past a gravel track's and 3.8 m past the boardwalk's (its marsh) | convention: Zephyr |
| Landmark clearance | footprint (belfry 15 m, fort 30 m, market hall 11 m, chapel 8 m, refuge 7 m, windmill 8 m (its stage and tail pole), beacon 5 m, lighthouse 4 m) plus the road's verge plus 3 m, pushed out 2 m at a time | convention: Zephyr |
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
- [Engine] Given a workout's intervals up a climb, when the group rides your workout, then it stays round you through efforts and recoveries, where a race-pace group would have shed riders. test `GroupRideTests.swift#inAWorkoutTheGroupRidesYourIntervalsWithYou`
- [Engine] Given an easy rider, when the group rides its own pace, then stronger riders ride away. test `GroupRideTests.swift#strongerRidersRideAwayFromAnEasyOne`
- [Engine] Given riders dropped by a surge, when the pace eases, then they come back to the group. test `GroupRideTests.swift#droppedRidersRegroupWhenThePaceEases`
- [Engine] Given a group ride, when it runs, then no two riders overlap and everyone stays on their half of the road. test `GroupRideTests.swift#ridersNeverRideThroughEachOther`
- [Engine] Given the group, when the rider list is read, then it runs front to back with you in it, gaps in seconds at your speed. test `GroupRideTests.swift#theRiderListRunsFrontToBackWithYouInIt`
- [Engine] Given an open road, when a group starts, then every rider starts on the road. test `GroupRideTests.swift#anOpenRoadStartsTheGroupOnTheRoad`
- [Engine] Given the island, when it's generated twice, then its ground and roads are identical. test `WorldTests.swift#theIslandIsTheSameEveryTime`
- [Engine] Given the island, when it's sampled, then the polders sit at their level, the col above 700 m, and the sea beyond the coast. test `WorldTests.swift#theIslandHasPoldersHillsMountainsAndSea`
- [Engine] Given every road, when its grade is measured, then it's never steeper than 10% (walls their own limit) and never runs out to sea. test `WorldTests.swift#roadsStayRideable`
- [Engine] Given the harbour towns, when the ground is read, then Havenmouth, its quay, North Bay and the Saltpans sit under 6 m with the sea within 1.3 km. test `AeoliaDesignTests.swift#harbourTownsSitOnTheSea`
- [Engine] Given every road, when its grade is measured, then the Chapel Wall is the steepest, past 11%, and cobbled at the top. test `AeoliaDesignTests.swift#theChapelWallIsTheSteepestRoad`
- [Engine] Given a lane and a polder road, when their bends are measured, then the lane winds through bends under 150 m and the polder road (Mill Dyke) runs straight between corners under 40 m. test `AeoliaDesignTests.swift#lanesWindAndPolderRoadsTurnSquare`
- [Engine] Given a lane and a gravel track, when their widths are read, then the lane is 3 m each side, the track 2.1 m, narrowing over tens of metres, and the group's lanes shifted onto it. test `AeoliaDesignTests.swift#lanesAndTracksAreNarrowAndTheGroupStaysOnThem`
- [Engine] Given the boardwalk, when the ground beside it is read, then it lies more than 60 cm below the deck. test `AeoliaDesignTests.swift#theMarshLiesBelowTheBoardwalk`
- [Engine] Given the landmarks, when they're placed, then every kind is there, the Seven Mills and more mills besides, and each planned one found its road. test `LandmarkTests.swift#everyRegionHasItsLandmark`
- [Engine] Given the buildings, when they're placed, then each stands clear of every road and on dry ground. test `LandmarkTests.swift#buildingsStandClearOfTheRoadsOnDryGround`
- [Engine] Given the boats, when they're placed, then they float within 800 m of a harbour town. test `LandmarkTests.swift#boatsFloatInTheHarbours`
- [Engine] Given the arches, when they're placed, then each, and each line, stands on its road's centre line spanning its width, the climbs' tops over 40 m above their feet, every sprint arched at both ends, and the boards count down to each finish in the verge. test `LandmarkTests.swift#bannersSpanTheirRoad`, test `LandmarkTests.swift#climbBannersMarkTheFootAndTop`, test `LandmarkTests.swift#boardsCountDownToEachFinishBesideTheRoad`
- [Engine] Given the towns, when they're read, then each is a junction, the harbours at sea level, every character present and no two terraced cores overlapping. test `LandmarkTests.swift#everyTownIsAJunctionAndTheHarboursAreOnTheSea`, test `LandmarkTests.swift#townCoresDontRunTogether`
- [Engine] Given the routes, when they're counted, then there are at least 22, a crit under 6 km, an epic over 80 km, four per style, and every signature road on one. test `AeoliaDesignTests.swift#thePortfolioHasARouteForEveryTaste`
- [Engine] Given easy rides, when routes are offered, then at least three loops have no wall, and the Polder Ring rides the Ring Canal, Sluice Road and the South Dyke. test `AeoliaDesignTests.swift#easyRidesHaveThreeFlatLoops`
- [Engine] Given two roads, when they're compared, then they only meet at a junction they share. test `WorldTests.swift#roadsMeetOnlyAtJunctions`
- [Engine] Given a road, when the ground beside it is read, then it's level with the road. test `WorldTests.swift#theGroundIsLevelWithTheRoad`
- [Engine] Given every named route, when it's built, then it's a loop whose end meets its start in place and height. test `WorldTests.swift#everyRouteIsAClosedLoopThroughTheNetwork`
- [Engine] Given the styles, when routes are compared, then flats climb least and alpine most, with a climb of 5 km or more on every alpine route. test `WorldTests.swift#stylesClimbAsTheirNamesSay`
- [Engine] Given a free ride, when the rider nears a junction having picked a turn, then the road ahead grows that way, only near its end, and the road behind stays put. test `WorldTests.swift#freeRidingTurnsTheWayYouAsk`
- [Engine] Given every junction, when its roads are counted, then there are at least two, so free rides never dead-end. test `WorldTests.swift#everyJunctionHasAWayOn`
- [Engine] Given a route, when the trainer's grade is read, then it changes smoothly along a road and by less than 2.5% per 10 m over a crest at a junction. test `RideTests.swift#gradeIsSmoothedOverTheRoadAhead`
- [Engine] Given a threshold workout and hilly routes, when it's matched, then most of the hard time falls on climbs. test `RideTests.swift#hardIntervalsLandOnClimbs`
- [Engine] Given a recovery or endurance ride, when routes are suggested, then they're the flattest without walls (no climb of 4% or more, no cobbled climb, so never the Mills and Marsh), never alpine or a classic climb; a route picked by hand still carries the workout. test `RouteSuggestionTests.swift#easyRidesGetFlatRoutes`, test `RouteSuggestionTests.swift#cobbledOrSteepClimbsAreWalls`
- [Engine] Given a threshold or VO2max workout, when routes are suggested, then the best puts most of the hard time on climbs and the three are distinct, best first. test `RouteSuggestionTests.swift#hardWorkoutsGetClimbsUnderTheirIntervals`
- [Engine] Given a climb, when its steady stretches are found, then each is at least 1 km inside it with its 200 m grade at 3% or more and within a 3% band; the Ventoux, the Alpe d'Huez and the Stelvio have them, the Koppenberg is too short. test `ClimbTrainingTests.swift#steadyStretchesHoldTheirGrade`
- [Engine] Given a threshold or sweet-spot workout and a classic climb, when it's matched, then nearly all its hard time is on the climb and most of it on steady stretches, and among starts as good on the climb the steadiest wins. test `ClimbTrainingTests.swift#thresholdAndSweetSpotIntervalsSitOnTheClimbsSteadyStretches`, test `ClimbTrainingTests.swift#aSteadierStartWinsATieOnTheClimb`
- [Engine] Given a workout holding its ERG target, when the road climbs, descends, changes surface or the draft changes, then the trainer hears only the target (once) and the road feel, never a grade, Crr or draft. test `TrainerDirectorTests.swift#ergNeverHearsTheRoad`
- [Engine] Given a workout off ERG, on an all-out step or eased, when the trainer is told, then in the world it rides the road (grade scaled, Crr, draft) and indoors it's released; paused it's released. test `TrainerDirectorTests.swift#offErgAllOutAndEasedRideTheRoadInTheWorld`
- [Engine] Given the road, when it's written, then the draft and grade go out only when they change enough, and again after ERG. test `TrainerDirectorTests.swift#theRoadIsResentOnlyWhenItChanges`
- [Engine] Given ERG holding a target, when cadence stays under 45 rpm for 3 s, then ERG eases with the target still shown, and comes back after 2 s at 65 rpm; a ramp test is never eased. test `TrainerDirectorTests.swift#collapsingCadenceEasesErgUntilTheLegsSpinAgain`, test `TrainerDirectorTests.swift#aRampTestIsNeverEased`
- [Engine] Given a workout ridden on target, when compliance is read, then every work interval is hit and the load is as planned; a faded last interval and a light load show as missed. test `WorkoutComplianceTests.swift#intervalsRiddenOnTargetAreHit`, test `WorkoutComplianceTests.swift#aFadedIntervalAndALightLoadShow`
- [Engine] Given warm-ups, recoveries and an interval skipped after 10 s, when compliance is read, then none count, while the live interval average still reads. test `WorkoutComplianceTests.swift#warmUpsRecoveriesAndSkippedStubsDontCount`
- [Engine] Given an all-out step, when it's ridden above its expected effort, then it's hit. test `WorkoutComplianceTests.swift#allOutStepsCountAgainstTheirExpectedEffort`
- [Engine] Given a grade, when the trainer is sent it, then it's an FTMS indoor bike simulation command. test `RideTests.swift#simulationCommandEncodesFTMS`
- [Engine] Given every road, when its surfaces are read, then they cover it end to end with no gaps, the same every time. test `RoadSurfaceTests.swift#everyRoadIsSurfacedEndToEnd`
- [Engine] Given the island, when its surfaces are counted, then it has every surface, and the Cobbler's Wall is cobbled and climbs more than 4%. test `RoadSurfaceTests.swift#theIslandHasEverySurface`
- [Engine] Given a route, when it's built from its roads, then each point has the surface of the road under it; the Polder Classic is mostly cobbles with bricks and the boardwalk, the Pinewood Gravel more than 5 km of gravel. test `RoadSurfaceTests.swift#routesFollowTheirRoadsSurfaces`
- [Engine] Given a steady power, when the surface is cobbles or gravel, then the steady speed is lower than on asphalt, gravel lowest. test `RoadSurfaceTests.swift#roughSurfacesSlowTheRider`
- [Engine] Given a surface and a speed, when the road feel is read, then it's off when stopped or on asphalt, stronger the faster and the rougher, in 5% steps and never over 60%. test `RoadFeelTests.swift#roadFeelScalesWithSurfaceAndSpeed`
- [Engine] Given a road feel, when it's encoded for a Tacx NEO, then it's an acknowledged ANT message (A4 09 4F 05) around FE-C page 0xFC with the surface in byte 5 and the strength in byte 6, closed by the XOR of every byte before it, matching frames captured from Tacx's app and the trainer. test `RoadFeelTests.swift#tacxRoadFeelEncodesPageFC`

- [Engine] Given the bundled climbs, when their roads are measured, then each matches its published length, gain and average gradient within 5%, 3% and 0.6 points. test `ClimbIslandTests.swift#climbsMatchTheirPublishedFigures`
- [Engine] Given the climb islands, when their land is mapped, then each stands at least 1.2 km of sea off Aeolia and 3 km from the others. test `ClimbIslandTests.swift#islandsStandApartInTheSea`
- [Engine] Given a climb island, when its ground is read along its road, then it meets the road within 6 m nearly everywhere. test `ClimbIslandTests.swift#theGroundRisesWithTheClimb`
- [Engine] Given each island, when its roads are traced, then a bridge of 3–9 km at no more than 6% joins its bridgehead to its foot, both are two-lane roads 3 m to a side, and its top is a dead end. test `ClimbIslandTests.swift#bridgesJoinEachClimbToItsBridgehead`
- [Engine] Given a bridge deck, when the ground under it is read, then it's still the sea; under a causeway it's the road. test `ClimbIslandTests.swift#theSeaStaysUnderABridgeDeck`
- [Engine] Given a classic-climb route, when it's ridden, then it tops out at the climb's full gain above its foot. test `ClimbIslandTests.swift#classicRoutesRideTheRealClimb`
- [Engine] Given the Koppenberg, when its route's surfaces are read, then its climb is a named cobbled sector. test `ClimbIslandTests.swift#theKoppenbergIsCobbled`

## Evidence

Status: observed

Last reviewed: 2026-12-27

This review covered drafting and the group only; the rest of the model is still unreviewed. Surface sources [E7]–[E16] were gathered the same day, not yet graded by a review.

- [E2] Kyle CR (1979). Reduction of wind resistance and power output of racing cyclists and runners travelling in groups. Ergonomics 22(4):387–397. https://doi.org/10.1080/00140137908924623. Supports: a trailing cyclist's drag falls by about 38% at 0.3 m, about 28% at 1.4 m (as cited by later reviews), power over 30% lower at racing speed. Grade: moderate
- [E3] Blocken B, Defraeye T, Koninckx E, Carmeliet J, Hespel P (2013). CFD simulations of the aerodynamic drag of two drafting cyclists. Computers & Fluids 71:435–445. https://doi.org/10.1016/j.compfluid.2012.11.012. Supports: trailing rider 27.1% (upright) to 13.8% (time trial) less drag at 0.01 m, falling with separation; the leading rider 0.8–2.6% less. Grade: moderate
- [E4] Barry N, Burton D, Sheridan J, Thompson M, Brown NAT (2015). Aerodynamic drag interactions between cyclists in a team pursuit. Sports Engineering 18:93–103. https://doi.org/10.1007/s12283-015-0172-8. Supports: positions 1–4 of a line save 5, 45, 55 and 57%. Grade: moderate
- [E5] Blocken B, van Druenen T, Toparlar Y, Malizia F, Mannion P, Andrianne T, Marchal T, Maas GJ, Diepens J (2018). Aerodynamic drag in cycling pelotons: new insights by CFD simulation and wind tunnel testing. J Wind Eng Ind Aerodyn 179:319–337. https://doi.org/10.1016/j.jweia.2018.06.011. Supports: riders in the middle and rear of a 121-rider peloton see 5–10% of a lone rider's drag. Grade: moderate
- [E6] Zdravkovich MM, Ashcroft MW, Chisholm SJ, Hicks N (1996). Effect of cyclist's posture and vicinity of another cyclist on aerodynamic drag. In: Haake S (ed.), The Engineering of Sport, Balkema, 21–28; with Barry et al.'s full-scale wind-tunnel tests (2014). Supports: the drafting benefit is lost quickly with lateral offset. Grade: limited (the Gaussian's width is ours)
- The literature leaves open: drafting on climbs (Blocken's uphill study finds it still worth a few percent at 7.5% and 25 km/h, which the model gives through speed alone), crosswinds (echelons), and the bunch's drag between a line of four and a peloton.
- [E7] Grappe F, Candau R, Barbier B, Hoffman MD, Belli A, Rouillon JD (1999). Influence of tyre pressure and vertical load on coefficient of rolling resistance and simulated cycling performance. Ergonomics 42(10):1361–1371. Supports: Crr = 0.1071·P^-0.477 (kPa), about 0.004–0.005 at road pressures on a smooth floor. Grade: moderate
- [E8] Fortier A, Robin M (2024). Impact of road surface on rolling resistance in road cycling. Sports Physics 2024 (abstract). https://sportsphysics24.sciencesconf.org/586761/document. Supports: cobbles 0.0099/0.0105/0.0113 at 3/4/5 bar against asphalt 0.0073/0.0063/0.0057 on the same rig; on cobbles Crr rises with pressure. Grade: limited
- [E9] Steyn WJvdM, Warnich J (2014). Comparison of tyre rolling resistance for different mountain bike tyre diameters and surface conditions. S Afr J Res Sport Phys Educ Recreat 36(2):179–193. https://repository.up.ac.za/handle/2263/42518. Supports: gravel about 3× bituminous surfacing (coast-down, MTB tyres; absolute values low). Grade: limited
- [E10] Turner MM (2024). Cycling on rough roads: a model for resistance and vibration. Vehicle System Dynamics 62(10):2729–2749. doi:10.1080/00423114.2024.2304031. Supports: resistance from roughness grows with road roughness (IRI) and speed. Grade: moderate
- [E11] Bongers Q (2026). The influence of road surface on power loss. MSc thesis, TU Delft. https://repository.tudelft.nl/record/uuid:b43d8df3-a89a-4c0e-8f67-8cdc8623f89c. Supports: klinkers (BRI about 40) far smoother than cobbles (about 160); most of the extra loss at 30 km/h isn't tyre hysteresis. Grade: limited
- [E12] Viellehner J, Potthast W (2020). Vibrations on cobblestones. ISBS Proceedings 38(1):216. https://commons.nmu.edu/isbs/vol38/iss1/216. Supports: cobbles at the dropouts 5.5–10.2 g RMS, 35–46 Hz. Grade: limited
- [E13] Viellehner J, Potthast W (2023). Gravel bike vibrations. ISBS Proceedings 41(1):110. https://commons.nmu.edu/isbs/vol41/iss1/110. Supports: flat gravel at 25 km/h 2–3.4 g RMS at the front dropout, about a third to half of cobbles. Grade: limited
- [E14] Hölzel C, Höchtl F, Senner V (2012). Cycling comfort on different road surfaces. Procedia Engineering 34:479–484. doi:10.1016/j.proeng.2012.04.082. Supports: vibration ranks asphalt < gravel < cobbles. Grade: limited
- [E15] Duc S, Puel F, Bertucci W (2016). Vibration exposure on the Paris-Roubaix cobbles. J Sci Cycling 5(2):19–20. hal-03124457. Supports: vibration RMS rises linearly with speed. Grade: limited
- [E16] Zwift Insider (2023). Crr in Zwift. https://zwiftinsider.com/crr/. Supports: what Zwift uses for road wheels (pavement 0.004, cobbles and bricks 0.0055–0.0065, gravel 0.012); secondary. Grade: practice
- [E17] OpenStreetMap contributors. Road geometry, names, numbers, surfaces and land cover, via the Overpass API. © OpenStreetMap contributors, ODbL 1.0 (https://www.openstreetmap.org/copyright): attribution required, derived databases share-alike. Supports: the classic climbs' roads, surfaces and land cover. Grade: practice
- [E18] Copernicus DEM GLO-30, from the open AWS bucket `copernicus-dem-30m`. © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018, provided under COPERNICUS by the European Union and ESA; free of charge worldwide under the Copernicus DEM licence, attribution required. Supports: the climbs' ground and road heights (a 30 m surface model; trees and buildings included). Grade: practice
- [E19] Published climb figures: Wikipedia "Mont Ventoux" (Bédoin: 21.8 km, 1,617 m, 7.43%, steepest kilometre 10.5%), "Alpe d'Huez" (13.8 km, 1,120 m, 8.1%, up to 13%, 21 hairpins) and "Koppenberg" (600 m, 64 m, 11.6%, up to 22%, cobbled); cyclingcols.com "Stelvio" (Prato: 24.8 km, 1,846 m, 7.4%) and bikeraceinfo.com (up to 11%, 48 hairpins). Supports: the gains the roads are stretched to and the figures they're checked against. Grade: practice
- Road feel protocol (not evidence, the wire format): Tacx NEO road feel is FE-C page 0xFC over Tacx's FE-C over BLE service, from open implementations that drive real trainers (pycycling `tacx_trainer_control.py` `set_neo_modes`; Berg0162 Tacx-Virtual-Shifting `writeFECRoadFeel`; OevreFlataeker ftms_emu's captured Tacx-app frames). Tacx's own PDF and the ANT+ FE-C profile weren't reachable; the NEO's response to each strength is unverified on hardware.
- Claims for the first review: the power-equation coefficients (Martin et al. 1998 validated the model on the road), typical CdA for amateurs, how much grade scaling indoor riders prefer, and the surface Crr marked inferred.

## Open questions

- Does the Tacx NEO keep FTMS ERG while it's sent road-feel page 0xFC? Zephyr plays the road feel in ERG as feel only; if the NEO drops ERG, road feel should go silent while a target holds. Needs a NEO. Owner: Douwe.

- Rough surfaces lose energy to vibration roughly with speed squared [E11]; model that as its own term rather than one Crr per surface? Owner: Douwe.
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
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RouteSuggestion.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/SteadySections.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/IslandTerrain.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadNetwork.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Design/AeoliaDesign.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Design/AeoliaLand.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Design/Shaper.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Design/Shapes.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadAlignment.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadFollow.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadFit.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Landmarks.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Towns.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/WorldMap.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/Noise.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/FTMS.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadSurface.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/ClimbData.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/ClimbIsland.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/ClimbRoads.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadField.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/ClimbRoutes.swift`
- `world/tools/make_climbs.py`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/RoadFeel.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/TrainerDirector.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/WorkoutCompliance.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/WorkoutPlayer.swift`
