# Tunnels

Real road tunnels through Aeolia's hills: a stretch of road marked as a tunnel runs under the ground rather than through a cutting, the hill left standing over it, with a portal at each end in a rock face or a masonry headwall, a lined bore lit by its own lamps, and the ride's light, cameras, culling, map, profile and sound following the rider in and out. Phase 7 of the Aeolia redesign; the corniches, lake roads, fjord shores and Glacier Pass are built on it.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Aeolia world design](aeolia-world-design.md), [Island editor](island-editor.md), [Island level](island-level.md), [Modelled scenery](modelled-scenery.md), [Ride engine](ride-engine.md)<br>
**Used by:** [Aeolia world design](aeolia-world-design.md), [Zephyr World](zephyr-world.md), [Zephyr Ride](zephyr-ride.md)

### The decision

Decided by the maintainer on 2027-01-01: build real tunnels (decision 7 of the Aeolia redesign), as their own engine phase before the regions that need them. It re-decides "a tunnel through the heightfield ground isn't possible, so the gallery stands in for one": the Col du Vent's avalanche gallery stays as a gallery. (confirmed by the maintainer, 2027-01-01)

## Anatomy

Status: observed

### In the design

- A road carries its tunnels (`tunnels`, beside `sectors`): each a stretch from and to a share of the road from its `from` end, its style (`rock` or `masonry`) and an optional name, written `[from, to, style, name]`. A road may hold several; they never overlap. (confirmed by the maintainer, 2027-01-01 that tunnels are a stretch on a road)
- **The road under the hill:** inside a tunnel the road's height doesn't follow the ground over it; it runs on from the ground at its portals, under the road's grade cap and smoothing as everywhere else, so a road through a headland stays near the level it arrives at.
- **The ground stays:** the hill over a tunnel keeps its own height, the road neither cutting it down nor pulling it to the road's height. Outside the portals the road comes in through a cutting that narrows over its last 30 m to a steep-sided notch just wider than the portal's headwall, so the headwall stands across it with its wings against the notch's walls.
- **The bore:** 6.5 m from the road to the crown, its clear width the road's paving and shoulder plus a metre a side, the walls 0.6 m thick.
- The sim rides a tunnel as any road: riders follow the route's line and heights, so nothing in the ride's physics changes.

### In the world

1. **Portals**, one at each end, facing out along the road, a little outside the point where the tunnel starts so no ground shows between the headwall and the cutting:
   - **Rock:** a shotcrete collar ring round the opening standing proud of a faceted rock face, cut back in a bench with a crown of rock above it, low sloped concrete wing walls each side and a drip lip over the arch, as the Alpine and Norwegian road tunnels cut since the 1970s are.
   - **Masonry:** an ashlar headwall with a voussoir arch, a keystone, a string course and a parapet, wing walls stepping down in three courses, as the 19th- and early 20th-century corniche and pass tunnels are.
   - **Fitted to the hill:** a portal's face stands 9 m high (masonry) or as high as the hill above it between 9 and 14 m (rock, its crown stretched to meet it), and the ground over the portal meets the face's top: cut down where the hill is higher, built up into a mound behind it where the hill is lower, easing back to the hill within 15 m behind the face and 3 m outside its sides. The cutting's notch runs on into the face's first metre and the ground climbs to the face's top inside its body (1 to 2.5 m behind it), so nothing leans out in front of the face.
2. **Lining:** the bore in short pieces bent round the road's curve, a kerbed walkway each side, a slab under the road so nothing shows beneath it, and a rough outer shell where the hill over it is thin:
   - **Rock:** light jointed wall panels 1.25 m wide over a dark plinth up to 3 m, grey shotcrete above, stained by seepage and soot towards the crown; an SOS niche with a lit blue sign and an orange cabinet every 150 m, past the first 20 m.
   - **Masonry:** coursed stone in 0.34 m courses of 30–60 cm blocks, buff and grey with the odd rusty one, dark mortar joints, soot at the crown and damp and moss at the foot; a refuge niche every 50 m; past the first 40 m from each portal the vault goes bare, the stone walls carrying a rough cut-rock vault.
3. **Lamps:** a line of fittings along the crown's shoulder every 12 m, white LED in rock tunnels and sodium amber in masonry ones, and twice as close over the first 40 m in from each portal (the entrance zone).
4. **The ground holed:** the near ground (the 2 m and 4 m tiles) leaves out its triangles over the bore only across each portal's face, where the ground steps from the road up to the face's top, so the opening is open; the lining and the headwall close what's left. Farther tiles draw the hill whole.
6. **Rock:** the tunnel's rock, the cuttings' walls and the ground's cliffs share one rock, projected from all three sides so it never stretches on a steep face.
5. **No roadside furniture** inside: no snow poles, parapets, walls, hedges, lamp posts, kilometre stones or banners; the trees and scatter over the hill stand on the hill.

### Light

- **Inside, the sun and the sky go:** a surface in the bore gets the daylight that reaches in at the portals, falling from full at the portal to nothing over about 30 m for the sky's fill and 8 m for the sun, and the lamps' light beside it, a pool under each fitting and a glint in the glossy panels, each fitting.
- **Exposure follows the eye** going in and coming out: it opens up towards the lamps' level over about 1.5 s riding in and closes down over about 0.6 s riding out, as eyes adapt (eased from where the camera is, not from the picture, so it never pumps).
- The daylight reaching in is the sky's at that hour and weather; at night the lamps are all there is.

### Culling

- **Occlusion while inside:** with the camera in a tunnel, only what can be seen through the portals is drawn besides the bore: the scenery, ground, grass, woods, life and shadow casters outside go unless they lie in the view through a portal on screen. Deep in a tunnel with neither portal in view, the sun's shadow passes are skipped.
- **Streaming:** the tiles stream along the road as everywhere, ahead of the rider through the hill.

### Cameras

- **Chase, first person:** ride through as anywhere; the chase camera stays under the crown and within the walls.
- **High, side, roadside and drone:** come down to the chase camera inside a tunnel and over its portal approaches (the last 20 m), and go back out after it.
- **Out of the exit:** the chase keeps the tunnel's rules until it trails clear of the exit's face (the face's 3 m, the chase's 4.4 m and 3 m more past the end), so it never climbs the hill over the portal.

### Map, profile and sound

- **The minimap** draws a tunnel as a dashed stretch of its road.
- **The profile** shades a tunnel's stretch under the road ahead, beside the surface strip.
- **Sound:** inside, the ride's sound gets a tunnel's reverb and the country's ambience falls away, easing in and out at the portals.

### In the island tool

- `add-tunnel road from to style [name]` (metres along the road from its `from` end), `set-tunnel road index [from] [to] [style] [name]`, `remove-tunnel road index`: each saves only the road's `tunnels` line, undoable.
- `show-road` lists a road's tunnels with their length, grade and least cover; `profile` marks tunnel stretches; `render` draws a tunnel's stretch dashed.

### Validation

| Code | Severity | When |
| ---- | -------- | ---- |
| `tunnel-off-road` | error | a stretch outside its road, or ending before it starts |
| `tunnels-overlap` | error | two of a road's tunnels overlap |
| `tunnel-too-short` | error | shorter than 30 m: a cover that short is an underpass |
| `tunnel-at-junction` | error | a portal within 40 m of the road's ends, where the junction's piece and the portal's cutting would meet |
| `tunnel-on-bridge` | error | a tunnel over a bridge or on a deck |
| `tunnel-in-town` | error | a tunnel through a town's stretch |
| `tunnel-roof-exposed` | error | the ground lower than the lining's top anywhere past the first and last 15 m |
| `tunnel-cover-thin` | warning | less than 3 m of ground over the lining anywhere past the first and last 15 m |
| `tunnel-portal-in-open` | warning | less than 4 m of hill over the road at a portal: the headwall would stand in the open |
| `tunnel-too-steep` | error over 7%, warning over 5% | the road's grade in the tunnel (convention: EU Directive 2004/54/EC, Annex I 2.2, keeps new tunnels at 5% where the ground allows) |
| `tunnel-bend-too-tight` | warning | a bend in the tunnel tighter than 80 m, or a hairpin |

### In the level

- `roads.json` keeps each road's tunnels in metres from its `from` end (start, end, style, name), as it keeps its bridges; the bake writes the ground over them as the world builds it. The near ground's holes follow from the tunnels when the tiles are built, so the level holds no picture of them.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Approaching | the cutting narrowing to the portal, the opening dark with the entrance lamps in it |
| At the portal | the headwall across the notch, the light falling off into the bore |
| Inside | the lined bore under its lamps, exposure opened up; only the view through the portals drawn of the world outside |
| Exiting | the far portal bright, exposure closing down over the last metres and past the portal |
| Night | the lamps and riders' lights only, inside and out |
| Editing | the tunnel listed on its road with its length, grade and cover; its problems named |

## Rules

Status: observed

- [Mac] [iPhone] [iPad] Given a road with a tunnel, when the ground is built, then the hill over the tunnel keeps its own height while the road runs under it below the lining's top. test `tunnels.rs#a_tunnel_keeps_the_hill_over_its_road`
- [Mac] [iPhone] [iPad] Given a road with a tunnel through a hill, when its heights are built, then the road runs on from the ground at its portals under its grade cap rather than over the hill. test `tunnels.rs#a_tunnels_road_runs_under_the_hill_from_its_portals`
- [Mac] [iPhone] [iPad] Given a tunnel's portals, when the ground is built, then the cutting narrows to a notch within the headwall's wings over the last 30 m. test `tunnels.rs#the_cutting_narrows_to_a_notch_at_each_portal`
- [Mac] [iPhone] [iPad] Given a route through a tunnel, when it's built, then it knows where the tunnel starts and ends in route metres, either way round. test `tunnels.rs#a_route_knows_where_its_tunnels_are`
- [Mac] [iPhone] [iPad] Given a tunnel, when its near tiles are built, then the ground over the bore is holed only across the portals' faces and whole everywhere else. test `tunnels.rs#the_ground_is_holed_only_at_the_portals`
- [Mac] [iPhone] [iPad] Given a tunnel, when its near tiles are built, then it has a portal of its style at each end facing out (a rock one with its crown reaching the face's top), lining pieces end to end along it with an SOS niche every 150 m in rock, and lamps along its crown, closer over the entrance zones. test `tunnels.rs#a_tunnel_is_lined_lit_and_framed_by_its_portals`
- [Mac] [iPhone] [iPad] Given a tunnel's portals, when the ground is built, then it meets each face's top over the portal, cut down or built up, the notch running on into the face's first metre, and keeps the hill's own height away from it. test `tunnels.rs#the_ground_meets_each_portal_faces_top`
- [Mac] [iPhone] [iPad] Given an old masonry tunnel, when its near tiles are built, then it is lined in stone at its ends with refuges every 50 m and a bare rock vault between. test `tunnels.rs#an_old_bore_is_lined_at_its_ends_with_refuges_and_bare_rock_between`
- [Mac] [iPhone] [iPad] Given a tunnel on a pass road, when its scenery is built, then no snow pole, parapet, wall, lamp post or marker stands in it. test `tunnels.rs#no_roadside_scenery_stands_in_a_tunnel`
- [Mac] [iPhone] [iPad] Given the portal, lining and lamp files, when they're checked, then each has its levels and stays in its category's budget. test `assets.rs#the_tunnel_models_pass_their_checks`
- [Mac] [iPhone] [iPad] Given the camera near a tunnel, when the light is gathered, then the bore's segments and lamps near it are handed to the shaders, the daylight falls from the portal inward and the lamps are closer at the entrances. test `tunnel_light.rs#daylight_falls_off_into_the_bore_and_the_lamps_take_over`
- [Mac] [iPhone] [iPad] Given a ride into and out of a tunnel, when exposure adapts, then it eases up going in and down coming out, faster out, with no overshoot frame to frame. test `tunnel_light.rs#exposure_eases_in_slowly_and_out_quickly_without_pumping`
- [Mac] [iPhone] [iPad] Given the camera deep in a tunnel, when the frame is culled, then the world outside is cut to the view through a portal on screen, and to nothing with no portal in view. test `tunnel_light.rs#the_world_outside_is_culled_to_the_portals_in_view`
- [Mac] [iPhone] [iPad] Given the chase camera in a tunnel, when it's placed, then it stays under the crown and within the walls. test `camera_tests.rs#the_chase_camera_stays_under_a_tunnels_roof`
- [Mac] [iPhone] [iPad] Given the chase camera riding out of a tunnel, when it passes the exit's face, then it stays near the rider's height without a jump. test `camera_tests.rs#the_chase_rides_out_of_a_tunnel_without_a_jump`
- [Mac] [iPhone] [iPad] Given the drone, high, side or roadside camera, when the rider is in a tunnel, then it comes down to the chase camera, and goes back out after. test `camera_tests.rs#outside_cameras_come_down_to_the_chase_in_a_tunnel`
- [Mac] [iPhone] [iPad] Given the minimap, when it's drawn, then a tunnel's stretch comes as its own line for the map to dash. test `tunnels.rs#the_minimap_has_a_line_for_each_tunnel`
- [Mac] [iPhone] [iPad] Given a route with a tunnel, when the profile ahead shows it, then its stretch is shaded under the road and its roof dashed over it. preview `Profile through a tunnel`
- [Mac] [iPhone] [iPad] Given the rider in a tunnel, when the ride's sound plays, then its reverb rises and the country's ambience and the rain fall away, easing over 20 m outside to 30 m inside each portal. test `SoundscapeTests.swift#aTunnelAddsReverbAndQuietsTheCountry`
- [Mac] [iPhone] [iPad] Given a route from the engine, when the app reads it, then its tunnels come with it and go back to the engine unchanged. test `RouteTunnelTests.swift#theEnginesTunnelsAreRead`
- [Web] Given a ride on the web, whose world is built in its workers, when it starts, then its route's tunnels are lit as the world's are. test `tunnels.rs#a_routes_tunnels_light_as_the_worlds_do`
- [Mac] Given a road, when a tunnel is added, set and removed, then only the road's `tunnels` line changes and undo brings back the file as it was. test `tunnels.rs#a_tunnel_is_added_set_and_removed_saving_only_its_line`
- [Mac] Given a tunnel, when it's validated, then thin cover, an exposed roof, a portal in the open, a steep grade, a tight bend, a junction, a bridge, a town and overlaps are each named. test `tunnels.rs#a_tunnel_needs_cover_a_gentle_grade_and_room_at_its_portals`, test `tunnels.rs#a_tunnel_keeps_off_bridges_towns_junctions_and_other_tunnels`
- [Mac] Given a road with a tunnel, when it's shown and profiled, then its tunnels, their length, grade and cover, and the tunnel stretches of the profile are listed. test `tunnels.rs#show_road_and_profile_mark_the_tunnel`
- [Mac] Given a design with a tunnel, when it's baked, then `roads.json` keeps the tunnel, and a world from the level alone builds it as the design's world does. test `level_parity.rs#a_baked_tunnel_builds_as_the_designs`
- [Mac] Given the shipped design, which has no tunnel, when it's built, then its ground, roads and tiles are as before. test `parity.rs#tiles_match_swift`

## Interactions

Status: observed

Not applicable: a tunnel is ridden as any road; it has no controls of its own. Its authoring is the [Island editor](island-editor.md)'s commands above.

## Platform notes

Status: observed

- **iPhone, iPad:** ride tunnels through the ride engine as the Mac; the companion's map dashes them as the Mac's minimap does.
- **Web:** the ride engine's web build draws the tunnels' models and holes from the same tiles; their light comes from the ride's route, so only the tunnels on it are lit from inside (observed).

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Leads | built 2027-01-01 on a design copy (the Ridgeway Tunnel Road, `ride-engine/tests/tunnels/ridgeway.json`, with a 1.6 km rock tunnel under the ridge); the shipped design has none until the reshape's corniches, lake roads and passes (phases 8 and 9) |
| iPhone | Matches | through the ride engine |
| iPad | Matches | through the ride engine |
| Web | Drift | lit only for the tunnels on the ride's route (see Platform notes) |

## Open questions

- How do tunnels light with the sky's light per region (phase 6's palettes)? Today the daylight reaching in is the island-wide sky's, and the lamps are white in rock tunnels and amber in masonry ones everywhere. Owner: the maintainer.
- Passing a portal's collar at the exit, the chase camera (held within 3 m of the road's middle) shows a few bright specks in the collar's near face for a frame or two (observed in the 2027-01-01 clip). Pull the camera in further at the collar, or close the collar's inner face? Owner: the maintainer.
- The far tiles (16 m and coarser) draw the hill whole, so a portal seen from more than about 300 m off the road ahead can sit behind a smeared slope until the near tiles come in; worth a coarser hole? Owner: the maintainer.

## Implementations

- Design and ground: `ride-engine/crates/world/src/tunnel.rs`, `ride-engine/crates/world/src/design.rs`, `ride-engine/crates/world/src/road_builder.rs`, `ride-engine/crates/world/src/road_alignment.rs`, `ride-engine/crates/world/src/world_map.rs`, `ride-engine/crates/world/src/road_fit.rs`, `ride-engine/crates/world/src/route.rs`
- Tiles: `ride-engine/crates/meshes/src/tunnels.rs`, `ride-engine/crates/meshes/src/place/tunnels.rs`, `ride-engine/crates/meshes/src/tiles.rs`, `ride-engine/crates/meshes/src/minimap.rs`
- Light and culling: `ride-engine/crates/render/src/tunnel_light.rs`, `ride-engine/crates/render/src/frame.rs`, `ride-engine/crates/render/src/shaders/common.wgsl`, `ride-engine/crates/ride_core/src/tunnels.rs`
- Surfaces: `ride-engine/crates/render/src/shaders/tunnel.wgsl`, `ride-engine/crates/render/src/shaders/terrain.wgsl`, `ride-engine/crates/render/src/mesh.rs`
- Cameras: `ride-engine/crates/ride_core/src/live/camera.rs`
- Island tool: `ride-engine/crates/island/src/tunnels.rs`
- Level: `ride-engine/crates/level/src/roads.rs`, `ride-engine/crates/meshes/src/baked/mod.rs`
- Models: `world/tools/scenery_tunnels.py`, `world/assets/models/props/`
- Test tunnel and perf view: `ride-engine/tests/tunnels/ridgeway.json`, `ride-engine/tools/perf-budget.sh`
- Web: `ride-engine/crates/web/src/host.rs`, `ride-engine/crates/web/src/ride.rs`
- Mac, iPhone and iPad: `Packages/ZephyrKit/Sources/ZephyrKit/Ride/Route+Tunnels.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Audio/Soundscape.swift`, `app/Zephyr/Zephyr/Components/UpcomingProfileView.swift`, `app/Zephyr/Zephyr/Components/RideMinimap.swift`, `app/Zephyr/Zephyr/Ride/Engine/EngineMinimap.swift`, `app/Zephyr/Zephyr/Ride/RideSound.swift`
