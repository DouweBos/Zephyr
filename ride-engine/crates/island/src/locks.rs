//! Lock and real flags (spec/composites/island-editor.md, Locks): a coast point carries them as a trailing object
//! (`[x, y, "cliff", 40, {"real": "Golden Gate"}]`), a road, junction or region as its own `locked` and `real` keys.
//! A real point is locked. No edit may move, reshape or remove a locked thing; `set-lock` is the only way to free it.
use serde_json::Value;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Flags {
    /// The real 1:1 window it belongs to.
    pub real: Option<String>,
    pub locked: bool,
}

impl Flags {
    pub fn of(v: &Value) -> Flags {
        let real = v.get("real").and_then(Value::as_str).map(String::from);
        let locked = real.is_some() || v.get("locked").and_then(Value::as_bool).unwrap_or(false);
        Flags { real, locked }
    }
}

/// A coast point's flags: its trailing object, if any.
pub fn point_flags(p: &Value) -> Flags {
    p.as_array().and_then(|a| a.iter().skip(3).find(|v| v.is_object())).map(Flags::of).unwrap_or_default()
}

/// The main coast's points with their flags, km.
pub fn coast(design: &Value) -> Vec<(f64, f64, String, Flags)> {
    ring(design.get("coast"))
}

/// Every islet's ring, as `coast` gives the main one.
pub fn islets(design: &Value) -> Vec<(String, Vec<(f64, f64, String, Flags)>)> {
    let list = design.get("islets").and_then(Value::as_array).cloned().unwrap_or_default();
    list.iter().map(|i| (i.get("name").and_then(Value::as_str).unwrap_or("").to_string(), ring(i.get("coast")))).collect()
}

fn ring(v: Option<&Value>) -> Vec<(f64, f64, String, Flags)> {
    let points = v.and_then(Value::as_array).cloned().unwrap_or_default();
    points
        .iter()
        .filter_map(|p| {
            let a = p.as_array()?;
            Some((a.first()?.as_f64()?, a.get(1)?.as_f64()?, a.get(2)?.as_str()?.to_string(), point_flags(p)))
        })
        .collect()
}

/// A named row's flags (`roads`, `regions` by name; `junctions` by id).
pub fn row_flags(design: &Value, key: &str, name: &str) -> Flags {
    let id = if key == "junctions" { "id" } else { "name" };
    rows(design, key).iter().find(|r| r.get(id).and_then(Value::as_str) == Some(name)).map(|r| Flags::of(r)).unwrap_or_default()
}

pub fn rows<'a>(design: &'a Value, key: &str) -> Vec<&'a Value> {
    design.get(key).and_then(Value::as_array).map(|a| a.iter().collect()).unwrap_or_default()
}

/// Every real window's name, with what belongs to it.
pub fn windows(design: &Value) -> Vec<String> {
    let mut names: Vec<String> = coast(design).into_iter().filter_map(|p| p.3.real).collect();
    for key in ["roads", "regions", "junctions"] {
        names.extend(rows(design, key).iter().filter_map(|r| Flags::of(r).real));
    }
    names.sort();
    names.dedup();
    names
}

/// What an edit did to locked things: each a line naming it. Empty when it left them all as they were.
pub fn violations(before: &Value, after: &Value) -> Vec<String> {
    let mut out = Vec::new();
    // A locked coast point must come through exactly: place, kind, height and flags.
    let raw = |v: Option<&Value>| v.and_then(Value::as_array).cloned().unwrap_or_default();
    let mut rings = vec![("the coast".to_string(), raw(before.get("coast")), raw(after.get("coast")))];
    let islet_rings = |d: &Value| -> Vec<(String, Vec<Value>)> {
        rows(d, "islets").iter().map(|i| (i.get("name").and_then(Value::as_str).unwrap_or("").to_string(), raw(i.get("coast")))).collect()
    };
    let after_islets = islet_rings(after);
    for (name, points) in islet_rings(before) {
        let now = after_islets.iter().find(|(n, _)| *n == name).map(|(_, p)| p.clone()).unwrap_or_default();
        rings.push((format!("islet {name}"), points, now));
    }
    for (what, was, now) in rings {
        for (k, p) in was.iter().enumerate().filter(|(_, p)| point_flags(p).locked) {
            if !now.contains(p) {
                let a = p.as_array().cloned().unwrap_or_default();
                let num = |i: usize| a.get(i).and_then(Value::as_f64).unwrap_or(0.0);
                out.push(format!("{what}'s locked point {k} ({:.3}, {:.3})", num(0), num(1)));
            }
        }
    }
    let strip = |v: &Value| {
        let mut v = v.clone();
        if let Some(o) = v.as_object_mut() {
            o.remove("locked");
            o.remove("real");
        }
        v
    };
    for (key, id, what) in [("roads", "name", "road"), ("regions", "name", "region"), ("junctions", "id", "junction")] {
        let now = rows(after, key);
        for row in rows(before, key).into_iter().filter(|r| Flags::of(r).locked) {
            let name = row.get(id).and_then(Value::as_str).unwrap_or("");
            let kept = now.iter().find(|r| r.get(id).and_then(Value::as_str) == Some(name));
            let unchanged = match (key, kept) {
                (_, None) => false,
                // A junction's place is what the lock holds; its name may change.
                ("junctions", Some(r)) => ["x", "y", "elevation"].iter().all(|f| r.get(f) == row.get(f)),
                (_, Some(r)) => strip(r) == strip(row),
            };
            if !unchanged {
                out.push(format!("locked {what} {name}"));
            }
        }
    }
    out
}
