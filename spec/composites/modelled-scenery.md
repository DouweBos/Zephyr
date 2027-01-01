# Modelled scenery

Every model the world places, as modelled glTF files kept in the repository (decision 112, and the [Ride engine](ride-engine.md)'s 2026-12-30 decision that models are asset files): buildings, landmarks, climb props, signs, arches, road furniture, bridges, quays, boats, the windmill's sails, rocks and the regions' plants and ice. Engine-neutral, so they carry over to any renderer; the Ride engine's `render` and [Zephyr World](zephyr-world.md) draw them where the meshes the app used to build in code stood. The trees, riders, bikes and life (fans, animals, flags, bunting) are generated files of their own (`world/assets/generated/`).

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md), [Island editor](island-editor.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Classic climb islands](climb-islands.md), [Model gallery](model-gallery.md)

## Anatomy

Status: observed

1. **The files** (`world/assets/models/<category>/`): each model as `<id>.glb` (near), `<id>_mid.glb` and `<id>_far.glb`, one mesh with its surfaces named by material, metre UVs (a roof's slopes: u along the ridge, v down from it), and plain matte PBR colours so any engine draws them undressed. Each keeps its code model's frame and footprint (y up, the ground at y = 0, the front where the app faces it), so the app's placements carry over.
2. **The sidecar** (`<id>.json`): its name, the kind and variant it stands for (`"replaces": "house-2"`, the `SceneryKind` by name and the variant), how far its foundations reach below ground by design (`foundation`, metres: plinths over a slope, the alpine chapel's terrace walled down one, a quay's wall into the harbour), `afloat` for boats, and `pivot` where its origin isn't its foot: `hub` for the windmill's sails, which turn about it, and `free` for the glyphs placed on a sign's face.
3. **The materials by name:** `wall` (limewashed plaster, each house its own wash), `trim` (the plaster's white woodwork: a wall's pieces thinner than 20 cm in two directions), `rock`, `roof` and `brick` (fired clay: tiles on slopes, courses on walls, one shade per building picked by where it stands), `glass` (lit at night), `iron`, `timber`, `thatch`, `door`, `shutter`, `red` (the lighthouse's band and dome, a fishing boat's hull, a fort's flag, the market's awnings), `lantern` and `lamp` (glass lit from within), `paint`, `sprintPaint` and `climbPaint` (sign white, sprint green and climb red), `leaves` and `foliage` (the vines' leaf cards, whose uvs carry the foliage shader's tint and height, and the reeds). The renderer dresses each in its own shader, the climbs' stone, timber and tiles in their island's palette, a snow wall's paint as snow and a serac's as ice.
4. **The levels:** the key buildings' near cuts real reveals for windows and doors (frames, glazing bars, sills, shutters, panelled doors under fanlights) and lays roofs in stepped tile courses under bargeboards; mid keeps the openings as framed panes standing on the walls and the roofs as plain slopes; far is the walls, roof and panes alone. The rest: mid drops the fine work (a building's frames and glazing bars, a prop's rungs, wires and chair legs), far keeps the big masses; the town and climb houses' far is a block under two slopes (what the far tiles draw), the blocks of flats' near windows only their seen faces (frame, glazing bars, sill) to stay in budget and their mid a band of glass per storey, the fort's, the dry-stone wall's and the vineyard's far their own plain shapes. A model too small to lose anything keeps its near shape at every level. The lamp post has near and mid only.
5. **The generators** (run in Blender's Python): the models as code a person edits and reruns, writing every file and sidecar. `world/tools/make_buildings.py` makes the key buildings, its kit (`buildings_kit.py`, `buildings_parts.py`) cutting pockets with Blender's exact boolean; `world/tools/make_scenery.py` makes the rest from the shapes the app's code models were built of (`scenery_kit.py`: boxes, lofts, tubes, ellipsoids and flat polygons, each piece in a named material), by family: `scenery_houses.py`, `scenery_landmarks.py`, `scenery_props.py`, `scenery_nature.py`. Flat-shaded where faces meet at more than 35 degrees, in the art direction's plain, flat style.

The set in place:

| File | Replaces | What it is |
| ---- | -------- | ---------- |
| `buildings/village_house` | house-0 | two storeys, seven by ten metres |
| `buildings/square_house` | house-1 | square, shuttered, steeper roof |
| `buildings/long_cottage` | house-2 | one storey, long, steep roof |
| `buildings/shuttered_house` | house-3 | two storeys, shuttered |
| `buildings/cottage` | house-4 | one storey under a steep roof |
| `buildings/warehouse` | house-5 | the harbour warehouse: brick, three storeys of loading doors under a hoist beam |
| `buildings/smock_mill` | windmill-0 | brick base, railed stage on struts, thatched smock with corner battens, boat cap; the app's sails turn at its hub |
| `buildings/lighthouse` | lighthouse-0 | whitewashed tower, red band, corbelled gallery with an iron rail, lantern under a red dome |
| `buildings/chapel` | chapel-0 | the vineyards' chapel: round-headed windows between buttresses, bell-cote, oculus over the door |
| `buildings/church` | belfry-0 | the town church: nave, apse, tower with clocks and louvred belfry under a broach spire |
| `props/lamp_post` | lampPost-0 | cast-iron post on a fluted foot, curled bracket, lantern |
| `buildings/alpine_chapel` | climbFeature-0 | stone nave on its terrace, tower with louvred openings under a bell-cast spire |
| `buildings/chalet` | climbHouse-3 | stone ground floor, timber storey, slatted balcony on brackets, shutters, roof on purlins |
| `buildings/weather_station` | summitTower-0 | the Ventoux's block with a parapet, drum tower, railed gallery, glazed ring, radome, lattice mast banded red and white |

And from `make_scenery.py`:

| Files | Replace | What they are |
| ----- | ------- | ------------- |
| `buildings/town_stepped_brick`, `town_neck_cafe`, `town_neck_balcony`, `town_cornice_shop`, `town_pitched_brick`, `town_cornice_stone`, `town_stepped_cafe`, `town_pitched_balcony`, `town_neck_stone`, `town_stepped_shop` | house-6 to house-15 (and farHouse-6 to -15 by their far levels) | the terraces' narrow town houses: stepped, neck, pitched or corniced fronts in brick, plaster or stone, some over a shop with a striped awning, a balcony or café tables |
| `buildings/stone_house`, `tall_stone_house`, `plaster_house`, `apartments`, `pass_hotel`, `farmhouse`, `barn` | climbHouse-0, -1, -2, -4 to -7 (and farClimbHouse) | the climbs' houses, blocks of flats with balconies, the pass hotel, farms and barns |
| `buildings/beacon`, `fort`, `refuge`, `market_hall` | beacon-0, fort-0, refuge-0, marketHall-0 | the beacon tower and brazier, the fort's walls, towers, gatehouse and keep, the col refuge, the market hall's pillars and stalls |
| `props/sprint_banner_road`, `_lane`, `climb_arch_road`, `_lane` | sprintBanner-0, -1, climbBanner-0, -1 | the arches over sprints and summits, for a road and a lane |
| `props/fishing_boat`, `sailboat`, `windmill_sails` | boat-0, sailboat-0, sails-0 | the harbour's boat and the yacht (afloat), the smock mill's latticed sails (the world turns them about their hub) |
| `props/harbour_crates`, `harbour_nets`, `harbour_pots`, `mooring_buoy`, `channel_buoy_red`, `_green`, `harbour_light` | harbourProp-0 to -5, harbourLight-0 | the harbours' props on the quays (stacked fish crates, a heap of nets with floats, lobster pots), their buoys afloat, and the light at a harbour's mouth, its lantern lit at dusk ([Island life](world-life.md)) (observed) |
| `props/kilometre_stone`, `hairpin_plate`, `digit_0` to `digit_9`, `digit_percent`, `segment_board_1000`, `_500`, `_200`, `_100`, `start_line_road`, `_lane`, `_track`, `finish_line_road`, `_lane`, `_track`, `pass_sign`, `cafe_terrace` | kmMarker-0, hairpinSign-0, digit-0 to -10, segmentBoard-0 to -3, startLine-0 to -2, finishLine-0 to -2, climbFeature-2, climbFeature-1 | signs, their glyphs, segment boards and lines, the climbs' pass sign and café terrace |
| `props/quay_plain`, `_bollard`, `_ladder`, `parapet_stone`, `barrier_timber`, `sea_wall`, `parapet_low_a`, `_b`, `snow_pole`, `boardwalk_railing`, `stone_wall`, `bridge_pier_concrete`, `_stone`, `bridge_deck_concrete`, `_stone`, `bridge_pylon`, `bridge_cable` | quay-0 to -2, parapet-0 to -4, snowPole-0, railing-0, stoneWall-0, pier-0, -1, deck-0, -1, pylon-0, cable-0 | road and harbour furniture, and the unit blocks placements stretch into the climbs' bridges |
| `nature/rock_0` to `rock_2`, `vineyard`, `reeds`, `tussock`, `pool_small`, `_medium`, `_large`, `serac_0` to `serac_2`, `snow_wall` | rock-0 to -2, vineBlock-0, tussock-0, -1, pool-0 to -2, serac-0 to -2, snowBank-0 | boulders, vine rows, reeds and tussocks, marsh pools, seracs and the Stelvio's ploughed snow wall |

Nothing the world places is built in code any more: code builds only what follows from the design (terrain, ground, roads, water, glaciers).

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Near (within about six times the model's size, 45 to 150 m) | The near file |
| Middle distance (to about twenty-two times its size, 160 to 700 m) | The mid file, crossing over in a dithered band |
| Far | The far file; the far tiles' houses (`farHouse`, `farClimbHouse`) are the houses' far files too |
| The windmill's sails | Turning about their hub, about once in ten seconds |
| A modelled file without a sidecar, or naming an unknown kind | Not drawn; the renderer reports the file |
| No asset files handed in | The kinds aren't drawn: no model is built in code to stand in |

## Rules

Status: observed

- [Mac] Given the modelled files in the repository, when they're vetted, then each names its code model, has a mid level and passes the asset checks without errors (budgets, scale, pivot within its foundation). test `assets.rs#the_modelled_files_pass_their_checks`
- [Mac] Given a sidecar's `foundation`, when a model's base reaches that far below its pivot, then the pivot check passes it, and fails it without. test `assets.rs#checks_flag_scale_and_pivot`, test `assets.rs#files_gather_their_levels_variants_and_sidecar`
- [Mac] Given a placed modelled model, when the engine draws its tile, then each placement takes one level by its distance (`Levels::pick`), so one gives way to the next with no gap or double draw. no coverage: checked with `ride-viewer --near-kind` stills and `ride-engine/tools/perf-budget.sh`
- [Mac] Given a modelled surface, when it's dressed, then its material name picks the world's shader (trim as the plaster's white, brick as the clay's courses), surfaces drawn alike merged into one, and houses take their limewash per placement. no coverage: checked by `ride-engine/tools/gallery-snapshots.sh`
- [Mac] Given a change to a model, when `make_buildings.py` or `make_scenery.py` reruns, then every file and sidecar is rewritten, and `zephyr-island assets check` vets them before the world uses them (a sidecar's `pivot` lets sails and glyphs stand off the ground). no coverage: Blender isn't run by the tests
- [Mac] [Web] Given every model the app's code used to send (the meshes goldens), when the parity test runs, then each is stood in for by a modelled file's sidecar (the far houses by their house's far level) or is a generated tree or life model, and the `meshes` crate builds none. test `parity.rs#fn every_model_swift_sent_is_a_file` (observed)
- [Mac] [Web] Given the modelled files in the repository, when the renderer's list of them (`assets::MODELLED`, what the browser fetches) is checked, then it names every sidecar. test `tests.rs#fn modelled_lists_every_sidecar` (observed)
- [Mac] [Web] Given a model's glass, when the camera moves past it, then its panes hold steady: a pane's outside face never shares its plane with an opaque face (nothing is culled, so flush faces z-fight), a shopfront standing plinth, iron panel and glass 2 cm apart. test `tests.rs#fn glass_never_shares_a_plane_with_an_opaque_face` (observed)
- [Mac] [Web] Given a windmill, when frames are drawn, then its sails turn about their hub. no coverage: checked by stills with `ride-viewer --near-kind 43` (observed)

### Decided

- Key buildings and props move to modelled glTF assets kept in the repository and engine-neutral. (confirmed by the maintainer, 2026-12-29, decision 112)
- The models are authored as Blender Python, so a person edits and reruns them like the code models they replace, and the glTF files are what ships. (observed)

## Interactions

Status: observed

- [Mac] Given a ride, when the rider rides past a modelled building, then it shows its levels by distance; there's nothing to click. no coverage: no input

## Platform notes

Status: observed

- **Mac:** the Ride engine's `render` loads the files from `world/assets`; the world builder places them and sends no mesh.
- **iPhone:** not applicable; the phone never renders the world.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | Every placed model is a file: 14 from `make_buildings.py`, 83 from `make_scenery.py` |
| iPhone   | Not applicable | The ride companion has no world |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web      | Leads          | The engine's page fetches the same files (`assets::MODELLED`) |

## Open questions

- Some code models used the clay roof material as a red (a fort's flag, a boat's hull, market awnings); the files paint those `red`, as the key buildings do. The town and climb houses' doors stay `roof` and their shutters `iron`, so each keeps its building's clay shade and dark shutters. (observed)
- The life's flags and bunting are still drawn from the renderer's own cloth meshes (`render/src/life/meshes.rs`), animated in the wind; they could become files with the cloth's uvs. (observed)

## Implementations

- Mac: `world/tools/make_buildings.py`
- Mac: `world/tools/buildings_kit.py`
- Mac: `world/tools/buildings_parts.py`
- Mac: `world/tools/buildings_landmarks.py`
- Mac: `world/tools/buildings_climbs.py`
- Mac: `world/tools/make_scenery.py`
- Mac: `world/tools/scenery_kit.py`
- Mac: `world/tools/scenery_houses.py`
- Mac: `world/tools/scenery_landmarks.py`
- Mac: `world/tools/scenery_props.py`
- Mac: `world/tools/scenery_nature.py`
- Mac: `ride-engine/crates/render/src/dressing/modelled.rs`
- Mac: `ride-engine/crates/assets/src/lib.rs`
- Mac: `ride-engine/crates/viewer/src/stage.rs`
- Mac: `world/assets/models/buildings/smock_mill.json`
- Tests: `ride-engine/crates/island/tests/assets.rs`, `ride-engine/crates/meshes/tests/parity.rs`, `ride-engine/crates/assets/src/tests.rs`
