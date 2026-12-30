# Modelled scenery

Aeolia's and the climbs' key buildings and props as modelled glTF files kept in the repository (decision 112), engine-neutral so they carry over to any future renderer, drawn by [Zephyr World](zephyr-world.md) in place of the meshes the app used to build in code.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md), [Island editor](island-editor.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Classic climb islands](climb-islands.md), [Model gallery](model-gallery.md)

## Anatomy

Status: observed

1. **The files** (`world/assets/models/<category>/`): each model as `<id>.glb` (near), `<id>_mid.glb` and `<id>_far.glb`, one mesh with its surfaces named by material, metre UVs (a roof's slopes: u along the ridge, v down from it), and plain matte PBR colours so any engine draws them undressed. Each keeps its code model's frame and footprint (y up, the ground at y = 0, the front where the app faces it), so the app's placements carry over.
2. **The sidecar** (`<id>.json`): its name, the code model it replaced (`"replaces": "house-2"`, the app's `SceneryKind` and variant) and how far its foundations reach below ground by design (`foundation`, metres: plinths over a slope, the alpine chapel's terrace walled down one).
3. **The materials by name:** `wall` (limewashed plaster, each house its own wash), `trim` (the plaster's white woodwork), `rock`, `roof` and `brick` (fired clay: tiles on slopes, courses on walls), `glass` (lit at night), `iron`, `timber`, `thatch`, `door`, `shutter`, `red` (the lighthouse's band and dome), `lantern` and `lamp` (glass lit from within), `paint` and `climbPaint`. Zephyr World dresses each in its own shader, the climbs' stone, timber and tiles in their island's palette.
4. **The levels:** near cuts real reveals for windows and doors (frames, glazing bars, sills, shutters, panelled doors under fanlights) and lays roofs in stepped tile courses under bargeboards; mid keeps the openings as framed panes standing on the walls and the roofs as plain slopes; far is the walls, roof and panes alone. The lamp post has near and mid only.
5. **The generator** (`world/tools/make_buildings.py`, run in Blender's Python): the models as code a person edits and reruns, writing every file and sidecar; its kit (`buildings_kit.py`, `buildings_parts.py`) cuts pockets with Blender's exact boolean.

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

Still built in code, to move next: the town houses (house-6 to house-15), the market hall, the fort, the refuge, the beacon, the other climb houses, the bridges and railings, the signs and arches.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Near (within about six times the model's size, 45 to 150 m) | The near file |
| Middle distance (to about twenty-two times its size, 160 to 700 m) | The mid file, crossing over in a dithered band |
| Far | The far file; the far tiles' houses (`farHouse`, `farClimbHouse`) are the houses' far files too |
| A modelled file without a sidecar, or naming an unknown kind | Not drawn; Zephyr World reports the file |

## Rules

Status: observed

- [Mac] Given the app's kinds, when the models message is built, then every placed kind is either sent as a model or named by a modelled file's sidecar, never both. test `ModelGalleryTests.swift#everyKindIsSentOrModelled`
- [Mac] Given the modelled files in the repository, when they're vetted, then each names its code model, has a mid level and passes the asset checks without errors (budgets, scale, pivot within its foundation). test `WorldAssetTests.swift#theModelledFilesPassTheirChecks`
- [Mac] Given a sidecar's `foundation`, when a model's base reaches that far below its pivot, then the pivot check passes it, and fails it without. test `WorldAssetTests.swift#checksFlagScaleAndPivot`, test `WorldAssetTests.swift#filesGatherTheirLevelsVariantsAndSidecar`
- [Mac] Given a placed modelled model, when Zephyr World builds its tile, then each level is drawn in the same cells with neighbouring levels sharing their crossover, so one gives way to the next with no gap or double draw. no coverage: Godot scenes aren't run by the unit tests; checked with `world/tools/perf-budget.sh` and stills
- [Mac] Given a modelled surface, when it's dressed, then its material name picks the world's shader (trim as the plaster's white, brick as the clay's courses), surfaces drawn alike merged into one, and houses take their limewash per placement. no coverage: Godot scenes aren't run by the unit tests; checked by `world/tools/gallery-snapshots.sh`
- [Mac] Given a change to a model, when `make_buildings.py` reruns, then every file and sidecar is rewritten, and `zephyr-island assets check` vets them before the world uses them. no coverage: Blender isn't run by the tests

### Decided

- Key buildings and props move to modelled glTF assets kept in the repository and engine-neutral. (confirmed by Douwe, 2026-12-29, decision 112)
- The models are authored as Blender Python, so a person edits and reruns them like the code models they replace, and the glTF files are what ships. (observed)

## Interactions

Status: observed

- [Mac] Given a ride, when the rider rides past a modelled building, then it shows its levels by distance; there's nothing to click. no coverage: no input

## Platform notes

Status: observed

- **Mac:** Zephyr World loads the files from its own project; the app places them and sends no mesh.
- **iPhone:** not applicable; the phone never renders the world.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | Fourteen models modelled; the rest still code (see Anatomy) |
| iPhone   | Not applicable | The ride companion has no world |
| Web      | Not applicable | Zephyr for web doesn't ride yet |

## Open questions

- Should the clay shader pick each roof's shade by the placement rather than a 9 m grid, so a long roof keeps one colour (as it didn't in code either)? Owner: Douwe.

## Implementations

- Mac: `world/tools/make_buildings.py`
- Mac: `world/tools/buildings_kit.py`
- Mac: `world/tools/buildings_parts.py`
- Mac: `world/tools/buildings_landmarks.py`
- Mac: `world/tools/buildings_climbs.py`
- Mac: `world/scripts/modelled.gd`
- Mac: `world/scripts/world_view.gd`
- Mac: `world/assets/models/buildings/smock_mill.json`
- Mac: `app/Zephyr/Zephyr/Ride/World/Scenery.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/WorldLink.swift`
- Tests: `app/Zephyr/ZephyrTests/ModelGalleryTests.swift`, `Packages/ZephyrKit/Tests/ZephyrKitTests/WorldAssetTests.swift`
