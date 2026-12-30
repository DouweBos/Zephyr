# Ride engine

A Rust engine for everything a ride needs: the world's design, the island editor's model, mesh building, the renderer, ride simulation and trainer logic. It builds natively into the Mac and iPhone apps, in-process, and to WebAssembly for [Zephyr for web](web-app.md), so the web can ride. It would replace Zephyr World's Godot renderer and the Swift world and ride code. Started 2026-12-29 on the `ride-engine` branch.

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
| Island editor model: typed edits, undo, validation, preview, `DesignJSON` | ZephyrKit `World/Editing/`, `ZephyrIsland` | about 2.5k |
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

1. **The Mac builds its world in Rust:** the engine loads `aeolia.json` and builds tiles and scenery itself; `WorldLinkStreamer` and the app's world builders go.
2. **The Mac rides in Rust:** the engine runs the ride (physics, group, events, trainer commands, the workout, the recorder and FIT) and poses the riders and cameras; Swift's `ZephyrRideSession` becomes a view model over the engine's state, and `WorldScene`, `RiderAvatar`, `RideCameraRig`, ZephyrKit's `Ride/`, `Events/` and `Trainer/` go. Done on 2026-12-30 (observed): the ride, the indoor ride, the trainer link, the fan, Headwind and Zwift controllers run behind C handles; the Garage draws in the engine on the Mac and the iPhone; the ride's runtime in ZephyrKit `Ride/` and `Trainer/` is gone, its goldens frozen. What the dashboards, the route cards and step 3 still read stays: the route, surface and segment types, the event calendar (`Events/`), `RidePhysics` for route matching, the workout player's data for the cards, and compliance scoring for imported rides.
3. **Routes, imports and the editor in Rust:** route ids, GPX import, the route builder and Sculpt through the engine; ZephyrKit's `World/` and the Swift `zephyr-island` go, the Rust `island` crate taking the CLI and MCP.
4. **Models as asset files:** the code-built models become glTF files from the Blender tools (town houses and farms first), and the code builders in `meshes` go. Done in Rust on 2026-12-30: `make_scenery.py` writes every placed model, `meshes` builds none (observed).
5. **Godot retired:** `world/`'s Godot project goes (its export, the app's launcher and `-ZephyrRenderer godot` went with step 1).
6. **The iPhone and web ride** through the same calls.

Each step lands whole: the Rust layer switched on and the Swift copy deleted in the same change, its goldens frozen as fixtures the Rust tests keep replaying.

## States

Status: proposed

| State | What's true |
| ----- | ----------- |
| Porting (2026-12-30) | The Mac renders in the engine; the world and the ride still run in Swift and stream to it; Rust ports of both match and wait |
| Step 1 done (2026-12-30) | The Mac's engine builds the world from the design itself; Swift sends only the camera, riders, atmosphere and course; the Swift world builders and Godot's launcher are gone |
| Step 2 done (2026-12-30) | The engine runs the ride and poses the riders and cameras; the apps send it trainer bytes, controls and the rider's kit, and show its status; the Swift ride, riders, cameras and trainer logic are gone |
| Switching | Each step switches the Mac to its Rust layer and deletes the Swift copy in the same change |
| Done | One engine on the Mac, the iPhone and the web; Godot and the world, ride and trainer Swift are deleted; models are asset files |

## Rules

Status: proposed

- [Mac] [iPhone] [Web] Given the apps, when they're built, then no Swift builds world geometry, poses riders, moves cameras, simulates the ride or speaks a trainer's protocol: those come from the engine through its C interface, and every model it draws is an asset file. no coverage: a script check is to come with the last step (confirmed by @DouweBos (owner), 2026-12-30)
- [Mac] Given a ride on Aeolia, when the engine starts it, then it builds the world from `aeolia.json` and the climb data itself, with nothing streamed from Swift. test `tests.rs#a_ride_on_aeolia_builds_its_world_from_the_design_with_nothing_streamed` (confirmed by @DouweBos (owner), 2026-12-30)
- [Mac] Given a ride on a classic climb or an imported island (a GPX file's or the route builder's), when the engine builds its world, then the island is moored off Aeolia as ZephyrKit's `WorldMap` moors it: the bundled climbs from their files, the imported islands from the files the app hands it in the order it moors them. no coverage: checked in the app with `-ZephyrRoute alpe-dhuez` and `-ZephyrImportGPX`
- [Mac] Given the camera, when the engine renders, then it wants the four rings of tiles round the camera with level 0 laid along the way it's going (2.5 s of its smoothed speed, up to 900 m), builds the missing ones nearest first on a pool of threads off the render thread (all but two cores, and four more for level 0 so the road never waits on the far rings), applies what has been built within a few milliseconds of each frame, and drops a tile left behind only once every wanted tile over its ground is in. test `world_stream_tests.rs#tiles_ahead_stay_inside_the_near_ring`, test `world_stream_tests.rs#a_tile_left_behind_stays_until_its_ground_is_covered`, test `world_stream_tests.rs#speed_is_smoothed_and_a_jump_is_not_speed`
- [Mac] Given a world that can't be built (no design, an unreadable file), when the ride waits for it, then the engine says why and the ride falls back to the flat ride view. test `world_stream_tests.rs#a_design_that_isnt_there_says_so`
- [Mac] Given a ride, when power and trainer bytes come in, then the engine moves the rider, the group and the race, decides the trainer's commands and records the FIT; the app shows its numbers and carries its bytes. test `host_tests.rs#power_and_trainer_bytes_in_run_the_ride_and_say_what_to_write`, test `tests.rs#a_hosted_ride_runs_on_trainer_bytes_through_its_own_handles` (confirmed by @DouweBos (owner), 2026-12-30)
- [Mac] [iPhone] Given a ride under way, when the app asks (`ride_session_status`, `ride_session_take_events`, `ride_session_command`), then the engine answers with the ride's state as JSON (the workout, partner, bunch, race, watch, segments, course, gallery and announcements), the moments since the last frame (the start, chimes, shifts, stills, checkpoints, the finish with its summary and FIT), and takes every control the HUD, the script, the shifters, the Edge and the phone send; `ZephyrRideSession` holds no ride logic of its own. test `host_tests.rs#a_free_ride_sends_the_road_and_a_finished_ride_its_summary_and_fit`, test `ZephyrRideTests.swift#powerMovesTheRiderAlongTheRoad` (observed)
- [Mac] Given a ride that stopped (a crash or quit), when the app offers it again, then the engine's checkpoint, written every 10 s from a minute in beside what only the app knows, resumes it where it left off: the workout at its step in ERG, the group's field round you, the recording carried on. test `host_tests.rs#a_checkpoint_resumes_where_it_left_off`, test `RideResumeTests.swift#aResumedWorkoutPicksUpAtItsStepInErgWithThatStepsTimeLeft` (observed)
- [Mac] [iPhone] Given a smart fan, a KICKR Headwind or a Zwift Click or Play, when it connects, then its logic runs in the engine (`ride_fan_*`, `ride_headwind_*`, `ride_zwift_*`): the fan's percent from speed or heart rate with its dead band and the end of the ride, Headwind's commands and state, the Zwift handshake, button masks and buzz; the app's CoreBluetooth only carries the bytes. test `devices.rs#the_fan_runs_on_speed_and_goes_off_at_the_end`, test `devices.rs#a_headwind_goes_manual_then_to_its_speed`, test `devices.rs#buttons_press_once_as_they_go_down`, test `SmartFanRideTests.swift#theFanFollowsSpeedGoesLowOnAPauseAndOffAtTheEnd` (observed)
- [Mac] [iPhone] Given the rider's look and the bunch, when the world is drawn, then the app sends each rider's kit once it changes (`ride_engine_dress`: the build, jersey, accent, skin, hair, frame, helmet, lens, shoes and the look's design and sponsor; the pace partner in their pace's kit) and the engine paints the body's covers, the frame and the shoes from it. test `dress.rs#a_kit_carries_its_paint_and_covers_on_the_body_and_its_shoes_on_their_piece`, test `GarageTests.swift#theLookDressesTheRiderAndThePartnerWearsTheirPace` (observed)
- [Mac] [iPhone] Given the Garage, when it opens, then the engine draws your rider on the Polder Loop's road turning slowly under a fixed camera (`ride_engine_showcase`), on the Mac in an `NSView` and on the iPhone in a `UIView` backed by `CAMetalLayer`; `ride_ffi` is built for the Mac, the iPhone and its simulator by the Build Ride Engine phase. no coverage: checked by screenshot on the Mac and the iPhone simulator (observed)
- [Mac] [Web] Given the same recording, when the engine and Godot both render it, then the comparison is written side by side until Godot is retired. no coverage: not built yet
- [Mac] [Web] Given Aeolia and its climbs, when the Rust `meshes` crate builds the land cover and a tile at each level (Aeolia's towns, coast, polder, bridges and every classic climb's island), then their `WorldLink` messages equal the app's byte for byte as the app's Swift builders wrote them before they were deleted; the scenery models the app sent are asset files instead. test `parity.rs#fn every_model_swift_sent_is_a_file`, test `parity.rs#fn tiles_match_swift`
- Meshes parity: `ride-engine/tests/golden/meshes/` (`models.zwl.gz`, `tiles.zwl.gz`) is frozen: the app's `WorldBuildGoldenTests` wrote it from the Swift builders, which went when the engine took the world over (2026-12-30). `cargo test -p meshes --test parity -- --nocapture` keeps replaying it and prints byte-identical counts (`PARITY_TILES=level:x:y,…` picks tiles). Bytes match because the crate copies Apple's simd on Arm as Swift compiles it: plain dot products, fused cross and matrix products, `rsqrt` as FRSQRTE plus two Newton steps, `__invert_f3`, Swift's `Float.pi`, FMA-stepped strides, `0 - x` negation and Swift's random draws. Merged scenery meshes aren't compared because the tile message carries only placements.
- [Mac] [Web] Given a design, a route and a distance, when `ride-viewer --design <aeolia.json> --route <id> --km <n> <out.png>` runs, then it builds the world there with no recording and renders a frame; with a recording instead of `--route`, it renders the built world under that recording's camera and riders, to compare with the recording's own render. no coverage: checked by eye
- [Mac] Given an island editor command, when it runs through the Rust model, then its JSON answer and the saved `aeolia.json` match the Swift model's. test `IslandGoldenTests.swift#theToolAnswersAsTheTranscriptRecords`, test `transcript.rs#the_tool_answers_as_swift_did`
- [Mac] [Web] Given Aeolia's design and the climb data, when the Rust world crate builds the world, then its ground, roads, routes, segments, landmarks, life and climb boards equal the Swift world's bit for bit. test `WorldGoldenTests.swift`, test `land.rs#fn land_fields`, test `routes.rs#fn climb_signs`
- [Mac] [Web] Given a GPX file or a drawn route and the recorded tiles, when the Rust import builds its island or routes its legs, then the island file (grids unpacked) and legs equal the Swift import's bit for bit. test `ImportGoldenTests.swift`, test `import.rs#fn islands`
- [Mac] [Web] Given dusk or night (the atmosphere's lamps on), when riders are drawn, then each of the eight nearest the camera carries Zephyr World's front light, a 24° beam down the road lighting every surface it reaches (Godot's spot attenuation, Lambert as its stylized light treats any light but the sun), and a red rear lens bright enough to bloom; the moonlit land takes Godot's moon and night fill. no coverage: compared with Zephyr World's shots by `tools/compare.sh` (night, dusk)
- [Mac] [Web] Given a low sun, when the horizon and far land are drawn, then the sky's colour along it comes from eight samples round the sun's bearing, so the glow stays narrow and the far mountains haze toward Zephyr World's muted pink rather than the sunward orange; rough surfaces reflect that ring blurred, and reflections low or down see the land's shade, as Godot's SDFGI traces them, so dusk kit stays dark. no coverage: compared with Zephyr World's shots by `tools/compare.sh` (dusk, golden)
- [Mac] [Web] Given rain, when the road is wet (past 15%, as Zephyr World turns Godot's SSR on), then it goes grey and glossy: every surface reflects the sky as Godot's radiance map gives it (its fixed fog drawn in), and the road also mirrors the riders, trees and sky along each reflected ray in screen space at half size, sharp in puddles and smeared on wet asphalt, uniforms and textures only so WebGL2 runs it; under a closed deck the shade takes SDFGI's sky light, so grass stays green, and the streaks stay sparse and faint. no coverage: compared with Zephyr World's shots by `tools/compare.sh` (rain, overcast, night-rain)
- Parity check: `ZEPHYR_WRITE_GOLDENS=1 swift test --filter 'WorldGoldenTests|ImportGoldenTests|IslandGoldenTests'` (or `scripts/write-goldens.sh`) rewrites `ride-engine/tests/golden/world/` and `ride-engine/tests/golden/island/`; `cargo test -p world -p island` in `ride-engine/` replays them, numbers at tolerance 0 and the editor's output byte for byte. Two outputs are left out of the comparison by design: `render`'s PNG pixels (labels drawn with ab_glyph, not CoreText) and Swift-only error wording (DecodingError descriptions), neither of which the transcript exercises.
- [Mac] [Web] Given riders on make_bike.py's bikes, when they're drawn, then each part the view or a shadow cascade sees is drawn at a coarser level of detail with distance (meshoptimizer's simplifier over the same vertices, as Godot's importer generates them), and the rest not at all. test `lod.rs#a_dense_grid_gets_coarser_levels`
- [Mac] [Web] Given a ride script, when it plays in the engine, then the ride's numbers and FIT file match the Swift ride's, as the frozen goldens recorded it before the Swift went: every trainer command each second, the ride's state, the saved activity, its compliance and event result, and the FIT bytes. test `ride.rs#rides_as_swift`
- [Mac] [Web] Given `ride-engine/tests/golden/sim/`, when `cargo test -p sim` reads it, then the `sim` crate's routes, seeded random, physics, drafting, pace partners, group rides, races, race watch, segments, events, trainer bytes and feel, workout player, recorder, director and FIT match ZephyrKit's exactly (tolerance 0: Rust and Swift share the Mac's libm, and Swift's random algorithms are replicated). Only the routes and random numbers are still rewritten by `scripts/write-goldens.sh` (their Swift stays for step 3); the rest is frozen, written by ZephyrKit's `Golden/Sim` suites before step 2 deleted them. test `group.rs#group_rides_match_swift`, test `events.rs#schedule_matches_swift`, test `trainer_bytes.rs#ftms_matches_swift`, test `workout_recorder.rs#fit_files_match_swift_bytes`
- [Mac] [Web] Given a route the world crate builds, when the sim rides it, then the sim reads `world`'s own `Route`, surfaces, segments and traversals (re-exported, not a copy; `Route::new` and `from_points` take the route's style), including its 1 m track along the roads' drawn curve, its turnarounds and the room either side of its line that riders are posed and kept apart in, and both crates still replay their goldens: the sim's tests build their routes through the world crate and check them against the golden's points, since the route JSON carries the track and room only when its sender built them. test `route.rs#routes_answer_as_swift`, test `routes.rs#fn route_library`
- [Mac] [Web] Given Zephyr World's modelled scenery (`world/assets/models/<category>/<id>.glb` with `_mid` and `_far` levels and a sidecar naming the `<kind>-<variant>` it `replaces`), when a tile places that kind and variant, then `render` draws the file in its place, its materials mapped by name as `modelled.gd` maps them, the near level out to six times its radius (45 to 150 m), the mid to twenty-two (160 to 700 m) and the far beyond, and far tiles' farHouse and farClimbHouse take the house's far level. Every kind the world places but the trees and life (drawn from their generated files) has such a file, the `meshes` crate builds no model and sends none, and the windmills' sails (`sails-0`, their origin on the hub) turn about the mill's axis each frame. no coverage: before and after stills by `ride-viewer --near-kind <kind>/<variant> --assets world/assets`; test `parity.rs#fn every_model_swift_sent_is_a_file` (observed)
- [Mac] [iPhone] [Web] Given a ride started on a route, when power comes in each frame (the trainer and sensors, or a manual power for testing), then `ride_core`'s live ride runs the sim's `RideSession` at its 20 Hz, tells the trainer what the director decides, and its HUD numbers (power, speed, cadence, heart rate, distance, grade, time, climbed, lap, draft) follow it. test `tests.rs#power_moves_the_rider_along_the_route_and_the_hud_reads_it`, test `tests.rs#a_ride_through_the_c_calls_moves_on_power_and_talks_to_a_trainer`
- [Mac] [iPhone] [Web] Given a live ride, when a frame is drawn (`ride_engine_pose` once a display frame), then you and the drawn bunch stand on the route as the app's former `WorldScene` and `Pack` placed them, with `RiderAvatar`'s ten pieces (body, wheels rolling, cranks, legs on the pedals), the cornering lean and the saddle posture's standing and sprint, riders off the road sunk out of sight, and rough roads shaking the camera and bike. test `tests.rs#the_frame_puts_the_rider_on_the_road_and_the_chase_camera_behind_and_above`, test `avatar.rs#the_shin_reaches_the_ankle_over_the_pedal`, test `tests.rs#riders_off_the_road_are_sunk_out_of_sight`, test `posture.rs#a_surge_over_one_and_a_half_ftp_is_a_sprint`, test `pose.rs#rough_roads_shake_the_camera_and_bike`
- [Mac] [iPhone] [Web] Given any of the ride's six cameras (chase, rider's eye, roadside, drone, high, side, in `RideCamera.allCases` order on the wire), when the ride moves, then it frames the rider as `RideCameraRig` does and never goes under the ground the stream has sent. test `tests.rs#every_camera_keeps_over_the_ground_it_knows`
- [Mac] [iPhone] [Web] Given the rider's-eye camera, when your dressed rider is drawn, then its head and neck fold away so the camera sees the road over the bars. no coverage: a render check, seen in the browser on WebGPU and WebGL2
- [Mac] [iPhone] [Web] Given an FTMS trainer connects, when its control point is found, then the engine asks for control, starts it once granted, and sends the waiting ERG target or SIM grade with the surface's Crr and a Cw the draft reduces, as the app's `BluetoothTrainer` does; the host's Bluetooth only carries the bytes. test `trainer_tests.rs#an_ftms_trainer_is_asked_for_control_then_started_then_given_the_waiting_target`, test `trainer_tests.rs#sim_carries_the_grade_the_surface_and_the_drafts_share_of_drag`
- [Mac] [iPhone] [Web] Given Indoor Bike Data, Cycling Power, Cycling Speed and Cadence and Heart Rate notifications, when they arrive, then they feed the ride through the sim's `RideSensors` (a power meter preferred when it reads, readings stale after 3 s). test `trainer_tests.rs#indoor_bike_data_power_meters_and_straps_feed_the_ride`

## Interactions

Status: proposed

- [Web] Given a signed-in rider with a supported browser and trainer, when they start a ride at `/app`, then Zephyr Ride opens in the browser with the same world, workouts and events as the Mac. no coverage: not built yet
- [Web] Given the engine's page opened with `?ride=1` (`&mockble=1` for stand-in devices, `&webgl=1` for WebGL2), when the recording has streamed in, then it rides the recording's route under a HUD of power by zone, speed, cadence and heart rate across the top, time, distance and climbed on the left, the grade on the right, and the route's profile, the power source and the devices along the bottom; arrow keys and a slider set manual power, 1 to 6 the camera, and a connected trainer or power meter takes over from the slider. no coverage: a browser page, driven with conductor on WebGPU and WebGL2

## Platform notes

Status: proposed

- **Mac:** the engine runs in Zephyr's process; the `Zephyr World.app` helper is no longer bundled or launched.
- **iPhone:** the engine embeds in-process and the iPhone rides on its own, with the world drawn on the phone; the companion stays for a Mac ride.
- **Web:** Web Bluetooth only in Chromium browsers; on Safari the web plans and says to ride in the apps.

## Conformance

Status: proposed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Drift | Steps 1 and 2 done: the engine builds the world, runs the ride and the indoor ride, poses the riders and cameras, takes the gallery's stills, and speaks the trainer's, fan's and controllers' protocols; the app is a view model over it. Drift: the app still hands the engine each ride's route as JSON (`Route.engineJSON`) rather than its id, since routes, imports and the editor stay in Swift until step 3; name tags aren't drawn in the engine yet. |
| iPhone | Drift | The Garage draws in the engine (`ride_ffi` built for the iPhone and its simulator); the iPhone doesn't ride on its own yet and is the companion for a Mac ride |
| Web | Missing | In progress: the engine's own page (`ride-engine/web`, `?ride=1`) rides a recording's route with the HUD, manual power and Web Bluetooth trainers and sensors; not in `/app`, no world of its own until mesh building lands, no workouts or events in the ride yet |

## Open questions

- Settled 2026-12-30: the Mac hands over a route id, and the engine builds the route itself (confirmed by @DouweBos (owner), 2026-12-30).

- Which renderer features need a second path for WebGL2 (no compute shaders, fewer storage buffers), and which simply turn off there? The spike lists them. Owner: the spike.

## Implementations

- Live ride: `ride-engine/crates/ride_core/src/live/` (the ride, posture, avatar, cameras, trainer link; `ride-engine/crates/ride_core/src/live/host/` hosts the apps' ride: setup, status, commands, checkpoints, the announcer and the gallery), `ride-engine/crates/ride_core/src/dress.rs` (riders' kits), `ride-engine/crates/ffi/src/session.rs` and `ride-engine/crates/ffi/src/devices.rs` (the ride, fan, Headwind and Zwift handles), `app/Zephyr/Zephyr/Ride/Engine/` (`EngineRide`, `TrainerLink`) and `app/Zephyr/Zephyr/Ride/RustWorld/` on the app's side, `ride-engine/crates/ride_core/src/route_json.rs` (routes as data, written by `cargo run -p ride_core --example route`), `ride-engine/crates/web/src/ride.rs` and `ride-engine/web/ride/` (the web ride, HUD and Web Bluetooth), `ride-engine/crates/ffi/src/ride.rs` with `ride-engine/apple/include/ride_engine.h`; ports of the app's former `WorldScene`, `RideCameraRig`, `RiderAvatar` and `BluetoothTrainer`'s protocol logic

- World building: `ride-engine/crates/ride_core/src/world_source.rs` (the design, climbs and moored islands, built once per process), `ride-engine/crates/ride_core/src/world_stream.rs` (tiles round the camera on a thread pool; a port of the app's former `WorldLinkStreamer` tile streaming), `ride-engine/crates/ffi/src/world.rs`; the app's side is `app/Zephyr/Zephyr/Ride/RustWorld/RustWorld.swift`, which hands over ZephyrKit's design and climbs (`WorldResources`) and `ImportedRouteStore.islandFiles`.

- Mac: `ride-engine/crates/sim/` (ride simulation, events, trainer logic, workout player, ride loop; checked by `ride-engine/crates/sim/tests/` against `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/Sim/`), `ride-engine/crates/world/` (world design and GPX import, builds for `wasm32-unknown-unknown`), `ride-engine/crates/island/` (the `zephyr-island` CLI and MCP server), `ride-engine/crates/meshes/` (terrain tiles, roads, water, land cover, scenery models and placement, the `WorldLink` writer; checked by `ride-engine/crates/meshes/tests/parity.rs` against the frozen goldens of the app's deleted builders); together they replace `world/`, the app's former riders, cameras and `WorldScene` link, `Packages/ZephyrKit/Sources/ZephyrKit/World/` (step 3), and the ride runtime that was in `Packages/ZephyrKit/Sources/ZephyrKit/Ride/` and `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/`
