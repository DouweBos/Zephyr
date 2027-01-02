# Aeolia climates

Each of Aeolia's regions has a climate: its own palette, light, weather, plants and sound, blended across region borders as the rider moves. It's phase 6 of the Aeolia redesign: the island stops being one temperate place and becomes many ([Aeolia world design](aeolia-world-design.md)).

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Aeolia world design](aeolia-world-design.md), [Zephyr World](zephyr-world.md), [Island level](island-level.md)<br>
**Used by:** [Island editor](island-editor.md), [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: confirmed by the maintainer, 2027-01-01

### A region's climate

- A region keeps its **biome** (its land use: polder parcels, dunes, marsh, fields, heath, vineyard rows, forest, alpine) and gains a **climate** (the place it's in: wet Dutch lowland, the Alps, a Riviera, a volcano). The biome says what the ground is used for; the climate says what it looks, feels and sounds like. (confirmed by the maintainer, 2027-01-01)
- A region without a climate is **temperate**: today's look, drawn exactly as before. The shipped island is all temperate until the reshape (phase 5) assigns the new world's climates. (confirmed by the maintainer, 2027-01-01)
- Climates are data. The engine ships a library of profiles, and the design may add its own or override one by name under `climates`. (confirmed by the maintainer, 2027-01-01)

### A climate profile

Each profile holds (observed):

| Part | What it sets |
| --- | --- |
| Ground | grass, dry grass, bare soil, rock and sand colours; aridity (how much bare ground shows between the grass); outcrops (how much open ground is bare rock: limestone pavement, lava fields); stand (how far its woods close into stands with their crowns touching, as a pineta's); the snowline, or none |
| Plants | the tree species for broadleaf, conifer and shrub spots, from the world's tree models; an empty list grows none of that kind, no list keeps the temperate pick |
| Sky and air | fog added to the forecast's, or a fog bank lying below a height and clearing above it; haze and clouds against the forecast's; the sun's strength |
| Weather | rain against the forecast's (a desert's stays dry), drizzle whenever it's cloudy (the fjord), heat shimmer over hot ground, wind gusts |
| Grade | warmth, saturation and contrast over the picture, on top of the art direction's grade |
| Sound | the ambient bed's birds, city, insects, frogs, water and wind, each 0 to 1, for the app's soundscape |
| Border | how far either side of a region's edge it blends into its neighbours, metres (700 by default, as the ground does) |

### The library

The art direction's base stays everywhere: slightly saturated, teal-leaning water, calm ([Zephyr World](zephyr-world.md#art-direction)). (confirmed by the maintainer, 2027-01-01) The profiles (observed):

| Climate | Ground | Plants | Sky, weather and sound |
| --- | --- | --- | --- |
| temperate | today's palette | today's species by habitat | the forecast as it comes |
| lowland (Dutch polders, dunes, kwelder) | a fresher, bluer green on dark peat, pale sand | today's species | more cloud, morning fog, drizzle under cloud, gusty; reeds, coots and wind |
| limburg (the marl hills) | a warm green on yellow loess, cream marl rock | today's species | mild, a little haze; birdsong |
| tallforest (temperate rainforest) | a deep blue-green on dark humus, moss-grey rock | conifers only | fog, drizzle, a dim sun, no gusts; drip and birdsong |
| alpine (the Divide) | a yellow-green turf, grey granite, snow from 1,150 m | spruce, fir and pine | thin clear air, a strong sun, a cool grade, gusts; wind and the odd bird |
| fjord (fjord and glacier) | a cool green, dark gneiss, snow from 850 m | spruce and birch | cloud, fog and drizzle, a weak sun, a cool muted grade; water and gulls |
| lakes (the Italian lakes) | a warm green, pale limestone | olive, lime, cypress | soft warm haze, calm, a warm grade; birds and water |
| canyon (red rock and the Pan) | khaki scrub on red sand, red sandstone, no snow | no trees, scrub only | clear and dry, rain mostly held off, a hard sun, heat shimmer, gusts; silence, the odd insect |
| mediterranean (the Riviera, the Argolid) | summer-dry straw grass in tussocks with stones in it, terra rossa (red-brown earth) between, grey limestone outcrops, pale sand on the beaches, no snow; its pinewoods close into stands | olive, stone pine, cypress, maquis | less cloud and rain, a strong sun, summer haze, a warm grade; cicadas |
| volcanic (Fire Mountain) | sparse hardy grass on rust-red cinder, black lava fields, black sand, no snow | pines (Scots pine until the Canary pine's model exists), sparse maquis scrub, nothing on the lava | haze (vog), a hard sun, shimmer on the cinder; wind |
| jungle (the Jungle Coast) | a deep lush green on red-brown earth, mossy basalt, no snow | today's broadleaf until the jungle's models exist | steam and fog, showers under cloud, humid haze, a warm wet grade; frogs, insects and birds |
| atlantic (Cork's coast) | a saturated wet green on dark earth, grey stone, no snow | today's species | soft drizzle under cloud, a soft sun, gusts off the sea; a saturated, cool grade; birds, sea and wind |
| coastfog (San Francisco's bay) | golden dry grass hills, tan rock, no snow | oak, pine, cypress | advection fog banks lying low (below about 280 m) and clearing higher up, otherwise clear; cool sea air; birds, sea and wind |
| aegean (Athens, Nafplio) | sparse pale straw grass over a paler, rosier terra rossa than the Riviera's, whiter limestone and marble showing, pale sand, no snow | olive, cypress, maquis | almost cloudless and dry, a hard bright sun, crisp air (less haze than the Riviera's), shimmer, high contrast; cicadas |
| urban (New York's riverside) | a tired park green, concrete grey, no snow | limes in streets and parks, no conifers | street-level haze, a slightly dimmed sun, calm, a muted grade; the city's hum, the river |

### The climates' trees

Modelled for the climates from the real trees' traits (observed), drawn only where a climate names them; today's trees keep their places and picks:

| Model | The real tree | Drawn as |
| --- | --- | --- |
| olive_0, olive_1 | an olive (as old grove trees grow in Puglia, Andalusia and the Peloponnese): a short, thick bole, twisted and often split into two or three stems, grey bark; a rounded, irregular, airy crown wider than tall (5–7 m), pruned to an open vase; narrow leaves, dark grey-green above and silvery below, so the crown reads silver-grey-green and shimmers | two or three leaning, twisting stems from one flared foot in grey bark; an open-centred crown of small, separate masses with sky between; the `olive` leaves: narrow, in opposite pairs, two in five turned silver; a grey-green leaf colour of its own |
| cypress_0 | an Italian cypress: a narrow, dense, near-black green flame 15–20 m tall and 2–3 m wide, widest low down, drawn to a sharp point, its outline smooth | a flame-profiled column of close scale-leaf clumps with a long, fine tip, darker than any other tree |
| stone_pine_0, stone_pine_1 | a stone pine (Pinus pinea, as on the Roman pines and the Tuscan coast): a stout bole of grey-brown plates with muted orange in the cracks between, 0.5–1 m across at the foot, forking at half to two-thirds of its 10–20 m into a few thick upswept limbs under a broad, dense dome of dark-green needle tufts 0.7–1.2 times as wide as the tree is tall and a third to half as deep, its underside flat, no sky through its middle; in pinetas they stand close, crowns touching | a stout grey-brown bole, orange only in its plate cracks, forking about halfway into a few thick rising limbs under a dense, domed parasol about as wide as the tree is tall and about 0.4 as deep, a closed disc from above; two models for heights from 10 to 20 m; the `needles` leaves: brush tufts of long paired needles, dark at the base, lighter at the tips |
| maquis_0 | maquis and garrigue (mastic, kermes oak, myrtle): low, dense, rounded evergreen cushions 1–2 m tall of small dark leaves, in clumps with bare ground between | a low cushion of close small-leaf masses down to the ground, dark green |

The climates' leaf pictures are drawn by `world/tools/make_climate_foliage.py`, not photographed: each gathers its leaves into sprigs dense enough to hold their shape as the picture shrinks with distance. Each species has its own leaf colour; today's trees share one green. (observed)

### How it's drawn

- **The ground** repaints its grass, dry grass, bare soil, rock, sand and snowline in the climate's colours wherever a climate other than temperate holds, and blends smoothly across borders: no seam on the ground. Temperate ground is drawn with no climate at all, so it doesn't change by a bit. (confirmed by the maintainer, 2027-01-01) The biome's own bare earth (vineyard soil, ploughed fields) stays earth, in the climate's soil colour at its own lightness; green ground takes the climate's grass (observed).
- **Outcrops** open in patches a hundred metres to half a kilometre across on open ground, their edges broken up, in the climate's rock colour with slabs and cracks of their own: pale limestone in the Mediterranean, black lava fields on the volcano. The patches are baked with the climate, so grass and trees keep off the same rock the ground shows. (observed)
- **Grass tufts** take the climate's grass in the same blend, thin out by its aridity, grow none on its bare rock, and a dry climate's verges carry few flowers; the grass creeping over the road's edge takes the climate's grass too.
- **Dry grass** grows in streaky tussocks with shadow between and stones lying in it, by the climate's aridity, so it never reads as flat sand; a bright green (a kept verge) takes the climate's grass only a little lighter. (observed)
- **Bare ground** shows through the grass in fine patches, more of it the drier the climate and the steeper the ground: the climate's soil (terra rossa in the dry climates) on the flatter ground, its rock on the steeper, speckled with grass and softened far off, so it reads as earth showing through rather than painted blobs. (observed)
- **Woods** close into stands by the climate's `stand`: where there are woods at all they fill in, so a pineta's crowns touch; open ground and the odd tree stay as they are. (observed)
- **Vines, hedges and scrub** darken to a dull olive by the climate's share and aridity, so a dry summer's vine rows read dark over the earth from the road and from above; temperate leaves stay as they are. (observed)
- **Trees** pick their species from the climate at their foot; across a border each tree rolls which side it belongs to, so woods mix rather than stop at a line. (observed)
- **The sky, light and weather** follow the climates round the camera: the forecast's weather, shifted by each climate near the camera by its share there, eased over a few seconds so light never jumps; a jump of the camera (a new route, a portal) takes the new place's air at once. (confirmed by the maintainer, 2027-01-01)
- **The grade** (warmth, saturation, contrast) and **heat shimmer** (a wavering of the far ground in hot, clear daylight) follow the same blend.
- **The climb islands** keep their own look; climates are Aeolia's. (observed)
- **The level** carries the climates: `climate.bin` holds the ground palette and which climates hold where, with the profiles used, baked only when the design uses a climate other than temperate ([Island level](island-level.md)). (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| All temperate (today's island) | today's look, unchanged; no climate picture is baked |
| Inside one climate | its palette, plants, air, grade and shimmer |
| At a border | both climates blended by distance over the border's width, on the ground and in the air |
| Crossing a border on a ride | the air eases to the new climate over a few seconds; the ground has already blended |
| Forecast weather | the forecast stays the base; a climate shifts it (a desert holds most rain off, the fjord drizzles under any cloud) |
| A climate with unbuilt species | its species list names only built models; the rest grow today's trees |

## Rules

Status: observed

- [Mac] Given the shipped design, when its climates are read, then every region is temperate and no climate picture is painted, so the ground, scenery and goldens stay as they were. test `climates.rs#a_temperate_island_paints_no_climate_picture`, test `climate_tests.rs#regions_without_a_climate_are_temperate`
- [Mac] Given the engine's library, when it's read, then it has temperate, the ten climates of the new world and the four from the maintainer's places (atlantic, coastfog, aegean, urban), each valid. test `climate_tests.rs#the_library_holds_every_climate_of_the_new_world`
- [Mac] Given a design's own `climates`, when it's decoded, then a profile of the same name overrides the library's and a new name adds one. test `climate_tests.rs#a_design_overrides_and_adds_climates`
- [Mac] Given two regions of different climates, when the weights are read across their border, then they sum to one everywhere and change smoothly over the border's width on either side. test `climate_tests.rs#climates_blend_smoothly_across_a_border`
- [Mac] Given a region in a climate, when the land cover is painted, then its texels carry the climate's palette and full share inside, and the share fades to nothing over the border into temperate ground. test `climates.rs#a_climate_paints_its_palette_and_fades_at_its_border`
- [Mac] Given a climate picture, when it's baked and read back, then it's the same picture and profiles. test `climate.rs#a_climate_picture_round_trips`
- [Mac] Given a climate picture, when it goes over the link to the renderer, then it arrives whole, and a land cover without one still reads. test `climates.rs#the_climate_goes_over_the_link_whole`
- [Mac] Given the camera in a climate, when the air is worked out, then the forecast is shifted by the climate's share round the camera, temperate leaves it untouched, and the light eases toward a new climate instead of jumping, unless the camera jumps. test `climate_tests.rs#temperate_leaves_the_atmosphere_as_it_came`, test `climate_tests.rs#the_air_eases_toward_the_climate_round_the_camera`
- [Mac] Given a desert and a fjord, when it rains or clouds over in the forecast, then the desert stays mostly dry and the fjord drizzles. test `climate_tests.rs#weather_leans_the_way_the_climate_does`
- [Mac] Given a fog bank climate (the fog coast), when the camera rises through it, then the fog is thick below its top and gone above it. test `climate_tests.rs#a_fog_bank_lies_low_and_clears_higher_up`
- [Mac] Given a tree in a climate with its own species, when its species is picked, then it's one of the climate's; a climate with no broadleaf grows its conifers there and the other way round, one with no shrubs grows none, a model not built yet leaves today's tree, and temperate picks as before. test `climate_tests.rs#a_climate_picks_its_own_species`
- [Mac] Given a climate with outcrops, when it's painted, then its bare rock lies in patches (not speckle) covering more ground the higher its share, none without, and the rock plane carries them. test `climates.rs#outcrops_are_baked_as_patches_where_a_climate_has_them`
- [Mac] Given a climate whose woods close into stands, when the woods are worked out, then every wood fills in and open ground stays open. test `climates.rs#a_climates_woods_close_into_stands`
- [Mac] Given a tree on a climate's bare rock, when its species is picked, then nothing grows there, and the climate's own trees grow off it. test `climate_tests.rs#nothing_grows_on_a_climates_bare_rock`
- [Mac] Given the island tool, when a region's climate is set, then only its lines change, temperate writes none, and an unknown climate is refused. test `climates.rs#a_regions_climate_is_set_in_its_own_line_and_temperate_writes_none`
- [Mac] Given the island tool, when a climate is made, changed or removed, then it's validated (ranges, hex colours), temperate can't be changed, and one in use can't be removed. test `climates.rs#a_design_climate_is_made_changed_and_removed`
- [Mac] Given a design, when it's validated, then an unknown or invalid climate, or an overridden temperate, is an error, and a species with no model a warning. test `climates.rs#climates_are_listed_shown_and_validated`
- [Mac] Given the temperate island, when the gallery and world snapshots are drawn, then they match the stored ones. no coverage: `ride-engine/tools/gallery-snapshots.sh` and `WorldSnapshotTests` are run by hand, not in `cargo test`

## Interactions

Status: observed

Not applicable: climates have no controls of their own; riders meet them by riding, and designers set them through the [Island editor](island-editor.md) (`set-region climate=…`, `set-climate`, `show-climate`, `list climates`).

## Platform notes

Status: observed

- **iPhone and iPad:** ride through the same engine, so the same climates. The companion's map doesn't show them.
- **Web:** Zephyr Ride on the web draws with the same renderer, so the same climates.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Leads | Built 2027-01-01 (phase 6's system): profiles, the blend, the ground, grass, trees, air, grade and shimmer, the bake and the editor. The sound bed is carried but the app's soundscape doesn't read it yet |
| iPhone | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)) |
| iPad | Matches | As the iPhone |
| Web | Matches | The web ride uses the same renderer (observed in `npm run build:ride`) |

## Open questions

- How sharply should each border blend? The rain shadow over the Divide should be quick, the dunes into the polder gradual: each profile's border width is a first guess until the reshape puts them side by side (awaits confirmation).
- Water tint per climate (a glacier lake's milky turquoise, a Riviera's clear blue) waits for the rivers' water work (phase 2) to settle the water shader (awaits confirmation).
- The app's soundscape should read the climate's ambient bed at the rider (`Soundscape`'s `Ambience`): a Swift change through the FFI, not built yet (awaits confirmation).
- The Canary pine can now take the stone pine's needle tufts; its model (a tall, narrow, irregular crown of long drooping needle tufts on a straight bole) is still to make, and the volcano grows the Scots pine until then (awaits confirmation).
- Terraces and dry stone walls belong to the Argolid's land, not its palette: they're level work (terraced slopes, walls along the lanes and round the groves) for that region's design pass (awaits confirmation).
- The jungle's palms, tree ferns and canopy trees, the canyon's juniper and sage, and the alpine larch and dwarf pine are still to model, in phases 8–10 (awaits confirmation).

## Implementations

- Profiles and the blend: `ride-engine/crates/world/src/climate.rs`, `ride-engine/crates/world/src/climates.json`
- Bake and link: `ride-engine/crates/meshes/src/climate_picture.rs`, `ride-engine/crates/level/src/climate.rs`, `ride-engine/crates/zwl/src/lib.rs`
- Renderer: `ride-engine/crates/render/src/climate.rs`, `ride-engine/crates/render/src/shaders/terrain.wgsl`, `ride-engine/crates/render/src/shaders/post.wgsl`, `ride-engine/crates/render/src/dressing/trees.rs`
- Editor: `ride-engine/crates/island/src/climates.rs`
- Species: `world/tools/make_trees.py`, `world/tools/make_climate_foliage.py`
