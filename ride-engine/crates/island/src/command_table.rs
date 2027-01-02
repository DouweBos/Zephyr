//! The commands themselves, word for word as ZephyrKit's `IslandCommand` table has them.
use crate::assets::{ANGLES, CATEGORIES, LEVEL_VIEWS, TIMES, WEATHERS};
use crate::commands::{Command, Kind, Param, Shape::*, command, one_of, p, req};
use crate::editor::PLACEABLE_LANDMARKS;
use crate::lookup::COAST_KINDS;
use world::design::{Biome, BridgeKind, TownKind};
use world::road::RoadClass;
use world::tunnel::TunnelStyle;

fn road_settings() -> Vec<Param> {
    vec![
        p("class", one_of(&RoadClass::NAMES), "Cross-section and edges: boulevard (polder main roads, town streets), country, lane, pass, coast, dyke."),
        p("radius", Number, "Default bend radius at its corners, metres (200 if unset)."),
        p("wiggle", Number, "Metres it wanders either side between corners, as lanes do."),
        p("grade", one_of(&["follow", "steady"]),
          "follow: the ground, smoothed and capped by maxGrade; steady: an even grade between its ends and pins (passes)."),
        p("maxGrade", Number, "Steepest it may be, a fraction (0.10 = 10%); walls stay at 0.22 at most (past 0.16 only on lanes, for 1.5 km at most)."),
        p("lift", Number, "Metres above the ground (dykes)."),
        p("reach", Number, "How far either side the ground is shaped to it, metres."),
        p("smoothing", Integer, "Samples (10 m) the ground under it is averaged over each way (20 if unset)."),
        p("patched", Boolean, "Rough patches, for quiet roads."),
        p("deck", one_of(&["viaduct", "cableStayed", "girder", "causeway", "none"]), "Carry it across the sea on a bridge of this build, at an even grade between its ends (the Summit Bridge); none lays it on the ground."),
        p("sectors", Sectors, "Its surfaces, [[from, to, surface, name?], …]: shares of it from its start (0 to 1), in order and apart; surface asphalt, worn, cobbles, gravel, bricks, boardwalk or concrete; a name makes it a timed sector; replaces what it had, [] for none."),
        p("town", Spans, "Shares of it from its start that run through a town, [[from, to], …] (0 to 1): a boulevard draws red cycle lanes, kerbs and footpaths there and is a main road with grey edge lines elsewhere; [] for none."),
        p("sunken", Spans, "Shares of it from its start sunk between steep banks with trees meeting overhead, [[from, to], …] (0 to 1): a holle weg, for lanes; [] for none."),
    ]
}

fn region_settings() -> Vec<Param> {
    vec![
        p("name", String, "The region's name."),
        p("biome", one_of(&Biome::NAMES), "Its land cover: what grows and how the ground is painted."),
        p("base", Number, "Ground level, metres."),
        p("relief", Number, "How much it rolls above base, metres."),
        p("scale", Number, "Width of its hills, km."),
        p("forest", Number, "Share of it that's wooded, 0 to 1."),
        p("weight", Number, "Its say where it overlaps other regions: 1 normally; painting defaults to 4 so the paint rules."),
        p("climate", String, "Its climate (palette, light, weather, plants, sound): a library climate or one of the design's; temperate (today's look) if unset."),
    ]
}

fn spot() -> Vec<Param> {
    vec![
        p("point", Point, "Where it stands, [x, y] km (x east, y north from the island's centre)."),
        p("moored", Point, "Afloat at [x, y] km (boats)."),
        p("road", String, "Stand beside this road instead of at a point."),
        p("fraction", Number, "With road: share of the way along it from its from end, 0 to 1."),
        p("side", Number, "With road: metres right of it (negative: left)."),
        p("heading", Number, "Radians counter-clockwise from east."),
    ]
}

fn with(mut a: Vec<Param>, b: Vec<Param>) -> Vec<Param> {
    a.extend(b);
    a
}

fn edits() -> Vec<Command> {
    use Kind::Edit as E;
    let islands: Vec<&str> = crate::shipped::placements().iter().map(|s| s.as_str()).collect();
    vec![
        command("add-junction", E, "Add a junction (a road end, town or crossroads).", vec![
            req("id", String, "Lowercase id with dashes, e.g. dune-end."),
            req("name", String, "Its name on the map."),
            req("x", Number, "km east of the island's centre."),
            req("y", Number, "km north of the island's centre."),
            p("elevation", Number, "Pin its height, metres; otherwise it sits on the ground round it."),
        ]),
        command("move-junction", E, "Move a junction; its roads and town follow.", vec![
            req("junction", String, "The junction's id."),
            req("x", Number, "New km east."), req("y", Number, "New km north."),
        ]),
        command("rename-junction", E, "Rename a junction (its id stays).", vec![
            req("junction", String, "The junction's id."), req("name", String, "Its new name."),
        ]),
        command("set-junction-elevation", E, "Pin a junction's height, or null to let it sit on the ground.", vec![
            req("junction", String, "The junction's id."),
            req("elevation", NullableNumber, "Metres, or null."),
        ]),
        command("remove-junction", E, "Remove a junction no road uses, with its town and paved centre.", vec![
            req("junction", String, "The junction's id."),
        ]),
        command("add-road", E, "Add a road between two junctions through its corner points.", with(vec![
            req("name", String, "A unique name."),
            req("from", String, "Junction id it starts at."),
            req("to", String, "Junction id it ends at."),
            p("path", Path,
              "Corners between the junctions: [x, y] km, optionally [x, y, radius m] and [x, y, radius m (0 for the road's own), pinned height m]."),
        ], road_settings())),
        command("remove-road", E, "Remove a road.", vec![req("road", String, "The road's name.")]),
        command("set-road", E, "Change a road's settings, ends or name (landmarks and streets by it follow a rename).", with(vec![
            req("road", String, "The road's name."),
            p("name", String, "A new name."),
            p("from", String, "Reconnect its start to this junction."),
            p("to", String, "Reconnect its end to this junction."),
        ], road_settings())),
        command("add-sector", E, "Lay a surface over a stretch of a road (cobbles, gravel, …); named, it's a timed sector.", vec![
            req("road", String, "The road's name."),
            req("from", Number, "Where it starts, a share of the road from its from end, 0 to 1."),
            req("to", Number, "Where it ends, a share, past from."),
            req("surface", one_of(&["asphalt", "worn", "cobbles", "gravel", "bricks", "boardwalk", "concrete", "hardpack", "fine", "chunky", "sand", "forest"]), "What it's laid with."),
            p("name", String, "Its name, as a sector the ride times (Cobbler's Wall)."),
        ]),
        command("remove-sector", E, "Take a surface off a road, by its index in the road's sectors (show-road lists them).", vec![
            req("road", String, "The road's name."),
            req("index", Integer, "The sector's index, from 0, in order along the road."),
        ]),
        command("move-road-point", E, "Drag one of a road's corner points.", vec![
            req("road", String, "The road's name."),
            req("index", Integer, "The point's index in its path, from 0."),
            req("x", Number, "New km east."), req("y", Number, "New km north."),
        ]),
        command("insert-road-point", E, "Add a corner point to a road's path before index (index = count appends).", vec![
            req("road", String, "The road's name."),
            req("index", Integer, "Where in its path, from 0."),
            req("x", Number, "km east."), req("y", Number, "km north."),
            p("radius", Number, "This corner's bend radius, metres."),
        ]),
        command("remove-road-point", E, "Remove a corner point from a road's path.", vec![
            req("road", String, "The road's name."),
            req("index", Integer, "The point's index in its path."),
        ]),
        command("set-road-point", E, "Set a corner's bend radius or pin the road's height there.", vec![
            req("road", String, "The road's name."),
            req("index", Integer, "The point's index in its path."),
            p("radius", Number, "Bend radius, metres (0: the road's own)."),
            p("pin", Number, "Height the road passes this corner at, metres (0: none)."),
        ]),
        command("add-tunnel", E, "Run a stretch of a road under the ground, with a portal at each end.", vec![
            req("road", String, "The road's name."),
            req("from", Number, "Where it starts, metres along the road from its from end."),
            req("to", Number, "Where it ends, metres along the road from its from end."),
            p("style", one_of(&TunnelStyle::NAMES), "rock: a shotcrete collar in a rock face, white lamps (default); masonry: an ashlar headwall and arch, sodium lamps."),
            p("name", String, "Its name."),
        ]),
        command("set-tunnel", E, "Move a road's tunnel, or change its style or name (an empty name clears it).", vec![
            req("road", String, "The road's name."),
            req("index", Integer, "The tunnel's index on the road, from 0, in order along it."),
            p("from", Number, "Where it starts, metres along the road."),
            p("to", Number, "Where it ends, metres along the road."),
            p("style", one_of(&TunnelStyle::NAMES), "rock or masonry."),
            p("name", String, "Its name."),
        ]),
        command("remove-tunnel", E, "Remove one of a road's tunnels.", vec![
            req("road", String, "The road's name."),
            req("index", Integer, "The tunnel's index on the road, from 0."),
        ]),
        command("paint-region", E,
                "Paint land cover: a new region over a polygon; unset ground settings come from the region under its middle.",
                with(vec![req("polygon", Polygon, "Its corners, [[x, y], …] km.")], region_settings())),
        command("set-region", E, "Change a region's land cover or ground.",
                with(vec![req("region", Pick, "Its index in the design or its name.")], region_settings())),
        command("remove-region", E, "Remove a region.", vec![req("region", Pick, "Its index or name.")]),
        command("move-region-point", E, "Drag a corner of a region.", vec![
            req("region", Pick, "Its index or name."), req("index", Integer, "The corner."),
            req("x", Number, "New km east."), req("y", Number, "New km north."),
        ]),
        command("insert-region-point", E, "Add a corner to a region before index.", vec![
            req("region", Pick, "Its index or name."), req("index", Integer, "Where, from 0."),
            req("x", Number, "km east."), req("y", Number, "km north."),
        ]),
        command("remove-region-point", E, "Remove a corner from a region (it keeps three).", vec![
            req("region", Pick, "Its index or name."), req("index", Integer, "The corner."),
        ]),
        command("set-town", E, "Place a town at a junction, or change its kind; move it with move-junction.", vec![
            req("junction", String, "The junction's id."),
            req("kind", one_of(&TownKind::NAMES), "harbour, market, village or hamlet."),
            p("style", one_of(&world::design::TownStyle::NAMES), "How it builds: plain, or limburg (vakwerk and marl houses, Limburg farmsteads); kept when unset."),
        ]),
        command("remove-town", E, "Remove the town at a junction.", vec![req("junction", String, "The junction's id.")]),
        command("set-centre", E, "Pave a town's centre round its junction; metres 0 removes it.", vec![
            req("junction", String, "The junction's id."),
            req("paving", one_of(&["cobbles", "bricks"]), "What it's paved with."),
            req("metres", Number, "How far along each road out of it."),
        ]),
        command("add-landmark", E, "Place a landmark at a point, moored, or beside a road.", with(vec![
            req("kind", one_of(&PLACEABLE_LANDMARKS), "What it is."),
            req("name", String, "Its name."),
        ], spot())),
        command("move-landmark", E, "Move a landmark to a point, mooring or road spot.",
                with(vec![req("landmark", Pick, "Its index or unique name.")], spot())),
        command("remove-landmark", E, "Remove a landmark.", vec![req("landmark", Pick, "Its index or unique name.")]),
        command("set-bridge", E, "Re-anchor a climb island's bridge: its bridgehead junction, the island's foot and heading.", vec![
            req("island", one_of(&islands), "The climb island."),
            p("bridgehead", String, "Junction id the bridge leaves from."),
            p("foot", Point, "Where the climb's foot lies, [x, y] km, out at sea."),
            p("heading", Number, "Which way the climb sets off, degrees counter-clockwise from east, away from the bridge."),
            p("kind", one_of(&BridgeKind::NAMES), "The bridge's build."),
            p("name", String, "The bridge's name."),
            p("footElevation", NullableNumber, "The foot's height, metres; null keeps the climb's real heights."),
        ]),
        command("remove-bridge", E, "Remove a climb island's bridge: the climb is moored and reached through Summit Isle's gates instead.", vec![
            req("island", String, "The climb island whose bridge goes."),
        ]),
        command("set-hub", E, "Set Summit Isle's Gate Plaza junction and the climbs its gates lead to, in their order round the plaza.", vec![
            req("plaza", String, "The plaza's junction id."),
            req("climbs", Strings, "The climbs' ids, in order: one gate each."),
        ]),
        command("move-coast-point", E, "Drag a point of the coast; the land grows or shrinks with it.", vec![
            req("index", Integer, "The point's index round the coast, from 0 (see coast)."),
            req("x", Number, "New km east."), req("y", Number, "New km north."),
        ]),
        command("insert-coast-point", E, "Add a point to the coast before index (index = count appends).", vec![
            req("index", Integer, "Where round the coast, from 0."),
            req("x", Number, "km east."), req("y", Number, "km north."),
            req("kind", one_of(&COAST_KINDS), "How the land meets the sea from here: beach, cliff, dyke, dune or flat (harbour fronts)."),
            p("height", Number, "A cliff's height above the sea, metres (cliffs only)."),
        ]),
        command("remove-coast-point", E, "Remove a point from the coast (it keeps eight).", vec![
            req("index", Integer, "The point's index."),
        ]),
        command("set-coast-point", E, "Change how the land meets the sea at a coast point: its kind or cliff height.", vec![
            req("index", Integer, "The point's index."),
            p("kind", one_of(&COAST_KINDS), "beach, cliff, dyke, dune or flat."),
            p("height", Number, "A cliff's height above the sea, metres."),
        ]),
        command("add-flat", E, "Level the ground round a point, for a town or harbour.", vec![
            req("name", String, "Its name."),
            req("x", Number, "km east."), req("y", Number, "km north."),
            req("inner", Number, "Flat out to here, km."),
            req("outer", Number, "Back to the land by here, km."),
            req("level", Number, "The flat's height, metres."),
        ]),
        command("remove-flat", E, "Remove a flat.", vec![req("flat", Pick, "Its index or unique name.")]),
        command("add-lake", E, "Fill a hollow with still water; its shore rises gently from it.", vec![
            req("name", String, "Its name."),
            req("level", Number, "The water's height, metres."),
            req("polygon", Polygon, "Its shore, [[x, y], …] km."),
        ]),
        command("remove-lake", E, "Remove a lake.", vec![req("lake", Pick, "Its index or unique name.")]),
        command("add-islet", E,
                "Raise an islet off the coast, a ring of coast points of its own; laid over the coast it joins the island (a causeway).",
                vec![
            req("name", String, "Its name."),
            req("coast", Coast, "Its shore round it, [[x, y, kind], [x, y, \"cliff\", height m], …] km: beach, cliff, dyke, dune or flat."),
        ]),
        command("remove-islet", E, "Remove an islet.", vec![req("islet", Pick, "Its index or unique name.")]),
        command("add-ridge", E, "Raise a ridge or knoll: the ground rises to its crest line and falls away on its flanks.", vec![
            req("name", String, "Its name."),
            req("line", Path, "Its crest, [[x, y, crest m], …] km and metres; one point makes a knoll."),
            req("slope", Number, "How steeply its flanks fall, metres a km (Beacon Hill's knoll 150, the Vent ridge 500)."),
        ]),
        command("remove-ridge", E, "Remove a ridge or knoll.", vec![req("ridge", Pick, "Its index or unique name.")]),
        command("set-extent", E,
                "Set the map the island is shaped on (ground grid, tiles, minimap); the climb islands moor 5 km north of it. Refused if the coast, a road or a junction would come within 1 km of its edge, or an islet past it.",
                vec![
            req("minX", Number, "West edge, km east of the island's centre."),
            req("minY", Number, "South edge, km north."),
            req("maxX", Number, "East edge, km east."),
            req("maxY", Number, "North edge, km north."),
        ]),
        command("set-climate", E, "Set a climate of the design's own: a library climate changed field by field, or a new one from another.",
                crate::climates::params()),
        command("remove-climate", E, "Remove a climate of the design's own; a library climate of that name takes its place.",
                vec![req("name", String, "The climate's name.")]),
    ]
    .into_iter()
    .chain(crate::river_edit::commands())
    .chain(crate::map_edit::commands())
    .collect()
}

fn queries() -> Vec<Command> {
    use Kind::Query as Q;
    vec![
        command("summary", Q, "Counts, total road, the routes and any problems: start here.", vec![]),
        command("list", Q, "List junctions, roads, regions, landmarks, towns, bridges or islets with their indexes.", vec![
            req("what", one_of(&["junctions", "roads", "regions", "landmarks", "towns", "bridges", "islets", "climates"]), "Which."),
        ]),
        command("show-climate", Q, "A climate's profile as the engine uses it, where it comes from and the regions in it.", vec![
            req("name", String, "The climate's name."),
        ]),
        command("show-road", Q, "A road's design, length, climbing, steepest grade and the routes and segments on it.", vec![
            req("road", String, "The road's name."),
        ]),
        command("routes", Q, "Every route's length and climbing, and what changed since the design was opened.", vec![]),
        command("profile", Q, "Elevation profile of a road or route: [distance m, road m, ground m] every step metres.", vec![
            p("road", String, "A road's name."), p("route", String, "Or a route's id."),
            p("river", String, "Or a river's name: [distance m, water m, bed m, crest m, ground m] along it."),
            p("step", Number, "Metres between points (100 if unset)."),
        ]),
        command("coast", Q, "The coast's points in order round the island: index, [x, y] km, kind and cliff height.", vec![]),
        command("validate", Q, "Check the design: roads joined and rideable, routes resolving, climbs intact, landmarks clear.", vec![]),
        command("lint", Q, "Check the map against docs/MAP-DESIGN.md's checklist: straight coasts and borders, appendages, ribbons, shares of the land, climate buffers, real windows' spacing, blobs, gravel dead ends and lagoon mouths; each finding with its place and a fix.", vec![
            p("checks", Strings, "Only these checks: straight-coast, straight-edge, appendage, ribbon, share, climate-buffer, window-spacing, blob, gravel, lagoon-mouth (all if unset)."),
        ]),
        command("diff", Q, "The lines of aeolia.json the edits changed, as a unified diff against the design as opened.", vec![]),
        command("render", Q, "Draw the design (relief, land cover, water, roads, junctions, landmarks) as a PNG; MCP returns the image.", vec![
            p("out", String, "PNG path to write (a temporary file if unset)."),
            p("center", Point, "Middle of the view, [x, y] km (the whole island if unset)."),
            p("span", Number, "Width of the view, km."),
            p("size", Integer, "Width in pixels (800 if unset)."),
            p("highlight", String, "A road or route id to draw over the rest."),
            p("contours", Number, "Draw a contour line every this many metres of height (none if unset)."),
            p("labels", one_of(&["levels"]), "levels: write each river point's water level beside it."),
            p("fast", Boolean, "A draft in about a second after a shaping edit: the ground built only under the view, at about a pixel's size."),
        ]),
        command("show-river", Q, "A river's length, fall, levels, width range, banks, flow, structures and the roads crossing it; every river in brief if unset.", vec![
            p("river", String, "The river's name."),
        ]),
    ]
}

fn session() -> Vec<Command> {
    use Kind::Session as S;
    vec![
        command("batch", S, "Make several edits as one: all or none.", vec![
            req("edits", Edits, "[{\"command\": \"move-road-point\", \"args\": {…}}, …]"),
        ]),
        command("undo", S, "Undo the last edit.", vec![]),
        command("redo", S, "Redo the last undone edit.", vec![]),
        command("history", S, "The edits that can be undone and redone.", vec![]),
        command("save", S, "Write the design to its file (edits save themselves unless autosave is off), or a copy to out.", vec![
            p("out", String, "Another path to write a copy to."),
        ]),
        command("reload", S, "Re-read the design file, dropping undo and redo: after it changed on disk.", vec![]),
    ]
}

fn assets() -> Vec<Command> {
    use Kind::Asset as A;
    vec![
        command("assets-list", A,
                "List the world's model files (bikes, riders, spectators, animals, buildings, trees, nature, props): levels, counts, variants.",
                vec![
            p("category", one_of(&CATEGORIES), "Only this category."),
            p("search", String, "Only ids or names containing this."),
        ]),
        command("assets-show", A, "One asset in full: levels with triangles, vertices, size and textures, variants, animations and its checks.", vec![
            req("id", String, "The asset's id, as assets-list gives it (trees/broadleaf_0)."),
        ]),
        command("assets-check", A,
                "Vet assets against the world's budgets: triangles and vertices per level, textures, missing levels, scale, pivot.",
                vec![p("id", String, "One asset (every asset if unset).")]),
        command("assets-snapshot", A,
                "Render an asset alone in the ride engine (its shaders and light) as a PNG; MCP returns the image.", vec![
            req("id", String, "A model file's id, or the <kind>-<variant> a model file stands in for (house-2)."),
            p("compare", String, "Another model file to stand beside it."),
            p("variant", String, "A variant by name: a spectator's gesture, an animal's pose, a rider's kit-<colour>."),
            p("angle", one_of(&ANGLES), "Where the camera looks from (three-quarter if unset)."),
            p("levels", one_of(&LEVEL_VIEWS), "Levels of detail to show side by side, or one (all if unset)."),
            p("time", one_of(&TIMES), "Time of day (midday if unset)."),
            p("weather", one_of(&WEATHERS), "Weather (clear if unset)."),
            p("wireframe", Boolean, "Not drawn by the ride engine: refused if set."),
            p("backdrop", one_of(&["ground", "plain"]), "Stand it on grass or against the sky alone."),
            p("size", String, "Pixels as WIDTHxHEIGHT (960x640 if unset)."),
            p("out", String, "PNG path to write (a temporary file if unset)."),
        ]),
    ]
}

/// The placed models (spec/composites/island-level.md, step 2): edits over the level's instances, by stable id.
fn instances() -> Vec<Command> {
    use Kind::Instance as I;
    let id = || req("id", String, "The instance's id, as instances, instance-at or show-instance give it.");
    let model = "A model as <kind>-<variant>, the name its asset file replaces (house-2, broadleaf-0, lampPost-0).";
    vec![
        command("add-instance", I, "Place a model by hand: on land (boats afloat), off the roads, clear of other models.", vec![
            req("model", String, model),
            req("x", Number, "km east of the island's centre."), req("y", Number, "km north of the island's centre."),
            p("yaw", Number, "Degrees it's turned, counter-clockwise seen from above (0: as modelled)."),
            p("scale", Number, "Its size, 0.25 to 4 (1 if unset)."),
        ]),
        command("move-instance", I, "Move a placed model on the ground; it stands on the terrain there.", vec![
            id(), req("x", Number, "New km east."), req("y", Number, "New km north."),
        ]),
        command("turn-instance", I, "Turn a placed model about its up axis.", vec![
            id(), req("yaw", Number, "Degrees counter-clockwise seen from above."),
        ]),
        command("scale-instance", I, "Scale a placed model, 0.25 to 4.", vec![id(), req("scale", Number, "Its new size, 0.25 to 4.")]),
        command("remove-instance", I, "Remove a placed model (generated ones stay removed when the generator runs again).", vec![id()]),
        command("duplicate-instance", I, "Copy a placed model as a hand-placed one, beside it or at a point.", vec![
            id(), p("x", Number, "km east (beside the original if unset)."), p("y", Number, "km north."),
        ]),
        command("lock-instance", I, "Lock a placed model (or unlock it): brushes leave it be, and it can't be moved or removed while locked.", vec![
            id(), p("locked", Boolean, "true to lock (the default), false to unlock."),
        ]),
        command("paint-cover", I, "Paint the baked level's ground cover over a circle: a class the clutter scatters from, or the ground kept clear of scatter (keepClear=false lets it grow again).", vec![
            req("x", Number, "km east."), req("y", Number, "km north."),
            p("radius", Number, "Metres, up to 200 (10 if unset)."),
            p("class", String, "sea, water, sand, mud, grass, lawn, yard, polder, pasture, heath, dunes, marsh, vines-x, vines-y, alpine, rock or woodland."),
            p("keepClear", Boolean, "true keeps the ground clear of scatter, false lets it grow."),
        ]),
        command("set-junction-piece", I, "Name a junction's piece in the baked level's roads.json; the junction is rebuilt with it.", vec![
            req("junction", String, "The junction's id."),
            req("kind", String, "through, t, crossroads, yFork, shallowMerge, miniRoundabout, townSquare, or auto for the pick's own."),
        ]),
    ]
}

fn instance_queries() -> Vec<Command> {
    use Kind::Query as Q;
    let at = || vec![req("x", Number, "km east."), req("y", Number, "km north.")];
    vec![
        command("instances", Q, "The placed models round a point, nearest first: id, model, where, yaw, scale, source and locked.", with(at(), vec![
            p("radius", Number, "Metres round the point, up to 300 (50 if unset)."),
            p("model", String, "Only this model (<kind>-<variant>)."),
        ])),
        command("instance-at", Q, "The placed model nearest a point.", with(at(), vec![
            p("radius", Number, "Metres to look within, up to 300 (3 if unset)."),
            p("model", String, "Only this model (<kind>-<variant>)."),
        ])),
        command("show-instance", Q, "One placed model by id.", vec![req("id", String, "The instance's id.")]),
        command("cover-at", Q, "The baked level's ground cover class at a point, and whether it's kept clear of scatter.", at()),
        command("junction-piece", Q, "A junction's piece: its type, whether it was named, the pick's own and the types that fit.", vec![
            p("junction", String, "The junction's id (or give x and y)."),
            p("x", Number, "km east: the nearest junction."), p("y", Number, "km north."),
            p("radius", Number, "Metres to look within (30 if unset)."),
        ]),
    ]
}

pub fn table() -> Vec<Command> {
    let mut all = edits();
    all.extend(instances());
    all.extend(queries());
    all.extend(instance_queries());
    all.extend(session());
    all.extend(assets());
    all
}
