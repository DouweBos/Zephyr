# Ride engine

A Rust engine for everything a ride needs: the world's design, the island editor's model, mesh building, the renderer, ride simulation and trainer logic. It builds natively into the Mac and iPhone apps, in-process, and to WebAssembly for [Zephyr for web](web-app.md), so the web can ride. It replaced Zephyr World's Godot renderer (deleted with step 5) and replaces the Swift world and ride code. Started 2026-12-29 on the `ride-engine` branch.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md), [Aeolia world design](aeolia-world-design.md), [Island editor](island-editor.md), [Model gallery](model-gallery.md), [Zephyr Ride](zephyr-ride.md), [Ride simulation](../engine/ride-simulation.md)<br>
**Used by:** [Zephyr for web](web-app.md), [Zephyr Ride](zephyr-ride.md), [Island editor app](island-editor-app.md)

### The decision

Decided by Douwe on 2026-12-29: Zephyr for web will ride, through one Rust engine shared by every platform, in the shape JOIN Ride uses (a Rust `ride_core` on wgpu plus a `sim` crate).  (confirmed by @DouweBos (owner), 2026-12-29)

Settled the same day (confirmed by @DouweBos (owner), 2026-12-29):

- **Graphics:** wgpu, WebGPU first with WebGL2 as the fallback (wgpu's GL backend), as JOIN does: one codebase for both, and the core passes never depend on compute shaders.
- **Custom, as JOIN:** our own renderer on wgpu, not Bevy or another engine.
- **iPhone rides too:** the iPhone gets its own Zephyr Ride through the engine, not only the companion.
- **Started now** in its own worktree (`ride-engine` branch), beside the implementation agent's queue.

Decided on 2026-12-30 (confirmed by @DouweBos (owner), 2026-12-30):

- **Swift is only the apps.** Everything about the world and the ride is an asset file or Rust: the world's design and building, routes, GPX import and the route builder, the riders, cameras and life, the island editor, and the ride's physics and trainer logic. The Swift copies are deleted as each Rust layer takes over, not kept beside it.
- **Models are asset files.** Every model the world draws (buildings, landmarks, climb props, bridges, quays, arches, signs, animals, the rider and bike, the windmill with its sails as an animation) is a glTF file written by the Blender and Python tools, as assets-112 started. Code builds only what follows from the design: the terrain, ground, roads, water and glaciers.
- **Godot goes** with the Swift world: the engine is the only renderer.

Planning stays in the TypeScript [backend](backend.md); this engine covers only what happens during a ride. The two meet at the catalog's expanded workout steps and the FIT file the ride records.

## Anatomy

Status: proposed

### What moves to Rust

| Layer | From today | Size (Swift) |
| ----- | ---------- | ------------ |
| World design: Aeolia's roads fitted to the ground, the road network, towns, life, climb islands, GPX import, the route builder's routing | ZephyrKit `World/` | about 6k lines |
| Island editor model: typed edits, undo, validation, preview, `DesignJSON` | ZephyrKit `World/Editing/`, `ZephyrIsland` (deleted 2026-12-30: the Rust `island` crate is the tool) | about 2.5k |
| Mesh building: terrain tiles, road profile and edges, Sculpt SDF and surface nets, scenery placement, sky (houses, landmarks, scenery models and the rider body become asset files instead) | app `Ride/World/` | about 7k |
| Renderer: terrain, roads, sky and atmosphere, shadows, TAA, impostors, horizon, instanced life and crowds, skinned riders, the stylized look | Godot `world/` | replaces it |
| Ride simulation: physics, drafting, partners, group rides, races and race watch, segments | ZephyrKit `Ride/`, `Events/` | about 4.5k |
| Trainer logic: FTMS parsing, ERG and SIM, trainer feel, virtual shifting, power match | ZephyrKit `Trainer/` | about 1.8k |
| Workout player: plays the steps the backend expanded | parts of ZephyrKit `Library/` | small |

### What stays where it is

- **Swift (Mac, iPhone):** the app shell, the ride HUD and screens, the Garage and route builder UI, the Bluetooth connections (CoreBluetooth, carrying the engine's bytes), HealthKit, EventKit, the Edge remote, the companion link, audio, saving and uploading the ride's FIT. They call the engine through a C interface and hold no world, model, physics or trainer logic of their own.
- **Web:** a HUD of its own in the web app's stack, and Web Bluetooth for the trainer (Chrome and Edge; Safari has no Web Bluetooth).
- **TypeScript backend:** planning, metrics, the catalog and its expanded steps, as [Zephyr backend](backend.md) has it.
- **Python asset tools** (`make_rider.py`, `make_bike.py`, `make_people.py`): they keep writing glbs, which the engine imports.

### Contracts

1. **`aeolia.json`** and the climb islands' data: the world's design, read by the engine.
2. **The island editor's command table**: the same command names and JSON schemas through the CLI (`zephyr-island`) and MCP, so agents and scripts keep working when the model moves to Rust.
3. **The C interface** (`ride-engine/apple/include/ride_engine.h`): the app opens the engine on a layer, loads the design and assets (`ride_engine_load_design`, `ride_engine_moor_islands`, `ride_engine_build_world`), starts a ride on a route id (or an imported island, or a drawn route), and each frame hands in sensor and trainer bytes, its controls and the time; it gets back the HUD's numbers, the trainer's commands as bytes, events (laps, segments, results) and the finished FIT. `WorldLink` is the engine's own business between its world builder and renderer.
4. **The expanded workout steps and the FIT file**, shared with the backend.

### Order

Done by 2026-12-30: the renderer (the Mac draws rides, the Garage and stills in it), and Rust ports of mesh building, the world design and GPX import, the island editor's model, and the ride simulation, trainer logic and workout player, each matching ZephyrKit and the app byte for byte.

1. **The Mac builds its world in Rust:** the engine loads `aeolia.json` and builds tiles and scenery itself; `WorldLinkStreamer` and the app's world builders go. The engine's web page does the same in Web Workers since 2026-12-30, riding the library's routes by id with no recording (observed).
2. **The Mac rides in Rust:** the engine runs the ride (physics, group, events, trainer commands, the workout, the recorder and FIT) and poses the riders and cameras; Swift's `ZephyrRideSession` becomes a view model over the engine's state, and `WorldScene`, `RiderAvatar`, `RideCameraRig`, ZephyrKit's `Ride/`, `Events/` and `Trainer/` go.
3. **Routes, imports and the editor in Rust:** route ids, GPX import, the route builder and Sculpt through the engine; ZephyrKit's `World/` and the Swift `zephyr-island` go, the Rust `island` crate taking the CLI and MCP. The editor's part is done (2026-12-30, observed): `scripts/zephyr-island` runs the Rust tool, and the Swift tool, ZephyrKit's `World/Editing/` and `World/Assets/` are deleted.
4. **Models as asset files:** the code-built models become glTF files from the Blender tools (town houses and farms first), and the code builders in `meshes` go. Done in Rust on 2026-12-30: `make_scenery.py` writes every placed model, `meshes` builds none (observed).
5. **Godot retired:** done 2026-12-30: `world/`'s Godot project (its scenes, scripts, shaders, native extension and export) is deleted, `world/` keeping only the asset files and the Blender and Python tools that write them; the perf budget, the gallery snapshots and `assets-snapshot`'s stills run on the engine (`tools/perf-budget.sh`, `tools/gallery-snapshots.sh`, `viewer::stage`). Its export, the app's launcher and `-ZephyrRenderer godot` went with step 1. (observed)
6. **The iPhone and web ride** through the same calls.

Each step lands whole: the Rust layer switched on and the Swift copy deleted in the same change, its goldens frozen as fixtures the Rust tests keep replaying.

## States

Status: proposed

| State | What's true |
| ----- | ----------- |
| Porting (2026-12-30) | The Mac renders in the engine; the world and the ride still run in Swift and stream to it; Rust ports of both match and wait |
| Step 1 done (2026-12-30) | The Mac's engine builds the world from the design itself; Swift sends only the camera, riders, atmosphere and course; the Swift world builders and Godot's launcher are gone |
| Switching | Each step switches the Mac to its Rust layer and deletes the Swift copy in the same change |
| Done | One engine on the Mac, the iPhone and the web; Godot and the world, ride and trainer Swift are deleted; models are asset files |

## Rules

Status: proposed

- [Mac] [iPhone] [Web] Given the apps, when they're built, then no Swift builds world geometry, poses riders, moves cameras, simulates the ride or speaks a trainer's protocol: those come from the engine through its C interface, and every model it draws is an asset file. no coverage: a script check is to come with the last step (confirmed by @DouweBos (owner), 2026-12-30)
- [Mac] Given a ride on Aeolia, when the engine starts it, then it builds the world from `aeolia.json` and the climb data itself, with nothing streamed from Swift. test `tests.rs#a_ride_on_aeolia_builds_its_world_from_the_design_with_nothing_streamed` (confirmed by @DouweBos (owner), 2026-12-30)
- [Mac] Given a ride on a classic climb or an imported island (a GPX file's or the route builder's), when the engine builds its world, then the island is moored off Aeolia as ZephyrKit's `WorldMap` moors it: the bundled climbs from their files, the imported islands from the files the app hands it in the order it moors them. no coverage: checked in the app with `-ZephyrRoute alpe-dhuez` and `-ZephyrImportGPX`
- [Mac] Given the camera, when the engine renders, then it wants the four rings of tiles round the camera with level 0 laid along the way it's going (2.5 s of its smoothed speed, up to 900 m), builds the missing ones nearest first on a pool of threads off the render thread (all but two cores, and four more for level 0 so the road never waits on the far rings), applies what has been built within a few milliseconds of each frame, and drops a tile left behind only once every wanted tile over its ground is in. test `world_stream_tests.rs#tiles_ahead_stay_inside_the_near_ring`, test `world_stream_tests.rs#a_tile_left_behind_stays_until_its_ground_is_covered`, test `world_stream_tests.rs#speed_is_smoothed_and_a_jump_is_not_speed`
- [Mac] Given a world that can't be built (no design, an unreadable file), when the ride waits for it, then the engine says why and the ride falls back to the flat ride view. test `world_stream_tests.rs#a_design_that_isnt_there_says_so`
- [Web] Given a ride in the browser, when the page opens it, then the engine builds the world itself from the design, the climbs' files and Zephyr World's model files it fetches, with no recording: a few Web Workers (the cores less two, one to four, `&workers=` to choose) each build Aeolia with its climbs' islands from the design and then the land cover and tiles they're handed, and the main thread's stream asks for the same rings of tiles round the camera as the Mac, level 0 laid along the way it's going, nearest first, up to two at a time per worker, applies what's built within 4 ms of each frame (12 ms under the loading card) and drops a tile left behind only once its ground is covered. test `stream_tests.rs#jobs_go_out_nearest_level_first_up_to_the_free_workers_and_never_twice`, test `stream_tests.rs#tiles_left_behind_go_only_once_their_ground_is_covered`, test `stream_tests.rs#the_budget_holds_back_the_rest_for_the_next_frame_after_one_message`, test `stream_tests.rs#a_tile_no_longer_wanted_is_dropped_unapplied_and_a_failed_one_asked_for_again` (observed)
- [Web] Given a route id, when the ride starts, then the lead worker builds that route from the world crate's route library (Aeolia's loops and the classic climbs) and hands it over as route JSON that rides exactly as the library built it, style included; with no recording's riders, you and a bunch of the sim's fifteen are drawn in Zephyr World's bodies and bikes. test `world.rs#a_route_from_the_workers_rides_as_the_library_built_it` (observed)
- [Mac] Given a ride, when power and trainer bytes come in, then the engine moves the rider, the group and the race, decides the trainer's commands and records the FIT; the app shows its numbers and carries its bytes. no coverage: not built yet (confirmed by @DouweBos (owner), 2026-12-30)
- [Mac] Given the built world's perf views (alpe-dhuez 11.5 km, harbour-crit 1.5, stelvio-prato 31, ventoux-bedoin 6.5, newland-ring 6.25, north-coast 23.5), when `tools/perf-budget.sh` times them at 1080p at midday and cloudy (the app's atmospheres, `ride-viewer --light`), then it prints each view's GPU frame time from the render crate's timer (rounds of 20 frames each timed alone, the median of the rounds' medians, as the GPU is shared and noisy) and fails if any is over 14.5 ms. no coverage: a GPU measurement, run by hand after changing the renderer (observed)
- Reference renders: Zephyr World's Godot shots that the night, dusk and rain looks below were matched against were never committed and went with Godot (2026-12-30); those looks are now checked by `ride-viewer --light <night|dusk|golden|rain|overcast|night-rain>` stills of the built world, and the gallery's references (`tests/gallery/`) are the engine's own. (observed)
- [Mac] [Web] Given Aeolia and its climbs, when the Rust `meshes` crate builds the land cover and a tile at each level (Aeolia's towns, coast, polder, bridges and every classic climb's island), then their `WorldLink` messages equal the app's byte for byte as the app's Swift builders wrote them before they were deleted; the scenery models the app sent are asset files instead. test `parity.rs#fn every_model_swift_sent_is_a_file`, test `parity.rs#fn tiles_match_swift`
- Meshes parity: `ride-engine/tests/golden/meshes/` (`models.zwl.gz`, `tiles.zwl.gz`) is frozen: the app's `WorldBuildGoldenTests` wrote it from the Swift builders, which went when the engine took the world over (2026-12-30). `cargo test -p meshes --test parity -- --nocapture` keeps replaying it and prints byte-identical counts (`PARITY_TILES=level:x:y,…` picks tiles). Bytes match because the crate copies Apple's simd on Arm as Swift compiles it: plain dot products, fused cross and matrix products, `rsqrt` as FRSQRTE plus two Newton steps, `__invert_f3`, Swift's `Float.pi`, FMA-stepped strides, `0 - x` negation and Swift's random draws. Merged scenery meshes aren't compared because the tile message carries only placements.
- [Mac] [Web] Given a design, a route and a distance, when `ride-viewer --design <aeolia.json> --route <id> --km <n> <out.png>` runs, then it builds the world there with no recording and renders a frame; with a recording instead of `--route`, it renders the built world under that recording's camera and riders, to compare with the recording's own render. no coverage: checked by eye
- [Mac] Given an island editor command, when it runs through the Rust model, then its JSON answer and the saved `aeolia.json` match the transcript the Swift tool wrote before it was deleted. test `transcript.rs#the_tool_answers_as_swift_did`
- [Mac] [Web] Given Aeolia's design and the climb data, when the Rust world crate builds the world, then its ground, roads, routes, segments, landmarks, life and climb boards equal the Swift world's bit for bit. test `WorldGoldenTests.swift`, test `land.rs#fn land_fields`, test `routes.rs#fn climb_signs`
- [Mac] [Web] Given a GPX file or a drawn route and the recorded tiles, when the Rust import builds its island or routes its legs, then the island file (grids unpacked) and legs equal the Swift import's bit for bit. test `ImportGoldenTests.swift`, test `import.rs#fn islands`
- [Mac] [Web] Given dusk or night (the atmosphere's lamps on), when riders are drawn, then each of the eight nearest the camera carries Zephyr World's front light, a 24° beam down the road lighting every surface it reaches (Godot's spot attenuation, Lambert as its stylized light treats any light but the sun), and a red rear lens bright enough to bloom; the moonlit land takes Godot's moon and night fill. no coverage: matched against Zephyr World's shots until Godot went; `ride-viewer --light night` and `dusk` stills
- [Mac] [Web] Given a low sun, when the horizon and far land are drawn, then the sky's colour along it comes from eight samples round the sun's bearing, so the glow stays narrow and the far mountains haze toward Zephyr World's muted pink rather than the sunward orange; rough surfaces reflect that ring blurred, and reflections low or down see the land's shade, as Godot's SDFGI traces them, so dusk kit stays dark. no coverage: matched against Zephyr World's shots until Godot went; `ride-viewer --light dusk` and `golden` stills
- [Mac] [Web] Given rain, when the road is wet (past 15%, as Zephyr World turns Godot's SSR on), then it goes grey and glossy: every surface reflects the sky as Godot's radiance map gives it (its fixed fog drawn in), and the road also mirrors the riders, trees and sky along each reflected ray in screen space at half size, sharp in puddles and smeared on wet asphalt, uniforms and textures only so WebGL2 runs it; under a closed deck the shade takes SDFGI's sky light, so grass stays green, and the streaks stay sparse and faint. no coverage: matched against Zephyr World's shots until Godot went; `ride-viewer --light rain`, `overcast` and `night-rain` stills
- [Mac] [Web] Given a polder or dyke road, when the engine draws it, then its tarmac runs to the class's half width (polder 3 m, dyke 2.9 m) before the verge's grass, as Zephyr World drew it: a polder road's edge line dashed 3 m on and 3 m off, its two-way fietspad 5.5 to 8 m out on its right; a dyke's red strips from 1.45 m out with no edge line; every cycle lane, strip and fietspad brick-red asphalt with the road's grain; and the ground cover's grass and tufts start at the same edges (it drew both roads' grass from 1.9 m, so riders on the tarmac looked to be in the verge). test `terrain.rs#the_grass_starts_at_each_tarmac_class_edge`; the shader by eye on `?ride=polder-loop` (observed)
- Parity check: `ZEPHYR_WRITE_GOLDENS=1 swift test --filter 'WorldGoldenTests|ImportGoldenTests'` (or `scripts/write-goldens.sh`) rewrites `ride-engine/tests/golden/world/`; `ride-engine/tests/golden/island/` (the script, its transcript, the fixture `aeolia.json` and two model files) is frozen: the Swift `zephyr-island` wrote it and was deleted on 2026-12-30, and only the `help` text's new `serve` line was edited in by hand since. `cargo test -p world -p island` in `ride-engine/` replays them, numbers at tolerance 0 and the editor's output byte for byte. Two outputs are left out of the comparison by design: `render`'s PNG pixels (labels drawn with ab_glyph, not CoreText) and Swift-only error wording (DecodingError descriptions), neither of which the transcript exercises.
- [Mac] [Web] Given riders on make_bike.py's bikes, when they're drawn, then each part the view or a shadow cascade sees is drawn at a coarser level of detail with distance (meshoptimizer's simplifier over the same vertices, as Godot's importer generates them), and the rest not at all. test `lod.rs#a_dense_grid_gets_coarser_levels`
- [Mac] [Web] Given a ride script, when it plays in the engine, then the ride's numbers and FIT file match the Swift ride's: every trainer command each second, the ride's state, the saved activity, its compliance and event result, and the FIT bytes. test `ride.rs#rides_as_swift`
- [Mac] [Web] Given ZephyrKit's `Golden/Sim` suites, when `scripts/write-goldens.sh` rewrites `ride-engine/tests/golden/sim/` and `cargo test -p sim` reads it, then the `sim` crate's routes, seeded random, physics, drafting, pace partners, group rides, races, race watch, segments, events, trainer bytes and feel, workout player, recorder, director and FIT match ZephyrKit's exactly (tolerance 0: Rust and Swift share the Mac's libm, and Swift's random algorithms are replicated). test `group.rs#group_rides_match_swift`, test `events.rs#schedule_matches_swift`, test `trainer_bytes.rs#ftms_matches_swift`, test `workout_recorder.rs#fit_files_match_swift_bytes`
- [Mac] [Web] Given a route the world crate builds, when the sim rides it, then the sim reads `world`'s own `Route`, surfaces, segments and traversals (re-exported, not a copy; `Route::new` and `from_points` take the route's style), including its 1 m track along the roads' drawn curve, its turnarounds and the room either side of its line that riders are posed and kept apart in, and both crates still replay their goldens: the sim's tests build their routes through the world crate and check them against the golden's points, since the route JSON carries the track and room only when its sender built them. test `route.rs#routes_answer_as_swift`, test `routes.rs#fn route_library`
- [Mac] [Web] Given Zephyr World's modelled scenery (`world/assets/models/<category>/<id>.glb` with `_mid` and `_far` levels and a sidecar naming the `<kind>-<variant>` it `replaces`), when a tile places that kind and variant, then `render` draws the file in its place, its materials mapped by name as `modelled.gd` maps them, the near level out to six times its radius (45 to 150 m), the mid to twenty-two (160 to 700 m) and the far beyond, and far tiles' farHouse and farClimbHouse take the house's far level. Every kind the world places but the trees and life (drawn from their generated files) has such a file, the `meshes` crate builds no model and sends none, and the windmills' sails (`sails-0`, their origin on the hub) turn about the mill's axis each frame. no coverage: before and after stills by `ride-viewer --near-kind <kind>/<variant> --assets world/assets`; test `parity.rs#fn every_model_swift_sent_is_a_file` (observed)
- [Mac] [Web] Given the sun's far cascade, when trees cast into it, then a cell of trees reaching within 60 m of the eye casts from the mid models and a cell wholly past it from its impostor's front picture on one upright card turned to the sun, cast from the same plane through the crown's middle; the near cascade takes the models alone. no coverage: before and after stills by `ride-viewer --route alpe-dhuez --km 11.5` (observed)
- [Mac] [iPhone] [Web] Given a ride started on a route, when power comes in each frame (the trainer and sensors, or a manual power for testing), then `ride_core`'s live ride runs the sim's `RideSession` at its 20 Hz, tells the trainer what the director decides, and its HUD numbers (power, speed, cadence, heart rate, distance, grade, time, climbed, lap, draft) follow it. test `tests.rs#power_moves_the_rider_along_the_route_and_the_hud_reads_it`, test `tests.rs#a_ride_through_the_c_calls_moves_on_power_and_talks_to_a_trainer`
- [Mac] [iPhone] [Web] Given a live ride, when a frame is drawn, then you and the drawn bunch stand on the route as the app's `WorldScene` and `Pack` place them, with `RiderAvatar`'s ten pieces (body, wheels rolling, cranks, legs on the pedals), the cornering lean and the saddle posture's standing and sprint, riders off the road sunk out of sight, written into the scene as the WorldLink frame the app sends today. test `tests.rs#the_frame_puts_the_rider_on_the_road_and_the_chase_camera_behind_and_above`, test `avatar.rs#the_shin_reaches_the_ankle_over_the_pedal`, test `tests.rs#riders_off_the_road_are_sunk_out_of_sight`, test `posture.rs#a_surge_over_one_and_a_half_ftp_is_a_sprint`
- [Mac] [iPhone] [Web] Given a live ride on a road narrower than a main road, when the engine draws the riders, then the sim's span across (its open lanes less their shift) is stretched over the tarmac between the edge lines, so the bunch spreads over the road rather than lining one edge, each rider's centre at least 0.6 m inside the paved edge (half the bars and elbows, 0.25 m, inside the edge line 0.29 m in; tighter where a corner's line or a junction's room is), the stretch easing in over the first 1.2 m of lane shift so a main road's riders keep its cycle lane; the sim's own lanes and spacing stay as they are, the drawn gaps only widening. Over ten minutes of polder-loop no drawn rider's elbows cross the edge line and on its 3 m roads at least a fifth ride each half (before, 2% rode left of the middle and the line's own riders sat 1 cm from it). test `world.rs#drawn_riders_stay_inside_the_edge_line_and_spread_over_the_road` (observed)
- [Mac] [iPhone] [Web] Given a rider sent without their kit's parts (the web's bunch), when the renderer dresses them in Zephyr World's body, then the covers the kit leaves out take the app's defaults (`RiderAvatar.surfaces`): a skin tone of the app's three by index, white socks (make_rider.py's socks are the shins, knee to ankle) and grippers, dark gloves; a kit that's sent wins (they were left off, so the shins were missing under the thighs and the skin drawn black). test `rider.rs#a_rider_sent_without_a_kit_still_wears_socks_gloves_grippers_and_skin` (observed)
- [Mac] [iPhone] [Web] Given any of the ride's six cameras (chase, rider's eye, roadside, drone, high, side, in `RideCamera.allCases` order on the wire), when the ride moves, then it frames the rider as `RideCameraRig` does and never goes under the ground the stream has sent. test `tests.rs#every_camera_keeps_over_the_ground_it_knows`
- [Mac] [iPhone] [Web] Given the rider's-eye camera, when your dressed rider is drawn, then its head and neck fold away so the camera sees the road over the bars. no coverage: a render check, seen in the browser on WebGPU and WebGL2
- [Mac] [iPhone] [Web] Given an FTMS trainer connects, when its control point is found, then the engine asks for control, starts it once granted, and sends the waiting ERG target or SIM grade with the surface's Crr and a Cw the draft reduces, as the app's `BluetoothTrainer` does; the host's Bluetooth only carries the bytes. test `trainer_tests.rs#an_ftms_trainer_is_asked_for_control_then_started_then_given_the_waiting_target`, test `trainer_tests.rs#sim_carries_the_grade_the_surface_and_the_drafts_share_of_drag`
- [Mac] [iPhone] [Web] Given Indoor Bike Data, Cycling Power, Cycling Speed and Cadence and Heart Rate notifications, when they arrive, then they feed the ride through the sim's `RideSensors` (a power meter preferred when it reads, readings stale after 3 s). test `trainer_tests.rs#indoor_bike_data_power_meters_and_straps_feed_the_ride`

## Interactions

Status: proposed

- [Web] Given a signed-in rider with a supported browser and trainer, when they start a ride at `/app`, then Zephyr Ride opens in the browser with the same world, workouts and events as the Mac. no coverage: not built yet
- [Web] Given the engine's page opened with `?ride=<route id>` (`?ride=1` is polder-loop; `&km=` starts that far along, `&mockble=1` for stand-in devices, `&webgl=1` for WebGL2), when it loads, then a card says it's building the world, with how much of the world round the start is in, and the ride waits at its start until it's all there; then it rides that route under a HUD of power by zone, speed, cadence and heart rate across the top, time, distance and climbed on the left, the grade on the right, and the route's profile, the power source and the devices along the bottom; arrow keys and a slider set manual power, 1 to 6 the camera, and a connected trainer or power meter takes over from the slider. no coverage: a browser page, driven with conductor on WebGPU and WebGL2 (observed)
- [Web] Given the engine's page opened with neither a route nor a recording, or the route's name in the HUD clicked, when the world has been built, then a picker lists the route library by style (flats, coast, hills, alpine) and then the classic climbs, the current route marked; picking one opens the page on it, keeping the backend and device parameters, and Close or Escape leaves the ride as it was. no coverage: a browser page, driven with conductor (observed)
- [Web] Given the engine's page opened with `?recording=<url>` (`&orbit=1` to drag round the rider), when the recording streams in, then it draws the recording's world, camera and riders as recorded, with no ride. no coverage: a browser page (observed)

## Platform notes

Status: proposed

- **Mac:** the engine runs in Zephyr's process; the `Zephyr World.app` helper is no longer bundled or launched.
- **iPhone:** the engine embeds in-process and the iPhone rides on its own, with the world drawn on the phone; the companion stays for a Mac ride.
- **Web:** Web Bluetooth only in Chromium browsers; on Safari the web plans and says to ride in the apps.

## Conformance

Status: proposed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Drift | Step 1 done: the engine builds the world from `aeolia.json`, the climbs and the moored imports round its own camera (`ride_core::world_stream`, `ride_engine_build_world`); the app's world builders, the Godot launcher and `-ZephyrRenderer godot` are gone. The app still runs the ride, poses the riders and cameras (`WorldScene`) and sends them each frame; `sim` is ported and waits for step 2; the Rust `island` crate is the island editor (the Swift tool is deleted). Step 5 done: Godot's project is deleted. Perf budget after the far-tree shadows and ground-last changes (2026-12-30, GPU shared): every view under 14.5 ms of summed passes, alpe-dhuez 11.5 about 10–11 ms midday and 11.4 cloudy (about 5 ms of frame span). |
| iPhone | Missing | The C interface with the ride's calls builds for `aarch64-apple-ios`; no app hosts it yet, and the iPhone is the companion today |
| Web | Missing | In progress: the engine's own page (`ride-engine/web`, `?ride=<route id>`) builds the world itself in Web Workers from the design, the climbs and the model files and rides any route of the library (picked from a list) with the HUD, manual power and Web Bluetooth trainers and sensors, on WebGPU and WebGL2; not in `/app`, no workouts, events, imported islands or rider looks in the ride yet. |

## Open questions

- Settled 2026-12-30: the Mac hands over a route id, and the engine builds the route itself (confirmed by @DouweBos (owner), 2026-12-30).

- Which renderer features need a second path for WebGL2 (no compute shaders, fewer storage buffers), and which simply turn off there? The spike lists them. Owner: the spike.

## Implementations

- Live ride: `ride-engine/crates/ride_core/src/live/` (the ride, posture, avatar, cameras, trainer link), `ride-engine/crates/ride_core/src/route_json.rs` (routes as data, written by `cargo run -p ride_core --example route`), `ride-engine/crates/web/src/ride.rs` and `ride-engine/web/ride/` (the web ride, HUD and Web Bluetooth), `ride-engine/crates/ffi/src/ride.rs` with `ride-engine/apple/include/ride_engine.h`; ports of `app/Zephyr/Zephyr/Ride/WorldScene.swift`, `app/Zephyr/Zephyr/Ride/World/RideCameraRig.swift`, `app/Zephyr/Zephyr/Ride/World/RiderAvatar.swift`, `app/Zephyr/Zephyr/Domain/BluetoothTrainer.swift`

- Web world: `ride-engine/crates/web/src/world.rs` (the builder each Web Worker runs), `ride-engine/crates/web/src/stream.rs` (the main thread's tile stream, `world_stream`'s bookkeeping without its threads), `ride-engine/web/world/` (the workers and handing them jobs), `ride-engine/web/ride/picker.js`; `ride-engine/web/build.sh` lays out `design/` and `assets/` beside the page.

- World building: `ride-engine/crates/ride_core/src/world_source.rs` (the design, climbs and moored islands, built once per process), `ride-engine/crates/ride_core/src/world_stream.rs` (tiles round the camera on a thread pool; a port of the app's former `WorldLinkStreamer` tile streaming), `ride-engine/crates/ffi/src/world.rs`; the app's side is `app/Zephyr/Zephyr/Ride/RustWorld/RustWorld.swift`, which hands over ZephyrKit's design and climbs (`WorldResources`) and `ImportedRouteStore.islandFiles`.

- Mac: `ride-engine/crates/sim/` (ride simulation, events, trainer logic, workout player, ride loop; checked by `ride-engine/crates/sim/tests/` against `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/Sim/`), `ride-engine/crates/world/` (world design and GPX import, builds for `wasm32-unknown-unknown`), `ride-engine/crates/island/` (the `zephyr-island` CLI and MCP server), `ride-engine/crates/meshes/` (terrain tiles, roads, water, land cover, scenery models and placement, the `WorldLink` writer; checked by `ride-engine/crates/meshes/tests/parity.rs` against the frozen goldens of the app's deleted builders); together they replace `world/`, what's left of `app/Zephyr/Zephyr/Ride/World/` (riders, cameras, `WorldScene`'s link), `Packages/ZephyrKit/Sources/ZephyrKit/World/`, `Packages/ZephyrKit/Sources/ZephyrKit/Ride/`, `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/`

- Tools: `ride-engine/crates/viewer/` (`ride-viewer`: stills, `--light`, `--perf`), `ride-engine/crates/viewer/src/stage.rs` (models alone), `ride-engine/tools/perf-budget.sh`, `ride-engine/tools/gallery-snapshots.sh`, `ride-engine/crates/island/src/assets/snapshot.rs`
