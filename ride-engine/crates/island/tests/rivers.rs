//! River, structure, bridge and outflow edits, their checks and queries (spec/composites/island-editor.md, Rivers), on
//! the shipped island and the river fixtures.
mod common;

use common::{changed_lines, list, preview, shipped};
use island::edit::Edit;
use island::editor::Editor;
use island::json::Json;
use island::validation::{check, errors, Issue};
use serde_json::{json, Value};

fn edit(e: &mut Editor, command: &str, args: Value) -> Result<(), String> {
    let args = Json::parse(&args.to_string())?;
    e.apply(&Edit::new(command, &args)?)
}

fn fixture(name: &str) -> Editor {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("../../tests/fixtures/{name}.json"));
    let text: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let mut e = shipped();
    for step in text["edits"].as_array().unwrap() {
        edit(&mut e, step["command"].as_str().unwrap(), step["args"].clone()).unwrap();
    }
    e
}

fn river<'a>(e: &'a Editor, name: &str) -> &'a Json {
    list(e, "rivers").iter().find(|r| r.str_at("name") == Some(name)).unwrap()
}

fn items<'a>(j: &'a Json, key: &str) -> &'a [Json] {
    j.get(key).and_then(Json::as_array).map(|v| v.as_slice()).unwrap_or(&[])
}

fn levels(e: &Editor, name: &str) -> Vec<f64> {
    items(river(e, name), "line").iter().map(|p| p.numbers_of().unwrap()[2]).collect()
}

/// The issues a design has that the shipped one doesn't.
fn new_issues(e: &Editor) -> Vec<Issue> {
    let before = check(&shipped());
    check(e).into_iter().filter(|i| !before.contains(i)).collect()
}

fn raises(e: &Editor, code: &str) -> bool {
    new_issues(e).iter().any(|i| i.code == code)
}

const BROOK: &str = r#"[[-10.6, -3.6, 1.8, 8], [-9.6, -3.6, 1.8, 8], [-9.0, -3.5, 1.8, 8]]"#;

#[test]
fn a_river_is_added_reshaped_and_removed() {
    let mut e = shipped();
    let text = e.text();
    let line: Value = serde_json::from_str(BROOK).unwrap();
    edit(&mut e, "add-river", json!({"name": "Test Brook", "kind": "canal", "line": line})).unwrap();
    assert!(changed_lines(&text, &e.text()) <= 8, "adding a river changes only its lines");
    edit(&mut e, "move-river-point", json!({"river": "Test Brook", "index": 2, "x": -9.0, "y": -3.55})).unwrap();
    edit(&mut e, "insert-river-point", json!({"river": "Test Brook", "index": 1, "x": -10.1, "y": -3.6})).unwrap();
    edit(&mut e, "set-river-point", json!({"river": "Test Brook", "index": 0, "level": 1.7, "width": 10})).unwrap();
    edit(&mut e, "remove-river-point", json!({"river": "Test Brook", "index": 1})).unwrap();
    let points: Vec<Vec<f64>> = items(river(&e, "Test Brook"), "line").iter().map(|p| p.numbers_of().unwrap()).collect();
    assert_eq!(points, [vec![-10.6, -3.6, 1.7, 10.0], vec![-9.6, -3.6, 1.8, 8.0], vec![-9.0, -3.55, 1.8, 8.0]]);
    assert!(edit(&mut e, "remove-river-point", json!({"river": "Test Brook", "index": 5})).is_err());
    edit(&mut e, "set-river", json!({"river": "Test Brook", "name": "Lock Brook"})).unwrap();
    assert!(e.undo().is_some());
    assert_eq!(river(&e, "Test Brook").str_at("name"), Some("Test Brook"));
    assert!(e.redo().is_some());
    edit(&mut e, "remove-river", json!({"river": "Lock Brook"})).unwrap();
    assert_eq!(e.text(), text);
    // Refused: one point, no name, a name taken, a point off the map.
    let mut e = shipped();
    assert!(edit(&mut e, "add-river", json!({"name": "One", "line": [[-10.0, -3.6, 1.8, 8]]})).is_err());
    assert!(edit(&mut e, "add-river", json!({"name": "", "line": line})).is_err());
    assert!(edit(&mut e, "add-river", json!({"name": "River Aeol", "line": line})).is_err());
    assert!(edit(&mut e, "add-river", json!({"name": "Far", "line": [[-10.0, -3.6, 1.8, 8], [-99.0, -3.6, 1.8, 8]]})).is_err());
    assert!(edit(&mut e, "remove-river", json!({"river": "Nowhere"})).is_err());
    assert_eq!(e.text(), shipped().text());
}

#[test]
fn banks_raise_the_water_above_the_polder() {
    let e = fixture("raised-canal");
    let p = preview(&e);
    assert_eq!(p.land.water_level(-10000.0, -2600.0), Some(4.9));
    assert!((p.ground(-10000.0, -2600.0 + 29.0) - 6.3).abs() < 0.15);
    assert!(p.ground(-10000.0, -2600.0 + 120.0) < 3.0);
    // Without banks and flow it is a plain canal again, cut into the polder.
    let mut e = e;
    edit(&mut e, "set-river", json!({"river": "Raised Canal", "banks": null, "flow": null})).unwrap();
    let r = river(&e, "Raised Canal");
    assert!(r.get("banks").is_none() && r.get("flow").is_none());
    let p = preview(&e);
    assert_eq!(p.land.crest_at(-10000.0, -2600.0 + 29.0), None);
    assert!(p.ground(-10000.0, -2600.0 + 29.0) < 4.0);
    assert!(edit(&mut e, "set-river", json!({"river": "Raised Canal", "banks": {"sides": "up"}})).is_err());
    assert!(edit(&mut e, "set-river", json!({"river": "Raised Canal", "banks": {"freeboard": -1}})).is_err());
}

#[test]
fn level_ground_snaps_to_the_land() {
    let mut e = shipped();
    let p = preview(&e);
    let line = json!([[3.66, 6.1, 3], [3.65, 5.8, 4], [3.78, 5.55, 5], [3.8, 5.1, 6]]);
    edit(&mut e, "add-river", json!({"name": "Sketch Beck", "line": line, "level": "ground"})).unwrap();
    let points: Vec<Vec<f64>> = items(river(&e, "Sketch Beck"), "line").iter().map(|q| q.numbers_of().unwrap()).collect();
    assert!(points.len() > 4, "points added where the land bends");
    assert!(points.windows(2).all(|w| w[1][2] <= w[0][2]), "never rising downstream");
    for q in &points {
        let calm = p.land.height(q[0] * 1000.0, q[1] * 1000.0) - p.land.detail(q[0] * 1000.0, q[1] * 1000.0);
        assert!(q[2] <= calm - 1.0, "a metre under the ground at {q:?}: {calm}");
    }
    let (first, last) = (&points[0], &points[points.len() - 1]);
    let calm = |q: &Vec<f64>| p.land.height(q[0] * 1000.0, q[1] * 1000.0) - p.land.detail(q[0] * 1000.0, q[1] * 1000.0) - 1.0;
    assert!(calm(first) - first[2] < 0.1 && calm(last) - last[2] < 0.1);
}

#[test]
fn structures_bridges_and_outflows_are_set_and_removed() {
    let mut e = fixture("raised-canal");
    let s = &items(river(&e, "Raised Canal"), "structures")[0];
    assert_eq!((s.str_at("kind"), s.get("at").and_then(Json::as_num)), (Some("lock"), Some(1.5)));
    // A point inserted before it moves it along.
    edit(&mut e, "insert-river-point", json!({"river": "Raised Canal", "index": 1, "x": -9.6, "y": -2.6})).unwrap();
    assert_eq!(items(river(&e, "Raised Canal"), "structures")[0].get("at").and_then(Json::as_num), Some(2.5));
    assert!(edit(&mut e, "add-structure", json!({"river": "Raised Canal", "at": 0.5, "kind": "dam", "name": "X"})).is_err());
    assert!(edit(&mut e, "add-structure", json!({"river": "Raised Canal", "at": 9, "kind": "weir", "name": "X"})).is_err());
    assert!(edit(&mut e, "add-structure", json!({"river": "Nowhere", "at": 0.5, "kind": "weir", "name": "X"})).is_err());
    edit(&mut e, "remove-structure", json!({"river": "Raised Canal", "index": 0})).unwrap();
    assert!(river(&e, "Raised Canal").get("structures").is_none());
    assert!(edit(&mut e, "remove-structure", json!({"river": "Raised Canal", "index": 0})).is_err());
    // A road's bridge: its kind and clearance, or dropped back to stone.
    let bridges = |e: &Editor| list(e, "roads").iter().find(|r| r.str_at("name") == Some("Bridge Lane")).unwrap().get("bridges").cloned();
    assert_eq!(bridges(&e).unwrap().as_array().unwrap()[0].str_at("kind"), Some("bascule"));
    assert!(edit(&mut e, "set-road-bridge", json!({"road": "Bridge Lane", "water": "Raised Canal", "kind": "rope"})).is_err());
    assert!(edit(&mut e, "set-road-bridge", json!({"road": "Nowhere", "water": "Raised Canal", "kind": "fixed"})).is_err());
    assert!(edit(&mut e, "set-road-bridge", json!({"road": "Bridge Lane", "water": "Nowhere", "kind": "fixed"})).is_err());
    edit(&mut e, "set-road-bridge", json!({"road": "Bridge Lane", "water": "Raised Canal", "kind": "none"})).unwrap();
    assert!(bridges(&e).is_none());
    // A lake's outflow.
    let mut e = fixture("valley-river");
    let outflow = |e: &Editor| list(e, "lakes").iter().find(|l| l.str_at("name") == Some("Beck Pool")).unwrap().str_at("outflow").map(String::from);
    assert_eq!(outflow(&e).as_deref(), Some("Pool Beck"));
    assert!(edit(&mut e, "set-lake-outflow", json!({"lake": "Beck Pool", "river": "Nowhere"})).is_err());
    // Renaming the river carries the outflow with it; removing it drops it.
    edit(&mut e, "set-river", json!({"river": "Pool Beck", "name": "Pool Water"})).unwrap();
    assert_eq!(outflow(&e).as_deref(), Some("Pool Water"));
    edit(&mut e, "set-lake-outflow", json!({"lake": "Beck Pool", "river": null})).unwrap();
    assert_eq!(outflow(&e), None);
}

#[test]
fn a_lake_takes_a_natural_shore_and_gives_it_back() {
    let mut e = fixture("valley-river");
    let natural = |e: &Editor, name: &str| list(e, "lakes").iter().find(|l| l.str_at("name") == Some(name)).unwrap().get("natural").and_then(|v| v.as_bool());
    assert_eq!(natural(&e, "Beck Pool"), Some(true));
    assert_eq!(natural(&e, "Stillmere"), None, "the shipped lakes keep their drawn shore");
    edit(&mut e, "set-lake-shore", json!({"lake": "Beck Pool", "natural": false})).unwrap();
    assert_eq!(natural(&e, "Beck Pool"), None, "a drawn shore writes nothing");
    assert!(edit(&mut e, "set-lake-shore", json!({"lake": "Beck Pool"})).is_err());
}

#[test]
fn each_river_validation_fails_and_passes() {
    let canal = fixture("raised-canal");
    let valley = fixture("valley-river");
    for (design, name) in [(&canal, "raised canal"), (&valley, "valley")] {
        assert!(new_issues(design).is_empty(), "the {name} passes: {:?}", new_issues(design));
    }
    let broken = |base: &Editor, steps: &[(&str, Value)]| {
        let mut e = Editor::new(&base.text(), None).unwrap();
        for (command, args) in steps {
            edit(&mut e, command, args.clone()).unwrap();
        }
        e
    };
    let cases: Vec<(&str, Editor)> = vec![
        ("water-spills", broken(&canal, &[("set-river", json!({"river": "Raised Canal", "banks": null}))])),
        ("level-step-without-structure", broken(&canal, &[("remove-structure", json!({"river": "Raised Canal", "index": 0}))])),
        ("river-runs-uphill", broken(&valley, &[("set-river-point", json!({"river": "Vent Beck", "index": 6, "level": 300}))])),
        ("road-in-water", broken(&canal, &[("move-junction", json!({"junction": "canal-west", "x": -10.4, "y": -2.6}))])),
        ("bank-under-road", broken(&canal, &[("set-junction-elevation", json!({"junction": "canal-west", "elevation": 3.5}))])),
        ("river-off-land", broken(&valley, &[("insert-river-point", json!({"river": "Pool Beck", "index": 1, "x": 3.7, "y": 10.2}))])),
        ("river-mouth-off-coast", broken(&valley, &[("move-river-point", json!({"river": "Pool Beck", "index": 56, "x": 3.78, "y": 2.9}))])),
        (
            "rivers-cross",
            broken(&valley, &[("add-river", json!({"name": "Cross Beck", "line": [[3.5, 3.5, 61.5, 4], [3.95, 3.45, 61, 4], [3.9, 2.35, 60, 4]], "flow": 0.2}))]),
        ),
        ("bridge-clearance", broken(&canal, &[("set-road-bridge", json!({"road": "Bridge Lane", "water": "Raised Canal", "kind": "fixed", "clearance": 1.0}))])),
        ("boat-aground", broken(&canal, &[("add-landmark", json!({"kind": "boat", "name": "Tjalk", "moored": [-10.0, -2.5]}))])),
        ("structure-off-line", broken(&canal, &[("remove-river-point", json!({"river": "Raised Canal", "index": 2}))])),
        ("outflow-level", broken(&valley, &[("set-river-point", json!({"river": "Pool Beck", "index": 0, "level": 58.5}))])),
    ];
    for (code, e) in &cases {
        assert!(raises(e, code), "{code}: {:?}", new_issues(e));
        for (other, _) in &cases {
            if other != code && !matches!((*code, *other), ("level-step-without-structure", "water-spills") | ("structure-off-line", _)) {
                assert!(!raises(e, other) || related(code, other), "{code} also raises {other}");
            }
        }
    }
    // Afloat in the canal, a boat is fine.
    assert!(!raises(&broken(&canal, &[("add-landmark", json!({"kind": "boat", "name": "Tjalk", "moored": [-10.0, -2.6]}))]), "boat-aground"));
}

/// Breakages that bring another with them by nature: a road in the water leaves the crest, water moved or
/// lifted over lower land spills.
fn related(code: &str, other: &str) -> bool {
    matches!(
        (code, other),
        ("road-in-water", "bank-under-road")
            | ("river-off-land", "river-runs-uphill")
            | ("river-off-land", "rivers-cross")
            | ("river-off-land", "water-spills")
            | ("river-runs-uphill", "water-spills")
            | ("outflow-level", "river-runs-uphill")
            | ("outflow-level", "water-spills")
            | ("level-step-without-structure", "water-spills")
            | ("river-mouth-off-coast", "water-spills")
            | ("rivers-cross", "water-spills")
    )
}

#[test]
fn the_test_designs_pass_and_their_breakages_fail() {
    let canal = fixture("raised-canal");
    assert!(errors(&check(&canal)).is_empty());
    assert!(new_issues(&canal).is_empty());
    let p = preview(&canal);
    let lane = p.roads.iter().find(|r| r.name == "Bridge Lane").unwrap();
    assert_eq!((lane.bridges.len(), lane.bridge_kind(0)), (1, "bascule"));
    let valley = fixture("valley-river");
    assert!(new_issues(&valley).is_empty());
    let fall = levels(&valley, "Vent Beck");
    assert!(fall[0] - fall[fall.len() - 1] > 295.0);
    // A rising river, one ending inland and an outflow 2 m below its lake.
    let mut rising = Editor::new(&valley.text(), None).unwrap();
    edit(&mut rising, "set-river-point", json!({"river": "Pool Beck", "index": 2, "level": 64})).unwrap();
    assert!(raises(&rising, "river-runs-uphill"));
    let mut inland = Editor::new(&valley.text(), None).unwrap();
    edit(&mut inland, "move-river-point", json!({"river": "Pool Beck", "index": 56, "x": 3.78, "y": 2.9})).unwrap();
    assert!(raises(&inland, "river-mouth-off-coast"));
    let mut low = Editor::new(&valley.text(), None).unwrap();
    edit(&mut low, "set-river-point", json!({"river": "Pool Beck", "index": 0, "level": 58.5})).unwrap();
    assert!(raises(&low, "outflow-level"));
}

#[test]
fn show_river_and_its_profile() {
    let e = fixture("raised-canal");
    let shown = island::queries::run("show-river", &Json::parse(r#"{"river": "Raised Canal"}"#).unwrap(), &e).unwrap();
    let num = |k: &str| shown.get(k).and_then(Json::as_num).unwrap();
    assert_eq!((num("fallM"), num("crestM"), num("bedM"), num("freeboardM")), (3.1, 6.3, 3.7, 1.4));
    assert!((num("lengthKm") - 2.17).abs() < 0.02);
    let crossings = shown.get("crossings").and_then(Json::as_array).unwrap();
    assert_eq!(crossings.len(), 1);
    assert_eq!((crossings[0].str_at("road"), crossings[0].str_at("kind")), (Some("Bridge Lane"), Some("bascule")));
    let all = island::queries::run("show-river", &Json::parse("{}").unwrap(), &e).unwrap();
    assert_eq!(all.get("rivers").and_then(Json::as_array).unwrap().len(), list(&e, "rivers").len());
    assert!(island::queries::run("show-river", &Json::parse(r#"{"river": "Nowhere"}"#).unwrap(), &e).is_err());
    let profile = island::queries::run("profile", &Json::parse(r#"{"river": "Raised Canal", "step": 500}"#).unwrap(), &e).unwrap();
    let rows: Vec<Vec<f64>> = profile.get("points").and_then(Json::as_array).unwrap().iter().map(|r| r.numbers_of().unwrap()).collect();
    assert_eq!(rows[0][..4], [0.0, 4.9, 3.7, 6.3]);
    assert!(rows[0][4] < 3.0, "the polder beside it");
    assert_eq!(rows.iter().map(|r| r[0]).collect::<Vec<_>>(), [0.0, 500.0, 1000.0, 1500.0, 2000.0]);
}
