# Island editor

The tool Aeolia is grown with: one edit model, the Rust `island` crate in the [Ride engine](ride-engine.md), that changes the island's design (`aeolia.json`) and works out what each change does, driven by a CLI and an MCP server, so a person and agents edit the same file the same way; and asset commands that list, vet and render the world's smaller models. The maintainer asked for it with "proper MCP/CLI integrations so you can keep on driving it" (decision 110). It began in ZephyrKit's Swift; the Rust port answers byte for byte as the Swift tool did and replaced it on 2026-12-30, keeping the command names, their JSON schemas and `aeolia.json` as the contract.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Aeolia world design](aeolia-world-design.md), [Ride simulation](../engine/ride-simulation.md)<br>
**Used by:** [Aeolia world design](aeolia-world-design.md), [Island editor app](island-editor-app.md)


Since 2026-12-30 the island is moving to an authored level ([Island level](island-level.md)): the editor's commands come to edit the level's files (instances, road splines and pieces, terrain and cover) rather than `aeolia.json`, which stays as the draft generator's input.

## Anatomy

Status: observed

### One model, two front ends

- **The edit model** (`island::editor::Editor`): the design as `aeolia.json` holds it, typed edits (`Edit`), undo and redo, validation (`validation`) and what the design makes (`preview`): the ground, the junctions' heights, every road's line and profile, the 31 routes' lengths and climbing, the named segments. It reads and writes the file through its `json` module, which keeps the key order and the original text of everything not edited, so a save changes only the lines an edit touched.
- **The CLI:** `scripts/zephyr-island <command> key=value …` (it builds `ride-engine/target/release/zephyr-island` when the crate changed) (or `--args '<json>'`, or `--args -` for stdin), JSON out. Edits save straight away unless `--dry-run`; undo and redo carry between runs in a journal under the temporary folder, kept only while the file is as the journal left it. Exit codes: 0 done, 1 the command failed, 2 bad usage, 3 `validate` found errors. Each design's ground grid is cached under `~/Library/Caches/zephyr-island/ground`, keyed to the tool's build. `serve` runs the [Island editor app](island-editor-app.md).
- **The MCP server:** `zephyr-island mcp`, stdio, newline-delimited JSON-RPC 2.0. Every command is a tool (snake case), with its arguments as a JSON schema written for agents: units, ranges and enums in each description. Edits save as they're made (`--no-autosave` to hold them for `save`); `render` returns the PNG as an image content block.
- **No Mac window:** `zephyr-island serve` is its window instead: the [Island editor app](island-editor-app.md), a local web page driving the same commands, with the world and the models drawn by the Ride engine (observed).

### Commands

The same table (`island::commands::all()`) drives the CLI's `help` and MCP's `tools/list`; it's the contract the Swift tool set and the Rust one kept.

| Kind | Commands |
| ---- | -------- |
| Junctions | add-junction, move-junction, rename-junction, set-junction-elevation, remove-junction |
| Roads | add-road, remove-road, set-road (class, radius, wiggle, grade, maxGrade, lift, reach, smoothing, patched, town stretches, `sectors`, `sunken` stretches (shares sunk between banks as holle wegen, lanes and country roads only), a new name, new ends), move-road-point, insert-road-point, remove-road-point, set-road-point (a corner's radius, a pinned height) |
| Surfaces | `sectors=[[from, to, surface, name?], …]` on add-road and set-road (shares of the road from its start, 0 to 1, as `aeolia.json` and `town` write them; `[]` for none), add-sector (road, from, to, surface, name?) and remove-sector (road, index): the surfaces the world already lays (asphalt, worn, cobbles, gravel, bricks, boardwalk, concrete slabs since Heuvelland); new kinds come with the phases that draw them (observed) |
| Tunnels | add-tunnel (road, from, to in metres, style `rock` or `masonry`, name?), set-tunnel and remove-tunnel (road, index), saved as the road's `tunnels` shares; validated for cover, portals, grade, bends, bridges, towns and junctions ([Tunnels](tunnels.md)) (observed) |
| Map | set-extent (minX, minY, maxX, maxY km): the design's extent, refused when the coast, a road or a junction would fall within 1 km of its edge, or an islet past it (the shipped Gannets and Summit Isle lie nearer than 1 km); `summary` gives the extent (observed) |
| Land cover | paint-region, set-region, remove-region, move-region-point, insert-region-point, remove-region-point |
| Towns | set-town (with a `style`: plain, or limburg for vakwerk and marl houses and the Limburg farm; observed), remove-town, set-centre (the paved centre) |
| Landmarks | add-landmark, move-landmark, remove-landmark: at a point, moored, or beside a road a share of the way along it; Heuvelland's kinds too: farmCourt, villageChurch, waysideCross, fieldChapel, castleRuin, marlCave and orchard (rows of hoogstam round the point, turned to its heading; observed) |
| Hub and decks | set-hub: Summit Isle's plaza junction and the climbs its gates lead to, in order; add-road and set-road take `deck` (viaduct, cableStayed, girder, causeway or null) for a road carried on its bridge across the sea; remove-bridge drops a climb's old bridge, set-bridge re-anchors one (observed) |
| Climates | set-region and paint-region take `climate` (a library or design climate; temperate writes none); set-climate makes or changes a design climate (`from` a library one, then any profile field), remove-climate drops one no region uses; show-climate, `list climates`. Validation: `climate-unknown`, `climate-invalid` and `climate-temperate-fixed` are errors, `climate-species-unknown` (no tree model of that name) a warning ([Aeolia climates](aeolia-climates.md)) (observed) |
| Coast | move-coast-point, insert-coast-point, remove-coast-point (it keeps eight), set-coast-point (beach, cliff with its height, dyke, dune or flat): the land grows or shrinks with it (observed) |
| Flats and lakes | add-flat (ground eased to a level round a point, for a town or harbour), remove-flat, add-lake (still water at a level in a polygon), remove-lake (observed) |
| Islets | add-islet (a name and a ring of coast points of its own, each beach, cliff with its height, dyke, dune or flat), remove-islet; `list islets`. The land is the union of the coast and every islet, so an islet laid over the shore joins the island, as a causeway's strip does (observed) |
| Ridges | add-ridge (a crest line or a knoll, with how steeply its flanks fall), remove-ridge (observed) |
| Rivers | add-river, set-river, remove-river, move-river-point, insert-river-point, remove-river-point, set-river-point, add-structure, remove-structure, set-road-bridge, set-lake-outflow, set-lake-shore; queries show-river and `profile river=` ([Rivers](#rivers)) (observed) |
| Placed models | add-instance, move-instance, turn-instance, scale-instance, remove-instance, duplicate-instance, lock-instance, set-junction-piece, paint-cover; queries instances, instance-at, show-instance, junction-piece, cover-at: the [Island level](island-level.md)'s step 2, by the level's ids, written into its instance files and `roads.json` (records over the generator where it isn't baked) (observed) |
| Queries | summary, list, show-road, show-river, routes, profile, coast (the points round the island with their indexes), validate, diff, render (`contours=<m>` draws the ground's contour lines that many metres apart, every fifth darker; observed) |
| Locks | set-lock: lock real or finished coast points, roads, regions and junctions, or free them ([Locks](#locks)) (observed) |
| Map tools | roughen-coast, grow-regions, add-range, ria-bay, escarpment ([Map tools](#map-tools)) (observed) |
| Map checks | lint (`checks=[…]` for some): [docs/MAP-DESIGN.md](../../docs/MAP-DESIGN.md)'s checklist as code ([Map checks](#map-checks)) (observed) |
| Session | batch (several edits, all or none), undo, redo, history, save, reload |
| Assets | assets-list, assets-show, assets-check, assets-snapshot (CLI: `assets list\|show <id>\|check [<id>]\|snapshot <id>`) |
| Level | `bake [--out <dir>] [tiles=[[x,y],…]]` (CLI only): runs the generator over the design and writes the [Island level](island-level.md) (default `world/level/aeolia`), keeping hand-placed, brushed and locked instances; `scripts/bake-level.sh` builds the tool and runs it. With a level beside the design, every design edit, undo and redo bakes again the tiles round what it changed (`rebaked` in the answer) (observed) |

Positions are kilometres (x east, y north from the island's centre), heights, widths and radii metres, as in `aeolia.json`. Landmarks and regions are picked by index or by a unique name.

### Rivers

Rivers and canals are edited in the tool, from a mountain brook falling through its valley to a canal raised above its polder behind dykes, as the Ronde Hoep's Amstel needs (confirmed by the maintainer, 2027-01-01).

- **A river** is a centreline of points, each `[x, y, level, width]` (km, then metres of water level and width), its kind (`river` or `canal`), and optionally:
  - `valley: [floor, side]`: metres of valley floor either side and how far its sides reach, for a river cut into high ground;
  - `banks`: `freeboard` (crest above the water, m), `crest` (width, m), `slope` (land side, 1:n), `inner` (water side, 1:n) and `sides` (`both`, `left` or `right` of the way the line runs), for water held above the land;
  - `flow`: metres a second down the line (negative: against it), drawn on the water and read by rowing later;
  - `structures`: `{at, kind, name, chamber?}` at a point of the line (`at` is a point index plus a share toward the next): `lock` (a chamber `[length, width]` m), `sluice`, `weir` or `pont`, where the level may step.
- **A lake** may name its `outflow`, the river draining it, whose first point must sit at the lake's level, and may have a natural shore (`natural`), wandering and shelving into reed beds rather than drawn to its outline.
- **A road** may set `bridges: [{water, kind, clearance}]` for the rivers it crosses: `stone` (today's default), `fixed`, `bascule` or `wooden`; the list stays open for later phases (`arch`, `suspension`, `high`).
- **Commands:**
  - `add-river name [kind] line [valley] [banks] [flow]`; `level=ground` sets each point's level a metre under the ground (its fine detail calmed, as beside the water), adding points where the land bends more than half a metre from a straight run and never letting the level rise downstream, for sketching;
  - `set-river river` (name, kind, valley, banks, flow; `null` clears one), `remove-river` (its lake outflows and bridges with it);
  - `move-river-point`, `insert-river-point`, `remove-river-point` (it keeps two), `set-river-point` (level, width);
  - `add-structure river at kind name [chamber]`, `remove-structure river index`;
  - `set-road-bridge road water [kind] [clearance]` (`kind=none` drops it), `set-lake-outflow lake river` (`river=null` drops it), `set-lake-shore lake natural` (`natural=false` gives back the drawn outline).
- **Queries:** `show-river` (length, fall, levels, width range, banks, flow, structures, the roads crossing it and their bridges) and `profile river=<name>` (water, bed, crest and ground along it every `step` metres).
- **Validation** (each code tested):
  - `water-spills` (error): the land just outside the waterline more than 0.3 m under the water (a raised river without banks, or a gap in them); an unbanked side keeps a natural lip over dips of up to a metre, and the ground's fine detail is calmed beside the water;
  - `level-step-without-structure` (error): the level changing by more than 0.3 m between points with no lock, sluice or weir there;
  - `river-runs-uphill` (error): a river's level rising downstream by more than 0.3 m without a structure (a canal may be level either way);
  - `road-in-water` (error): a road's edge inside a waterline off its bridges;
  - `bank-under-road` (warning): a road running along a dyke's crest more than 0.3 m under it for 50 m (not ramping onto it);
  - `river-off-land` (error): a river point out at sea other than its mouth;
  - `river-mouth-off-coast` (warning): a river ending neither at the sea, a lake nor another river;
  - `rivers-cross` (error): two waters crossing away from a point they share;
  - `bridge-clearance` (warning): a fixed bridge lower over the water than 1.5 m, too low for rowing boats;
  - `boat-aground` (warning): a boat moored on dry land, now against a raised river's water as well as the sea;
  - `structure-off-line` (error): a structure past its river's line (an unknown kind is refused when the design is read);
  - `outflow-level` (error): a lake's outflow starting above or below the lake by more than 0.3 m.
- **Render:** banks as a darker band beside the water, structures as bars across it, and `labels=levels` writes each river point's level.

### Map checks

`lint` measures the design against the map-design rules a reviewer used to check by eye from renders, so a map pass gets its feedback in a second rather than a review round. Each finding names its check, a severity, what it's about, where it is (km) and a fix to try, the fix naming the tool command where there is one; lint exits 3 on errors, as validate does. The outline and regions are laid on a 50 m grid (land is the coast and islets, regions owned by the heaviest, the later on a tie) with exact distance transforms, so widths and gaps are measured. Thresholds are the checklist's (convention: [MAP-DESIGN](../../docs/MAP-DESIGN.md)):

| Check | Finds | Exempt |
| ----- | ----- | ------ |
| `straight-coast` | a run of the coast or an islet staying within 25 m plus 1% of its chord for over 1 km (a warning to 1.5 km, an error past it) | dyke, locked or real points (at a run's ends they're trimmed off and the rest judged), a run along a dyke road |
| `straight-edge` | the same along a region's border where it shows on land (the owner changes across it), once for two regions sharing it | a locked or real region or neighbour, a stretch along a dyke road or canal |
| `appendage` | land cut off by a chord across land under 2.5 km between two coast points far apart along the coast (at least four times the chord and 3 km), the lobe at least 1.5 km² and four times the chord squared; one finding per lobe | necks between real points |
| `ribbon` | land (lakes out) narrower than 600 m for over 1 km, what opening the land by 300 m takes away | stretches whose coast is mostly dyke, locked or real |
| `share` | one biome over 25% of the land | |
| `climate-buffer` | tropical country within 3 km of temperate or cold, or arid within 3 km of cold (zones: jungle tropical; Mediterranean, lakes and coast fog warm, clashing with nothing; alpine and fjord cold; aridity 0.5 or more arid; the rest temperate); a design naming no climates gets a warning | |
| `window-spacing` | two real windows (their coast points, roads, junctions and regions' land) within 1 km | |
| `blob` | a region whose land fills 86% of its hull and whose border on land (over 2 km) is under 2.5% longer measured at 50 m than at 500 m | locked or real regions |
| `gravel` | a gravel road (gravel sectors over half of it) ending at a junction nothing else uses, or passing within 150 m of a junction it doesn't use | |
| `lagoon-mouth` | sea cut off from the open sea once water narrower than 500 m is taken out, at least 0.5 km², whose widest way out (a best-bottleneck search) is under 500 m, or which has none | |

### Locks

Real 1:1 places and finished work are marked in the design so no later pass reshapes them. `set-lock` marks coast points (an index span on the main coast or an islet, or every point inside an area) with a trailing object, `[x, y, kind, height?, {"real": "Golden Gate"}]` or `{"locked": true}`, and roads, regions and junctions with `locked` and `real` keys; `real` names the window and implies locked, and `locked=false` takes both off. Every other edit is refused when it would change a locked thing: a locked coast point must still be in its ring exactly as it was (points round it can be added, moved and removed), a locked road or region unchanged, a locked junction where it was. Lint exempts real and locked things where a real place is allowed to break a rule.

### Map tools

Shaping edits that do in one command what a map pass did point by point, each seeded so a run repeats, each respecting [locks](#locks):

- `roughen-coast from to [amplitude=120] [step=150] [seed] [islet]`: a stretch of coast resampled every `step` m and pushed along its normal by fractal noise of about `amplitude` m (octaves from six amplitudes down to two steps), easing to nothing at the stretch's ends and at every locked, real or dyke point, which stay exactly as they were; a run between two dyke points is kept whole. Normals are taken across neighbours so corners don't fold; if the ring would cross itself the amplitude halves, up to four times, then the edit is refused. `from=0 to=<last>` roughens the whole ring.
- `grow-regions rules=[…] [area] [margin=1.5] [cell=100] [smooth=2]`: named regions' borders redrawn from the terrain as it stands before the edit. On a grid over the area (or the named regions' polygons grown by `margin` km), each land cell goes to the first rule it fits, by priority then order: `minHeight`/`maxHeight` (m), `minSlope`/`maxSlope` (grade, %), `aspect` (the way the slope faces, a compass point or degrees, within `aspectWidth`, 90°, on slopes of 2% or more), `shadow` (`lee`: ground 150 m higher within 6 km upwind of `wind`, 250° by default; `windward`: not), `maxCoast` (km from the sea); a rule with none of these takes the rest. Borders are smoothed by majority passes and run on 600 m out to sea; a region is one polygon, so its smaller parts go to the country round them, holes of unclaimed land are filled, and a hole holding another region is opened to the outside by a corridor a cell wide rather than drawn over (regions blend where they overlap). Each polygon is traced from its cells, simplified and rounded off; the regions' other settings are kept. A region that fits nowhere, or a locked one, is refused.
- `add-range name line=[[x, y, crest m], …] [slope=300] [spurs] [spurLength] [jitter=80] [seed]`: hill country rather than a single cone. The crest, resampled every 400 m, wanders up to about 2.5 jitters sideways and rises and falls by a jitter with peaks on top; spurs either side (one a side per 1.2 km by default), alternating, leave it at up to 35° off square, kinked, falling to 72% of the crest halfway and 38% at the tip, each with a branch forking 50° off its middle; their smooth maximum leaves branching gullies between them. All are ridges of the design (`<name>`, `<name> spur 1`, `<name> spur 1a`, …), so the shaper and every ridge command treat them as any other. A name already used by ridges, or a point off the map, is refused.
- `ria-bay from to head=[x, y] [branches=2] [kind=cliff] [height=40] [seed]`: the coast points between `from` and `to` replaced by a drowned valley running to `head`, which must be on land at least 300 m in: its centre line wanders in long bends, its width narrows from the mouth's (0.05 to 5 km) to 50 m, and side arms alternate off it 30–75% of the way up, each about a third as long, narrowing to 40 m. Its shores are of `kind`. If it would cross the coast it's refused, and so is removing a locked point.
- `escarpment name line=[[x, y], …] height [depth=4] [reentrants] [biome=heath] [seed]`: a table on the line's left: a region (made at weight 2, or reshaped) at the height reaching `depth` km back, its edge ragged and cut back by re-entrants (one per 1.5 km by default) up to half a kilometre wide, forked at their heads, and a rim ridge 120 m inside the edge steep enough to fall the height in 250 m, since a region's border alone ramps over 1.4 km.

### What the model needed

- The climb islands' bridges moved from Swift into the design (`bridges`: island, bridgehead, kind, name, foot, heading, foot elevation), so they can be re-anchored (decision 108 needs it). Since 2026-12-31 the climbs are moored and reached through Summit Isle's gates, so `bridges` is empty; the design has a `hub` and roads may be decks (observed).
- Regions carry a `weight`, their say where they overlap (1 unless set); painted land cover takes 4, so the paint rules where it's laid rather than blending half and half with the region under it.
- `ZEPHYR_AEOLIA_DESIGN=<file>` makes the world read another design, so an edited copy can be rendered by the world's own snapshot tests without touching the shipped file.

### Assets

- **What's listed:** the world's model files: the generated ones (`world/assets/generated/`: bike parts, riders, spectators, animals, boats, trees) and modelled ones (`world/assets/models/<category>/<id>.glb`, the home of decision 112's files). `<id>_mid.glb` and `<id>_far.glb` are its levels, `<id>_<word>.glb` its variants, and an optional `<id>.json` sidecar names it, the code model it replaces (`replaces: "house-2"`), whether it floats, how far its foundations reach below ground by design (`foundation`, metres), and other level or variant files. Categories: bikes, riders, spectators, animals, buildings, trees, nature, props. Riders add the app's six kit colours as variants; standing spectators clap, wave, cheer or hold a flag.
- **What's read:** each `.glb` without a renderer (`assets::glb`): triangles and vertices per level, its box in metres as its nodes place it, texture sizes and animations.
- **Checks** (`assets::checks`, each finding with a severity and stable code): `over-triangles` and `over-vertices` per level against the category's budget (mid levels half of it, far levels 15%); `texture-too-large` and `texture-not-power-of-two`; `missing-lod` where the category is drawn far off (spectators, buildings, trees); `scale` (height outside the category's range, as a model in centimetres would be); `pivot-off-ground` (its base off y = 0; trees and rocks may sink a metre, buildings half one or as far as their sidecar's foundation, hulls, the ferry and water birds float) and `pivot-off-centre`, skipped where the origin is meant elsewhere (a sidecar's `pivot`; a bird in flight hangs about its body, the runner leans ahead of its foot); `unreadable`. A generated file without a sidecar takes these from its name, and the runner, drawn only beside the rider, needs no far level (observed). Budgets are the heaviest shipped model per category with about a quarter's headroom (convention, unreviewed): bikes 120k triangles, riders 125k, spectators 8k, animals 2k, buildings 6k, trees 8k, nature and props 4k.
- **Stills:** `assets-snapshot` renders a model file through the ride engine's renderer (`viewer::stage`, since Godot went on 2026-12-30) under the world's own light and shaders: trees as the world grows them, spectators and animals in the life shaders (in the gesture or pose asked for), modelled buildings and props in the world's materials as a ride dresses them ([Modelled scenery](modelled-scenery.md)), other files painted by their material names; its levels side by side (or one), another file beside it with `compare`, from an angle, at a time of day and in a weather, on grass or a plain backdrop (no wireframe); the grass drops under the row when a piece hangs about its origin rather than standing on it (over a quarter of it below, as a crank or wheel), so it shows whole (observed). A tree's levels are told apart by distance, not by file: each is drawn from inside its own band (near inside the crossover, mid between it and the impostors, far as the impostor), side by side for `levels=all`, so mid, far and impostor can be vetted per species (observed). A model can be asked for by the `<kind>-<variant>` it stands in for (`house-2`). MCP returns the still as an image ([Model gallery](model-gallery.md)).

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Unedited | the design as opened; save writes it back byte for byte |
| Edited | the changed lines only; undo steps back through each edit |
| Problems | each issue with its severity, a stable code (`route-broken`, `road-too-steep`, `roads-cross`, …), what it's about and a sentence on why |

## Rules

Status: observed

- [Mac] Given the design opened and saved with no edits, when it's written, then it's the same file byte for byte. test `editor.rs#an_unedited_design_saves_exactly_as_it_was_written`
- [Mac] Given a road point moved, when the design is saved, then only that line of the file changes and the built road passes the new point. test `editor.rs#moving_a_road_point_changes_only_that_line_and_the_road_follows`
- [Mac] Given edits made, when undo and redo are used, then the design steps back and forth through them, and a new edit clears redo. test `editor.rs#undo_and_redo_step_through_the_edits`
- [Mac] Given an edit that can't be made (an unknown road, a point off the map, a batch with a bad step), when it's tried, then the design stays as it was and the error says why. test `editor.rs#a_failed_edit_leaves_the_design_as_it_was`
- [Mac] Given junctions, when they're added, moved, pinned and removed, then ids stay unique and lowercase and a junction a road still uses can't be removed. test `editor.rs#junctions_are_added_moved_pinned_and_removed`
- [Mac] Given roads, when they're added, reshaped point by point and removed, then the file keeps its layout (name and class first) and roads that follow the coast or a river have no points to move. test `editor.rs#roads_are_added_reshaped_and_removed`
- [Mac] Given a road renamed, when it's saved, then the landmarks and streets by it follow, and walls stay at 22% at most. test `editor.rs#renaming_a_road_takes_its_landmarks_and_streets`
- [Mac] Given land cover painted, when it's laid, then unset ground settings come from the region under it, and its corners can be moved, added and removed down to three. test `editor.rs#land_cover_is_painted_and_reshaped`
- [Mac] Given land cover painted over a region, when the ground is built, then the paint's biome rules there. test `editor.rs#a_painted_region_changes_the_ground`
- [Mac] Given towns, landmarks, bridges and the hub, when they're placed, moved and removed, then the design holds them and a landmark name shared by several must be picked by index; the shipped design bridges no climb, its climbs waiting behind Summit Isle's gates in the hub's order. test `editor.rs#towns_and_centres_are_placed_at_junctions`, test `editor.rs#landmarks_are_placed_moved_and_removed`, test `editor.rs#a_bridge_is_re_anchored`, test `editor.rs#a_bridge_is_removed_and_the_hub_set`, test `editor.rs#the_shipped_climbs_wait_behind_summit_isles_gates_not_bridges`
- [Mac] Given the coast, when a point is moved out to sea, added, retyped and removed, then the land grows where it moved, only cliffs keep a height, unknown kinds and points are refused and `coast` lists the points (observed). test `editor.rs#the_coast_is_moved_reshaped_and_retyped`
- [Mac] Given a flat or a lake added, when the ground is read, then it lies at the flat's level, or under the lake's water with that level; an inside-out flat or a two-corner lake is refused and removing them gives back the file (observed). test `editor.rs#flats_and_lakes_shape_the_ground`
- [Mac] Given open sea, when an islet is raised there, then the ground rises above the sea inside it with cliffs where it's cliffed, sea stays between it and the coast, `list islets` names it and removing it gives back the file as it was; laid over the shore as a strip, it joins the island as a causeway; a nameless, two-point, heightless-cliff, off-map or duplicate islet is refused (observed). test `islets.rs#an_islet_raises_land_out_at_sea_with_sea_round_it`, test `islets.rs#an_islet_over_the_shore_joins_the_island_as_a_causeway`, test `islets.rs#an_islet_needs_a_name_and_a_shore`
- [Mac] Given a knoll added, when the ground is built, then it rises there, a crest without heights or a flat slope is refused, and removing it leaves the file as it was (observed). test `editor.rs#a_ridge_raises_the_ground`
- [Mac] Given a river added, reshaped point by point, re-levelled and removed, when it's saved, then only its lines change, undo and redo step through it, a one-point or nameless river is refused and removing it gives back the file (observed). test `rivers.rs#a_river_is_added_reshaped_and_removed`
- [Mac] Given a river with banks and flow, when the ground is built, then the water stands above the polder behind its crest and set-river clears them again (observed). test `rivers.rs#banks_raise_the_water_above_the_polder`
- [Mac] Given a river sketched with `level=ground`, when it's added, then each point's level follows the ground under it (observed). test `rivers.rs#level_ground_snaps_to_the_land`
- [Mac] Given structures, bridges and a lake's outflow, when they're set and removed, then the design holds them and unknown kinds, rivers and roads are refused (observed). test `rivers.rs#structures_bridges_and_outflows_are_set_and_removed`
- [Mac] Given a lake, when its shore is set natural and back, then the design writes `natural: true` and then nothing, the shipped lakes never carrying it. test `rivers.rs#a_lake_takes_a_natural_shore_and_gives_it_back` (observed)
- [Mac] Given each river validation, when a design breaks it and when it doesn't, then the code is raised only for the broken one. test `rivers.rs#each_river_validation_fails_and_passes`
- [Mac] Given the test designs `raised-canal.json` and `valley-river.json`, when they're validated, then the raised canal, its dyke road, lock and bascule bridge pass, the valley beck falling 300 m into its pool and the pool draining by its outflow into Stillmere pass, and a rising river, one ending inland and an outflow 2 m below its lake fail. test `rivers.rs#the_test_designs_pass_and_their_breakages_fail`
- [Mac] Given a river, when `show-river` and `profile river=` are asked for, then they give its length, fall, levels, banks, flow, structures and crossings, and its water, bed, crest and ground along it (observed). test `rivers.rs#show_river_and_its_profile`
- [Mac] Given any edit, when it's spelled as a command and arguments, then it reads back as the same edit, and unknown or missing arguments are named. test `editor.rs#every_edit_reads_back_from_its_command_and_arguments`
- [Mac] Given the shipped island, when it's validated, then it has no errors, and the preview's roads, route lengths and profiles are the world's. test `validation.rs#the_shipped_island_has_no_problems`, test `validation.rs#the_preview_builds_the_same_roads_as_the_world`, test `validation.rs#route_lengths_and_climbing_match_the_route_library`, test `validation.rs#a_profile_follows_the_road_from_its_start`
- [Mac] Given an edit that breaks the island, when it's validated, then it names the routes and segments it broke, a split network, a road out to sea, roads meeting away from a junction, a road over its grade, a flattened climb, a landmark on the road and a bridge onto land. test `validation.rs#removing_a_road_breaks_the_routes_that_ride_it`, test `validation.rs#a_road_to_nowhere_splits_the_network`, test `validation.rs#a_road_out_to_sea_is_caught`, test `validation.rs#roads_meeting_away_from_a_junction_are_caught`, test `validation.rs#a_steep_road_is_caught`, test `validation.rs#a_flattened_climb_is_caught`, test `validation.rs#a_landmark_on_the_road_is_caught`, test `validation.rs#a_bridge_from_nowhere_or_onto_land_is_caught`
- [Mac] Given a road's `maxGrade`, when it's set or validated, then 0.20 on a lane passes, 0.18 on a country road warns `steep-wall`, a lane steeper than 16% for more than 1.5 km warns `steep-wall`, and past 0.22 is refused, or `wall-too-steep` in the file (confirmed by the maintainer, 2027-01-01). test `walls.rs#a_lane_may_reach_twenty_percent`, test `walls.rs#steep_walls_off_lanes_or_too_long_warn`, test `walls.rs#past_twenty_two_percent_is_refused`
- [Mac] Given a road's surfaces, when sectors are added, set and removed, then only that road's lines change, they're kept in order along it, the world lays them (a name kept on its stretch), and a sector off the road (`sector-off-road`), overlapping another (`sectors-overlap`) or of an unknown surface (`sector-kind-unknown`) is refused, or reported in the file (observed). test `sectors.rs#sectors_are_added_and_removed_changing_only_their_road`, test `sectors.rs#set_road_replaces_the_sectors_and_the_world_lays_them`, test `sectors.rs#bad_sectors_are_refused_and_reported`
- [Mac] Given a lane, when sunken stretches are set, then they round-trip into the file, the world sinks those stretches, and one on a road that isn't a lane or country road warns `sunken-off-lane` (observed). test `heuvelland_edits.rs#sunken_stretches_round_trip_and_warn_off_lanes`
- [Mac] Given a town, when its style is set, then limburg round-trips as the towns row's third entry, plain drops it, an unknown style is refused, and setting the kind alone keeps the style (observed). test `heuvelland_edits.rs#a_towns_style_round_trips`
- [Mac] Given a render with `contours`, when it's drawn, then contour lines darken the map where the ground crosses each step (observed). test `heuvelland_edits.rs#contours_draw_on_the_render`
- [Mac] Given the design's extent, when it's set, then it round-trips into the file, it's refused when it would cut off the coast, a road, a junction or an islet, and a design with something outside it reports `outside-extent` (confirmed by the maintainer, 2027-01-01). test `extent.rs#set_extent_round_trips`, test `extent.rs#set_extent_refuses_to_cut_off_the_coast`, test `extent.rs#outside_extent_is_reported`
- [Mac] Given an edit made, when it answers, then it lists the errors left, the issues it added or fixed and the routes whose length or climbing it changed. test `validation.rs#an_edit_reports_what_it_changed`
- [Mac] Given edited JSON, when it's written, then short arrays and objects sit on a line, point lists wrap within 120 columns and longer objects take a member a line. test `design_json.rs#long_point_lists_wrap_and_objects_break_a_member_a_line`, test `design_json.rs#an_edit_rewrites_only_what_changed`
- [Mac] Given placed models, when they're moved, turned, scaled, removed, added, duplicated and locked, then each is validated, undo puts back exactly the files it changed, and undo walks design and instance edits in one line (observed). test `instances.rs#a_generated_model_moves_turns_and_undoes_exactly`, test `instances.rs#placements_are_checked_against_land_roads_and_footprints`, test `instances.rs#models_are_added_duplicated_locked_and_removed_by_hand`, test `instances.rs#design_and_instance_edits_undo_in_one_line`, test `level_edits.rs#a_baked_model_is_edited_in_the_level_files_and_undone_exactly`
- [Mac] Given a baked level beside the design, when a design edit is made, then the level tiles round it are baked again and the answer says how many (observed). test `level_edits.rs#a_design_edit_rebakes_the_tiles_round_it_keeping_the_authors_edits`
- [Mac] Given a junction, when `set-junction-piece` names a piece that fits its arms, then `roads.json` keeps it and the junction is built with it; one that doesn't fit is refused (observed). test `level_edits.rs#a_junction_piece_is_named_rebuilt_and_undone`
- [Mac] Given a test island with nothing wrong, when it's linted, then no check fails and naming no climates is a warning. test `lint.rs#a_natural_island_passes` (observed)
- [Mac] Given each map check, when a test island breaks it (a square coast, an arm on a 0.8 km neck, a 300 m spit, a lagoon behind a 300 m mouth, meadow over a quarter, jungle beside alpine, two real windows 300 m apart, an elliptical wood, a gravel dead end passing 80 m from a junction) and when it doesn't (a dyke or real square, a 900 m mouth, warm country round the jungle, windows across the island), then the check fails only for the broken one, at the place and with the fix. test `lint.rs#straight_coasts_are_found_unless_dyke_or_real`, test `lint.rs#an_arm_on_a_narrow_neck_is_an_appendage`, test `lint.rs#a_thin_spit_is_a_ribbon`, test `lint.rs#a_lagoon_needs_a_wide_mouth`, test `lint.rs#no_kind_of_country_over_a_quarter`, test `lint.rs#clashing_climates_need_a_buffer`, test `lint.rs#real_windows_keep_a_kilometre_apart`, test `lint.rs#a_smooth_round_region_is_a_blob`, test `lint.rs#gravel_makes_loops_and_keeps_clear_of_junctions` (observed)
- [Mac] Given a square test island (beach, cliffs, dunes with a real point, a dyke side), when roughen-coast runs round it, then lint finds no straight coast, the dyke's points and the real point are all still there unchanged and in order, cliffs keep a height and nothing strays more than 750 m; the same seed repeats, another differs, the rest of the ring is kept, a stretch over index 0 keeps point 0 first, and bad arguments are refused. test `shape.rs#roughen_coast_breaks_up_straight_shores_but_not_dykes_or_real_points`, test `shape.rs#roughen_coast_is_seeded_and_keeps_the_rest_of_the_ring`, test `shape.rs#roughen_coast_checks_its_arguments` (observed)
- [Mac] Given the square halved down x = 0 with a ridge across it, when grow-regions gives Tops the ground over 260 m, Highwood the rain shadow and Downs the rest, then Tops runs along the crest over high ground only, the forest lies east of the ridge in the lee of a west-south-west wind and the meadow to windward, the straight border is gone, other settings are kept and the same rules draw the same borders; empty rules, unknown keys or values, unknown or unfitting regions and locked ones are refused. test `shape.rs#grow_regions_follows_height_and_rain_shadow`, test `shape.rs#grow_regions_refuses_what_it_cannot_draw` (observed)
- [Mac] Given a crest line, when add-range builds it, then there are two spurs with branches per 1.2 km, each falling away, the crest wanders and peaks, and a line a kilometre off the crest crosses at least four more rises and falls than beside a single ridge on the same line; clashing names, bad arguments and points off the map are refused. test `relief.rs#a_range_has_spurs_and_gullies_where_a_ridge_is_a_rod`, test `relief.rs#add_range_refuses_clashes_and_bad_arguments` (observed)
- [Mac] Given the square's cliff coast, when ria-bay drowns a valley between two points with three arms, then the sea runs up it to near its head with land round it, only the points between are new (cliffs with their height), and lint finds no lagoon or ribbon; a head at sea, a mouth over 5 km, a head too near, one point for both ends and a locked point in the mouth are refused. test `shape.rs#ria_bay_drowns_a_valley_into_the_coast`, test `shape.rs#ria_bay_refuses_what_would_not_be_a_ria` (observed)
- [Mac] Given a foot line, when escarpment raises a table, then a weight-2 region at the height and a rim ridge are added, the ground a kilometre and a half in is over 100 m higher than before and as far out stays low, and re-entrants cut the outline back behind the foot. test `relief.rs#an_escarpment_raises_a_table_with_a_steep_notched_edge` (observed)
- [Mac] Given coast points locked as real, when an edit would move, remove or retype them, then it's refused naming set-lock, while points round them still move and inserting before them keeps them; freed, they edit. test `locks.rs#locked_coast_points_survive_every_edit` (observed)
- [Mac] Given a locked region, when it's set or reshaped, then it's refused; real implies locked, freeing takes both off, and an area locks every coast point inside it; set-lock needs a target and undoes. test `locks.rs#locked_regions_and_areas`, test `locks.rs#set_lock_needs_a_target_and_undoes` (observed)
- [Mac] Given the CLI, when a bend is moved, a lane added and a landmark placed, then each reply and the saved file match the frozen transcript the Swift tool wrote. test `transcript.rs#the_tool_answers_as_swift_did`
- [Mac] Given the CLI, when edits are undone and redone in later runs, tried as a dry run, given as JSON or key=value, or fail, then the file and exit code follow. test `transcript.rs#the_tool_answers_as_swift_did`
- [Mac] Given a route through Summit Isle's gates, when its profile is asked for, then it follows the route as the world builds it, onto the climb's island and back, the gates its only jumps. test `validation.rs#a_profile_follows_a_route_through_summit_isles_gates` (observed)
- [Mac] Given the CLI's queries, when routes, a road, a profile and a render are asked for, then each answers, the render as a PNG. test `transcript.rs#the_tool_answers_as_swift_did`
- [Mac] Given a model file, when it's read, then its triangles, vertices, box as its nodes place it, textures' sizes and animations are found, and a file that isn't glTF is refused. test `assets.rs#a_model_file_is_read_for_counts_bounds_and_textures`
- [Mac] Given model files beside each other, when they're listed, then `_mid` and `_far` files are levels, other suffixes variants, the sidecar names it and what it replaces, and generated files fall into their categories. test `assets.rs#files_gather_their_levels_variants_and_sidecar`, test `assets.rs#generated_files_fall_into_their_categories`
- [Mac] Given a model over its budget, with big or odd textures, without a far level, at the wrong scale or off its pivot, when it's checked, then each is named; trees may sink and boats float. test `assets.rs#checks_flag_budgets_textures_and_missing_levels`, test `assets.rs#checks_flag_scale_and_pivot`
- [Mac] Given the world's generated files, when they're checked, then none has an error: the ferry, swan and duck float, the flying bird hangs about its body and the runner has no findings (observed). test `assets.rs#the_generated_files_pass_their_checks`
- [Mac] Given a still of a model centred on its origin, when it's drawn on grass, then the grass stands under its lowest point, and models standing on their pivot keep it at the pivot (observed). test `stage.rs#the_ground_drops_under_a_model_centred_on_its_origin`
- [Mac] Given a still asked for, when the stage dresses a model file, then trees and life files name the kind and variant the world places. test `stage.rs#tree_files_name_the_kind_and_variant_the_world_places`, test `stage.rs#life_files_name_the_kind_and_variant_the_world_places`; the stills themselves checked by eye
- [Mac] Given the CLI and MCP, when assets are listed, shown and checked, then they answer, a failing check exits 3 and MCP lists the four asset tools. test `transcript.rs#the_tool_answers_as_swift_did`
- [Mac] Given the MCP server, when an agent initializes, lists the tools and calls edits, queries, render and undo, then each answers, errors come back as tool errors, and the edits are saved in the file. test `transcript.rs#the_tool_answers_as_swift_did`

## Interactions

Status: observed

- [Mac] Given an agent or person, when they drive the island, then it's through the CLI or MCP commands, or the [Island editor app](island-editor-app.md)'s page posting the same commands (observed). test `transcript.rs#the_tool_answers_as_swift_did`, test `serve.rs#commands_answer_as_the_cli_does`

## Platform notes

Status: observed

- **iPhone:** no editor; the iPhone reads the island the editor saves.
- **Web:** a developer tool on the Mac; the Rust tool serves the [Island editor app](island-editor-app.md) to a browser on the same Mac, not from Zephyr for web.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Leads | model, CLI, MCP, asset commands and `serve` built in the Rust `island` crate; the Swift tool was deleted on 2026-12-30, its transcript frozen as the Rust test's fixture (help and MCP's tool list updated for the placed models' commands, 2026-12-30; set-extent, add-sector, remove-sector, `sectors`, the tunnel commands and the 22% wall wording are newer than the transcript and left out of the comparison, 2027-01-01; Heuvelland's `sunken`, `style` and `contours` too, and its design and route library changes re-recorded into the transcript's replies from the Rust tool with `ISLAND_REWRITE_TRANSCRIPT=1`, 2027-01-02, observed; so are lint and its exit code and the map edits, 2027-01-02) |
| iPhone | Not applicable | a Mac developer tool |
| iPad | Not applicable | a Mac developer tool |
| Web | Not applicable | a Mac developer tool; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

- The asset budgets are conventions from today's models; should they come from a frame-time budget once 112's files land? Owner: the maintainer.

## Implementations

- Model: `ride-engine/crates/island/src/editor.rs`, `ride-engine/crates/island/src/edit.rs`, `ride-engine/crates/island/src/edit_args.rs`, `ride-engine/crates/island/src/apply.rs`, `ride-engine/crates/island/src/apply_more.rs`, `ride-engine/crates/island/src/lookup.rs`, `ride-engine/crates/island/src/commands.rs`, `ride-engine/crates/island/src/command_table.rs`, `ride-engine/crates/island/src/validation.rs`, `ride-engine/crates/island/src/validation_more.rs`, `ride-engine/crates/island/src/preview.rs`, `ride-engine/crates/island/src/queries.rs`, `ride-engine/crates/island/src/json.rs`, `ride-engine/crates/island/src/climates.rs`
- CLI and MCP: `ride-engine/crates/island/src/cli.rs`, `ride-engine/crates/island/src/tool.rs`, `ride-engine/crates/island/src/mcp.rs`, `ride-engine/crates/island/src/render.rs`, `ride-engine/crates/island/src/main.rs`, `scripts/zephyr-island`
- Assets: `ride-engine/crates/island/src/assets/glb.rs`, `ride-engine/crates/island/src/assets/catalog.rs`, `ride-engine/crates/island/src/assets/checks.rs`, `ride-engine/crates/island/src/assets/snapshot.rs`, `ride-engine/crates/island/src/assets/mod.rs`, `ride-engine/crates/viewer/src/stage.rs`
- Placed models: `ride-engine/crates/island/src/instances/mod.rs`, `ride-engine/crates/island/src/instances/commands.rs`, `ride-engine/crates/island/src/instances/store.rs`, `ride-engine/crates/island/src/instances/level.rs`, `ride-engine/crates/island/src/instances/junctions.rs`, `ride-engine/crates/island/src/rebake.rs`
- Rivers: `ride-engine/crates/island/src/river_edit.rs`, `ride-engine/crates/island/src/river_apply.rs`, `ride-engine/crates/island/src/river_checks.rs`, `ride-engine/crates/island/src/river_queries.rs`, fixtures `ride-engine/tests/fixtures/raised-canal.json` and `ride-engine/tests/fixtures/valley-river.json`, tests `ride-engine/crates/island/tests/rivers.rs`
- Locks and map edits: `ride-engine/crates/island/src/map_edit.rs`, `ride-engine/crates/island/src/map_apply.rs`, `ride-engine/crates/island/src/map_roughen.rs`, `ride-engine/crates/island/src/map_grow.rs`, `ride-engine/crates/island/src/map_trace.rs`, `ride-engine/crates/island/src/map_relief.rs`, `ride-engine/crates/island/src/map_ria.rs`, tests `ride-engine/crates/island/tests/relief.rs`, tests `ride-engine/crates/island/tests/shape.rs`, `ride-engine/crates/island/src/locks.rs`, the check in `ride-engine/crates/island/src/editor.rs`, tests `ride-engine/crates/island/tests/locks.rs`
- Map checks: `ride-engine/crates/island/src/lint/mod.rs`, `ride-engine/crates/island/src/lint/raster.rs`, `ride-engine/crates/island/src/lint/outline.rs`, `ride-engine/crates/island/src/lint/regions.rs`, `ride-engine/crates/island/src/lint/network.rs`, `ride-engine/crates/island/src/locks.rs`, tests `ride-engine/crates/island/tests/lint.rs` (test islands in `ride-engine/crates/island/tests/maps/mod.rs`)
- Tests: `ride-engine/crates/island/tests/instances.rs`, `ride-engine/crates/island/tests/level_edits.rs`, `ride-engine/crates/island/tests/editor.rs`, `ride-engine/crates/island/tests/climates.rs`, `ride-engine/crates/island/tests/validation.rs`, `ride-engine/crates/island/tests/islets.rs`, `ride-engine/crates/island/tests/design_json.rs`, `ride-engine/crates/island/tests/assets.rs`, `ride-engine/crates/island/tests/transcript.rs` (replays `ride-engine/tests/golden/island/`, frozen from the Swift tool)
