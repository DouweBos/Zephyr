//! The map-shaping edits (spec/composites/island-editor.md, Map tools): locks, coast and region shaping, ridges and
//! imports. Each keeps its command and arguments as given, checked when made, so it reads back as it was spelled.
use crate::commands::{command, one_of, p, req, Command, Kind, Shape};
use crate::edit::R;
use crate::json::Json;

#[derive(Clone, Debug, PartialEq)]
pub struct MapEdit {
    pub command: &'static str,
    pub args: Json,
}

/// The map edits built so far, in the table's order.
pub const NAMES: &[&str] = &["set-lock", "roughen-coast", "grow-regions", "add-range", "ria-bay", "fjord", "escarpment", "badlands", "clear-badlands", "remove-basin", "import-coast", "set-seabed", "set-track", "set-crossing"];

pub fn commands() -> Vec<Command> {
    use Kind::Edit as E;
    use Shape::*;
    let all = vec![
        command("set-lock", E, "Lock real or finished things so no edit moves, reshapes or removes them, or free them: coast points by index span or area, a road, region or junction; real names the 1:1 window they belong to (and locks them).", vec![
            p("coast", Point, "Coast points [from, to] by index, inclusive, running on round the ring (from > to wraps)."),
            p("area", Polygon, "Or every coast point inside this polygon, [[x, y], …] km."),
            p("islet", String, "The islet whose points coast or area pick, instead of the main coast."),
            p("road", String, "A road's name."),
            p("region", String, "A region's name."),
            p("junction", String, "A junction's id."),
            p("locked", Boolean, "true locks (the default), false frees, taking real off too."),
            p("real", NullableString, "The real window's name (Golden Gate): real things are locked and lint exempts them; null takes it off."),
        ]),
        command("roughen-coast", E, "Give a stretch of coast natural detail at every scale: headlands and bays of about amplitude metres, coves within them and small detail last, in a character, with new points every step metres; locked and real points and dykes stay exactly where they are.", vec![
            req("from", Integer, "First coast point of the stretch, by index."),
            req("to", Integer, "Last coast point, inclusive (from > to wraps round the ring)."),
            p("amplitude", Number, "How far the largest headlands and bays reach either side, metres (120 if unset); smaller scales are smaller."),
            p("character", one_of(&crate::map_roughen::Character::NAMES), "mixed (the default), rocky (more medium headlands and coves) or sandy (long smooth arcs, a rare spit)."),
            p("step", Number, "Metres between the new points (150 if unset)."),
            p("seed", Integer, "The noise's seed (1 if unset): another seed, another coast."),
            p("islet", String, "An islet's ring instead of the main coast."),
        ]),
        command("grow-regions", E, "Redraw regions' borders from the terrain: each region claims the land its rules fit (height, slope, aspect, rain shadow, distance to the sea), inside a search area, and its polygon is traced from what it won.", vec![
            req("rules", Edits, "[{region, minHeight?, maxHeight?, minSlope?, maxSlope?, aspect? (facing: n, ne, e, …, or degrees), aspectWidth? (degrees, 90), shadow? (lee|windward), wind? (degrees the wind comes from, 250), maxCoast? (km from the sea), priority?}, …]: the first rule a cell fits, by priority then order, wins it."),
            p("area", Polygon, "Where to grow, [[x, y], …] km (the regions' own polygons grown by margin if unset); a named region outside it is lost."),
            p("within", Polygon, "Or redraw only inside this polygon, km: outside it every named region keeps its outline point for point, and cells no rule fits keep their region."),
            p("margin", Number, "How far past the named regions' polygons they may grow, km (1.5 if unset)."),
            p("cell", Number, "Grid metres (100 if unset)."),
            p("smooth", Integer, "Passes of majority smoothing so borders don't fray (2 if unset)."),
        ]),
        command("add-range", E, "Add a range of hill country: a crest polyline with noise along it, peaks and side spurs branching off it (gullies between), as several ridges in the design; not a single cone.", vec![
            req("name", String, "A unique name; spurs are named after it."),
            req("line", Path, "The main crest, [[x, y, crest m], …] km."),
            p("slope", Number, "How steeply its flanks fall, metres a km (300 if unset)."),
            p("spurs", Integer, "Side spurs either side (about one per 1.2 km of crest if unset)."),
            p("spurLength", Number, "Their length, km (about a quarter of the crest, 1.5 at most, if unset)."),
            p("jitter", Number, "Metres the crest wanders and heights vary (80 if unset)."),
            p("seed", Integer, "The noise's seed (1 if unset)."),
        ]),
        command("ria-bay", E, "Drown a river valley into the coast as a ria: a long branching inlet narrowing inland, its shores cliffed or beach, cut into the coast between two coast points.", vec![
            req("from", Integer, "The coast point where its mouth begins, by index."),
            req("to", Integer, "Where its mouth ends (the points between are replaced)."),
            req("head", Point, "Its head inland, [x, y] km."),
            p("branches", Integer, "Side arms (2 if unset)."),
            p("kind", one_of(&["cliff", "beach", "flat"]), "Its shores' kind (cliff if unset)."),
            p("height", Number, "A cliffed shore's height, metres (40 if unset)."),
            p("seed", Integer, "The noise's seed (1 if unset)."),
        ]),
        command("fjord", E, "Carve a fjord into the coast along a path: a long, narrow, steep-walled inlet with a rounded head, a shallow sill at its mouth and a basin deepening inland then shallowing at its head, curving side arms and hanging valleys, its walls rising straight from the water into high ground that falls back over several km; the coast and design basins.", vec![
            req("name", String, "The fjord's name, for its basins."),
            req("from", Integer, "The coast point where its mouth begins, by index."),
            req("to", Integer, "Where its mouth ends (the points between are replaced)."),
            req("path", Path, "Its course inland from the mouth, [[x, y], …] km, 5 to 20 km in all; bends are rounded."),
            p("width", Number, "Its width, km, 0.5 to 2 (1 if unset)."),
            p("walls", Number, "The walls' height, metres, 75% of it at the mouth rising to 115% at the head (600 if unset)."),
            p("depth", Number, "The basin's depth, metres (150 if unset)."),
            p("sill", Number, "The sill's depth at the mouth, metres (15% of the basin's, 150 m's at most, if unset)."),
            p("head", Number, "The water's depth at its head, metres (8 if unset)."),
            p("arms", Integer, "Side arms, 0 to 6 (2 if unset)."),
            p("hanging", Integer, "Hanging valleys, small U-valleys whose floors end high on the walls, 0 to 6 (2 if unset)."),
            p("kind", one_of(&["cliff", "beach", "flat"]), "Its shores' kind (cliff if unset)."),
            p("height", Number, "A cliffed shore's height at the water, metres, the walls rising from it (20 if unset)."),
            p("shores", Number, "How far either side of the mouth the open coast is roughened into headlands and coves, km, 0 to 15 (6 if unset; 0 leaves it)."),
            p("islet", String, "Carve into this islet's coast rather than the main one."),
            p("seed", Integer, "The noise's seed (1 if unset)."),
        ]),
        command("escarpment", E, "Raise a table edge: a ragged escarpment along a line, the high side a region at a height with forked re-entrants cut back into it, its edge sharp (the top breaking straight into a cliff with talus below).", vec![
            req("name", String, "The table's region name (made, or reshaped if it exists)."),
            req("line", Path, "The escarpment's foot, [[x, y], …] km, the table on its left as it runs."),
            p("height", Number, "The table's height, metres (required unless edgeOnly, which takes the region's base)."),
            p("depth", Number, "How far the table reaches back from the edge, km (4 if unset)."),
            p("edgeOnly", Boolean, "Reshape only an existing region's rim: the stretch of its outline along the line becomes the notched, sharp edge; the rest of its outline and all its settings stay."),
            p("reentrants", Integer, "Re-entrants cut back into the edge (one per 1.5 km if unset)."),
            p("biome", one_of(&world::design::Biome::NAMES), "The table's biome (heath if unset)."),
            p("seed", Integer, "The noise's seed (1 if unset)."),
        ]),
        command("badlands", E, "Turn a plateau region into mesa country: its edge broken into spurs and branching box canyons cut back into the table, the top breaking straight into a cliff with talus below, buttes standing off it as small tables, and its top given a network of washes feeding the canyons, low dunes and a tilt; seeded, and refused if a road would go over its grade.", vec![
            req("region", String, "The plateau's region."),
            p("edge", Path, "The stretch of its outline to break, [[x, y], …] km along it (all of it if unset)."),
            p("height", Number, "The table's height, metres (the region's base if unset)."),
            p("foot", Number, "The ground below the edge, metres (the default region's base if unset)."),
            p("canyons", Integer, "Canyons cut back into the edge (one per 3.5 km if unset)."),
            p("spurs", Integer, "Spurs standing out from it (one per 4 km if unset)."),
            p("buttes", Integer, "Buttes off the edge, varied in size, elongated, some lobed or notched, a few with a caprock step (one per spur, at least two, if unset)."),
            p("washes", Integer, "Washes draining off the rim on the downhill side, besides each canyon's feeder (5 if unset)."),
            p("tilt", Number, "How far the top falls, metres a km (15 if unset; 0 for none)."),
            p("tiltToward", Number, "The bearing it falls toward, degrees (0, north, if unset)."),
            p("dunes", Number, "The dunes' height, metres (6 if unset; 0 for none)."),
            p("wind", Number, "The bearing the wind blows toward, degrees, the dunes' crests across it (70 if unset)."),
            p("seed", Integer, "The noise's seed (1 if unset)."),
            p("replace", Boolean, "Clear the region's badlands first (as clear-badlands does) and make them again, rather than refusing."),
        ]),
        command("clear-badlands", E, "Take a region's badlands off so they can be made again: its surface, sharp edge and buttes removed, and its outline and edge put back as they were before.", vec![
            req("region", String, "The plateau's region."),
        ]),
        command("remove-basin", E, "Remove a design basin by name or index; a fjord's takes the arms it made (<name> arm N) with it. The coast it was carved into stays.", vec![
            req("basin", Pick, "The basin's name or index."),
            p("arms", Boolean, "false keeps a fjord's arms (true if unset)."),
        ]),
        command("import-coast", E, "Splice a real coastline into the coast from GeoJSON (a cached file or OpenStreetMap's coastline), turned, moved and scaled, between two coast points; landmarks it must keep are checked, and the new points are marked real.", vec![
            req("source", String, "A GeoJSON file (LineString or Polygon features, lon/lat) or osm:<south,west,north,east> (fetched once into the cache folder)."),
            req("window", String, "The real window's name, written on every new point."),
            req("from", Integer, "The coast point the splice starts after."),
            req("to", Integer, "The coast point it ends before (the points between are replaced)."),
            req("origin", Point, "The [lon, lat] that lands on at."),
            req("at", Point, "Where the origin lands, [x, y] km."),
            p("rotate", Number, "Degrees anticlockwise (0 if unset)."),
            p("scale", Number, "1 is 1:1 (1 if unset)."),
            p("landmarks", Edits, "[{name, lon, lat}, …]: real places that must end up on land, within tolerance of the coast they stood by."),
            p("simplify", Number, "Metres of detail dropped (Douglas-Peucker, 20 if unset)."),
            p("kind", one_of(&["cliff", "beach", "flat", "dune", "dyke"]), "The new points' kind (beach if unset)."),
            p("cache", String, "Folder for fetched coastlines (ride-engine/tests/fixtures/coast if unset)."),
        ]),
        command("set-seabed", E, "How the seabed falls away from the coast: blended averages the coast's kinds along the shore, so a cliff beside a beach leaves no wedge; nearest (the default) takes the nearest edge's, as the shipped island is shaped.", vec![
            req("mode", one_of(&["blended", "nearest"]), "blended or nearest."),
        ]),
        command("set-track", E, "Make a road a gravel track of a class, which sets the grade it may climb at when it sets none (doubletrack 12%, narrow 15%, past 16% allowed like a lane), and say how its gravel rides.", vec![
            req("road", String, "The road's name."),
            p("track", NullableString, "doubletrack or narrow; null makes it a road again (10% unless maxGrade says)."),
            p("gravel", NullableString, "hardpack, fine, chunky, sand or forest; null takes it off."),
        ]),
        command("set-crossing", E, "A gravel track over a paved road at grade, the road kept whole: the junction the tracks meet at is snapped onto the road, which is pinned to its height there. Routes ride straight over; turning onto the road there is not yet possible.", vec![
            req("road", String, "The paved road crossed, kept whole."),
            req("junction", String, "The junction the crossing tracks end at, within 100 m of the road."),
            p("remove", Boolean, "Takes the crossing off (the junction stays where it is)."),
        ]),    ];
    all.into_iter().filter(|c| NAMES.contains(&c.name.as_str())).collect()
}

impl MapEdit {
    pub fn new(command: &str, args: &Json) -> R<MapEdit> {
        let command = *NAMES.iter().find(|n| **n == command).ok_or_else(|| format!("no edit called {command}"))?;
        crate::map_apply::check(command, args)?;
        Ok(MapEdit { command, args: args.clone() })
    }
}
