# Classic climbs

How the classic climbs, each an island of its own loaded on demand and reached through its portal gate on Summit Isle, dress their real roads so each reads as the climb it is: Bédoin's plane trees and the Ventoux's white summit, the Alpe's numbered hairpins and its ski town, the Stelvio's snow walls and pass hotels, the Koppenberg's cobbled lane between the fields, with the summit arches and kilometre boards every classic climb carries. The roads, ground and heights are [Aeolia's design](aeolia-world-design.md) and [Ride simulation](../engine/ride-simulation.md)'s; this spec is what stands on them.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Aeolia's design](aeolia-world-design.md), [Island life](world-life.md), [Zephyr World](zephyr-world.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Imported routes](imported-routes.md)

## Anatomy

Status: observed

1. **Kilometre boards** (ZephyrKit `ClimbKilometre`, `Landmark.Kind.kilometreBoard`): on every climb of 2 km or more, a roadside stone at each whole kilometre back from the top, facing riders coming up: white slab with a red rounded cap on a stone plinth, the kilometres to the top large ("5") and the next kilometre's average gradient under it ("9%"), in original seven-segment numerals. They replace the single 1000 m board on those climbs.
2. **Summit arches:** climb segment arches are a fuller original summit finish: two lattice towers wrapped in white with red dots, a lattice gantry carrying a deep white banner with red dots and bands, a red roundel with a white peak on each face, between the arch's flags. Sprint arches keep their green banner.
3. **Climb villages** (`ClimbVillages.swift`): houses of the climb's own country along stretches of its road, set square to it, their corners clear of every road:
   - **Ventoux:** Bédoin's first 340 m, stone and plastered houses with tiled roofs and shutters close along both sides, a plane tree beside every other one, and a café terrace (umbrellas and tables) on the street.
   - **Alpe d'Huez:** chalets (stone ground floor, timber storey with a balcony, broad roof) round the foot in the first 1 km, La Garde's chalets and plastered houses close along both sides at 1.01–1.06 km, Huez's at 1.48–1.6 km, then the ski station's apartment blocks and chalets near the top; a stone chapel with its bell tower on the outside of hairpin 16, at the road's height on its own stone terrace with no house within 35 m, as La Garde's church stands.
   - **Stelvio:** Prato's chalets and plastered houses close along both sides for the first 935 m, then the pass: big stone-based hotels at the top and beyond it, and an original pass sign at the top with its height.
   - **Koppenberg:** Flemish brick farmhouses and barns set back among the fields.
4. **Ventoux:** the forest middle as before; above Chalet Reynard (1,400 m) the ground is bare white limestone scree, the ground cover nearly gone (96% of grass, flowers and shrubs skipped on the island's rock); the last 650 m walled both sides in knee-high pale limestone blocks; past the top an original weather station: a two-storey block, a white drum tower with a gallery and dome, and a red-and-white banded mast with dishes and an antenna. The wind strengthens above Chalet Reynard to 11 m/s more at the top (`SummitWind`), so trees sway, flags stream and the wind sounds harder.
5. **Alpe d'Huez:** the 21 hairpins numbered 21 at the foot down to 1 at the top (`ClimbIsland.numberedHairpins`), each with an original plate on the outside of the bend just before it, readable from the chase camera: 1.7 × 1.3 m on two posts, its centre 2.1 m up, white with a red border, the number in black. The hairpin crowds stay.
6. **Stelvio:** low grey granite-block parapets along the pass's drops; one continuous ploughed snow wall along the uphill side of the top hairpins above 2,550 m, 1.3 m high rising to 2.2 m toward the top, broken only where the ground falls away and at the odd lay-by: a sheer cut face toward the road, a rounded crest, and its back running 4.6 m down into a snowfield banked against the road; above the pastures (2,250–2,450 m) alpine tundra, short turf in patches between grey scree and lying stones; old snow on the ground from about 2,350 m on north-facing slopes and in hollows, most of it above 2,800 m, south faces barer, with a sharp edge against the rock and off faces steeper than about 55° (`ClimbGlaciers.snow`); up to three glacier tongues (`ClimbGlaciers.tongues`) from the summits 350–2,000 m off the upper road, each following the fall line down to about 2,400 m and narrowing to a snout, the ones riders on the top hairpins look straight at most, white underfoot and broken into blue seracs 10–30 m high, drawn out to the far tiles.
7. **Koppenberg:** a narrow kerbless lane (`RoadClass.lane`) between hedges and fields; its cobbles as before; both verges of its steepest 180 m packed with fans, knots every 30 m, heard as the hairpin crowds are.
8. **Imported routes** are dressed the same way from their own map ([Imported routes](imported-routes.md)): woods, fields, rock and water from OpenFreeMap's land cover, houses wherever it has a village (chalets when the road goes above 1,000 m, plastered and stone houses lower down), and arches and kilometre boards on the climbs their gradient finds; none of the one-offs above. (observed)
9. **The HUD** reads the kilometre boards: on a climb kilometre, the profile's line says "5 km to the top, this km 9%".
10. **Each climb an island of its own** (confirmed by the maintainer, 2026-12-31): never part of Aeolia's geography, built from its climb file the way imported routes get their island (`climb_island::moored`), moored in open sea north of Aeolia, west to east in the hub's order and 5 km apart, real north up and at its real heights (observed). No bridge reaches it: behind the foot the ground falls away to a shore. Its tiles, near and far, are streamed only round a rider on it or nearing its gate, so from Aeolia none shows (observed).
11. **Portal gates** (an original design, never Zwift's; confirmed by the maintainer, 2027-01-01): one per climb round Summit Isle's Gate Plaza ([Aeolia's design](aeolia-world-design.md)), one at each climb's foot that riders come out of, and a return gate 40 m past each summit arch, each standing 5 m out onto its spur past where its road ends so a rider passes its veil at the middle of the gate's 10 m. A gate is a modelled gateway (`world/tools/scenery_portals.py`) standing over the road, scaled to it so each pylon keeps 2.6 m clear of the paving (on a plaza boulevard about 12 m tall): two tapering ashlar pylons under low pyramid caps, a deep lintel and cornice across them, a dark slate band on both faces of the lintel carrying where the gate leads in gilt Barlow Condensed (the climb's name, and under it its country and summit height, "FRANCE · 1860 M"; the return and foot gates read "SUMMIT ISLE · GATE PLAZA"), and on the cornice the climb's own elevation profile cut in gilt (Gate Plaza's shows the four climbs side by side). Inside the frame the veil is a window onto where the gate leads: the far gate's side drawn live from the eye carried through the gate, so it moves with true parallax under the same sky, light and weather, and it opens once the far side's tiles have streamed in on the last 600 m, easing in from a painted glimpse of the place (the Ventoux's bald white cone, the Alpe's green ridges, the Stelvio's rock and glaciers, the Koppenberg's green swells, Summit Isle over the sea), which stays from afar and wherever the window can't be drawn. It shimmers, bands of light drift up it and a glowing channel runs up each pylon's inner face, all in the gate's own light (limestone gold, meadow green, ice blue, amber, turquoise); from across the plaza the veil's rim glows broad in that colour so each gate reads at a glance, and as you near, within about 90 m, it wakes: the rim tightens and brightens and the light up the channels quickens, a few fine sparks rising close to the rim, all of it fading back as you reach the veil so the far side shows clear. The veil faces the road riders come and go by, so a rider coming out of a gate rides out of it and the camera behind them sees through its back; it casts no shadow. The gate stands on a stone apron running 8 m either side of the arch, the road and its markings running through it and on 15 m past the gate, so a rider carrying on through the gate's far half is on paving, never grass. The paving doesn't stop there in a field: it tapers into a gravel farm track that bends away 30 m, a stone bollard either side of its mouth, to a bench at its end looking out, on the plaza over Summit Isle and past a summit over the valley.
12. **Riding through** (confirmed by the maintainer, 2026-12-31): through a gate on the plaza you come out of the gate at that climb's foot, riding on; through the return gate at the top you come out of the climb's own gate on the plaza, facing the plaza, so a route carries on in Aeolia. The engine cuts cleanly, with no frame hitch: the far gate's island is built while the rider rides the last 600 m to the near one, its ground cover too, the camera cuts rather than swinging across, and a camera that reaches the veil before its rider reaches the gate's middle is carried through with the riders beside it, so it never stands past a veil with no window in front of it (observed), the tiles left behind are freed a few a frame rather than all in the cut's, and the ride goes on at the same speed (observed). Group riders, pacers and world riders on the route go through with you, each as they reach the gate. The road runs through the window unbroken: the paving through both gates of a way and 10 m on is the same road, as wide, marked and surfaced alike and level, meeting at the same height, tapering into the climb road or the plaza boulevard only past it, and the window is lit as the near side until the last few metres, so its edges, centre line and colour carry on across the seam (observed). Distance, time, the FIT file and segments run on across a gate: the gate's 10 m are ridden road, level, so there is no jump in speed or distance and the trainer feels no step (the 10 m and level observed).
13. **The hub's climb list is the server's** (`GET /api/world/climbs`, [Zephyr backend](backend.md); confirmed by the maintainer, 2026-12-31): which climbs Summit Isle's gates lead to and in what order, the same for everyone, written from the design's `hub` with the baked level; the engine seeds the same list from the level for offline. A new climb ships as data, its climb file and its line in the list, plus its island, with no app change.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Below a climb's first board | The HUD's climb line as before ("Climb: 2.4 km at 6%") |
| On a climb kilometre | "5 km to the top, this km 9%"; the next board ahead reads the same |
| Ventoux above Chalet Reynard | White scree, no trees, wind rising |
| Stelvio above 2,300 m | Tundra, then the ploughed snow wall, snow on the north slopes and in hollows, a glacier ahead from the top hairpins |
| Far away on the same island | Villages as painted blocks, the weather station in its place |
| Riding the last 600 m to a gate | The far gate's island and its grass and trees build round it, unseen (observed) |
| Through a gate on the plaza | Cut to the climb's foot, coming out of its gate, riding on (observed) |
| Through the return gate past the top | Cut to the climb's gate on Summit Isle, facing the plaza (observed) |
| On Aeolia or Summit Isle | No climb island in sight (observed) |

## Rules

Status: observed

- [Mac] Given a climb of 2 km or more, when its boards are placed, then there's one at each whole kilometre back from the top, reading the kilometres to go and the next kilometre's average gradient, and the 1000 m board gives way to them. test `LandmarkTests.swift#kilometreBoardsCountDownToTheTopWithTheNextKilometresGradient`
- [Mac] Given a ride on a climb, when the rider is on a kilometre, then the route reads the same kilometre and gradient its board does. test `LandmarkTests.swift#aRouteReadsTheKilometreItsBoardsRead`
- [Mac] Given the Alpe d'Huez, when its hairpins are numbered, then they count 21 at the foot down to 1 at the top, and each plate carries its number. test `LandmarkTests.swift#theAlpesHairpinsAreNumberedTwentyOneDownToOne`, test `climbs.rs#the_alpes_hairpin_plates_carry_their_numbers`
- [Mac] Given a kilometre stone, when it's dressed, then its numbers stand on its face. test `climbs.rs#kilometre_stones_read_their_numbers`
- [Mac] Given each climb island, when its tiles are built, then its own village stands on it (stone houses at Bédoin, chalets and blocks on the Alpe, chalets and hotels on the Stelvio, farms on the Koppenberg). test `climbs.rs#each_climb_has_its_own_village`
- [Mac] Given the one-offs (Bédoin's terrace, the Alpe's chapel, the Stelvio's pass sign), when the islands are built, then each stands on its own climb. test `climbs.rs#the_one_offs_stand_on_their_climbs`
- [Mac] Given the Alpe's chapel, when it's placed, then it stands on hairpin 16 at the road's height with no house over it. test `climbs.rs#the_alpes_chapel_stands_clear_on_hairpin_sixteen_at_the_roads_height`
- [Mac] Given the Ventoux, when its top is built, then the weather station stands just past it, on the Ventoux only, and the last of the road is walled both sides. test `climbs.rs#the_ventouxs_weather_station_stands_just_past_its_top`, test `climbs.rs#the_ventoux_summit_road_is_walled_both_sides`
- [Mac] Given the Stelvio, when its edges are built, then the pass has low stone parapets and nearly unbroken snow walls stand above 2,550 m. test `climbs.rs#the_stelvio_has_low_parapets_and_snow_walls_up_top`
- [Mac] Given the Stelvio's top hairpins, when the snow wall is placed, then it's one run of overlapping 4 m lengths with a sheer cut face toward the road, 1.3–2.2 m high, broken only by the odd gap. test `stelvio.rs#the_snow_wall_is_one_continuous_ploughed_wall`
- [Mac] Given the Stelvio at 2,450–2,700 m off its mapped rock and snow, when its ground is packed, then it's tundra: full alpine share with part of it scree. test `stelvio.rs#above_the_pastures_the_ground_is_tundra`
- [Mac] Given a rider on the Stelvio's top hairpins, when they climb, then a glacier's ice lies dead ahead over the ground from several points. test `stelvio.rs#riders_on_the_top_hairpins_look_straight_at_a_glacier`
- [Mac] Given the Stelvio, when its glaciers are traced, then at least two tongues narrow down to a snout, their heads on the ice, with seracs out to the far tiles. test `climbs.rs#the_stelvios_glaciers_come_down_beside_the_pass`
- [Mac] Given the Stelvio's ground at 2,500–2,800 m, when its snow is laid, then the north slopes are mostly snow, more than twice the south's, with hardly any ground at the half-way share the terrain cuts as the snow's edge (the share ramps softly so the ground's grid draws the edge as a curve). test `climbs.rs#snow_lies_on_the_stelvios_north_slopes_with_a_sharp_edge`
- [Mac] Given the Koppenberg, when its road is laid, then it's a lane and the mountain climbs two-lane passes. test `LandmarkTests.swift#theKoppenbergIsAKerblessLaneAndThePassesTwoLaneRoads`
- [Mac] Given the Koppenberg's steepest 180 m, when life is placed, then six knots of fans pack both verges and play as crowds. test `LifeTests.swift#theKoppenbergsSteepestCobblesArePackedWithFans`
- [Mac] Given the Ventoux, when the rider climbs past Chalet Reynard, then the wind rises to 11 m/s more at the top, and nowhere else. test `LandmarkTests.swift#theWindRisesAboveChaletReynardOnTheVentouxOnly`
- [Mac] Given the bundled climbs, when the world is built, then each is an island of its own moored clear of Aeolia, Summit Isle and every other island, no road joining it to them. test `climb_portals.rs#each_climb_is_an_island_of_its_own`
- [Mac] Given Summit Isle, when its plaza is built, then there is one gate per climb of the hub's list, in its order, its lane leading from the plaza to that climb's foot through a portal, and a return portal from 40 m past the top back to the gate. test `climb_portals.rs#summit_isles_gates_lead_to_each_climb_in_order`
- [Mac] Given Summit Isle's gates, when their tiles are built, then each plaza gate wears its own climb's model and veil and the return and foot gates Gate Plaza's, every one shipped, each veil facing the road riders come and go by with the spur behind it. test `portals.rs#each_plaza_gate_wears_its_own_climbs_model_and_the_rest_lead_home`, test `portals.rs#each_veil_faces_the_road_riders_come_and_go_by`, test `portals.rs#every_gate_model_ships`
- [Mac] Given a gate's spur, when it's built, then past its 10 m of paving it runs on 30 m as a gravel track, with a bollard either side of the track's mouth and a bench at its end. test `portals.rs#each_gates_spur_runs_on_as_a_gravel_track_to_a_bench`
- [Mac] Given a gate, when it's placed, then nothing of it but its veil reaches onto the paving. test `road_clearance.rs#nothing_placed_reaches_onto_a_road`
- [Mac] Given a rider nearing a gate, when it's drawn, then the veil is a window: the eye carried through the gate lands on the far gate riding on, sees the far side, cut at the far veil and scissored to the opening, easing in once the far side has arrived. test `portal_tests.rs#the_near_gate_carried_through_lands_on_the_far_gate_riding_on`, test `portal_tests.rs#a_camera_carried_through_sees_the_far_side_where_the_window_is`, test `portal_tests.rs#the_oblique_near_plane_cuts_at_the_far_gate_and_keeps_depth_in_order`, test `portal_tests.rs#the_window_is_scissored_to_the_opening_on_screen`, test `portal_tests.rs#the_window_opens_near_and_eases_in_as_the_far_side_arrives`
- [Mac] Given a rider nearing a gate, when it's drawn, then its rim and channels brighten within about 90 m with a few sparks near the rim, and the window takes the near side's light until the last few metres. test `portal_tests.rs#the_window_takes_the_near_sides_light_until_it_fills_the_frame`; the look checked in window clips frame by frame (observed)
- [Mac] Given a way through a pair of gates, when the world is built, then the paving through both gates is as wide, marked, surfaced and level alike, meeting at the gates' height. test `climb_portals.rs#the_paving_through_both_gates_of_a_way_is_the_same_and_level`, test `portals.rs#each_way_leads_from_its_gate_to_the_gate_riders_come_out_of`
- [Mac] Given a route through a gate, when it's ridden, then distance runs on by the gate's 10 m, level, the rider coming out at the far gate on the far half, and the grade either side reads its own road. test `climb_portals.rs#a_route_through_a_gate_runs_on_level`
- [Mac] Given a classic climb's route, when it's built, then it starts at the climb's foot, goes up through the return gate, round its lane on Summit Isle's plaza and back through its gate to the foot. test `climb_portals.rs#a_classic_climbs_route_starts_at_its_foot_and_comes_back_through_its_gates`
- [Mac] Given a free ride down a gate's lane, when its gate comes up, then the gate is the way on like any other, named for the gate and leading to its climb (never onto the paving past it), and the road grows through it onto the climb, over the top and back through the return gate to the plaza; a ride stopped in a gate carries on from the far side. test `free_ride.rs#a_free_ride_goes_through_summit_isles_gates_like_any_other_way_on` (observed)
- [Mac] Given a ride nearing a gate, when the rider is 600 m off, then the tiles round the far gate are wanted, and once through, the camera has cut and the tiles behind go. test `camera_tests.rs#the_camera_cuts_through_a_gate_and_the_far_island_streams_in_first`
- [Mac] Given a ride through a gate, when the frames are drawn, then you move on every frame but the one cut to the far island, never pausing under the arch, and nobody leans into the jump. test `judder_tests.rs#through_a_gate_you_ride_on_without_a_pause`, test `camera_tests.rs#the_camera_cuts_through_a_gate_and_the_far_island_streams_in_first`
- [Mac] Given a ride nearing a gate, when the ground cover follows the camera, then the far side's chunks are built after the camera's own, so the cut builds none. test `schedule.rs#a_gates_far_side_is_built_before_the_cut_so_the_cut_builds_nothing`
- [Mac] Given a ride through a gate, when the chase camera reaches the near veil before the rider reaches the gate's middle, then it is carried through once, never standing past the veil on the near side. test `judder_tests.rs#the_camera_never_stands_past_a_veil_it_wasnt_carried_through`
- [Mac] Given a gate on a route, when the window is drawn and the camera is carried, then both carry the near veil onto the far one the same way, each veil at the middle of the gate's 10 m where the route carries riders across, so riders and road go on through the window without a jump. test `judder_tests.rs#the_carried_camera_and_the_window_make_the_same_move_through_each_gate`
- [Mac] Given a ride through a gate, when the cut's frame is drawn, then it costs no more than a frame: the far side's ground cover was built on the way and the dropped tiles' buffers are freed a few a frame. no coverage: a timing, measured with `cargo run --release -p ride_core --example gate_frames` (the cut's frame 12 to 14 ms unpipelined at 1080p) and checked in window clips' frame gaps (observed)
- [Mac] Given a ride through a gate, when the HUD reads the grade, then it reads only the near side of the gate, never the far island's height as a slope. test `SummitIsleTests.swift#theGradeReadsOnlyThisSideOfAGate`
- [Mac] Given SIM or ERG, when the summit wind rises, then resistance doesn't change: the wind is seen and heard only (the trainer is never sent wind), SIM still following the gradient and ERG the workout. no coverage: the trainer has no wind path (observed)
- [Mac] Given Zephyr World, when it draws the climbs, then Bédoin's stone houses are photographed stone (`old_stone_wall`), the brick farms brick, roofs tiled, the parapets and summit walls unbroken runs of hand-laid stone (each 3 m block a touch longer than the spacing so bends leave no gap; irregular stones of every size and shade from the rock photograph in deep dark joints, never repeating, under a capping of short flat stones; weathered on the Tour climbs, pale limestone on the Ventoux's top, grey granite on the Stelvio), the snow walls' cut faces layered snow with thin dirty partings, grit low down and wet with meltwater at the foot, their crests and the snowfields blue-white snow, the Alps' tundra grey scree patches with a few short browned tufts and stones (no clumps or shrubs), the seracs its own faceted ice blocks in place of the app's leaning cylinders (four or six tilted blocks to a serac in a rough grid split by crevasses, sunk a fifth of their height into the glacier, each side two rows of flat facets with a jagged outline and a slanted broken top under a domed snow cap that overhangs its brink as a cornice, fallen ice half buried round the foot), weathered blue-grey ice, bluer where freshly broken facet by facet and deep blue down the crevasses and at the foot, layered clear blue, bubbly white and grey-brown dusty bands that tilt with the block, dark blue fracture lines, fractured relief and meltwater runnels, little light through the ice, the Stelvio's snowfields worked by the wind (drift ridges with sharp crests and lee hollows across the slope, sastrugi grooved along the wind close to the road, patches of glazed grey-blue crust, rock breaking through where the snow lies thin on steeper ground, its albedo kept below white so none of it clips flat in the sun), the Ventoux's top pale limestone scree, and steep faces textured from the side by the face's own normal with no stripes down them. no coverage: checked by hand with `WorldLinkTests.swift#chosenRecordings` stills (observed)

### Decided

- Signs, arches, the weather station and the pass sign are original designs; no real sign faces or brands.
- The summit wind is scenery: weather's wind already never reaches the trainer.
- Key buildings and props (the chapel, chalets and weather station first) move to modelled glTF assets kept in the repository and engine-neutral, so they carry over should Zephyr build its own engine. (confirmed by the maintainer, 2026-12-29)
- The climbs no longer hang off Aeolia by a bridge each: one hub island off the coast from downtown, reached by one bridge, has a portal gate per climb on a plaza, an original design; each climb is its own island loaded on demand as imported routes are, its dressing kept; past the summit arch a return portal takes you back to the hub so a route carries on in Aeolia; the server owns the hub's climb list (`GET /api/world/climbs`), seeded the same in the engine offline, so a new climb ships as data plus its island with no app change; the portal is the engine's, a clean cut with no frame hitch, group riders and pacers going through with you, distance, FIT and segments continuous. (confirmed by the maintainer, 2026-12-31)

## Interactions

Status: observed

- [Mac] Given a ride, when the rider climbs, then everything here responds to position alone; there's nothing to click. no coverage: no input

## Platform notes

Status: observed

- **iPhone:** not applicable; it's the ride companion, which shows the map, not the world. (confirmed by the maintainer, 2026-12-28 scope decision)

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | Zephyr World draws it with photographed materials; the gates' veils are live windows |
| iPhone   | Not applicable | The ride companion |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web | Not applicable | Zephyr Ride on the web (`ride_web`) keeps the gates' painted veil, drawing no window. Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/World/ClimbSigns.swift`
- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/World/Landmarks.swift`
- Mac: `world/tools/make_scenery.py`
- Mac: `world/tools/scenery_portals.py`
- Mac: `ride-engine/crates/meshes/src/place/portals.rs`
- Mac: `ride-engine/crates/render/src/shaders/veil.wgsl`
- Mac: `ride-engine/crates/render/src/portal.rs`
- Mac: `ride-engine/crates/render/src/window.rs`
- Mac: `ride-engine/crates/ride_core/src/gates.rs`
- Mac: `ride-engine/crates/world/src/hub.rs`
- Mac: `ride-engine/crates/meshes/src/place/climb_villages.rs`
- Mac: `ride-engine/crates/meshes/src/place/climb.rs`
- Mac: `ride-engine/crates/meshes/src/tiles.rs`
- Mac: `ride-engine/crates/meshes/src/glaciers.rs`
- Mac: `ride-engine/crates/meshes/src/place/road_edges.rs`
- Mac: `ride-engine/crates/render/src/mesh.rs`
- Mac: `ride-engine/crates/render/src/shaders/paint.wgsl`
- Mac: `ride-engine/crates/render/src/shaders/terrain.wgsl`
- Mac: `ride-engine/crates/world/src/climb_island.rs`
