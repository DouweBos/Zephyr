# Designing Aeolia's map

The rules a map pass is judged against: read before drawing, and check each render against them before showing it. The maintainer's decisions are marked with the date; the rest are the reviewer's standing critiques, written down so a pass needs fewer rounds. The spec ([Aeolia world design](../spec/composites/aeolia-world-design.md)) says what's built; this says what good looks like.

## Process

- **Redraw, don't bolt on.** Until the maintainer says the map is frozen, a pass may reshape the whole outline, move regions and retire routes, segments and places. Adding a new rectangular block or peninsula to today's island is the wrong answer (decided 2027-01-02).
- **Ask how far a pass may go** before starting one, and say what the pass will and won't move.
- **Work on a copy** (`--design`/`ZEPHYR_ISLAND_DESIGN` under the worktrees folder), never the shipped design, until the pass is agreed.
- **Iterate fast.** Shape with the [map tools](../spec/composites/island-editor.md#map-tools) rather than point by point, edit with `--quick` (no validation, a fifth of a second) and look with `render fast=true` (about a second); validate and render in full before showing.
- **Judge your own render first.** Before showing a map, go through the checklist at the end and fix what fails; list what still fails and why.
- **Size is free.** Area isn't a constraint; the engine streams versioned tiles (decided 2027-01-01). Don't shrink or fold real places to save space.
- **After release** the map grows without breaking existing routes and segments; that rule isn't in force yet.

## Where things come from

- **Prefer Dutch when the Netherlands has it** (decided 2027-01-01): flats and polders from the Amsterdam polders (the Ronde Hoep and the Amstel), hills from Limburg (Heuvelland). Everything else comes from abroad; the app isn't Dutch throughout.
- **Real places at 1:1** where a real route is the point (the Argolic Gulf from Xiropigado to Nafplio and Epidaurus, the Golden Gate into the Marin Headlands, the Ronde Hoep and the Amstel into Amsterdam). Keep their shape, grades and distances; rotating a whole piece is allowed.
- **Names:** real names where a place is part of a real route, invented ones otherwise (decided 2027-01-01). Inspired-by regions (New York, Cork, Athens, the redwoods) get invented names and may take liberties.
- **Climate isn't realistic island-wide:** neighbouring regions may have very different climates, as long as the transition between them is believable.
- **Respectful** treatment of real towns and landmarks; no parody.

## One landmass

- **It reads as one real place, not a collage.** Someone seeing the outline cold should take it for a real island.
- **No straight coastlines, rectangles or ruler edges.** No coast run, region border or polder block with a straight edge over about 1 km unless it's a real man-made line (a dyke, a canal, a quay). Sandy coasts are the exception in their own way: dunes and beaches may run for many kilometres in a long gentle arc, as the Holland coast and the Landes do, as long as they bow (at least as much as a circle 60 km across); ruler-straight sand still fails (decided 2027-01-02).
- **No appendages.** No region that sticks out of the island as a slab, arm or box; each region sits inside the outline with land or water round it that explains it.
- **Regions join through geography**, never a seam: a ridge, a valley, a river, a pass, a cape, a bay, a change of height. The look blends across the border (climate border widths).
- **The outline tells its story.** Capes where hard rock reaches the sea, bays where soft ground or rivers meet it, dunes on the windward flats, cliffs on the high coasts, estuaries at river mouths, islets off headlands.
- **Rain shadow and height make sense.** Dry country sits in the lee of the spine or at height; lush country on the windward side and in valleys; snow only on the highest ground.
- **Neighbours make sense.** Don't put two famous real places side by side where their juxtaposition jars (San Francisco's Marina beside a Greek fishing village); separate them with invented land, water or a ridge, or give each its own coast.
- **Real windows blend out.** A real 1:1 piece blends into invented coast over a band (500 m or more) at its edges, so its window's box never shows.
- **Real windows keep apart:** at least 1 km between any two real pieces, so each can blend out.
- **Check real coasts against landmarks** (for San Francisco: Fort Point, Lands End, Ocean Beach) after every splice; splices can silently drop real land.
- **Clashing climates get a buffer** of at least 3 km of in-between country (tropical next to temperate). Dry country may meet ice directly in a range's rain shadow: lint lets arid cells with a crest of 500 m or more within 8 km upwind (the prevailing wind from 250°) touch cold ones.
- **Marsh and kwelder lie on sheltered water** (a lagoon or estuary), never on an exposed coast.
- **Region shapes follow the terrain.** A region's border runs along a ridge, valley, river, contour or escarpment, not a smooth rounded blob or an even band of colour; a later region painted over an older one mustn't leave the older edge showing.
- **No ribbons.** Land between two waters is wide enough to carry relief and more than one road, or it's a real spit, causeway or dyke.
- **Grow region borders from the terrain:** high regions end at a contour; fill regions over land first, then extend them out to sea.
- **Ridges have spurs,** with no straight crest run over 2 km; hill country isn't a row of cones.
- **Real 1:1 roads keep clear** of high regions and ridge cones by about 1 km, so generated relief doesn't bend their grades.
- **Lagoons have a mouth** at least 500 m wide.
- **A real coast keeps its own kind;** never merge it into its neighbours' coast kinds.

## How the ground reads regions

- **A weight under 1 still shapes the ground.** Each region adds its height in proportion to its weight (ramped over 700 m either side of its border), and the default region only fills what's left when the weights there sum to under 1. A region at weight 0.5 alone is half its own height and half the default's, not none of it; a backstop region meant to leave the shape to others needs a weight near 0 (0.01).
- **Overlaps blend; list order picks the owner.** Where regions overlap, the ground and climate blend by weight whatever their order. Everything that picks one region for a point takes the last in the list: lint's checks, grow-regions and the settings a new paint-region starts from (the render colours by the blended ground). `paint-region` appends, so a newly painted region wins every overlap it makes, even at a lower weight. To reshape a region without changing who wins, edit its outline in place (`insert-region-point`, `move-region-point`, `remove-region-point`, or `grow-regions within=`) rather than removing and repainting it.
- **Reach for the relief tools** rather than stacking regions: `escarpment` (with `edgeOnly` to redraw just a rim), `badlands` for mesa country (a table broken into spurs, canyons and buttes, its top tilted and washed), `fjord` for glacial inlets (a sill, a deep basin, U-walls from the water and hanging valleys), `add-range` for hill country. A table's cliff is its region's sharp `edge` (escarpment and badlands set it): never lay a ridge along a rim, which stands as a wall with a trough behind it.

## Variety and riding

- **Variety over the whole island,** by area: no one kind of country (flat polder, say) over about a quarter of the land. Compare against a big game world's combined worlds, not a single map.
- **Flats aren't a grid.** Polder roads follow dykes, rivers and old lines; a few turns square, but the network isn't graph paper. Put interest along the flats: rivers, villages, windmills, dykes, water.
- **Every region has a reason to ride it:** a signature climb, sprint, loop or view, and at least one route that starts or ends in it.
- **Roads are physically plausible** (decided 2027-01-01): no glass bridges, floating decks or roads through the sky. Bridges cross water or valleys on piers; tunnels go through real hills; grades match the terrain under them.
- **Real climbs keep their real numbers.** Where generated terrain can't give a real climb its height or grade, record it as an engine gap (terrain import), not a compromise in the route.
- **Routes in every length and style** (the portfolio rules in the spec): flat loops for easy rides, walls, long climbs, crits, epics.
- **Connections, not dead ends:** regions link by more than one road where the geography allows, so loops exist.
- **Gravel is a network:** tracks form loops with no dead ends, link to paved roads for mixed routes, keep clear of junctions they don't use, and cover every region where real country has unpaved roads.

## Rendering the map for review

- **Labels readable:** no piled-up names; show junction names only when zoomed in; town names over road names.
- **Water reads as water:** depth from the coast, no blocky wedges.
- **Show the whole island and zooms at every former seam** and at each real piece.

## Checklist before showing a map

`zephyr-island lint` checks 2, 7 and the spacing, buffer, gravel and lagoon rules as code (exit 3 on errors, each finding with a fix); Lock each real window as it's placed, so lint exempts it and no edit moves it: `set-lock area=[…] real=<window>` for its coast, then `set-lock region=<name> real=<window>` and `road=<name>` for each of its regions and roads (rivers and canals can't be locked yet). The rest needs eyes on the render.

1. Would someone take the outline for a real island? Any slab, box or arm?
2. Any straight coast or region edge over 1 km that isn't a real dyke, canal or quay? Any region that's a smooth blob or an even band? Any ribbon of land?
3. Does each region join its neighbours through a ridge, valley, river, pass or bay?
4. Do climate and height make sense (dry in the lee, snow only up high)?
5. Any jarring neighbours among the real places?
6. Do the real 1:1 pieces keep their shape, and does their window blend out?
7. Is any kind of country over about a quarter of the land? Are the flats a grid?
8. Does every region have a reason to ride it and a route through it?
9. Are all roads physically plausible, with real climbs at real numbers (or an engine gap logged)?
10. Are the labels and water clean in the render?
