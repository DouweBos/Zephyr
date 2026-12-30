# Island level

Aeolia as authored content: a level saved as files (terrain, ground cover, road splines with their junction and road-change pieces, and every placed model) that the [Ride engine](ride-engine.md) loads as it is, and that the [Island editor](island-editor.md) and its [app](island-editor-app.md) edit in place, in the engine's own 3D view. It replaces building the world from `aeolia.json` at every launch.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Ride engine](ride-engine.md), [Aeolia world design](aeolia-world-design.md), [Modelled scenery](modelled-scenery.md), [Model gallery](model-gallery.md)<br>
**Used by:** [Island editor](island-editor.md), [Island editor app](island-editor-app.md), [Zephyr Ride](zephyr-ride.md), [Zephyr for web](web-app.md)

### The decision

Decided by Douwe on 2026-12-30 (confirmed by @DouweBos (owner), 2026-12-30): stop changing the design's data and hoping the generator draws it well. Douwe: "why dont we just start modelling the island as well instead of constantly changing data and praying the engine/renderer works. This is what that level editor should have been for".

- **The level is the source.** Today's generator runs once more to bake Aeolia into a level; from then on the level's files are the island, and `aeolia.json` is only the input of the draft generator.
- **What you see is what ships.** The editor edits the level in the engine's renderer, so an edit looks the same in the editor, on the Mac, on the iPhone and on the web.
- **Generators become brushes.** The village, field, forest and verge generators run on an area the author picks, save what they make, and never overwrite what was placed or locked by hand.
- **Junctions and road changes are pieces.** Each junction and each change of surface or road class is a piece with a type, picked from a reusable set rather than left to the meeting ribbons, as Zwift builds its roads from pieces.

## Anatomy

Status: confirmed by @DouweBos (owner), 2026-12-30

### The level's files

Under `world/level/aeolia/`, text where people and agents diff it, compact binary where it's bulk, all in 1 km tiles on the island's grid so an edit touches only the tiles it changes. As built in step 1 (observed, `ride-engine/crates/level`): tiles are 1024 m (four of the engine's 256 m tiles, one of its 1 km ones), named `<x>_<y>` by their index from the island's origin; writing an unchanged file writes nothing.

- **`level.json`:** the manifest: format version, tile size, bounds, sea level, the islands (Aeolia and the climb islands) and their tiles, the light and weather defaults, and the files below. As built: the tiles are a map of rows, one character a tile (`#` the level's terrain, `.` open sea at the seabed's depth with no terrain file, `g` generated for now); the light is the sun's direction, and no weather defaults yet.
- **`roads.json`:** the road graph. Nodes are junctions and road ends; each road is a spline of points (position, height, bank) with its width, class and surface stretches, its cuttings and banks, and its named sectors. Each junction names its piece and the piece's parameters; each road change names its piece too. As built in step 1: the junctions, and each road's samples every 10 m (x, y, height), class, width, reach, surface stretches, bridges and deck, as the world holds them; banks and sectors come with step 3. As built in step 2: `pieces.junctions` holds the pieces the author named (`JunctionPiece`, by junction id), which the engine builds with in place of its own pick; a bake keeps them. (observed)
- **`routes.json`:** the route library: each route's stops through the road graph, name, style, segments and start. Routes come from the road splines, so riders ride exactly what's drawn. As built: id, name, style and stops (a classic climb's names its island); segments and starts are still worked out from the roads. The engine's library reads it where a level is loaded (`World::route_entries`, `World::route`), and the web's route picker and its rides with it; the Mac's route ids still come from ZephyrKit's `RouteLibrary` (observed).
- **`terrain/<x>_<y>.bin`:** the ground's height on a 4 m grid for each land or shore tile, compressed. Sea tiles hold none. As built: whole 1/64 m (1.6 cm; the engine draws heights rounded so, both from the level and from the design, and it halves the files against 1/1024 m), less the plane through each point's west, south and south-west neighbours, as varints, deflated; plus the 2 m points of the cells near roads where level 0 draws 2 m ground. (observed)
- **`cover/<x>_<y>.bin`:** the ground cover class on the same grid (grass, crops by kind, heath, sand, rock, mud, paved yard…), painted. As built in step 1: what the terrain's shader reads today, the polder share in 255ths and the far ground's woodland in ninths, with the 2 m points refined where they differ from the grid's. As built for step 4 (observed): each point's class too, one byte: sea, water, sand, mud, grass, lawn (a landmark's glade, kept clear), yard (village ground), polder (its crops striped by the shader), pasture (hedged fields), heath, dunes, marsh, vines-x and vines-y (vine rows east–west or north–south, across the fall), alpine (meadow and scree) and rock and woodland, with a keep-clear bit where the author wants no scatter. A bake derives them from what the generator decides (`clutter::Classifier`: the sea, the glades and villages, lakes and the shore, then the regions in the generator's order, then the alpine band, polder, rock and woods). The polder and woodland planes stay the shader's blend; painting a class writes them from it (polder 255ths for polder, nine ninths for woodland, else none). Painted with `paint-cover` (a class, keep-clear or both over a circle, undoable) and read with `cover-at`.
- **`instances/<x>_<y>.jsonl`:** every placed model in the tile, one per line: a stable id, the model (an asset id from `world/assets/`), position, yaw, scale, variant, its source (`hand`, `bake`, `scatter` or `brush:<name>`) and whether it's locked. As built: the model is its kind as the assets' sidecars name it (`broadleaf`, `house`); the engine levels that draw it (0 and 1 near, left out, 2 and 3 far) and its height in level 1 where that differs; the full basis where yaw and scale can't rebuild it exactly; and for baked ones the engine tile that placed them and their place in its list, which orders them as the generator did. Lines are ordered by that, then by id. A baked line leaves out what follows from it (observed): its id and source, and its tile when it stands in the tile that placed it (`"n"`, its place in the list, stands for the tile then). Level 1 stands the scattered trees where level 0 does, so few baked lines need a level 1 height.
- **Scatter stays scatter:** grass, flowers, crop rows, stones and other ground clutter nobody looks at one by one are still scattered at runtime from the painted cover, with a fixed seed per tile, so the files stay small. Anything a rider notices on its own (trees, hedges, houses, walls, fences, lamps, signs, props, landmarks, boats at their berths) is an instance. As built (observed): the regions' clutter (marram and marsh tussocks, heather, gorse and the hedge shrubs round pasture, vine rows, scree and boulders) is scattered as a near tile is built, from the classes and the 4 m heights (on level 0's triangles) with a fixed hash per 10 m cell, by the generator and from the level alike (`clutter::Ground`), and comes after the tile's instances. The rest stays instances: forest and roadside trees, roadside hedges, a region's odd birch or hedge tree and its pools, the life. What the author does wins: nothing is scattered on ground kept clear, within a hand-placed or brushed model's footprint, on a junction piece's tarmac, or where a scattered piece was removed, moved or locked (its line, the same model within 25 cm). Scattered pieces read `s<level>.<x>.<y>.<n>` with source `scatter` in the editor; moving one makes it the author's as a baked one's first edit does, removing it leaves a retired line, locking it writes it down (unlocking hands it back to the scatter), and models placed by hand needn't clear its footprint.

### Pieces

Road ribbons are still built in code, but from the authored splines, and they stop short of each junction; a piece fills the gap.

- **Junction pieces:** T-junction, crossroads, Y-fork, shallow merge, mini roundabout and town square, picked from the number of arms, their angles and surfaces, or named by the author. Each has rounded kerbs at its corners, no edge lines across its mouths, give-way teeth and a stop line on the minor arms (the main road's lines run through), and blends arms of different width or surface. The riders' room is measured against the piece, so no line cuts its corners.
- **Road-change pieces**, 8 to 15 m long, wherever a road's surface or class changes: polder into town (the road narrows, a band of setts, the kerb begins, the lines end, optionally a raised table and a name sign), asphalt to brick (a kerbed threshold band, the widths tapering into each other), asphalt to gravel, cobbles or concrete (a ragged feathered edge), and bridge approaches.
- Their fixed parts (kerb stones, sign posts, gateway posts, bollards) are model files from the Blender tools; their shape follows the roads they join.
- A junction's piece can be named by the author (`set-junction-piece`, or the World view's piece picker): it's kept in `roads.json`'s `pieces.junctions`, and the engine picks that type for the junction, working out its arms, corners and paving from the roads as they are; `auto` hands it back to the pick. Only types that fit the arms are offered: a through junction two, a T, Y-fork or shallow merge three, a crossroads four, a mini roundabout or town square three or more. (observed)
- Until the level is the source, the pieces are picked from the design's roads as the world is built (`meshes::pieces`), described as plain types `roads.json` can embed: `JunctionPiece` (type, main arms, corner radius, paving) and `ChangePiece` (type, where it starts, changes and ends, raised table, name sign). (observed)
- The pick: two arms in line need nothing, a kink between two gets a piece; three arms make a T when two run on in line (within 40°) and the third leaves at 35° or more, a shallow merge when it leaves closer, else a Y-fork; four arms a crossroads unless two leave within 45°; five or more, or a crowded four, a mini roundabout; a town's own junction paved for half its arms or more a town square. Kerb corners are 8 m on boulevards, 6 m on country, polder, coast and pass roads, 4 m on lanes, dykes and paving, 2.5 m in a square. (observed)
- A junction's patch is drawn from the island's ground plan, not its arms' rows, so no arm's lines or kerbs cross it; its paint (the main road's centre and far edge lines, teeth and a stop line across each minor arm's inbound half, a roundabout's island) is laid a centimetre over it on the nearest tiles only. (observed)

### The engine

- Loads the level and builds tiles from it: terrain and ground from the height and cover tiles, roads from the splines and pieces, instances placed as their files say, scatter from the cover. Nothing about where things go is decided at load.
- Routes, the riders' room, the minimap and the HUD's profile come from `roads.json` and `routes.json`.
- The Mac and iPhone apps bundle the level; the web fetches its tiles as it fetches assets.

### The editor

- **3D view first:** the [Island editor app](island-editor-app.md)'s World view becomes where the island is edited, drawn by the engine's renderer exactly as a ride draws it. Click picks an instance, a road point, a junction or a piece. Gizmos move, turn and scale. Instances can be added from the model catalogue, deleted, duplicated and locked. Road points are dragged on the ground, and a junction's piece is picked from a list. Ground cover and terrain are painted with brushes (raise, lower, smooth, flatten to a road).
- **Every edit is a command** of the island tool's table (`scripts/zephyr-island`, MCP and `serve`), validated and undoable, so agents make the same edits and check them with stills from the renderer.
- **Brushes:** `village`, `farmstead`, `field`, `forest`, `verge`, `hedgerow`, `harbour` and `scatter-trees` run today's generators on an area and save what they make with their source, skipping locked and hand-placed instances. Rerunning one replaces only its own unlocked output there.
- **Map view** stays for the overview: the road graph, the routes and the tiles, drawn from the level.
- **Step 2 as built (observed):** where the baked level holds a tile (`world/level/aeolia/level.json` for the shipped design, `ZEPHYR_ISLAND_LEVEL` for another), edits write its own `instances/` files and a model's id is the level's: baked `b<level>.<x>.<y>.<n>`, hand-placed `h.<x>.<y>.<n>` after the 1 km tile it was first placed in. A hand-placed model is changed in place. A baked one's first move, turn or scale makes it the author's: it comes back under a new hand-placed id, and its baked line stays where the generator put it, locked and drawn at no level, as a removed baked model's does, so a re-bake places nothing there again. The far tiles (1 and 4 km) follow: a house's far house and a landmark's far self go, move and turn with it, and a hand-placed house or landmark is seen from afar too. Edits write the level at once, and undo puts back the files they changed byte for byte. Where the level doesn't hold a tile (the climb islands, still generated) edits are records over the generator's placements as before, filed as JSON lines in 1 km tiles under `world/level/aeolia/overrides/` (`<design>-instances/` beside a copy), with ids of the near tile, model and spot (`0_-10/house-11@184,-24711`, hand-placed `hand-<n>`); a model can't cross between the two. Commands: `add-instance`, `move-instance`, `turn-instance`, `scale-instance`, `remove-instance`, `duplicate-instance`, `lock-instance`, `set-junction-piece`, and the queries `instances`, `instance-at`, `show-instance`, `junction-piece`.
- **Design edits keep the level in step (observed):** every design edit (and its undo and redo) bakes again the level tiles round what it changed: each changed element's points, the junctions and roads it names, and 1.5 km round them; an island-wide change (the defaults) bakes everything. A re-bake keeps hand-placed, brushed and locked models and the retired lines of removed and edited ones, replaces only the bakes of the engine tiles it bakes (a partial bake leaves its neighbours' be), keeps the other tiles' classes and the named pieces, and rewrites `roads.json` and `routes.json` whole. The answer says how many tiles it baked (`rebaked`).

## States

Status: confirmed by @DouweBos (owner), 2026-12-30

| State | What shows |
| ----- | ---------- |
| Baking (step 1) | The generator writes the level (`zephyr-island bake`, `scripts/bake-level.sh`); the engine can load either the level or the design, and both build identical tiles. Built 2026-12-30: terrain, cover and placements come from the level; roads, water, routes and the climb islands still from the design |
| Editing in 3D (step 2) | The editor's World view picks, moves, adds and deletes instances, and saves them to the level (observed: built, written into the level's own files; records only over the still generated climb islands, see Anatomy > The editor) |
| Pieces (step 3) | Junctions and road changes are pieces; road points and pieces are edited in the 3D view |
| Painting (step 4) | Terrain and ground cover are painted in the editor (observed: the cover's classes, the keep-clear bit and `paint-cover` are built; brushes in the World view and terrain painting aren't) |
| Brushes (step 5) | The generators run as brushes on an area |
| Level only (step 6) | The engine loads only the level; building the world from `aeolia.json` at runtime is gone |

## Rules

Status: confirmed by @DouweBos (owner), 2026-12-30

- [Mac] [Web] Given the baked level, when the engine builds a tile from it, then the tile matches what the generator built from `aeolia.json` byte for byte. test `level_parity.rs#tiles_from_the_level_match_the_generators_byte_for_byte`
- [Mac] [Web] Given a tile the level doesn't hold (a climb island's, still generated, or past its bounds), when the engine builds it, then the generator builds it from the design as before. test `level_parity.rs#tiles_from_the_level_match_the_generators_byte_for_byte` (observed)
- [Mac] [Web] Given a level present (`world/level/aeolia`, served as `design/level/` on the web), when a ride's world is built, then its tiles are drawn from it; `-ZephyrDesignWorld YES` on the Mac and `?world=design` on the web keep to the design alone. no coverage: checked in the app and the browser (observed)
- [Mac] [iPhone] [Web] Given a ride, when the engine loads Aeolia, then everything it places comes from the level's files and the scatter seeded from its cover, and nothing is generated from the design. no coverage: not built yet (step 6)
- [Mac] Given an edit made in the editor, through the CLI or over MCP, when it's saved, then only the files of the tiles it touched change, and undo restores them exactly. test `level_edits.rs#a_baked_model_is_edited_in_the_level_files_and_undone_exactly`, test `instances.rs#a_generated_model_moves_turns_and_undoes_exactly`, test `instances.rs#only_the_touched_tile_is_built_differently`, test `serve.rs#an_instance_edit_rebuilds_only_its_tile`
- [Mac] [Web] Given a baked model removed or moved, when the near and far tiles are drawn and after the level is baked again, then it's gone from where the generator put it, near and far (observed). test `level_edits.rs#a_removed_house_stays_gone_near_and_far_and_after_a_rebake`; a ride's still before and after removing three houses checked with `ride-viewer` and `ZEPHYR_ISLAND_LEVEL`
- [Mac] Given a design edit, when it's made or undone, then the level tiles round it are baked again, keeping the author's models, removals and named pieces, and the tiles beside them as they were (observed). test `level_edits.rs#a_design_edit_rebakes_the_tiles_round_it_keeping_the_authors_edits`, test `level_edits.rs#a_partial_bake_leaves_the_tiles_beside_it_as_they_were`, test `rebake.rs#a_moved_road_point_touches_the_tiles_round_its_road`
- [Mac] [Web] Given a junction's piece named in the level, when the junction is built, then it's built as that piece, and undo hands it back (observed). test `level_edits.rs#a_junction_piece_is_named_rebuilt_and_undone`; Market Square as a mini roundabout checked in a ride's still
- [Mac] Given a placed model added, moved, duplicated or scaled, when the command checks it, then it must stand on land (boats afloat), off the roads' tarmac and clear of other models' footprints, an unknown model or a scale outside 0.25 to 4 is refused, a locked model can't be moved or removed, and a failed edit saves nothing (observed). test `instances.rs#placements_are_checked_against_land_roads_and_footprints`, test `instances.rs#models_are_added_duplicated_locked_and_removed_by_hand`
- [Mac] Given design edits and instance edits made in turn, when undo and redo are used, then they step back and forth through both in one line, and a new edit of either clears redo (observed). test `instances.rs#design_and_instance_edits_undo_in_one_line`
- [Mac] Given a brush run on an area, when it saves, then no locked or hand-placed instance is moved, removed or covered, and its own earlier unlocked output there is replaced. no coverage: not built yet (step 5)
- [Mac] [Web] Given the baked level, when a near tile is built from it, then its ground clutter is scattered from the cover's classes, none of it is in the instance files, and it matches the generator's (observed). test `clutter.rs#clutter_scatters_from_the_cover_and_gives_way_to_the_author`, test `level_parity.rs#tiles_from_the_level_match_the_generators_byte_for_byte`; stills of the vineyards, the heath, the Downs, the dunes and the saltmarsh from the level against the generator before the change, a mean pixel difference under 0.5 in 255
- [Mac] [Web] Given ground kept clear or painted another class, a model placed by hand, or a scattered piece removed, when the tile is built, then nothing is scattered there, and undo puts the files back byte for byte (observed). test `clutter.rs#clutter_scatters_from_the_cover_and_gives_way_to_the_author`, test `level_edits.rs#scattered_clutter_is_removed_kept_clear_and_undone_exactly`
- [Mac] [iPhone] [Web] Given a junction, when clutter is scattered round it, then none stands on its piece's tarmac (observed). test `clutter.rs#no_clutter_on_a_junctions_tarmac`
- [Mac] [iPhone] [Web] Given any junction, when it's drawn, then its piece joins the arms with rounded kerbs and no edge line crosses its mouths. test `pieces.rs#fn no_ribbon_or_edge_line_inside_a_junction`, test `pieces.rs#fn kerb_corners_are_continuous`
- [Mac] [iPhone] [Web] Given a junction's piece, when its arms' ribbons are drawn, then each ribbon ends on the piece's own vertices, within a centimetre, at every tile level. test `pieces.rs#fn ribbon_ends_meet_the_piece`
- [Mac] [iPhone] [Web] Given a junction, when riders ride through it, then they stay inside its piece's drivable outline. test `pieces.rs#riders_through_a_junction_stay_on_its_piece` (observed: the engine's routes measure their room against the tarmac as drawn, the arms' ribbons stopping short of the pieces and the pieces' outlines, `World::paved`; measured against the ribbons alone, 424 of 11,716 points through Aeolia's junctions fell off it. The Mac's routes come from ZephyrKit with their room already measured, so they don't yet)
- [Mac] [iPhone] [Web] Given a change of surface or road class along a road, when it's drawn, then a road-change piece joins the two over 8 to 15 m, with no step in width, kerb or line. test `pieces.rs#fn road_changes_taper_without_a_step`
- [Web] Given the level's routes.json, when the route library is read, then it lists those routes in their order and builds each from the roads between its stops, the same line the engine's own library builds (observed). test `level_parity.rs#the_levels_routes_ride_as_the_library_does`
- [Mac] Given a road edited in the level, when its routes are rebuilt, then each route still rides its stops and the riders ride on the drawn road. no coverage: not built yet (step 3)

## Interactions

Status: confirmed by @DouweBos (owner), 2026-12-30

- [Mac] Given the World view, when the author clicks a model, then it's selected with a gizmo, its properties (model, variant, source, locked) beside it; dragging the gizmo moves it on the ground, and Delete removes it. test `pick.rs#a_ray_at_a_placed_model_picks_it`, test `pick.rs#a_model_behind_a_hill_is_not_picked_through_it`; the page checked in a browser on WebGPU and WebGL2 (screenshots under the agent's scratch folder)
- [Mac] Given the model catalogue, when the author drags a model into the World view, then it's placed on the ground there as a hand-placed instance. test `pick.rs#a_ray_past_every_model_finds_the_ground`, test `instances.rs#models_are_added_duplicated_locked_and_removed_by_hand`; the palette's drop and Place in the world checked in a browser
- [Mac] Given a junction picked in the World view, when the author picks another piece type, then the junction is rebuilt with it at once. test `level_edits.rs#a_junction_piece_is_named_rebuilt_and_undone`; the picker checked in a browser (observed)
- [Mac] Given a brush and an area painted in the World view, when the author runs it, then its output shows at once and is one undoable edit. no coverage: not built yet (step 5)

## Platform notes

Status: confirmed by @DouweBos (owner), 2026-12-30

- **Editor:** a local web app (`zephyr-island serve`), so it runs on the Mac in a browser; the apps only load the level and don't edit it.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac      | Leads  | Step 1 (2026-12-30): the engine draws Aeolia's terrain, cover and placements from the baked level when one is there (`ride_engine_load_level`), the rest from `aeolia.json`; the level is in git (`world/level/aeolia`, about 61 MB) and a Release build (and a Debug one with `ZEPHYR_BUNDLE_WORLD=YES`) bundles it as `Resources/WorldLevel/aeolia` beside `WorldAssets` and loads it from there; a Debug build otherwise loads the checkout's, and `ZEPHYR_AEOLIA_LEVEL` names another (2026-12-30). Junction and road-change pieces are built (step 3's meshing), picked from the design's roads unless `roads.json` names a junction's. Step 2: models are picked, moved, turned, scaled, added, duplicated, locked and deleted in the editor's World view, written into the level's files; a junction's piece is picked there too; design edits re-bake the tiles round them |
| iPhone   | Drift  | Not built; follows the Mac when the iPhone rides |
| Web      | Drift  | Step 1: the workers fetch the level's tiles from `design/level/` (laid out by `web/build.sh` from the level in git), the rest from `aeolia.json`, with the same pieces through the `meshes` crate, and `roads.json` for the named pieces |

## Open questions

- Terrain and cover files: about how many MB the land's tiles take at 4 m once compressed, and whether they need Git LFS. Measured in step 1. Owner: Douwe.
  - Measured 2026-12-30: 647 land tiles, 1064 open sea, 993 generated. Terrain 36 MB, cover 3.6 MB, roads.json 2.6 MB, instances 331 MB (2.22 million: tussocks 0.99 M, shrubs 0.71 M, broadleaves 0.20 M, vine rows 0.17 M, rocks 40 k), about 373 MB in all, 99 MB as a tar.gz. Terrain and cover would sit in git as they are; the instances can't, so `world/level/` is ignored and baked by `scripts/bake-level.sh` for now. Proposal: tussocks, vine rows, shrubs and stones are the ground clutter the Anatomy keeps as scatter; once cover carries classes (step 4) they scatter from it again, leaving about 300 k instances (about 45 MB), and the level goes into git, with Git LFS only for terrain and cover's binaries if their churn grows.
  - Measured again 2026-12-30 once the clutter scatters from the cover (observed): 646 land tiles; terrain 17.1 MB (whole 1/64 m), cover 2.2 MB (classes included), roads.json 2.5 MB, instances 38.8 MB (363 k: broadleaves 204 k, shrubs 48 k, sheep 32 k, parapets 17 k, rocks 13 k), about 61 MB in all and about 32 MB as git stores it. So the level is in git under `world/level/aeolia` without Git LFS; LFS would only be worth it for terrain and cover if their churn grows.
- The climb islands: baked into the level like Aeolia, or kept generated from their climb data until each is edited. Owner: Douwe.
- Imported GPX routes and the route builder: they build islands of their own from real roads; they stay generated (not baked levels) for now. Owner: Douwe.
- A baked id (`b<level>.<x>.<y>.<n>`) is its place in its tile's list, so a design edit that changes what the generator places there gives the same id to another model; re-bakes match the author's retired and locked lines by model and spot (within 25 cm) as well as by id. Stable ids for generated models would take the generator naming what it places. Owner: Douwe.
- Undo keeps the changed instance files whole (up to a few MB each) in the CLI's journal; diffs would keep it small. Owner: Douwe.
- The backend's events schedule and route distances read routes; they read `routes.json` once the level is the source. Owner: Douwe.

## Implementations

- Format and edits: `ride-engine/crates/level/`
- Bake and load: `ride-engine/crates/meshes/src/baked/`, `ride-engine/crates/island/src/bake.rs`
- Cover classes and clutter: `ride-engine/crates/level/src/cover.rs`, `ride-engine/crates/meshes/src/clutter.rs`, `ride-engine/crates/meshes/src/place/region.rs`, `ride-engine/crates/island/src/instances/cover.rs`, `ride-engine/crates/meshes/tests/clutter.rs`
- Mac: `ride-engine/crates/meshes/src/tiles.rs`, `ride-engine/crates/ride_core/src/world_source.rs`, `ride-engine/crates/ffi/src/world.rs`, `ride-engine/crates/meshes/src/pieces/`, `ride-engine/crates/meshes/src/road_mesh.rs`, `world/tools/scenery_road.py`
- Editing placed models: `ride-engine/crates/island/src/instances/` (records, commands, store), `ride-engine/crates/render/src/pick.rs` and `ride-engine/crates/render/src/overlay.rs` (picking, the editor's lines), `ride-engine/crates/web/src/picking.rs`, `ride-engine/editor/place.js`
- Tests: `ride-engine/crates/island/tests/instances.rs`, `ride-engine/crates/island/tests/level_edits.rs`, `ride-engine/crates/island/src/rebake.rs`
- Level edits, named pieces and re-bakes: `ride-engine/crates/island/src/instances/level.rs`, `ride-engine/crates/island/src/instances/junctions.rs`, `ride-engine/crates/island/src/rebake.rs`
- Web: `ride-engine/web/world/worker.js`
