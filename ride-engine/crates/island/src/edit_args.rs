//! Edits back to their command name and JSON arguments, as the CLI's journal and replies spell them.
use crate::edit::*;
use crate::json::Json;

impl Edit {
    /// The command's name, as the CLI spells it.
    pub fn command(&self) -> &'static str {
        use Edit::*;
        match self {
            AddJunction { .. } => "add-junction",
            MoveJunction { .. } => "move-junction",
            RenameJunction { .. } => "rename-junction",
            SetJunctionElevation { .. } => "set-junction-elevation",
            RemoveJunction { .. } => "remove-junction",
            AddRoad { .. } => "add-road",
            RemoveRoad { .. } => "remove-road",
            SetRoad { .. } => "set-road",
            MoveRoadPoint { .. } => "move-road-point",
            InsertRoadPoint { .. } => "insert-road-point",
            RemoveRoadPoint { .. } => "remove-road-point",
            SetRoadPoint { .. } => "set-road-point",
            AddTunnel { .. } => "add-tunnel",
            SetTunnel { .. } => "set-tunnel",
            RemoveTunnel { .. } => "remove-tunnel",
            PaintRegion { .. } => "paint-region",
            SetRegion { .. } => "set-region",
            RemoveRegion { .. } => "remove-region",
            MoveRegionPoint { .. } => "move-region-point",
            InsertRegionPoint { .. } => "insert-region-point",
            RemoveRegionPoint { .. } => "remove-region-point",
            SetTown { .. } => "set-town",
            RemoveTown { .. } => "remove-town",
            SetCentre { .. } => "set-centre",
            AddLandmark { .. } => "add-landmark",
            MoveLandmark { .. } => "move-landmark",
            RemoveLandmark { .. } => "remove-landmark",
            SetBridge { .. } => "set-bridge",
            RemoveBridge { .. } => "remove-bridge",
            SetHub { .. } => "set-hub",
            MoveCoastPoint { .. } => "move-coast-point",
            InsertCoastPoint { .. } => "insert-coast-point",
            RemoveCoastPoint { .. } => "remove-coast-point",
            SetCoastPoint { .. } => "set-coast-point",
            AddRidge { .. } => "add-ridge",
            RemoveRidge { .. } => "remove-ridge",
            SetClimate { .. } => "set-climate",
            RemoveClimate { .. } => "remove-climate",
            AddFlat { .. } => "add-flat",
            RemoveFlat { .. } => "remove-flat",
            AddLake { .. } => "add-lake",
            RemoveLake { .. } => "remove-lake",
            AddIslet { .. } => "add-islet",
            RemoveIslet { .. } => "remove-islet",
            SetExtent { .. } => "set-extent",
            AddSector { .. } => "add-sector",
            RemoveSector { .. } => "remove-sector",
            River(r) => r.command(),
            Map(m) => m.command,
        }
    }

    /// Its arguments, read back by `Edit::new`.
    pub fn args(&self) -> Json {
        if let Edit::River(r) = self {
            return r.args();
        }
        if let Edit::Map(m) = self {
            return m.args.clone();
        }
        let mut o = Json::object(vec![]);
        let mut put = |key: &str, value: Option<Json>| {
            if let Some(v) = value {
                o.put(key, v)
            }
        };
        let num = |v: Option<f64>| v.map(Json::num);
        let str = |v: &Option<String>| v.as_ref().map(Json::str);
        let s = |v: &str| Some(Json::str(v));
        let n = |v: f64| Some(Json::num(v));
        let i = |v: i64| Some(Json::num(v as f64));
        let pick = |p: &Pick| {
            Some(match p {
                Pick::Index(i) => Json::num(*i as f64),
                Pick::Name(n) => Json::str(n),
            })
        };
        let points = |list: &[Vec<f64>]| Some(Json::array(list.iter().map(|p| Json::numbers(p)).collect()));
        let road = |put: &mut dyn FnMut(&str, Option<Json>), st: &RoadSettings| {
            put("name", str(&st.name));
            put("from", str(&st.from));
            put("to", str(&st.to));
            put("class", str(&st.road_class));
            put("radius", num(st.radius));
            put("wiggle", num(st.wiggle));
            put("grade", str(&st.grade));
            put("maxGrade", num(st.max_grade));
            put("lift", num(st.lift));
            put("reach", num(st.reach));
            put("smoothing", num(st.smoothing));
            put("patched", st.patched.map(Json::bool));
            put("deck", str(&st.deck));
            put("town", st.town.as_ref().map(|t| Json::array(t.iter().map(|&(a, b)| Json::numbers(&[a, b])).collect())));
            put("sunken", st.sunken.as_ref().map(|t| Json::array(t.iter().map(|&(a, b)| Json::numbers(&[a, b])).collect())));
            put("sectors", st.sectors.as_ref().map(|s| crate::sectors::to_json(s)));
        };
        let region = |put: &mut dyn FnMut(&str, Option<Json>), st: &RegionSettings| {
            put("name", str(&st.name));
            put("biome", str(&st.biome));
            put("base", num(st.base));
            put("relief", num(st.relief));
            put("scale", num(st.scale));
            put("forest", num(st.forest));
            put("weight", num(st.weight));
            put("climate", str(&st.climate));
        };
        let spot = |put: &mut dyn FnMut(&str, Option<Json>), sp: &Spot, heading: Option<f64>| {
            match sp {
                Spot::Point(x, y) => put("point", Some(Json::numbers(&[*x, *y]))),
                Spot::Moored(x, y) => put("moored", Some(Json::numbers(&[*x, *y]))),
                Spot::Road(r, f, side) => {
                    put("road", s(r));
                    put("fraction", n(*f));
                    put("side", n(*side));
                }
            }
            put("heading", num(heading));
        };
        use Edit::*;
        match self {
            AddJunction { id, name, x, y, elevation } => {
                put("id", s(id));
                put("name", s(name));
                put("x", n(*x));
                put("y", n(*y));
                put("elevation", num(*elevation));
            }
            MoveJunction { id, x, y } => {
                put("junction", s(id));
                put("x", n(*x));
                put("y", n(*y));
            }
            RenameJunction { id, name } => {
                put("junction", s(id));
                put("name", s(name));
            }
            SetJunctionElevation { id, elevation } => {
                put("junction", s(id));
                put("elevation", Some(num(*elevation).unwrap_or_else(Json::null)));
            }
            RemoveJunction { id } => put("junction", s(id)),
            AddRoad { name, from, to, path, settings } => {
                put("name", s(name));
                put("from", s(from));
                put("to", s(to));
                put("path", points(path));
                road(&mut put, settings);
            }
            RemoveRoad { name } => put("road", s(name)),
            SetRoad { name, settings } => {
                put("road", s(name));
                road(&mut put, settings);
            }
            MoveRoadPoint { road: r, index, x, y } => {
                put("road", s(r));
                put("index", i(*index));
                put("x", n(*x));
                put("y", n(*y));
            }
            InsertRoadPoint { road: r, index, x, y, radius } => {
                put("road", s(r));
                put("index", i(*index));
                put("x", n(*x));
                put("y", n(*y));
                put("radius", num(*radius));
            }
            RemoveRoadPoint { road: r, index } => {
                put("road", s(r));
                put("index", i(*index));
            }
            SetRoadPoint { road: r, index, radius, pin } => {
                put("road", s(r));
                put("index", i(*index));
                put("radius", num(*radius));
                put("pin", num(*pin));
            }
            AddTunnel { road: r, from, to, style, name } => {
                put("road", s(r));
                put("from", n(*from));
                put("to", n(*to));
                put("style", s(style));
                put("name", str(name));
            }
            SetTunnel { road: r, index, from, to, style, name } => {
                put("road", s(r));
                put("index", i(*index));
                put("from", num(*from));
                put("to", num(*to));
                put("style", str(style));
                put("name", str(name));
            }
            RemoveTunnel { road: r, index } => {
                put("road", s(r));
                put("index", i(*index));
            }
            PaintRegion { polygon, settings } => {
                put("polygon", points(polygon));
                region(&mut put, settings);
            }
            SetRegion { pick: p, settings } => {
                put("region", pick(p));
                region(&mut put, settings);
            }
            RemoveRegion { pick: p } => put("region", pick(p)),
            MoveRegionPoint { pick: p, index, x, y } | InsertRegionPoint { pick: p, index, x, y } => {
                put("region", pick(p));
                put("index", i(*index));
                put("x", n(*x));
                put("y", n(*y));
            }
            RemoveRegionPoint { pick: p, index } => {
                put("region", pick(p));
                put("index", i(*index));
            }
            SetTown { junction, kind, style } => {
                put("junction", s(junction));
                put("kind", s(kind));
                if let Some(style) = style {
                    put("style", s(style));
                }
            }
            RemoveTown { junction } => put("junction", s(junction)),
            SetCentre { junction, paving, metres } => {
                put("junction", s(junction));
                put("paving", s(paving));
                put("metres", n(*metres));
            }
            AddLandmark { kind, name, spot: sp, heading } => {
                put("kind", s(kind));
                put("name", s(name));
                spot(&mut put, sp, *heading);
            }
            MoveLandmark { pick: p, spot: sp, heading } => {
                put("landmark", pick(p));
                spot(&mut put, sp, *heading);
            }
            RemoveLandmark { pick: p } => put("landmark", pick(p)),
            RemoveBridge { island } => put("island", s(island)),
            SetHub { plaza, climbs } => {
                put("plaza", s(plaza));
                put("climbs", Some(Json::array(climbs.iter().map(|c| Json::str(c)).collect())));
            }
            SetBridge { island, settings: st } => {
                put("island", s(island));
                put("bridgehead", str(&st.bridgehead));
                put("foot", st.foot.as_ref().map(|f| Json::numbers(f)));
                put("heading", num(st.heading));
                put("kind", str(&st.kind));
                put("name", str(&st.name));
                if let Some(e) = st.foot_elevation {
                    put("footElevation", Some(num(e).unwrap_or_else(Json::null)));
                }
            }
            MoveCoastPoint { index, x, y } => {
                put("index", i(*index));
                put("x", n(*x));
                put("y", n(*y));
            }
            InsertCoastPoint { index, x, y, kind, height } => {
                put("index", i(*index));
                put("x", n(*x));
                put("y", n(*y));
                put("kind", s(kind));
                put("height", num(*height));
            }
            RemoveCoastPoint { index } => put("index", i(*index)),
            SetCoastPoint { index, kind, height } => {
                put("index", i(*index));
                put("kind", str(kind));
                put("height", num(*height));
            }
            AddRidge { name, line, slope } => {
                put("name", s(name));
                put("line", points(line));
                put("slope", n(*slope));
            }
            RemoveRidge { pick: p } => put("ridge", pick(p)),
            SetClimate { name, from, fields } => {
                put("name", s(name));
                put("from", from.as_ref().map(|f| Json::str(f)));
                for (k, v) in fields {
                    put(k, Some(v.clone()));
                }
            }
            RemoveClimate { name } => put("name", s(name)),
            AddFlat { name, x, y, inner, outer, level } => {
                put("name", s(name));
                put("x", n(*x));
                put("y", n(*y));
                put("inner", n(*inner));
                put("outer", n(*outer));
                put("level", n(*level));
            }
            RemoveFlat { pick: p } => put("flat", pick(p)),
            AddLake { name, level, polygon } => {
                put("name", s(name));
                put("level", n(*level));
                put("polygon", points(polygon));
            }
            RemoveLake { pick: p } => put("lake", pick(p)),
            AddIslet { name, coast } => {
                put("name", s(name));
                let rows = coast.iter().map(|c| {
                    let mut row = vec![Json::num(c.x), Json::num(c.y), Json::str(&c.kind)];
                    row.extend(c.height.map(Json::num));
                    Json::array(row)
                });
                put("coast", Some(Json::array(rows.collect())));
            }
            RemoveIslet { pick: p } => put("islet", pick(p)),
            AddSector { road: r, sector } => {
                put("road", s(r));
                put("from", n(sector.from));
                put("to", n(sector.to));
                put("surface", s(&sector.surface));
                put("name", str(&sector.name));
            }
            RemoveSector { road: r, index } => {
                put("road", s(r));
                put("index", i(*index));
            }
            SetExtent { min_x, min_y, max_x, max_y } => {
                put("minX", n(*min_x));
                put("minY", n(*min_y));
                put("maxX", n(*max_x));
                put("maxY", n(*max_y));
            }
            River(_) => unreachable!("written by RiverEdit::args"),
            Map(_) => unreachable!("kept by MapEdit"),
        }
        o
    }
}
