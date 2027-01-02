//! set-crossing (spec/composites/island-editor.md, Map tools): a gravel track over a paved road at grade, the road
//! kept whole.
mod maps;
use island::edit::Edit;
use island::editor::Editor;
use island::json::Json;

fn edit(command: &str, args: &str) -> Edit {
    Edit::new(command, &Json::parse(args).unwrap()).unwrap()
}

fn crossed(e: &Editor) -> bool {
    island::validation::check(e).iter().any(|i| i.code == "roads-cross" || i.code == "network-split")
}

#[test]
fn a_gravel_track_crosses_a_paved_road_without_splitting_it() {
    let mut e = Editor::new(&serde_json::to_string_pretty(&maps::island()).unwrap(), None).unwrap();
    for (id, x, y) in [("west", -3.0, 0.3), ("east", 3.0, -0.3), ("north", 0.2, 3.0), ("south", -0.2, -3.0), ("gate", 0.03, 0.05)] {
        e.apply(&edit("add-junction", &format!(r#"{{"id": "{id}", "name": "{id}", "x": {x}, "y": {y}}}"#))).unwrap();
    }
    e.apply(&edit("add-road", r#"{"name": "Valley Road", "from": "west", "to": "east", "class": "country"}"#)).unwrap();
    e.apply(&edit("add-road", r#"{"name": "North Track", "from": "north", "to": "gate", "class": "lane", "sectors": [[0, 1, "gravel"]]}"#)).unwrap();
    e.apply(&edit("add-road", r#"{"name": "South Track", "from": "gate", "to": "south", "class": "lane", "sectors": [[0, 1, "gravel"]]}"#)).unwrap();
    // Ending at a junction the road doesn't pass through, the tracks run into it, cut off from its network.
    assert!(crossed(&e));
    e.apply(&edit("set-crossing", r#"{"road": "Valley Road", "junction": "gate"}"#)).unwrap();
    assert!(!crossed(&e), "{:?}", island::validation::check(&e));
    let doc = e.document.to_serde();
    assert_eq!(doc["roads"].as_array().unwrap().len(), 3, "the road stays one road");
    assert_eq!(doc["roads"][0]["crossings"], serde_json::json!(["gate"]));
    let gate = &doc["junctions"][4];
    let (gx, gy) = (gate["x"].as_f64().unwrap(), gate["y"].as_f64().unwrap());
    assert!((gy - (0.3 - 0.1 * (gx + 3.0))).abs() < 1e-3, "snapped onto the road's line: {gx}, {gy}");
    // The road is pinned to the crossing's height, so the tracks meet it at grade.
    let p = island::preview::make(&e.document).unwrap();
    let j = p.junctions.iter().find(|j| j.id == "gate").unwrap();
    let s = p.road("Valley Road").unwrap().samples.iter().min_by(|a, b| (a.x - j.x).hypot(a.y - j.y).total_cmp(&(b.x - j.x).hypot(b.y - j.y))).unwrap();
    assert!((s.x - j.x).hypot(s.y - j.y) < 15.0 && (s.elevation_m - j.elevation_m).abs() < 0.5, "{s:?} vs {j:?}");
    e.apply(&edit("set-crossing", r#"{"road": "Valley Road", "junction": "gate", "remove": true}"#)).unwrap();
    assert!(e.document.to_serde()["roads"][0].get("crossings").is_none());
    assert!(crossed(&e));
    // Refused at an end, or too far off the road to snap.
    assert!(e.apply(&edit("set-crossing", r#"{"road": "Valley Road", "junction": "west"}"#)).is_err());
    assert!(e.apply(&edit("set-crossing", r#"{"road": "Valley Road", "junction": "north"}"#)).is_err());
    assert!(Edit::new("set-crossing", &Json::parse(r#"{"road": "Valley Road"}"#).unwrap()).is_err());
}
