//! Decoding `aeolia.json` with the same required and optional keys and defaults as ZephyrKit.
use super::*;
use serde_json::Value;

type R<T> = Result<T, String>;

fn get<'a>(o: &'a Value, key: &str, at: &str) -> R<&'a Value> {
    match o.get(key) {
        Some(v) if !v.is_null() => Ok(v),
        _ => Err(format!("{at}: missing {key}")),
    }
}
fn opt<'a>(o: &'a Value, key: &str) -> Option<&'a Value> {
    o.get(key).filter(|v| !v.is_null())
}
fn num(v: &Value, at: &str) -> R<f64> {
    v.as_f64().ok_or_else(|| format!("{at}: expected a number"))
}
fn string(v: &Value, at: &str) -> R<String> {
    v.as_str().map(str::to_owned).ok_or_else(|| format!("{at}: expected a string"))
}
fn array<'a>(v: &'a Value, at: &str) -> R<&'a Vec<Value>> {
    v.as_array().ok_or_else(|| format!("{at}: expected an array"))
}
fn numbers(v: &Value, at: &str) -> R<Vec<f64>> {
    array(v, at)?.iter().map(|n| num(n, at)).collect()
}
fn points(v: &Value, at: &str) -> R<Vec<Vec<f64>>> {
    array(v, at)?.iter().map(|p| numbers(p, at)).collect()
}
fn opt_num(o: &Value, key: &str, at: &str) -> R<Option<f64>> {
    opt(o, key).map(|v| num(v, &format!("{at}.{key}"))).transpose()
}
fn opt_str(o: &Value, key: &str, at: &str) -> R<Option<String>> {
    opt(o, key).map(|v| string(v, &format!("{at}.{key}"))).transpose()
}
fn list<T>(o: &Value, key: &str, f: impl Fn(&Value, &str) -> R<T>) -> R<Vec<T>> {
    array(get(o, key, "design")?, key)?.iter().enumerate().map(|(i, v)| f(v, &format!("{key}[{i}]"))).collect()
}
fn object<'a>(v: &'a Value, at: &str) -> R<&'a Value> {
    if v.is_object() { Ok(v) } else { Err(format!("{at}: expected an object")) }
}
fn integer(v: &Value, at: &str) -> R<i64> {
    match v.as_f64() {
        Some(n) if n == n.trunc() => Ok(n as i64),
        _ => Err(format!("{at}: expected a whole number")),
    }
}

fn region(v: &Value, at: &str) -> R<Region> {
    object(v, at)?;
    let biome = string(get(v, "biome", at)?, at)?;
    Ok(Region {
        name: opt_str(v, "name", at)?.unwrap_or_default(),
        biome: Biome::named(&biome).ok_or_else(|| format!("{at}: no biome {biome}"))?,
        base: num(get(v, "base", at)?, at)?,
        relief: num(get(v, "relief", at)?, at)?,
        scale: num(get(v, "scale", at)?, at)?,
        forest: num(get(v, "forest", at)?, at)?,
        polygon: opt(v, "polygon").map(|p| points(p, at)).transpose()?.unwrap_or_default(),
        weight: opt_num(v, "weight", at)?.unwrap_or(1.0),
        climate: opt_str(v, "climate", at)?,
        surface: opt(v, "surface").map(|s| surface(s, &format!("{at}.surface"))).transpose()?,
        edge: opt(v, "edge")
            .map(|e| -> R<RegionEdge> {
                let at = format!("{at}.edge");
                Ok(RegionEdge {
                    cliff: num(get(e, "cliff", &at)?, &at)?,
                    talus: num(get(e, "talus", &at)?, &at)?,
                    lines: match opt(e, "lines") {
                        Some(l) => array(l, &at)?.iter().map(|l| points(l, &at)).collect::<R<_>>()?,
                        None => vec![],
                    },
                })
            })
            .transpose()?,
    })
}

fn fixed<const N: usize>(v: Option<&Value>, at: &str) -> R<Option<[f64; N]>> {
    v.map(|p| numbers(p, at).and_then(|n| n.try_into().map_err(|_| format!("{at}: {N} numbers")))).transpose()
}

fn surface(v: &Value, at: &str) -> R<RegionSurface> {
    object(v, at)?;
    Ok(RegionSurface {
        tilt: fixed::<2>(opt(v, "tilt"), &format!("{at}.tilt"))?,
        dunes: fixed::<3>(opt(v, "dunes"), &format!("{at}.dunes"))?,
        washes: match opt(v, "washes") {
            Some(_) => list(v, "washes", |w, at| Ok(Wash { width: num(get(w, "width", at)?, at)?, line: points(get(w, "line", at)?, at)? }))?,
            None => vec![],
        },
    })
}

fn road(v: &Value, at: &str) -> R<RoadPlan> {
    object(v, at)?;
    let class = opt_str(v, "class", at)?;
    let road_class = match class {
        Some(c) => RoadClass::named(&c).ok_or_else(|| format!("{at}: no road class {c}"))?,
        None => RoadClass::Boulevard,
    };
    let grade = match opt_str(v, "grade", at)?.as_deref() {
        None | Some("follow") => Grade::Follow,
        Some("steady") => Grade::Steady,
        Some(g) => return Err(format!("{at}: no grade {g}")),
    };
    let mut sectors = vec![];
    if let Some(rows) = opt(v, "sectors").and_then(Value::as_array) {
        for row in rows {
            let row = array(row, at)?;
            if row.len() < 3 {
                return Err(format!("{at}: a sector is [from, to, surface, name?]"));
            }
            sectors.push(Sector {
                from: num(&row[0], at)?,
                to: num(&row[1], at)?,
                surface: string(&row[2], at)?,
                name: row.get(3).map(|n| string(n, at)).transpose()?,
            });
        }
    }
    let mut town = vec![];
    if let Some(rows) = opt(v, "town").and_then(Value::as_array) {
        for row in rows {
            let row = array(row, at)?;
            if row.len() != 2 {
                return Err(format!("{at}: a town stretch is [from, to]"));
            }
            town.push((num(&row[0], at)?, num(&row[1], at)?));
        }
    }
    let mut sunken = vec![];
    if let Some(rows) = opt(v, "sunken").and_then(Value::as_array) {
        for row in rows {
            let row = array(row, at)?;
            if row.len() != 2 {
                return Err(format!("{at}: a sunken stretch is [from, to]"));
            }
            sunken.push((num(&row[0], at)?, num(&row[1], at)?));
        }
    }
    let mut tunnels = vec![];
    if let Some(rows) = opt(v, "tunnels").and_then(Value::as_array) {
        for row in rows {
            let row = array(row, at)?;
            if row.len() < 3 {
                return Err(format!("{at}: a tunnel is [from, to, style, name?]"));
            }
            let style = string(&row[2], at)?;
            tunnels.push(crate::tunnel::TunnelPlan {
                from: num(&row[0], at)?,
                to: num(&row[1], at)?,
                style: crate::tunnel::TunnelStyle::named(&style).ok_or_else(|| format!("{at}: no tunnel style {style}"))?,
                name: row.get(3).map(|n| string(n, at)).transpose()?,
            });
        }
    }
    let follow = match opt(v, "follow") {
        Some(f) => {
            object(f, at)?;
            Some(Follow {
                coast: opt_num(f, "coast", at)?,
                river: opt_str(f, "river", at)?,
                offset: opt_num(f, "offset", at)?,
            })
        }
        None => None,
    };
    let track = match opt_str(v, "track", at)? {
        Some(t) => Some(Track::named(&t).ok_or_else(|| format!("{at}: track is doubletrack or narrow"))?),
        None => None,
    };
    let gravel = opt_str(v, "gravel", at)?;
    if let Some(g) = &gravel {
        if !GRAVEL_GRADES.contains(&g.as_str()) {
            return Err(format!("{at}: gravel is {}", GRAVEL_GRADES.join(", ")));
        }
    }
    let crossings = match opt(v, "crossings") {
        Some(c) => array(c, at)?.iter().map(|j| string(j, at)).collect::<R<Vec<_>>>()?,
        None => vec![],
    };
    Ok(RoadPlan {
        name: string(get(v, "name", at)?, at)?,
        from: string(get(v, "from", at)?, at)?,
        to: string(get(v, "to", at)?, at)?,
        path: opt(v, "path").map(|p| points(p, at)).transpose()?.unwrap_or_default(),
        radius: opt_num(v, "radius", at)?.unwrap_or(200.0),
        wiggle: opt_num(v, "wiggle", at)?.unwrap_or(0.0),
        road_class,
        grade,
        max_grade: opt_num(v, "maxGrade", at)?.unwrap_or(track.map_or(DEFAULT_MAX_GRADE, Track::max_grade)),
        smoothing: opt(v, "smoothing").map(|s| integer(s, at)).transpose()?.unwrap_or(DEFAULT_SMOOTHING),
        lift: opt_num(v, "lift", at)?.unwrap_or(0.0),
        reach: opt_num(v, "reach", at)?,
        sectors,
        town,
        sunken,
        patched: opt(v, "patched").map(|b| b.as_bool().ok_or(format!("{at}: patched is true or false"))).transpose()?.unwrap_or(false),
        follow,
        deck: match opt_str(v, "deck", at)? {
            Some(k) => Some(BridgeKind::named(&k).ok_or_else(|| format!("{at}: no bridge kind {k}"))?),
            None => None,
        },
        bridges: crate::river::decode_bridges(v, at)?,
        tunnels,
        track,
        gravel,
        crossings,
    })
}

impl AeoliaDesign {
    pub fn parse(text: &str) -> R<Self> {
        let v: Value = serde_json::from_str(text).map_err(|e| e.to_string())?;
        Self::from_value(&v)
    }

    pub fn from_value(v: &Value) -> R<Self> {
        object(v, "design")?;
        let coast_point = |p: &Value, at: &str| -> R<CoastPoint> {
            let p = array(p, at)?;
            if p.len() < 3 {
                return Err(format!("{at}: a coast point is [x, y, kind, height?]"));
            }
            let kind = match string(&p[2], at)?.as_str() {
                "beach" => CoastKind::Beach,
                "cliff" => CoastKind::Cliff,
                "dyke" => CoastKind::Dyke,
                "dune" => CoastKind::Dune,
                "flat" => CoastKind::Flat,
                k => return Err(format!("{at}: no coast kind {k}")),
            };
            Ok(CoastPoint { x: num(&p[0], at)?, y: num(&p[1], at)?, kind, height: p.get(3).filter(|h| !h.is_object()).map(|h| num(h, at)).transpose()?.unwrap_or(0.0) })
        };
        let coast = list(v, "coast", coast_point)?;
        let islets = if v.get("islets").is_some_and(|i| !i.is_null()) {
            list(v, "islets", |o, at| {
                let ring = array(get(o, "coast", at)?, at)?;
                Ok(Islet {
                    name: string(get(o, "name", at)?, at)?,
                    coast: ring.iter().enumerate().map(|(i, p)| coast_point(p, &format!("{at}.coast[{i}]"))).collect::<R<_>>()?,
                })
            })?
        } else {
            vec![]
        };
        let towns = list(v, "towns", |row, at| array(row, at)?.iter().map(|s| string(s, at)).collect())?;
        let centres = list(v, "centres", |row, at| {
            let row = array(row, at)?;
            if row.len() < 3 {
                return Err(format!("{at}: a centre is [junction, paving, metres]"));
            }
            Ok(Centre { junction: string(&row[0], at)?, paving: string(&row[1], at)?, metres: num(&row[2], at)? })
        })?;
        let street = |s: &Value, at: &str| -> R<Street> {
            let kind = string(get(s, "kind", at)?, at)?;
            Ok(Street {
                road: string(get(s, "road", at)?, at)?,
                from: num(get(s, "from", at)?, at)?,
                to: num(get(s, "to", at)?, at)?,
                side: integer(get(s, "side", at)?, at)?,
                kind: TownKind::named(&kind).ok_or_else(|| format!("{at}: no town kind {kind}"))?,
            })
        };
        let bridge = |b: &Value, at: &str| -> R<BridgePlan> {
            let kind = string(get(b, "kind", at)?, at)?;
            Ok(BridgePlan {
                island: string(get(b, "island", at)?, at)?,
                bridgehead: string(get(b, "bridgehead", at)?, at)?,
                kind: BridgeKind::named(&kind).ok_or_else(|| format!("{at}: no bridge kind {kind}"))?,
                name: string(get(b, "name", at)?, at)?,
                foot: numbers(get(b, "foot", at)?, at)?,
                heading: num(get(b, "heading", at)?, at)?,
                foot_elevation: opt_num(b, "footElevation", at)?,
            })
        };
        let extent = match opt(v, "extent").filter(|e| !e.is_null()) {
            Some(e) => match numbers(e, "extent")?.as_slice() {
                &[a, b, c, d] if a < c && b < d => Some([a, b, c, d]),
                _ => return Err("extent: [minX, minY, maxX, maxY] km, each min under its max".into()),
            },
            None => None,
        };
        Ok(Self {
            extent,
            coast,
            islets,
            default: region(get(v, "default", "design")?, "default")?,
            regions: list(v, "regions", region)?,
            ridges: list(v, "ridges", |r, at| {
                Ok(Ridge {
                    name: string(get(r, "name", at)?, at)?,
                    slope: num(get(r, "slope", at)?, at)?,
                    line: points(get(r, "line", at)?, at)?,
                    whole: opt(r, "whole").map(|b| b.as_bool().ok_or(format!("{at}: whole is true or false"))).transpose()?.unwrap_or(false),
                })
            })?,
            flats: list(v, "flats", |f, at| {
                Ok(Flat {
                    name: string(get(f, "name", at)?, at)?,
                    x: num(get(f, "x", at)?, at)?,
                    y: num(get(f, "y", at)?, at)?,
                    inner: num(get(f, "inner", at)?, at)?,
                    outer: num(get(f, "outer", at)?, at)?,
                    level: num(get(f, "level", at)?, at)?,
                })
            })?,
            rivers: list(v, "rivers", |r, at| {
                let canal = match opt_str(r, "kind", at)?.as_deref() {
                    None | Some("river") => false,
                    Some("canal") => true,
                    Some(k) => return Err(format!("{at}: no river kind {k}")),
                };
                Ok(River {
                    name: string(get(r, "name", at)?, at)?,
                    canal,
                    valley: opt(r, "valley").map(|x| numbers(x, at)).transpose()?.unwrap_or_default(),
                    line: points(get(r, "line", at)?, at)?,
                    extras: crate::river::decode_extras(r, at)?,
                })
            })?,
            lakes: list(v, "lakes", |l, at| {
                Ok(Lake {
                    name: string(get(l, "name", at)?, at)?,
                    level: num(get(l, "level", at)?, at)?,
                    polygon: points(get(l, "polygon", at)?, at)?,
                    outflow: opt_str(l, "outflow", at)?,
                    natural: l.get("natural").and_then(|v| v.as_bool()).unwrap_or(false),
                })
            })?,
            clearings: points(get(v, "clearings", "design")?, "clearings")?,
            junctions: list(v, "junctions", |j, at| {
                Ok(JunctionPlan {
                    id: string(get(j, "id", at)?, at)?,
                    name: string(get(j, "name", at)?, at)?,
                    x: num(get(j, "x", at)?, at)?,
                    y: num(get(j, "y", at)?, at)?,
                    elevation: opt_num(j, "elevation", at)?,
                })
            })?,
            roads: list(v, "roads", road)?,
            centres,
            towns,
            streets: match opt(v, "streets") {
                Some(_) => list(v, "streets", street)?,
                None => vec![],
            },
            landmarks: list(v, "landmarks", |l, at| {
                Ok(LandmarkPlan {
                    kind: string(get(l, "kind", at)?, at)?,
                    name: string(get(l, "name", at)?, at)?,
                    point: opt(l, "point").map(|p| numbers(p, at)).transpose()?,
                    moored: opt(l, "moored").map(|p| numbers(p, at)).transpose()?,
                    heading: opt_num(l, "heading", at)?,
                    road: opt_str(l, "road", at)?,
                    fraction: opt_num(l, "fraction", at)?,
                    side: opt_num(l, "side", at)?,
                })
            })?,
            bridges: match opt(v, "bridges") {
                Some(_) => list(v, "bridges", bridge)?,
                None => vec![],
            },
            hub: match opt(v, "hub") {
                Some(h) => Some(HubPlan {
                    plaza: string(get(h, "plaza", "hub")?, "hub.plaza")?,
                    climbs: array(get(h, "climbs", "hub")?, "hub.climbs")?.iter().map(|c| string(c, "hub.climbs")).collect::<R<_>>()?,
                }),
                None => None,
            },
            climates: match opt(v, "climates") {
                Some(_) => list(v, "climates", |c, at| serde_json::from_value(c.clone()).map_err(|e| format!("{at}: {e}")))?,
                None => vec![],
            },
            blended_seabed: match opt(v, "seabed").map(|s| s.as_str()) {
                None => false,
                Some(Some("blended")) => true,
                Some(Some("nearest")) => false,
                _ => return Err("seabed is blended or nearest".into()),
            },
            basins: match opt(v, "basins") {
                Some(_) => list(v, "basins", |b, at| {
                    Ok(Basin {
                        name: string(get(b, "name", at)?, at)?,
                        width: num(get(b, "width", at)?, at)?,
                        line: points(get(b, "line", at)?, at)?,
                        walls: fixed::<3>(opt(b, "walls"), &format!("{at}.walls"))?,
                        hanging: match opt(b, "hanging") {
                            Some(_) => list(b, "hanging", |h, at| {
                                Ok(Hanging { width: num(get(h, "width", at)?, at)?, floor: num(get(h, "floor", at)?, at)?, line: points(get(h, "line", at)?, at)? })
                            })?,
                            None => vec![],
                        },
                    })
                })?,
                None => vec![],
            },
        })
    }

    /// The towns the design names, by junction; rows with an unknown kind are left out, as the world leaves them.
    pub fn town_list(&self) -> Vec<(String, TownKind)> {
        self.towns.iter().filter(|r| r.len() > 1).filter_map(|r| TownKind::named(&r[1]).map(|k| (r[0].clone(), k))).collect()
    }

    /// A town's style, its row's third entry (plain when unset).
    pub fn town_style(&self, junction: &str) -> crate::design::TownStyle {
        self.towns.iter().find(|r| r.first().is_some_and(|j| j == junction)).and_then(|r| r.get(2)).and_then(|s| crate::design::TownStyle::named(s)).unwrap_or_default()
    }
}
