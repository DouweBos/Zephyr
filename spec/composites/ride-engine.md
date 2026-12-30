# Ride engine

A Rust engine for everything a ride needs: the world's design, the island editor's model, mesh building, the renderer, ride simulation and trainer logic. It builds natively into the Mac and iPhone apps, in-process, and to WebAssembly for [Zephyr for web](web-app.md), so the web can ride. It would replace Zephyr World's Godot renderer and the Swift world and ride code. Started 2026-12-29 on the `ride-engine` branch.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md), [Aeolia world design](aeolia-world-design.md), [Island editor](island-editor.md), [Model gallery](model-gallery.md), [Zephyr Ride](zephyr-ride.md), [Ride simulation](../engine/ride-simulation.md)<br>
**Used by:** [Zephyr for web](web-app.md), [Zephyr Ride](zephyr-ride.md)

### The decision

Decided by Douwe on 2026-12-29: Zephyr for web will ride, through one Rust engine shared by every platform, in the shape JOIN Ride uses (a Rust `ride_core` on wgpu plus a `sim` crate).  (confirmed by @DouweBos (owner), 2026-12-29)

Settled the same day (confirmed by @DouweBos (owner), 2026-12-29):

- **Graphics:** wgpu, WebGPU first with WebGL2 as the fallback (wgpu's GL backend), as JOIN does: one codebase for both, and the core passes never depend on compute shaders.
- **Custom, as JOIN:** our own renderer on wgpu, not Bevy or another engine.
- **iPhone rides too:** the iPhone gets its own Zephyr Ride through the engine, not only the companion.
- **Started now** in its own worktree (`ride-engine` branch), beside the implementation agent's queue.

Planning stays in the TypeScript [backend](backend.md); this engine covers only what happens during a ride. The two meet at the catalog's expanded workout steps and the FIT file the ride records.

## Anatomy

Status: proposed

### What moves to Rust

| Layer | From today | Size (Swift) |
| ----- | ---------- | ------------ |
| World design: Aeolia's roads fitted to the ground, the road network, towns, life, climb islands, GPX import, the route builder's routing | ZephyrKit `World/` | about 6k lines |
| Island editor model: typed edits, undo, validation, preview, `DesignJSON` | ZephyrKit `World/Editing/`, `ZephyrIsland` | about 2.5k |
| Mesh building: terrain tiles, road profile and edges, Sculpt SDF and surface nets, houses, landmarks, scenery, rider body, sky | app `Ride/World/` | about 7k |
| Renderer: terrain, roads, sky and atmosphere, shadows, TAA, impostors, horizon, instanced life and crowds, skinned riders, the stylized look | Godot `world/` | replaces it |
| Ride simulation: physics, drafting, partners, group rides, races and race watch, segments | ZephyrKit `Ride/`, `Events/` | about 4.5k |
| Trainer logic: FTMS parsing, ERG and SIM, trainer feel, virtual shifting, power match | ZephyrKit `Trainer/` | about 1.8k |
| Workout player: plays the steps the backend expanded | parts of ZephyrKit `Library/` | small |

### What stays where it is

- **Swift (Mac, iPhone):** the app shell, the ride HUD and screens, the Garage and route builder UI, the Bluetooth connections (CoreBluetooth), HealthKit, EventKit, the Edge remote, the companion link, audio. They call the engine through a C interface.
- **Web:** a HUD of its own in the web app's stack, and Web Bluetooth for the trainer (Chrome and Edge; Safari has no Web Bluetooth).
- **TypeScript backend:** planning, metrics, the catalog and its expanded steps, as [Zephyr backend](backend.md) has it.
- **Python asset tools** (`make_rider.py`, `make_bike.py`, `make_people.py`): they keep writing glbs, which the engine imports.

### Contracts

1. **`aeolia.json`** and the climb islands' data: the world's design, read by the engine.
2. **The island editor's command table**: the same command names and JSON schemas through the CLI (`zephyr-island`) and MCP, so agents and scripts keep working when the model moves to Rust.
3. **`WorldLink`**: what the world builder streams to the renderer. While both exist, the Swift builder and its Rust port must stream the same bytes for the same island.
4. **The expanded workout steps and the FIT file**, shared with the backend.

### Order

1. **Renderer spike:** a Rust/wgpu crate that plays a `WorldLink` recording (terrain, roads, sky, a rider) embedded in a SwiftUI view on the Mac and as WebAssembly in a browser page on WebGPU. It shows the model gallery's `models.zwl.gz` beside Godot's render of it, and measures frame time against the perf budget.
2. **Mesh building**, ported until its `WorldLink` stream matches the Swift builder's byte for byte.
3. **World design and the island editor's model**, behind the same CLI and MCP commands; the editor then previews in 3D through the engine.
4. **Ride simulation, trainer logic and the workout player**, checked against ride scripts and recorded rides.
5. **The web ride:** the web HUD, Web Bluetooth, and Zephyr Ride at `/app`.
6. **Godot retired** once the engine matches it in the gallery comparisons and the perf budget on the Mac.

Swift and Godot stay the shipping code until each layer matches; nothing breaks halfway.

## States

Status: proposed

| State | What's true |
| ----- | ----------- |
| Planned (today) | Godot renders on the Mac; world, ride and trainer code is Swift; the web plans only |
| Porting | Each layer runs in both; the Rust one is checked against the Swift one and switched on when it matches |
| Done | One engine on the Mac, the iPhone and the web; Godot and the ported Swift are deleted |

## Rules

Status: proposed

- [Mac] [Web] Given the same recording, when the engine and Godot both render it, then the comparison is written side by side until Godot is retired. no coverage: not built yet
- [Mac] Given the same island, when the Swift builder and the Rust builder both stream it, then their `WorldLink` bytes are equal before the Rust one is switched on. no coverage: not built yet
- [Mac] Given an island editor command, when it runs through the Rust model, then its JSON answer and the saved `aeolia.json` match the Swift model's. test `IslandGoldenTests.swift#theToolAnswersAsTheTranscriptRecords`, test `transcript.rs#the_tool_answers_as_swift_did`
- [Mac] [Web] Given Aeolia's design and the climb data, when the Rust world crate builds the world, then its ground, roads, routes, segments, landmarks, life and climb boards equal the Swift world's bit for bit. test `WorldGoldenTests.swift`, test `land.rs#fn land_fields`, test `routes.rs#fn climb_signs`
- [Mac] [Web] Given a GPX file or a drawn route and the recorded tiles, when the Rust import builds its island or routes its legs, then the island file (grids unpacked) and legs equal the Swift import's bit for bit. test `ImportGoldenTests.swift`, test `import.rs#fn islands`
- [Mac] [Web] Given dusk or night (the atmosphere's lamps on), when riders are drawn, then each of the eight nearest the camera carries Zephyr World's front light, a 24° beam down the road lighting every surface it reaches (Godot's spot attenuation, Lambert as its stylized light treats any light but the sun), and a red rear lens bright enough to bloom; the moonlit land takes Godot's moon and night fill. no coverage: compared with Zephyr World's shots by `tools/compare.sh` (night, dusk)
- [Mac] [Web] Given a low sun, when the horizon and far land are drawn, then the sky's colour along it comes from eight samples round the sun's bearing, so the glow stays narrow and the far mountains haze toward Zephyr World's muted pink rather than the sunward orange; rough surfaces reflect that ring blurred, and reflections low or down see the land's shade, as Godot's SDFGI traces them, so dusk kit stays dark. no coverage: compared with Zephyr World's shots by `tools/compare.sh` (dusk, golden)
- [Mac] [Web] Given rain, when the road is wet (past 15%, as Zephyr World turns Godot's SSR on), then it goes grey and glossy: every surface reflects the sky as Godot's radiance map gives it (its fixed fog drawn in), and the road also mirrors the riders, trees and sky along each reflected ray in screen space at half size, sharp in puddles and smeared on wet asphalt, uniforms and textures only so WebGL2 runs it; under a closed deck the shade takes SDFGI's sky light, so grass stays green, and the streaks stay sparse and faint. no coverage: compared with Zephyr World's shots by `tools/compare.sh` (rain, overcast, night-rain)
- Parity check: `ZEPHYR_WRITE_GOLDENS=1 swift test --filter 'WorldGoldenTests|ImportGoldenTests|IslandGoldenTests'` (or `scripts/write-goldens.sh`) rewrites `ride-engine/tests/golden/world/` and `ride-engine/tests/golden/island/`; `cargo test -p world -p island` in `ride-engine/` replays them, numbers at tolerance 0 and the editor's output byte for byte. Two outputs are left out of the comparison by design: `render`'s PNG pixels (labels drawn with ab_glyph, not CoreText) and Swift-only error wording (DecodingError descriptions), neither of which the transcript exercises.
- [Mac] [Web] Given riders on make_bike.py's bikes, when they're drawn, then each part the view or a shadow cascade sees is drawn at a coarser level of detail with distance (meshoptimizer's simplifier over the same vertices, as Godot's importer generates them), and the rest not at all. test `lod.rs#a_dense_grid_gets_coarser_levels`
- [Mac] [Web] Given a ride script, when it plays in the engine, then the ride's numbers and FIT file match the Swift ride's: every trainer command each second, the ride's state, the saved activity, its compliance and event result, and the FIT bytes. test `ride.rs#rides_as_swift`
- [Mac] [Web] Given ZephyrKit's `Golden/Sim` suites, when `scripts/write-goldens.sh` rewrites `ride-engine/tests/golden/sim/` and `cargo test -p sim` reads it, then the `sim` crate's routes, seeded random, physics, drafting, pace partners, group rides, races, race watch, segments, events, trainer bytes and feel, workout player, recorder, director and FIT match ZephyrKit's exactly (tolerance 0: Rust and Swift share the Mac's libm, and Swift's random algorithms are replicated). test `group.rs#group_rides_match_swift`, test `events.rs#schedule_matches_swift`, test `trainer_bytes.rs#ftms_matches_swift`, test `workout_recorder.rs#fit_files_match_swift_bytes`

## Interactions

Status: proposed

- [Web] Given a signed-in rider with a supported browser and trainer, when they start a ride at `/app`, then Zephyr Ride opens in the browser with the same world, workouts and events as the Mac. no coverage: not built yet

## Platform notes

Status: proposed

- **Mac:** the engine runs in Zephyr's process, replacing the `Zephyr World.app` helper.
- **iPhone:** the engine embeds in-process and the iPhone rides on its own, with the world drawn on the phone; the companion stays for a Mac ride.
- **Web:** Web Bluetooth only in Chromium browsers; on Safari the web plans and says to ride in the apps.

## Conformance

Status: proposed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Missing | In progress: the `sim` crate (ride simulation, events, trainer logic, workout player, recorder and FIT) and the world design, GPX import and island editor (`world`, `island`) are ported to Rust at parity with ZephyrKit but not yet switched on; the renderer runs in `ride-viewer`, the browser and an AppKit host; Zephyr World (Godot) renders |
| iPhone | Missing | Not started; the iPhone is the companion today |
| Web | Missing | Not started; the web plans only |

## Open questions

- Which renderer features need a second path for WebGL2 (no compute shaders, fewer storage buffers), and which simply turn off there? The spike lists them. Owner: the spike.

## Implementations

- Mac: `ride-engine/crates/sim/` (ride simulation, events, trainer logic, workout player, ride loop; checked by `ride-engine/crates/sim/tests/` against `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/Sim/`), `ride-engine/crates/world/` (world design and GPX import, builds for `wasm32-unknown-unknown`), `ride-engine/crates/island/` (the `zephyr-island` CLI and MCP server); together they replace `world/`, `app/Zephyr/Zephyr/Ride/World/`, `Packages/ZephyrKit/Sources/ZephyrKit/World/`, `Packages/ZephyrKit/Sources/ZephyrKit/Ride/`, `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/`
