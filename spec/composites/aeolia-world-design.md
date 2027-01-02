# Aeolia world design

The design of Aeolia, Zephyr Ride's island: its regions, landmarks, signature climbs, roads and routes, and Summit Isle, the hub off its coast whose gates lead to the classic climbs' islands. Zwift's Watopia sets the bar: distinct regions you can recognise, climbs with their own character, routes of every length and style, and places you remember. This spec is where the world is planned. [Ride simulation](../engine/ride-simulation.md) holds the generation rules and their numbers, and the two renderers draw what it describes.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Ride simulation](../engine/ride-simulation.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Zephyr World](zephyr-world.md)

## Anatomy

Status: observed

### Size

- Aeolia is about 34 by 19 km of land (grown from 22 by 19 km by decision 108, its west reshaped round bays, a headland and islets) inside a 38.5 by 25 km sea, with about 307 km of road on 59 roads between 33 junctions, three times Watopia's road (about 100 km). The climb islands, moored out of sight and reached through Summit Isle's gates, add their own (see Summit Isle and the climb gates). (observed)
- **Grown west (observed):** the island grew beyond the old sea dyke, where the coast ran at x = -11 km, out to Gull Head at x = -23.75 km. The west is country of its own kinds round an indented coast, as Watopia's regions are each a place, rather than one reclaimed slab: Newland Polder is its one flat piece, deliberately, beside the old polders; the Old Isle's moraine hills fill its middle; the Cove, Gull Head, Seal Bay, the High Dunes and North Hook make its coast, with islets off it. The old Long Dyke and South Dyke stand inland now, raised roads between the old polder and the new.
- **The west's rules (observed):** only Newland Polder's sea dyke runs straight along the west's coast, the rest turning through bays and headlands; polder is about a third of its land at most; its longer routes start from the old island's junctions, so they link with it; landmarks stand at its junctions and headlands (mills on the polder corners, the church at Isleby, a chapel on Tern Isle, a light and a battery on Gull Head); roads off the polder curve with the land.

### Authored, not generated

The island is written down as a design, `aeolia.json`, and the ground is built to fit it, where it used to be noise with roads laid on top. The design holds:

- **The coast:** 98 points round the island, each with its kind: dykes (straight sea walls in the west), dunes, beaches, flat harbour fronts and cliffs with their heights.
- **Islets (observed):** rings of coast of their own off the island, each point with its kind as the coast's: sea stacks, rocky islets and tidal isles. The land is the union of the coast and every islet, each point shaped by the shore it lies deepest inside (or nearest, at sea), so an islet's strip laid over the shore is a causeway joined to the island.
- **Regions:** polygons with a ground cover, a base height, how much it rolls and at what scale, and how wooded it is. Neighbouring regions blend over about 700 m, each by its weight (1 unless set; land cover painted in the editor takes 4, so it rules where it's laid).
- **Ridges:** crest lines with heights (the Vent ridge with the col's notch, Mont Vent, the Ridgeway, the old land edge above the polders, knolls for Beacon Hill, Chapel Hill and Fort Hill).
- **Water:** the River Aeol from the massif through the Stillmere lake to Havenmouth's harbour, brooks through Heuvelland, a creek through the saltmarsh and four polder canals, each with its water level and width; rivers carve their valleys. A river or canal may stand above the land round it, held by banks: a bed, a waterline, an inner slope, a crest a set height above the water (its freeboard) and a grassy slope down to the land, on one side or both, so the Amstel can sit about 2.4 m over its polder behind its dykes; a road along it rides the crest, and the water is drawn only inside its banks, its ripples running down-current at its flow. Rivers off the mountains fall with the land in their valleys, a lake may drain by an outflow river, and locks, sluices and weirs sit on a river at a point of its line where its level steps (confirmed by the maintainer, 2027-01-01). A lake may have a natural shore: wandering in slow curves about its drawn outline, the ground's fine relief calmed toward it, shelving through shallows where reed beds stand; the shipped lakes keep their drawn shores until a design pass sets it (observed). Water narrower than the ground's 40 m grid, a river or a sea inlet, stays water: the ground never fills it in (confirmed by the maintainer, 2027-01-01). As built (observed): a river is drawn inside its own waterline whatever the grid, and sea within about 200 m of land both ways keeps its drawn shore against the coast's wander (which may still widen it) and stays over a metre deep; an unbanked river keeps a natural lip over dips of up to a metre beside it, the ground's fine detail calmed there; a road on a crest shapes only the crest, the dyke being its bank. A dyke is mown grass down both faces to its toe, stone only at the waterline, and nothing woody grows on it; nothing grows in a raised river's water (the renderers read its bed as mown ground). The Stillmere's shore rises gently from the water, steepening away from it, and between Lakeside Road and the lake lies open grazing, short green grass with a lone tree here and there, so the lake shows from the road. Ditches of still water run round every polder parcel, every 70 m east and 210 m north, near the road in both renderers and painted on the ground beyond.
- **Flats** that level the ground for towns and harbours.
- **The hub** (`hub`, observed): Summit Isle's plaza junction and the climbs its gates lead to, in order. A road can be a **deck** (`deck`: viaduct, cableStayed, girder or causeway), carried on its bridge across the sea at an even grade between its ends, as the Summit Bridge is. The design has no climb bridges any more (`bridges` stays empty).
- **Junctions, roads, towns and landmarks.** Each road is a list of corners with their bend radii (or a coast or river to follow at an offset), how it climbs (following the ground under a grade cap, or an even grade between pinned heights for pass roads), its width, its named sectors and how far its cuttings and banks reach.

The ground then fits the roads: a road in a cutting or on a bank pulls the ground round it to its own height, easing out over tens of metres (wider round hairpins, so the slope between legs runs smoothly), grassy banks rise beside stretches of open road past its level shoulder (Look), and polder roads run beside water-filled ditches along other stretches, and a road that crosses a river or canal gets a bridge with clearance over the water. The same design gives the same island every time.

**Authoring:** edit `aeolia.json` through the [Island editor](island-editor.md) (`scripts/zephyr-island`, its MCP server or `zephyr-island serve`'s editor app), which checks each change and saves only the lines it touched; or by hand, then render the atlas: `ZEPHYR_ATLAS=<dir> swift test --filter AeoliaAtlas` writes the ground and roads, `python3 scripts/aeolia-atlas.py <dir>` draws `map.png` (relief, ground cover, water, roads by surface, bridges, landmarks and junction heights), `roads.png` (each road's profile against the ground) and `routes.png` (each route's profile with its segments).

### Regions

West to east:

1. **The Polders** (west, High Polder at 4 m and Low Polder at 2.5 m behind the dykes): flat parcels between canals, brick villages (Windmill Corner, Polder Cross, North Dyke), the Long Dyke and South Dyke on the sea wall, Dyke Gate and the Sea Sluice where the polder drains. Roads run dead straight with square corners, on dyke tops and beside canals. Landmarks: the Seven Mills in a row along the Mill Canal, and lone mills at Polder Cross, the Sea Sluice and Windmill Corner, all Dutch smock mills (stellingmolens) with a brick base, a railed stage, a thatched octagonal smock, a boat-shaped cap and latticed sails.
2. **The Dunes** (north-west coast): a belt of low rolling dunes behind the beach, the Dune Road along it to North Bay.
3. **The Saltmarsh and Saltpans** (south-west, at sea level): tidal flats and marsh round the Salt Creek, crossed by the Marsh Boardwalk on Saltmarsh Lane.
4. **Havenmouth** (south): the harbour town at the River Aeol's mouth, its quay, boats, the Promenade (the Havenmouth Sprint), Fort Street climbing cobbled to the fort on Fort Hill, and the Ramparts round the back; from the quay the Summit Bridge runs out to Summit Isle (observed).
5. **Heuvelland** (centre-west, after South Limburg; confirmed by the maintainer, 2027-01-01): two plateaus of open fields at 130–140 m, the Kalkplateau and the Zuidveld, standing over the Hawthorn and Salt brooks' valleys at 35–60 m, their edges steep scarps wooded in places, cut by short walls that climb the ground as it lies; the old land edge is the Kalkplateau's west scarp over the polder. Villages of half-timbered (vakwerk) and marl houses round a marl church: Hagendoorn (Hawthorn Green renamed, the hub where the valley roads meet the walls), Bergrade below its castle ruin on the Burchtberg, Kalkhoven on the plateau, and the hamlets of Heuvelrade, Mergelrode and Oversloot; square farm courts (vierkantshoeven), wayside crosses and field chapels, hoogstam orchards of tall apple and pear round the villages, hedged fields, marl caves in the scarps, each face set into a cutting: a level quarry floor before it between flanks of the hill coming forward past its ends, the ground behind at the face's top and rising on about 4.5 m more, its mouth facing its road (observed). Lanes are narrow, tarmac, concrete slabs or cobbles, and the Dassenberg, the Kalkberg's foot and the Keienberg's foot run sunken between banks (holle wegen) under beeches meeting overhead. Walls of 1–2 km at 5–10%, up to 21%: Cobbler's Wall, the Kalkberg, the Dassenberg, the Bergrade Wall, the Keienberg and the Mergelweg. Self-contained (its regions, ridges, roads and junctions lie within x −6.4…−1.6, y −5…3.2 km) so the island's reshape can move it whole. Its regions (Heuvelland, Kalkplateau, Zuidveld) are the ones a Limburg climate profile will take (observed).
6. **The Vale and Market Square** (centre): the River Aeol's valley from the Stillmere lake down past Market Square, the island's old town with its belfry and market hall, to Havenmouth; Vale Road's Harbour Setts.
7. **The Ridgeway and Beacon Hill** (north-centre): an open heath ridge with its strade and the Beacon Track, rising to the beacon on Beacon Hill (205 m); Mere End by the lake.
8. **The Vineyards** (south-east hills): vine rows on south-facing slopes, Vintner's Cross, the Chapel Wall up to the chapel on Chapel Hill (153 m), and the Corniche and Cliff Road above the sea to Lighthouse Point.
9. **Pinewood** (east): a wooded plateau at 150–250 m with gravel tracks; East Cross; the East Coast Road climbing the Vent Shoulder's flank to its top (330 m).
10. **The Vent Massif** (north-east, Mont Vent at 1,390 m): alpine meadow, then rock and snow, crossed by the Col du Vent (916 m) from three sides, the refuge at the col, cliffs to the sea.
11. **Newland Polder** (south-west, at 1 m behind its dykes; observed): the west's one reclaimed piece, kept flat and fast on purpose, a Watopia-style sprint loop: Newland Road and Westgate Road, a 7 km boulevard straight from the Sea Sluice through Newland to Westgate with the Westgate Sprint, the West Dyke, Hook Dyke and Sea Dyke along its sea walls, Hook Road through its middle, and the Sluice Dyke and Marsh Dyke home to the Sea Sluice and the Saltpans. Newland, a brick village with its mill, Westgate on the west dyke above the Cove, the hamlets of South Cross, Hook Sluice (where the causeway leaves for the Koppenberg) and Marsh Gate, a mill at each corner.
12. **The Cove and West Hook** (south-west, at sea level; observed): a bay two kilometres deep behind Cove Point, Cove Rock in its mouth, a reed marsh at its head and low meadows round it; West Hook, a fishing harbour with its boats on the cove's north shore; the Cove Road along the beach (the Cove Sprint) and Harbour Lane up to Westgate.
13. **Gull Head** (far west, up to 255 m; observed): a heath headland ending in 110–190 m sea cliffs, the Gannets, three sea stacks, off its point; the Gull Head Road climbs it from West Hook as a pass road, gently at first, then through three hairpins to the light and the old battery at the top (the Gull Head climb), and the Head Road drops to Seal Bay.
14. **Seal Bay and the High Dunes** (west coast; observed): a sandy bay under the headland's north side with Seal Rocks off it and a hamlet at its head; behind the beach northwards, dunes up to 40 m with pinewood in their hollows, the Dune Way winding through them to North Hook.
15. **North Hook and Tern Isle** (north-west; observed): a sand spit curling round a lagoon, the hamlet at its root, and a straight causeway out to Tern Isle, a low green isle with a chapel and cliffs on its seaward side; the Isle Loop round it past the chapel, ridden out and back over the causeway.
16. **The Old Isle** (north-west and centre, 20–170 m; observed): rolling moraine hills, meadow and beech woods round Isle Mere, ending in 25–48 m cliffs over the north shore with a cove between their heads; Isleby, its village and church, at its middle, with lanes to Newland, Dyke Gate, Westholt and North Dyke; Isle Hill, about 2 km at 6% through two hairpins and Isle Wood after a gentle approach, over its top to North Hook; the Cliff Top Road along the north shore to North Dyke; Westholt, a hamlet on the heath road between Westgate and Seal Bay.

Each region grows its own scenery in its own pattern, near the road (the 256 m tiles): marram tussocks across the dunes (drawn in Zephyr World within about 70 m of the camera, the ground's painted drifts beyond); in the saltmarsh, pools of still water fringed with reed, reed beds in patches and marsh grass between; heather mats, gorse and the odd birch on the Ridgeway's heath; vine rows 2.5 m apart across the Vineyards, each vine a bare stem under a head of leaves trained along posts and two wires, in blocks of 160 by 120 m, each planted across its slope with headlands between and one in eight lying fallow, drawn in Zephyr World within 160 m of the camera, the ground's painted rows carrying on beyond; fields of about 85 by 65 m hedged round in Heuvelland, a tree in the hedge here and there and a gap for the gate; and above 820 m scree fans of small stones on the steep ground with the odd boulder on the alpine meadow. Woods still grow where the region is wooded, except that Heuvelland's farmland is open: its woods hang on the steepest valley sides and scarps, with the odd small wood and copse between the fields, so it never reads as one forest (about a sixth of its ground wooded; observed). Under it all the ground takes each region's own paint in Zephyr World, from a land cover Zephyr sends once (a texel per 40 m cell of the design's grid): pale sand on the dunes, dark peat and reed-green in the marsh, dark olive ling flowering muted mauve in drifts, moor grass, bracken and gorse on the heath, mottled bush by bush (never a flat pink wash), tilled soil with grassy alleys between the vine rows, and grey scree below the massif's crags; the grass thins where sand, peat, heather or soil shows through. The polder's fenced pastures are a lush grazed sward, deep green with drifts of white-flowering clover and the odd thistle, worn to mud only at the gate in the west fence and round the water trough.

### Signature climbs and sprints

| Segment | Character | Where |
| ------- | --------- | ----- |
| Cobbler's Wall | cobbled, about 1.4 km at 9%, up to 19%, on a spur up the scarp (observed) | off the polder at Polder Cross up the Kalkplateau's west scarp to Kalkhoven |
| Kalkberg | about 1.1 km at 8%, a sunken foot, then up to 21%: the island's steepest road (observed) | Hagendoorn up the Kalkplateau's east scarp to Kalkhoven |
| Dassenberg | about 1.4 km at 8.5%, up to 15%, sunken under beeches (observed) | Windmill Corner up the Kalkplateau's north end to Heuvelrade |
| Bergrade Wall | about 1.8 km at 5.5%, its middle 700 m at 10–11% (observed) | out of Bergrade onto the Zuidveld at Mergelrode |
| Keienberg | about 1.5 km at 6%, a sunken foot, then cobbled at up to 16% (observed) | Oversloot up the Zuidveld's south scarp to Mergelrode |
| Mergelweg | concrete slabs, about 0.9 km at 7%, a kick to 18% (observed) | Oversloot up the Kalkplateau's south scarp, timed against the road's direction |
| Chapel Wall | about 900 m at 7%, up to 14%, cobbled to the chapel | Market Square to Chapel Hill |
| Fort Street | cobbled, about 570 m at 8%, up to 12% | Havenmouth Quay to Fort Hill |
| Beacon Hill | about 2.4 km at 6% | Beacon Road from Mere End |
| Isle Hill | about 2 km at 6% through two hairpins after a gentle approach (observed) | Isle Hill from Isleby over the Old Isle's top |
| Gull Head | about 6.3 km at 4%, the top half at 5% through three hairpins (observed) | the Gull Head Road from West Hook's harbour to the light |
| Col du Vent, south side | about 8.8 km at 9% through two stacks of hairpins of varied spacing and radius | Ridge Foot to the col |
| Col du Vent, north side | about 10.7 km at 8.5% from sea level: along the coast shoulder, then four hairpins | North Bay to the col |
| Col du Vent, east side | about 6.1 km at 9.5%: a traverse, then four hairpins | the Vent Shoulder to the col |
| Havenmouth Sprint | flat 300 m straight on the Promenade | Havenmouth |
| Mills Sprint | flat 300 m past the Seven Mills, both ways | Mill Dyke |
| Saltpans Sprint | flat 300 m | Sluice Road |
| North Bay Sprint | flat 300 m behind the dunes | Dune Road |
| Westgate Sprint | flat 300 m on Newland Polder's boulevard into Westgate, both ways (observed) | Westgate Road |
| Cove Sprint | flat 300 m behind the Cove's beach into West Hook (observed) | Cove Road |

### Road character

- **Polders:** dead straight on dykes and beside canals, turning at square corners of 24–30 m radius.
- **Road classes:** each road has a class in the design, with its own cross-section and edges in both renderers:
  - boulevard: two lanes, red cycle lanes, kerbs and a brick footpath on its `town` stretches (shares of the road, set with `set-road town=[[from, to], …]`): the polder main roads and town streets; elsewhere a main road with the same width, white edge lines and a grey paved shoulder. (observed)
  - country road: 6 m, a faded centre line, the tarmac fraying into a stony shoulder.
  - lane: about 4 m with no centre line between grass verges, hedgerows and dry-stone walls (three courses of flat, uneven grey stones laid breaking joint, each face lit flat so they read as split rock) in stretches of a few hundred metres. Hedgerow shrubs, roadside shrubs and boulders stand far enough back for their spread to stay off the tarmac and its verge, at least half a metre clear of a lane's edge. (observed)
  - pass: 5.8 m, edge lines and a dashed centre line, a gravel shoulder that fades into the earth beside it, stone parapets (timber rails lower down) on the drop side and round the outside of every hairpin, rock breaking through the cut above, red and white snow poles above 600 m (1500 m on the classic climbs).
  - coast road: 6.6 m with edge lines and a low whitewashed wall on the sea side.
  - dyke: 5.8 m on the crest with a red fietsstrook about 1.45 m wide inside each edge behind a dashed line, grass falling away to a ditch at its foot.
  - polder road: a country road with a 2.5 m two-way red fietspad on its right beyond a 2.5 m grass verge (Sluice Road).
- **Tracks** (observed): an unpaved road carries a `track` class and a `gravel` grade (the island editor's names), laid over its whole length with sectors of another grade where the design sets them. Both classes are plausible ground, not singletrack:
  - doubletrack (a fire road): 3.6 m of track, two wheel ruts about 0.4 m wide 1.6 m apart and 4.5 cm below a crown, a loose edge into the verge; the group rides two abreast in the ruts; a grade cap of 12%. The crown carries a strip of real grass, not a painted line: from nothing to about 60 cm wide and back along the track with no hard ends, ragged at its edges, bare earth in patches and a margin of dark earth round it, the verge's own grass colour under the same light gone a little dry, and short dry tufts of the verge's blades standing on it, thinning toward the ruts where wheels stray over it.
  - narrow: a 2 m track, one worn line down it; the group rides single file; a grade cap of 15%.
  - a gravel sector on a road with no `track` keeps today's 4.2 m track.
- **Gravel grades** (observed), each its own surface with its own rolling resistance, vibration and look ([Ride simulation](../engine/ride-simulation.md)):
  - hardpack: compact, warm and pale buff, pressed smooth with fine pores and the odd embedded stone, the wheel lines polished paler with thin tyre prints along them (strade bianche);
  - fine (fine loose, today's `gravel`): light grey-tan loose grit and pea gravel, kicked up paler in windrows beside the wheel lines (and over the middle of a track with none) and drifting to the edges, pressed darker in the lines;
  - chunky: embedded stones, ruts and washboard;
  - sand: the palest, soft, drifting in from both edges in lobes with a shaded lee and across in low ridges, wind ripples a hand apart on the undisturbed sand, the wheel lines churned and soft-edged;
  - forest: dark loam under leaf litter and needles, moss at its edges, packed and a little damp in the lines, roots crossing it.
  - Every grade holds crisp grit, grains and small stones in its first metres (sized by the pixel's true footprint, fading before they'd shimmer), never a smear.
- **Track scenery** (observed), modelled assets: a cattle grid across a doubletrack where it comes out of the woods into open grazing, with a field gate (open) beside it; a ford where a track crosses a brook (a shallow wash of water over stones, the track dipping into it, the banks easing off down to the water and the ground beside it kept just above the brook); a trail signpost at each end of a track where it meets the paved road, and waymark posts along it every 700 m; a fire-road barrier (a swing barrier, open) beside a doubletrack's entry from a paved road; and cairns along narrow tracks over open ground every 320 m.
- **Heuvelland, Vineyards and lanes:** winding, bends of 60–180 m radius with a little seeded wander.
- **Heuvelland's lanes:** the walls follow the ground, within a few metres of it, never a cutting (observed). Stretches set `sunken` run as holle wegen: banks of about 3–5 m either side from just past the verge, their faces curving up over about 6 m and drawn in Zephyr World finer than the ground round them (a skin every metre along and half metre up, so no facets show), under ivy, moss and ferns with roots gripping their upper faces and bare loess only in small scars, rank grass but no meadow flowers, no hedge or dry-stone wall at their foot, beeches along their tops every 7 m leaning out over the lane with hazel below, clear of junctions (observed). Farm roads are concrete slabs (betonplaten): 4.5 m slabs split down the middle, tar or grass joints, lichen and tyre tracks, no lines (observed).
- **Coast and river roads:** following the coast or the river at a set distance in long sweeping bends.
- **Pinewood:** Pine Road is a fire road of hardpack through the pines (doubletrack, grass down the middle), with a stretch of chunky (the Pinewood Rocks) past halfway and a ford where it crosses Pine Brook, which runs on past it into Pine Pond (observed).
- **Saltmarsh:** the boardwalk, a 4.4 m deck of planks with posts and rails, over still marsh water.
- **Massif:** pass roads, 5.8 m wide, at an even grade through hairpins of 11–25 m radius, stacked at different spacings so no two flights look alike; the north side traverses a shoulder above the sea.
- **Towns:** paved centres (cobbles or bricks), lamp posts, terraced streets in the harbours and the market town (narrow 2–3 storey gabled fronts of 5–7 m, shops with awnings at street level, balconies, café tables and limes on the main streets), the Promenade terraced along its sea front, stone quays round the harbours, villages and hamlets of cottages and farms; each town several rows deep behind walled, hedged and fenced gardens, with side and back streets, a green of limes round its church, and farmsteads out along its roads (observed).
- **Bridges** where every road crosses the river, brooks, creek and canals, with clearance over the water: a stone deck 1.2 m wider than the road, stone parapets a metre high, abutments at each end and piers in the water about every 12 m on spans over 26 m.
- **The col's gallery:** near the top of the south side, the longest stretch (80–220 m) above 560 m cut into rising ground, clear of the hairpins, is roofed against snow and rock: a concrete roof 5.2 m clear, a wall on the uphill side, pillars every 6 m along the drop and a stone portal at each end; the open road's poles and parapets stop for it. It was built when a tunnel through the heightfield ground wasn't possible; real tunnels now are ([Tunnels](tunnels.md)), and the gallery stays (observed).

### Summit Isle and the climb gates

The classic climbs used to hang off Aeolia's coast by a bridge each (the Vent Viaduct, the Oisans Bridge, the North Bay Bridge and the Hook Causeway), which didn't scale as climbs are added. Now (confirmed by the maintainer, 2026-12-31):

- **Summit Isle**, one hub island off the coast from downtown, reached by one bridge (confirmed by the maintainer, 2026-12-31). Market Square, the market town, lies inland at the island's middle, so the hub lies off its harbour: off the south coast below Havenmouth, at the foot of the Vale 6 km down Vale Road, about 1 km across, low and green; the **Summit Bridge**, a cable-stayed deck about 1.7 km long, runs out to it from Havenmouth Quay; **Plaza Way** leads from the bridge to the **Gate Plaza** at the isle's middle, with a lane out to each climb's gate round it, the lanes spread evenly away from Plaza Way (observed).
- **A portal gate per climb** on the plaza, an original design ([Classic climbs](climb-islands.md)): ride through and you come out at that climb's foot; at the top, past the summit arch, a return gate brings you back out of the climb's gate on the plaza, so a route carries on in Aeolia (confirmed by the maintainer, 2026-12-31).
- **Each climb its own island, loaded on demand**, built from its climb file as imported routes' islands are and kept out of Aeolia's geography (confirmed by the maintainer, 2026-12-31): moored in open sea north of Aeolia, west to east in the hub's order, 5 km apart, real north up and at real heights, its tiles streamed only round a rider there (observed).
- **The hub's climb list is the server's** (`GET /api/world/climbs`): the same for everyone, written from the design's `hub` with the baked level and seeded the same in the engine for offline; a new climb ships as data (its climb file and its line in the list) plus its island, with no app change (confirmed by the maintainer, 2026-12-31).

| Gate | Island |
| ---- | ------ |
| Mont Ventoux | Mont Ventoux from Bédoin: 21.7 km at 7.5% |
| Alpe d'Huez | Alpe d'Huez from Le Bourg-d'Oisans: 13.5 km at 8.3% through 21 hairpins |
| Passo dello Stelvio | Passo dello Stelvio from Prato: 25.1 km at 7.4% through 48 hairpins |
| Koppenberg | the Koppenberg from Melden: Flemish lanes, then 500 m of cobbles at 12.6% |

Each island is the climb's real road and ground from OpenStreetMap and the Copernicus DEM, fading to the seabed about 2 km from the road and behind its foot ([Ride simulation](../engine/ride-simulation.md), Climb islands).

Imported GPX routes become islands of their own, built on the device from OpenFreeMap and terrain tiles, moored in the sea 5 km south of Aeolia, west to east, real north up and with no bridge: a ride starts on the route ([Imported routes](imported-routes.md), [Route import](../engine/route-import.md)). (observed) The route builder (tap points on a map, following the roads) and Strava's starred segments on real roads are the next phases.

The island ground, the sea between, the minimap and the route picker must all reach beyond Aeolia's coast, within the design's extent. The streamed tiles and the snapshot map's extent grow to take in the islands. The extent is the design's own (`extent: [minX, minY, maxX, maxY]` km, −25…13.5 × ±12.5 km when unset), and the classic climbs' islands moor from 5 km north of its top edge, so a bigger island pushes them out rather than sitting on them (observed).

### Routes

34 routes, each with a reason to ride it, built from the junctions in order (see States for the portfolio); a route can pass through Summit Isle's gates, riding on at the far gate. Each classic climb is a route too: from its foot up through the return gate, round its lane on the plaza and back through its gate to the foot, so laps are hill repeats (observed). Styles stay Flats, Coast, Hills and Alpine; surfaces show on every card.

### Look

Each region's ground, plants and buildings in its own palette, slightly saturated, greens leaning yellow against the app's teal accent, which the water picks up ([Zephyr World](zephyr-world.md#art-direction)). (confirmed by owner 2026-12-28 (art direction)) The palette below is drawn island-wide, the only look (confirmed by: owner 2026-12-29 (stylized rollout)); rows marked rollout are new or changed with it (observed). It's the temperate climate's: a region given another climate is repainted in that one's ([Aeolia climates](aeolia-climates.md)). (confirmed by the maintainer, 2027-01-01)

| Region | Ground | Plants and buildings |
| ------ | ------ | -------------------- |
| Polders | fresh meadow and a deeper grazed sward, parcels of ripe wheat, potato rows on brown soil, mown hay; ditches dark teal | yellow-green poplars and willows; red-brown brick, terracotta roofs, limewashed fronts in eight soft washes |
| Dunes | pale warm sand | grey-green marram |
| Saltmarsh | dark peat | olive reed, teal pools |
| Heuvelland and the Vale | meadow in broad light and dark drifts | hedgerows a darker green; Heuvelland's roofs in the Limburg palette only: grey-blue slate on the vakwerk houses, churches and chapels, orange or red pantiles on the marl houses and farm courts, the same pantile through a village (about 420 m); turf and scrub on its caves and ruins the meadow's green (observed) |
| Ridgeway | olive ling flowering muted mauve, rust bracken | dark gorse |
| Vineyards | warm tilled soil, grass in the alleys | vine green |
| Pinewood | dark forest floor | blue-green conifers |
| Vent Massif | yellow-green alpine turf, warm grey rock in soft strata, white snow | |
| Climb islands | the massif's turf, rock and snow; the Ventoux's top pale limestone | |
| Polders (third pass) | the kept verge a field green grass mass of fine clumps, tufts and wildflowers over the tarmac's edge, fading into the land cover over about 13 m | white window frames; roofs orange-red, old red or anthracite, one per house; glass a sky reflection over a warm room |
| Village (rollout) | | klinkers, footpaths and brick walls a warmer terracotta-brown (about #806049 in the sun) that stays terracotta at golden hour; the lighthouse's band and cap painted red over its plaster |
| Stone (rollout) | | walls, quays and parapets one weathered warm grey (about #999689) per wall, each face its own shade; the Ventoux's parapets pale limestone, the Stelvio's grey granite, quays cool ashlar |
| Climb islands (rollout) | the Ventoux's top a darker warm limestone (about #A8A399) broken into stones, so it never reads as snow | |
| Tracks (rollout) | gravel a darker sandy brown (about #998A70) with brushed stones and deeper ruts; boardwalk planks a weathered brown (about #78614C) | kerbs pale concrete blocks, each its own shade, with a lit arris |
| Vegetation (rollout) | grass clumps fans of drawn yellow-green tufts | tree crowns soft lobed leaf masses in their species' green, shrubs domes of the same |
| Grass (fourth pass) | verges and meadows soft masses of opaque blades in the ground's own green, darker at the root and lighter at the tips, some gone to straw, seed stalks and flowers among them (buttercup, daisy and clover in the lowlands, ragwort on the dunes, knapweed on the heath, gentian, white and arnica up high), thinning into the painted turf by about 70 m; the turf patchy a few metres across with drifts of flower colour; hay mown in stripes and raked into windrows, pastures with dark rush tussocks (observed) | near tree crowns sharper, their masses' edges broken into leaf-sized scallops; poplar columns drawn tighter to their spindle (observed) |
| Roads (fourth pass) | asphalt with tyre-polished paths a shade lighter in each lane, oil darkening the lane's middle, square repairs of newer tar, black crack seals along the centre joint, across the lane and in patches of fatigue cracking, and road grime over its last half metre (observed) | |
| Whites (fourth pass) | snow a softer white (painted at about 0.45 of the light, not 0.95) so its drifts, layers and shading read in a high sun | limewash and window frames the same, before their brushwork (observed) |
| Climb palettes (rollout) | the Stelvio's snow walls and seracs' caps the terrain's snow white | Ventoux limestone houses under faded orange tiles; Alps granite and dark timber boards under slate; Flanders brick under red tiles |
| Riders (rollout) | | kit flat and bold in its own colours with a faint sheen; skin flat with its tone; a sleek helmet hugging the head |
| Light (fifth pass) | a warm sun and a cool violet-grey shade under a rich blue sky with a few fair-weather clouds; JOIN's grade (warm gain, S-curve, cool lift, vibrance, vignette) over everything (observed) | |
| Roadside (fifth pass) | | hedgerows in runs just past the verge in Heuvelland and the hills, gorse scrub on the heath, thin runs in the polder, field-edge tree lines behind them (observed) |
| Roads (fifth pass) | asphalt wear visible from the saddle: older and newer stretches, lighter wheel paths, a darker lane middle; tar repairs with soft, wandering edges (observed) | |
| Far ground (fifth pass) | far meadows in broad light and dark swathes with painted scrub masses on open grass (observed) | |
| Climb palettes (fifth pass) | the Stelvio's snow walls a cooler, greyer white on their cut faces | the Ventoux's limestone a near-neutral pale grey (about #A8A399), not cream (observed) |
| Sky (sixth pass) | a few large fair-weather cumulus with open blue between and a bank of cumulus heads along a pale horizon (observed) | |
| Banks (sixth pass) | grassy banks and cuttings beside the roads in stretches, about 1.3 m high in the polder and 3.2 m in the hills (observed) | |
| Roadside (sixth pass) | | clipped flat-topped hedgerows in Heuvelland and the hills, with gate gaps and overgrown stretches (observed) |
| Light (sixth pass) | shade a warmer, lighter violet-grey (observed) | |
| Banks (eighth pass) | hill banks rising from about 9 m off the road's middle, along most of the open roadside, grassed up their face (observed) | |
| Roadside (eighth pass) | | hedgerows in three species' greens, a hawthorn green, a darker hazel and holly, a yellower field maple, in stretches along a run (observed) |
| Polder roadside (eighth pass) | ditches of open water a few metres past the verge along stretches of polder road, reed-edged | pollard willows or post-and-wire fences along the ditch's far bank in stretches (observed) |
| Roads | darker warm asphalt (about #55 to #5E in the sun) with roller streaks, crisp white edge lines and a dark edge, red cycle lanes, grey setts, red-brown klinkers that stay terracotta in a low sun, pale gravel | concrete kerbs, clay footpaths, grass over the tarmac's edge |

### Training in the world

Every part of the world serves the training plan as well as the ride. The world is where a planned workout is ridden, so its terrain is designed and labelled for the efforts a plan prescribes ([Zephyr Ride](zephyr-ride.md), Training in the world, matches workouts to routes).

| Terrain | Where on Aeolia | Serves |
| ------- | --------------- | ------ |
| Flat and steady, no stops | the eight Flats routes, all under 4% everywhere and wall-free: the Polder Ring, Polder Loop, Windmill Run, Dyke and Saltpans, Saltpans and Sluices, Mills and Marsh, Newland Ring and Outer Dyke (Newland Polder's straights and the Cove Road, for pack riding and races) | recovery, endurance, tempo and sweet spot held at an even power |
| Rolling | Heuvelland's valleys, Hedgerow Hills, Valley Circuit, Vineyard Lanes, the Old Isle, Isle Circuit and Tern Isle | endurance with variety, unstructured over-unders |
| Short steep walls, 0.5–2 km | Cobbler's Wall, Chapel Wall, Fort Street, the Kalkberg, Dassenberg, Bergrade Wall, Keienberg and Mergelweg; the Harbour Crit, Three Walls, the Bergrade Loop and the Heuvelland Classic (observed) | VO2max and anaerobic repeats, one wall per interval |
| Sustained climbs, 2–11 km | Isle Hill (2 km), Beacon Hill (2.4 km), Gull Head (6.3 km), the Col du Vent's east (6 km), south (9 km) and north (11 km) sides, the climb islands (13–25 km) | threshold, sweet spot and long climbing intervals |
| Flat sprints, about 300 m | the Havenmouth, Mills, Saltpans, North Bay, Westgate and Cove sprints | neuromuscular sprints |

- **Routes carry their terrain:** each route's style, length, climbs (`Route.climbs`) and surfaces are data in ZephyrKit, so a workout can be matched to a route by terrain character and duration. New routes keep a clear character rather than mixing everything.
- **Banners mark the efforts:** every timed segment ([Segments](../engine/segments.md)) is marked in the world: arches at the start and finish of each sprint (green) and climb (white with red dots), classic climbs included, a white start line and a chequered finish line across the road, and 1000, 500 and 200 m boards before the finish (200 and 100 m on the sprints), so a rider can line an interval up with the terrain. (observed)
- **ERG wins:** in a workout held in ERG the resistance comes from the workout's target, never from the gradient or the surface. Gradient and rolling resistance then only set the speed the world moves at; the road feel's vibration still plays on rough surfaces, as it adds no load. In SIM (free ride, or a workout with ERG off) the gradient and surface set the resistance.

## States

Status: observed

### Route portfolio

| Route | Style | Length | Why ride it |
| ----- | ----- | ------ | ----------- |
| Polder Ring | Flats | about 14 km | the shortest dead-flat loop, along the Ring Canal, down Sluice Road and home on the South Dyke: recovery spins |
| Polder Loop | Flats | about 19 km | up the Long Dyke and back past the Seven Mills, with the Mills Sprint |
| Windmill Run | Flats | about 28 km | the whole polder grid with two sprints, for long tempo |
| Dyke and Saltpans | Flats | about 25 km | the South Dyke out over the Marsh Boardwalk to the salt flats and back |
| Saltpans and Sluices | Flats | about 25 km | from the Saltpans over the boardwalk, round the sluices and the Saltpans Sprint |
| Mills and Marsh | Flats | about 39 km | the longest flat ride, mills to marsh, for endurance |
| Newland Ring | Flats | about 21 km | Newland Polder's ring: the boulevard out to Westgate and its sprint, the sea dykes round and the Sluice Dyke home (observed) |
| Outer Dyke | Flats | about 24 km | through the polder on Hook Road, round the Cove on the beach road and its sprint, back along the boulevard and the Westgate Sprint, for pack riding and races (observed) |
| Harbour Crit | Coast | about 4 km | a short crit round Havenmouth: the Promenade sprint and Fort Street each lap |
| Harbour Loop | Coast | about 20 km | up the Salt Brook on the Salters' Pavé, home down the Vale on the Harbour Setts |
| Cliffs and Vines | Coast | about 17 km | the Corniche to the lighthouse, back through the vines and over Fort Hill |
| Lighthouse Loop | Coast | about 32 km | the cliff roads to the lighthouse and East Cross, home across the island |
| North Coast | Coast | about 24 km | the dunes to North Bay and its sprint, home on the Bay Road |
| Two Bays | Coast | about 52 km | Havenmouth to North Bay along the west coast, home over Beacon Hill and down the Vale |
| Polder Classic | Coast | about 29 km | a spring classic: the Cobbler's Wall onto the Kalkplateau, down the Kalkberg through Hagendoorn and Bergrade, the Salters' Pavé and the boardwalk |
| Tern Isle | Coast | about 34 km | up the Long Dyke and along the Old Isle's cliff tops to North Hook, out over the causeway, once round Tern Isle past its chapel and back, home over Isle Hill and past Isle Mere (observed) |
| Hedgerow Hills | Hills | about 24 km | Heuvelland's valley lanes to North Bay and over Beacon Hill from the north |
| Ridgeway | Hills | about 20 km | along the open ridge on its strade to Beacon Hill |
| Valley Circuit | Hills | about 36 km | up the Vale to the lake, round the Ridgeway and back down |
| Pinewood Gravel | Hills | about 24 km | more than 5 km of gravel through the pines |
| Beacon Loop | Hills | about 14 km | Beacon Hill, the KOM, every lap |
| Chapel Circuit | Hills | about 20 km | the Chapel Wall and the vineyard terraces, home on the Cross Island Road |
| Vineyard Lanes | Hills | about 21 km | the Chapel Wall, the vines to the lighthouse, home along the cliffs |
| Three Walls | Hills | about 41 km | the Cobbler's Wall, the Chapel Wall and Fort Street in one ride |
| Bergrade Loop | Hills | about 13 km, 210 m up | Heuvelland's punchy loop: up the Bergrade Wall, down the Keienberg's cobbles, up the Mergelweg's slabs, down the Kalkberg home (observed) |
| Heuvelland Classic | Hills | about 49 km, 720 m up | the Amstel-style classic from Mergelrode: the Kalkberg twice, Cobbler's Wall down and up, the Dassenberg, the Keienberg and across the plateaus, finishing up the Bergrade Wall (observed) |
| Old Isle | Hills | about 32 km | up onto the Old Isle, over Isle Hill to North Hook, through the High Dunes and over the heath home to Westgate's boulevard (observed) |
| Isle Circuit | Hills | about 53 km | the old polder to North Dyke, Isle Lane rolling onto the Old Isle, Isle Hill, the dunes and the heath, the Westgate Sprint (observed) |
| Gull Head | Hills | about 21 km | round the Cove to West Hook, up the Gull Head climb to the light, down to Seal Bay and home over the heath (observed) |
| Col du Vent | Alpine | about 33 km | up the south side's hairpins, down the north to the sea, home over Beacon Hill |
| High Passes | Alpine | about 27 km | up the south side, down the east and home on the Pinewood gravel |
| The Long Road | Alpine | about 27 km | from sea level at North Bay up the north side, the island's biggest climb |
| Island Tour | Alpine | about 74 km | the west coast, the col from the north, down the east side and home by the cliffs |
| Grand Tour | Hills | about 84 km | west and back under 90 km: the Marsh Dyke, the sea dykes, the Cove, the Gull Head climb, the dunes, the Old Isle's cliff tops, Beacon Hill, the Ridgeway's strade and the Chapel Wall (observed) |
| Tour of Aeolia | Alpine | about 93 km | every region in one ride, the epic |
| Market to the Alpe | Alpine | about 33 km | down the Vale from Market Square, over the Summit Bridge and through the Alpe's gate, up the 21 hairpins and back through the return gate, home by Fort Street (observed) |

### Build status

| Part | Status |
| ---- | ------ |
| Authored island: coast by kind, regions, ridges, rivers, canals, the lake, flats, as data | built |
| Roads as designed alignments: corners with arc bends, coast and river roads, pass roads with varied hairpins | built |
| Ground fitted to the roads: cuttings, banks, valleys under river roads, bridges with clearance | built, with stone bridges drawn over every crossing |
| The atlas: map, road and route profiles from the design | built |
| The 26-route portfolio with four sprints and seven climbs re-keyed to the new roads | built |
| The bigger island (decision 108): grown west, then reshaped round the Cove, Gull Head, Seal Bay, the High Dunes, North Hook and Tern Isle, with Newland Polder its one flat piece; seven western routes, the Westgate and Cove sprints, the Isle Hill and Gull Head climbs, the Koppenberg's causeway re-anchored | built (observed) |
| Country lanes, narrow gravel tracks and a raised boardwalk with rails over marsh water | built |
| Gravel grades (hardpack, fine, chunky, sand, forest), doubletrack and narrow track classes, and their scenery (gate, cattle grid, ford, signpost, barrier, cairn) | built (observed) |
| Heuvelland (phase 4 of the redesign): the plateaus and valleys, six walls, sunken lanes, concrete slabs, Limburg villages (vakwerk and marl houses), farm courts, marl church, wayside crosses and field chapels, the castle ruin, marl caves, hoogstam orchards, the Bergrade Loop and Heuvelland Classic, the Heuvelland Classic race | built (observed) |
| Landmarks: the Seven Mills and three lone mills, lighthouse, belfry, market hall, chapel, beacon, fort, refuge, arches, boats | built: the lighthouse on the brink of its headland's sea cliff, on open turf with granite outcrops round its foot and boulders down the cliff to the surf |
| Water in the renderers: rivers, canals and the lake at their own levels | built (flat water per tile over the ground, both renderers), with the polder ditches |
| Rivers and raised water (phase 2 of the redesign): banks, dyke crests and their roads, flow, locks and sluices, bridge kinds, valley rivers and lake outflows, narrow water kept open, all edited in the island tool | built (observed): proved on the test designs `raised-canal.json` and `valley-river.json`; the shipped rivers set none of it yet, so today's island is unchanged until the Ronde Hoep (phase 3) |
| Ground cover by region in the renderers (vine rows, hedgerow fields, marsh, dunes, heath) | placed: vine rows, hedged fields, reed beds, pools and marsh grass, marram, heather and gorse, scree; the ground painted by region in Zephyr World |
| Dutch smock mills: brick base, railed stage, thatched octagonal smock, boat cap, latticed sails (two clothed), tail pole and winch | built (`asset-windmill`) |
| Human-scale, varied town buildings and a harbour quay | built: ten narrow town house fronts (stepped, neck, pitched and corniced gables; plaster, brick or stone; shopfronts with awnings, balconies, café tables), street limes, the Promenade and Fort Street terraced, the harbours' basins dug 3.5 m deep to within a 9 m quay of their streets (the Promenade, North Bay), so the terraces front the water across a paved stone quay with bollards and ladders; quays on the low old shore beyond, none at a cliff's foot |
| Climb islands | built: ground, two-lane roads, routes, island scenery, the Koppenberg a kerbless lane between hedges; each climb dressed as itself ([Classic climbs](climb-islands.md)); moored out of sight, reached through Summit Isle's gates (observed) |
| Summit Isle, the Summit Bridge and the gates | built (observed) |
| A tunnel under the col's ridge | built as an avalanche gallery on the south side |
| Real tunnels under the ground: holed portals, lined and lit bores, light, cameras, culling, map, profile, sound, island tool and bake ([Tunnels](tunnels.md)) | built (observed), proved on a design copy; the shipped design has none yet |
| The island editor: edit model, CLI and MCP server | built ([Island editor](island-editor.md)) |

## Rules

Status: observed

- [Mac] [iPhone] Given the island, when it's generated, then it's the same ground, roads and routes every time. test `WorldTests.swift#theIslandIsTheSameEveryTime`
- [Mac] [iPhone] Given the island, when it's sampled, then it has polders, hills, a massif past 700 m and the sea round it. test `WorldTests.swift#theIslandHasPoldersHillsMountainsAndSea`
- [Mac] [iPhone] Given every road, when it's measured, then it stays rideable and never runs out to sea. test `WorldTests.swift#roadsStayRideable`
- [Mac] [iPhone] Given the shipped design, which sets no extent, when the world is built, then its extent is −25…13.5 × ±12.5 km, the land grid and far tiles are as before, and the classic climbs moor from y 17.5 km (observed). test `extent.rs#extent_defaults_to_todays`
- [Mac] [iPhone] Given a design with a wider extent, when the world is built, then its ground grid, far tiles, minimap and the climb islands' moorings follow it (confirmed by the maintainer, 2027-01-01). test `extent.rs#extent_from_design`
- [Mac] [iPhone] Given the shipped design, or one whose land reaches farther north with its extent grown to hold it, when the climb islands moor, then none lies within 5 km of land (confirmed by the maintainer, 2027-01-01). test `extent.rs#moorings_clear_land`
- [Mac] [iPhone] Given the route portfolio, when styles are compared, then flats climb least and alpine most. test `WorldTests.swift#stylesClimbAsTheirNamesSay`
- [Mac] [iPhone] Given the island's roads, when the ground beside them is built, then grassy banks rise past the level shoulder along a share of the roadside (more than a tenth, less than three quarters), never higher than about 5.3 m. test `RoadBanksTests.swift#banksRiseBesideStretchesOfOpenRoad`
- [Mac] [iPhone] Given a road with banks beside it, when its own ground is read, then the road and its verge stay where they were. test `RoadBanksTests.swift#theRoadAndItsShoulderStayWhereTheyAre`
- [Mac] [iPhone] Given a junction or a town, when banks are built, then none rises within 20 m of a junction or in a town. test `RoadBanksTests.swift#banksKeepOffJunctionsAndTowns`
- [Mac] [iPhone] Given the polder's roads, when the ground beside them is built, then stretches of them (more than a fifth, less than four fifths) run beside a ditch, and none off the polder (observed). test `RoadBanksTests.swift#polderRoadsRunBesideDitchesInStretches`
- [Mac] [iPhone] Given the west, when its ground is read, then polder, heath, dunes, meadow, wood and marsh each hold their own part, the polder lies at about 1 m, Gull Head rises past 220 m and Isle Hill past 150 m (observed). test `AeoliaWestTests.swift#eachPartOfTheWestHasItsOwnGround`
- [Mac] [iPhone] Given the land west of the old sea dyke, when it's sampled, then polder is under 35% of it (observed). test `AeoliaWestTests.swift#newlandPolderIsOnePieceNotTheWholeWest`
- [Mac] [iPhone] Given the west's coast, when it's read, then the Cove, Seal Bay and the lagoon are sea, Gull Head stands high behind its cliffs, the Gannets rise out of the sea off it and Tern Isle off North Hook, joined only by its causeway (observed). test `AeoliaWestTests.swift#theWestCoastIsIndentedWithIsletsOffIt`
- [Mac] [iPhone] Given the west's segments, when they're placed, then Gull Head climbs over 220 m in 6 km at nearly 4%, Isle Hill about 2 km at over 5%, the Westgate and Cove sprints are flat 300 m and Westgate Road runs straight and level for over 3 km (observed). test `AeoliaWestTests.swift#theWestsClimbsAndSprints`
- [Mac] [iPhone] Given the west's routes, when they're built, then the Newland Ring (about 21 km) and Outer Dyke (about 24 km) are flat, Gull Head is under 25 km, the Old Isle over 25, the Isle Circuit over 45 and the Grand Tour 80–90 km, and the longer ones start from the old island's junctions (observed). test `AeoliaWestTests.swift#theWestsRoutesComeInEveryLength`
- [Mac] [iPhone] Given the portfolio, when it's counted, then it has at least 22 routes, a crit, an epic, four per style and every signature road. test `AeoliaDesignTests.swift#thePortfolioHasARouteForEveryTaste`
- [Mac] [iPhone] Given a recovery or endurance ride, when routes are matched, then at least three wall-free flat loops are offered. test `AeoliaDesignTests.swift#easyRidesHaveThreeFlatLoops`
- [Mac] [iPhone] Given the harbour towns, when the ground is read, then they sit at sea level beside the water. test `AeoliaDesignTests.swift#harbourTownsSitOnTheSea`
- [Mac] [iPhone] Given the East Coast Road, when its climb to East Bay is measured, then it lies on the Vent Shoulder's flank, never more than 12 m above the natural ground. test `AeoliaDesignTests.swift#theEastCoastRoadClimbsTheVentShoulderOnTheHillside`
- [Mac] [iPhone] Given the harbours, when their front is read, then each basin comes to within a 9 m quay of its streets, dry at the quay and over 2.8 m deep past it, for at least 150 m of street. test `AeoliaDesignTests.swift#harbourBasinsComeToANarrowQuayAtTheirStreets`
- [Mac] [iPhone] Given the Promenade, when its scenery is built, then town houses of at least six fronts line its landward side, each facing the street. test `town.rs#the_promenade_is_terraced_on_its_landward_side`
- [Mac] [iPhone] Given the coastal towns, when their scattered houses are placed, then none stands within 45 m of the sea, so the beach and the dune foot stay open. test `town.rs#no_house_stands_on_the_beach`
- [Mac] [iPhone] Given the harbours, when their scenery is built, then stone quays stand on the shore with the land behind them and the sea before. test `town.rs#harbours_have_quays`
- [Mac] [iPhone] Given the walls, when they're measured, then the Kalkberg is the island's steepest road, past 18%, and the Chapel Wall is still cobbled at the top (observed). test `heuvelland.rs#the_kalkberg_is_the_steepest_road`
- [Mac] [iPhone] Given Heuvelland's walls, when they're measured, then each climbs at least 80 m at a 5% average or more, no steeper than 22%, its road within 9 m of the natural ground the whole way, and the Kalkberg past 18% (observed). test `heuvelland.rs#the_walls_climb_the_ground_as_it_lies`
- [Mac] [iPhone] Given Heuvelland's routes, when they're built, then the Bergrade Loop is 10–16 km and the Heuvelland Classic 40–55 km climbing over 600 m, and together they ride every wall uphill (observed). test `heuvelland.rs#the_routes_ride_every_wall_up`
- [Mac] [iPhone] Given a sunken stretch of lane, when its banks are built, then banks rise on both sides of it, about 3–5 m, 3.5 m on average and never over 5.3 m, and beeches stand along their tops leaning over the lane (observed). test `heuvelland.rs#a_sunken_lane_runs_between_banks`, test `heuvelland.rs#beeches_arch_over_a_sunken_lane`
- [Mac] Given a sunken stretch of lane, when its ground is drawn, then a skin every metre along and half metre up lies on its banks' faces at the land's own height and the 2 m ground under it sinks out of sight (observed). test `heuvelland.rs#a_sunken_lanes_banks_are_drawn_finer_than_the_ground`; the faces' ivy, ferns, roots and loess, painted by the face's own direction so no steep wall streaks: no coverage, checked in viewer stills
- [Mac] [iPhone] Given a Limburg village, when its houses are built, then they're the vakwerk and marl houses, and its farmsteads the Limburg farm (observed). test `town.rs#a_limburg_village_is_vakwerk_and_marl`
- [Mac] [iPhone] Given an orchard, when it's planted, then hoogstam apples and pears stand in rows about 10 m apart, a fifth of them pears, none on the road or in water (observed). test `heuvelland.rs#an_orchard_is_rows_of_hoogstam`
- [Mac] [iPhone] Given Heuvelland's ground, when its woods are laid, then under a quarter of it is wooded and over half its steep sides are (observed). test `heuvelland.rs#heuvelland_is_open_farmland_with_woods_on_its_steep_sides`
- [Mac] [iPhone] Given a marl cave, when the ground round it is built, then a level floor lies before its face, the ground a few metres behind stands at the face's top and higher still further back, flanks rise past its ends, and its mouth faces its road (observed). test `heuvelland.rs#a_marl_cave_is_cut_into_its_hill`
- [Mac] Given Heuvelland's buildings, when their roofs and turf are painted, then slate is Limburg's grey-blue, pantiles orange or red by village and the same through it, other houses keep their island's tiles, and a cave's turf is the meadow's green. test `modelled.rs#heuvellands_marl_oak_and_slate_keep_their_own_paint_on_a_house`; the village's one pantile: no coverage, checked in viewer stills (observed)
- [Mac] [iPhone] Given each road class, when its scenery is built, then passes carry snow poles up high, parapets on their drops and a stone wall round the outside of every hairpin, lanes run between hedgerows and walls, coast roads have a wall on the sea side, and every class survives the road mesh's packing. test `road_edges.rs#each_class_has_its_edges`, test `road_edges.rs#hairpins_are_walled_round_their_outside`, test `road_edges.rs#road_classes_pack_into_the_mesh`
- [Mac] [iPhone] Given a lane's bend, when its scenery is built, then no shrub, hedge or bush stands on the verge inside the bend, so the lane's inside stays clear to see round (observed). test `road_edges.rs#the_inside_of_a_lane_bend_keeps_a_clear_verge`
- [Mac] [iPhone] Given lanes and polder roads, when their bends are measured, then lanes wind and polder roads turn square. test `AeoliaDesignTests.swift#lanesWindAndPolderRoadsTurnSquare`
- [Mac] [iPhone] Given a lane or a gravel track, when the group rides it, then the road is narrower and the riders stay on it. test `road_rules.rs#lanes_and_tracks_are_narrow_and_the_group_stays_on_them`
- [Mac] [iPhone] Given a road with a `track` class and a `gravel` grade, when its surfaces are laid, then it's that grade end to end at its class's width (3.6 m doubletrack, 2 m narrow), sectors of another grade over it. test `gravel.rs#a_tracks_grade_and_class_lay_its_surface_and_width` (observed)
- [Mac] [iPhone] Given a doubletrack and a narrow track, when the group rides them, then it rides two abreast in the ruts on the doubletrack and single file on the narrow track. test `band_tests.rs#two_abreast_in_the_ruts_single_file_on_narrow_track` (observed)
- [Mac] [iPhone] Given a doubletrack, when its crown is drawn, then its grass strip runs from nothing to about 60 cm wide and back, easing over a metre or more with no hard ends, and only a doubletrack's surface carries one. test `terrain.rs#a_doubletracks_grass_strip_comes_and_goes` (observed); the strip's tufts and earth margin and each grade's look: no coverage, checked in viewer stills and clips
- [Mac] [iPhone] Given the track scenery's model files, when they're checked, then each has its levels and stays in its category's budget. test `assets.rs#the_track_models_pass_their_checks` (observed)
- [Mac] [iPhone] Given Pinewood's tracks, when their near tiles are built, then a barrier stands beside each end of the fire road with a signpost across from it, waymarks along it, a cattle grid with a field gate where it leaves the wood, and its crossing of Pine Brook is a ford. test `gravel_scenery.rs#pinewood_has_its_barriers_signposts_and_ford` (observed)
- [Mac] [iPhone] Given the boardwalk, when it's drawn, then it's a narrow deck with posts and rails over marsh water below it. test `AeoliaDesignTests.swift#theMarshLiesBelowTheBoardwalk`
- [Mac] [iPhone] Given the landmarks, when they're placed, then every region's stands clear of the roads, the boats float in the harbours and arches span the sprint and the climbs. test `LandmarkTests.swift#buildingsStandClearOfTheRoadsOnDryGround`, test `LandmarkTests.swift#boatsFloatInTheHarbours`, test `LandmarkTests.swift#bannersSpanTheirRoad`
- [Mac] [iPhone] Given the lighthouse, when it's placed, then it stands on the cliff top at a sea cliff's brink, the sea within 110 m. test `LandmarkTests.swift#theLighthouseStandsOnItsHeadlandOverTheSea`
- [Mac] [iPhone] Given the lighthouse's headland, when its scenery is built, then at least a dozen rocks lie round it and down its cliff, and no tree stands within 70 m. test `town.rs#the_lighthouse_stands_among_rocks_on_open_turf`
- [Mac] [iPhone] Given each region, when its scenery is built, then the Vineyards carry vine rows, the dunes marram, the heath mostly heather and gorse with few trees, the saltmarsh round the boardwalk reed beds, marsh grass and pools, and Heuvelland hedges along its field edges. test `regions.rs#each_region_grows_its_own`, test `regions.rs#the_saltmarsh_has_reeds_pools_and_marsh_grass`, test `regions.rs#the_downs_are_hedged_in_fields`
- [Mac] Given the sea cliffs, when the land cover goes to Zephyr World, then the cliff under the lighthouse is marked so its faces are drawn bare rock with no grass, and the dykes and Market Square are not. test `regions.rs#the_sea_cliffs_are_marked_for_rock`
- [Mac] Given Lakeside Road, when the land cover goes to Zephyr World, then the Stillmere's open shore is marked for short grass and no shrubs or woods, and Market Square's fields are not. test `regions.rs#the_stillmeres_shore_is_marked_along_lakeside_road`
- [Mac] Given each region, when the land cover goes to Zephyr World, then the Vineyards, dunes, heath and the marsh round the boardwalk carry their own weight and Heuvelland stays grass. test `regions.rs#each_region_paints_its_ground`, test `regions.rs#it_goes_over_the_link_whole`
- [Mac] [iPhone] Given the polder's fields, when their near tiles are built, then their ditches hold water on the parcel lines, just over the ground, and none lies off the polder. test `ground.rs#the_ditches_hold_water`
- [Mac] [iPhone] Given Aeolia's roads, when their crossings and the col are built, then every crossing has a stone deck with parapets and the col's south side runs through a roofed gallery with pillars along its drop. test `road_edges.rs#every_crossing_has_a_bridge`, test `road_edges.rs#a_gallery_roofs_the_col_road`
- [Mac] Given Summit Isle, when the design is validated, then it's an islet joined to Aeolia only by the Summit Bridge's deck, and its Gate Plaza is a junction with a gate lane for each climb of the hub's list. test `climb_portals.rs#the_summit_bridge_is_a_deck_over_the_sea`, test `climb_portals.rs#summit_isles_gates_lead_to_each_climb_in_order`
- [Mac] [iPhone] Given the island, when its surfaces are counted, then it has cobbles, bricks, gravel (hardpack and chunky in Pinewood, fine elsewhere; sand and forest dirt wait for the redesign's gravel network), the boardwalk, rough asphalt and concrete slabs. test `RoadSurfaceTests.swift#theIslandHasEverySurface`, test `heuvelland.rs#the_plateau_lanes_are_concrete_slabs`, test `gravel.rs#a_tracks_grade_and_class_lay_its_surface_and_width`
- [Mac] Given a banked river standing over its polder, when the ground is read, then it lies at the bed inside the waterline, rises at the inner slope to the crest at the water's level plus its freeboard, runs level across the crest and falls at its slope to the land, nowhere within its banks lower than the water; a river without banks or flow reads as before. test `rivers.rs#a_banked_river_stands_above_its_polder`, test `rivers.rs#unbanked_rivers_read_as_before` (observed)
- [Mac] Given a road along a banked river's crest, when its heights are built, then it rides the crest within 0.1 m and takes no dyke lift on top. test `rivers.rs#a_road_on_the_dyke_rides_the_crest` (observed)
- [Mac] Given a road beside a river, when the ground is fitted to the road, then the road's banks never fill the water inside its waterline. test `rivers.rs#roads_never_fill_the_water` (observed)
- [Mac] Given a road crossing a river with a bridge kind and clearance set, when it's built, then its bridge clears the water by that much and keeps its kind; a road running along the water isn't bridged over it. test `rivers.rs#a_bridge_takes_its_kind_and_clearance` (observed)
- [Mac] Given a river falling through a valley into a lake, and a lake draining by its outflow, when the ground is read, then the water falls with the valley floor, its bed below its water all the way. test `rivers.rs#a_mountain_river_falls_with_its_valley` (observed)
- [Mac] Given a sea channel 60 m wide where the coast's wander would close it, when the ground is built, then it stays water over a metre deep down its middle, its drawn shores kept. test `rivers.rs#a_narrow_inlet_stays_water` (observed)
- [Mac] Given locks, sluices and weirs on a river, when the world reads them, then each sits on its river's line at its point, across the water, with the levels either side. test `rivers.rs#structures_sit_on_their_river` (observed)
- [Mac] Given a lock on a banked river, when the world builds it, then it is a schutsluis to scale: a chamber 40 m long and 7 m wide (unless the design sets its size) walled in brick under stone coping, with bollards and a ladder, mitre gates with white balance beams at both heads, the water stepping at the upper gate, the dyke held at the upper level round the chamber and ramped down beyond it, and a lock-keeper's house beside it. test `rivers.rs#locks_and_weirs_are_built_across_the_water` (observed)
- [Mac] Given a lake with a natural shore, when the world builds it, then the shore runs in slow curves with no knob of fine relief breaking it and reed beds a few to twenty metres long stand in irregular patches in its shallows, thick at their hearts and thinning out, with open shore and water between. test `rivers.rs#a_natural_lake_shore_is_calm_and_reedy` (observed)
- [Mac] Given a lake, when the world places its scenery, then no tree or shrub stands inside its waterline; a lone tree may stand on its shore. test `rivers.rs#nothing_woody_stands_in_a_lake` (observed)
- [Mac] Given a flowing beck, when the world builds it, then stones lie along its edges, half in the water, with a few out in the stream. test `rivers.rs#a_flowing_beck_has_its_stones` (observed)

### Decided

- The island may grow past 22 by 19 km of land; the bridges to the climb islands are re-anchored and lengthened to suit. (confirmed by the maintainer, 2026-12-29; the bridges gave way to Summit Isle on 2026-12-31)
- The classic climbs hang off one hub island off the coast from downtown, reached by one bridge, with a portal gate per climb on its plaza; each climb is its own island loaded on demand; a return portal past each summit arch leads back to the hub; the server owns the hub's climb list. (confirmed by the maintainer, 2026-12-31)
- Walls may reach 22%, on lanes and for at most 1.5 km; steeper than 16% elsewhere is a warning. This re-decides "walls stay at 14% at most" (2026-12-29), for the Limburg walls. (confirmed by the maintainer, 2027-01-01)
- The island's extent is part of its design, and the climb islands moor 5 km beyond it. (confirmed by the maintainer, 2027-01-01)
- Rivers and canals may stand above the land behind banks (bed, waterline, inner slope, crest at its freeboard, land-side slope), roads along them ride the crest, water shows only inside its banks and runs at its flow; mountain rivers fall with the land and lakes may drain by an outflow; narrow water is never filled in; every river edit is an island-tool command, validated. (confirmed by the maintainer, 2027-01-01)
- Each region has a climate as well as its biome: palette, light, weather, plants and sound, blended across borders; regions without one stay temperate, today's look ([Aeolia climates](aeolia-climates.md)). (confirmed by the maintainer, 2027-01-01)
- Roads may run through real tunnels under the ground, with rock or masonry portals; no covered roads or new galleries, and the Col du Vent's gallery stays ([Tunnels](tunnels.md)). (confirmed by the maintainer, 2027-01-01)
- Until the map is frozen, a pass redraws the whole island rather than bolting blocks onto it, and asks first how far it may go; size is free, as the level streams versioned tiles. The design rules a pass is judged against are in [Designing Aeolia's map](../../docs/MAP-DESIGN.md). (confirmed by the maintainer, 2027-01-02)
- The Downs become Heuvelland, hills after South Limburg: plateau and valley beside the polder, walls of 1–3 km at 8–22% that climb the ground as it lies, holle wegen, vakwerk farms and villages with a church, marl, the castle ruin, hoogstam orchards, tarmac, concrete-slab and cobbled lanes, an Amstel-style classic, a short punchy loop and a classic race; every name invented, no route following a real Limburg climb; self-contained so the reshape can move it. (confirmed by the maintainer, 2027-01-01)
- The design is edited in an island editor that agents can drive too, every edit a CLI command and an MCP tool ([Island editor](island-editor.md)). (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

Not applicable: the world's design has no controls of its own; riders reach it through [Zephyr Ride](zephyr-ride.md)'s route picker and free ride.

## Platform notes

Status: observed

- **iPhone:** the same island and routes, generated on the phone for the ride companion's map; only the Mac draws the world in 3D. (confirmed by the maintainer, 2026-12-28 scope decision)

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Leads | Build status above says what's still planned. Drift (observed): bascule, fixed and wooden bridges draw with today's concrete deck, and sluice gates in concrete, until the Ronde Hoep's scenery (phase 4) models them; a road wider than its dyke's crest widens the crest by its shoulders, so a dyke meant to carry a road is given a crest as wide as the road (the test canal's is 6.5 m) |
| iPhone | Leads | same island, drawn as the companion's map |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

- None open.

## Implementations

- Design: `Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Design/AeoliaDesign.swift`, atlas `Packages/ZephyrKit/Tests/ZephyrKitTests/AeoliaAtlasTests.swift` and `scripts/aeolia-atlas.py`
- Generation: `Packages/ZephyrKit/Sources/ZephyrKit/World/Design/AeoliaLand.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Design/Shaper.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadAlignment.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadFit.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadBanks.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/IslandTerrain.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadNetwork.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/RoadSurface.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Landmarks.swift`, `ride-engine/crates/world/src/route_library.rs`, `world/level/aeolia/routes.json`
- Mac: `ride-engine/crates/render/src/scene.rs`, `ride-engine/crates/render/src/ground/place.rs`
- Rivers and raised water: `ride-engine/crates/world/src/river.rs`, `ride-engine/crates/world/src/river_land.rs`, `ride-engine/crates/meshes/src/river_water.rs`, `ride-engine/crates/meshes/src/place/river_works.rs`, `ride-engine/crates/render/src/shaders/water.wgsl`, tests `ride-engine/crates/world/tests/rivers.rs` and `ride-engine/crates/meshes/tests/rivers.rs` on the fixtures `ride-engine/tests/fixtures/raised-canal.json` and `ride-engine/tests/fixtures/valley-river.json`
- iPhone: `ride-engine/crates/meshes/src/scenery.rs`, `world/tools/make_scenery.py`, `ride-engine/crates/meshes/src/place/town.rs`, `ride-engine/crates/meshes/src/tiles.rs`
