//! Lock and real flags (spec/composites/island-editor.md, Locks): what set-lock marks, no edit changes.
mod maps;
use island::edit::Edit;
use island::editor::Editor;
use island::json::Json;

fn editor() -> Editor {
    Editor::new(&serde_json::to_string_pretty(&maps::island()).unwrap(), None).unwrap()
}

fn edit(command: &str, args: &str) -> Edit {
    Edit::new(command, &Json::parse(args).unwrap()).unwrap()
}

fn coast(e: &Editor) -> Vec<serde_json::Value> {
    e.document.to_serde()["coast"].as_array().unwrap().clone()
}

#[test]
fn locked_coast_points_survive_every_edit() {
    let mut e = editor();
    e.apply(&edit("set-lock", r#"{"coast": [3, 5], "real": "Golden Gate"}"#)).unwrap();
    assert_eq!(coast(&e)[4][3], serde_json::json!({"real": "Golden Gate"}), "the flag rides on the point");
    assert!(coast(&e)[6].as_array().unwrap().len() == 3, "only the span");
    for (command, args) in [
        ("move-coast-point", r#"{"index": 4, "x": 9, "y": 9}"#),
        ("remove-coast-point", r#"{"index": 5}"#),
        ("set-coast-point", r#"{"index": 3, "kind": "dune"}"#),
    ] {
        let err = e.apply(&edit(command, args)).unwrap_err();
        assert!(err.contains("locked point") && err.contains("set-lock"), "{command}: {err}");
    }
    // Points round them still move, and inserting before them shifts them without changing them.
    e.apply(&edit("move-coast-point", r#"{"index": 10, "x": 11.5, "y": 6.2}"#)).unwrap();
    let p = &coast(&e)[1];
    e.apply(&edit("insert-coast-point", &format!(r#"{{"index": 1, "x": {}, "y": {}, "kind": "beach"}}"#, p[0], p[1].as_f64().unwrap() + 0.01)))
        .unwrap();
    assert_eq!(coast(&e)[5][3]["real"], "Golden Gate");
    // Freed, they move.
    e.apply(&edit("set-lock", r#"{"coast": [4, 6], "locked": false}"#)).unwrap();
    assert!(coast(&e).iter().all(|p| p.as_array().unwrap().len() == 3));
    e.apply(&edit("set-coast-point", r#"{"index": 5, "kind": "cliff", "height": 30}"#)).unwrap();
}

#[test]
fn locked_regions_and_areas() {
    let mut e = editor();
    e.apply(&edit("set-lock", r#"{"region": "Wedge 2"}"#)).unwrap();
    assert_eq!(e.document.to_serde()["regions"][2]["locked"], true);
    let err = e.apply(&edit("set-region", r#"{"region": "Wedge 2", "forest": 0.6}"#)).unwrap_err();
    assert!(err.contains("Wedge 2"), "{err}");
    let err = e.apply(&edit("move-region-point", r#"{"region": "Wedge 2", "index": 3, "x": 0, "y": 0}"#)).unwrap_err();
    assert!(err.contains("Wedge 2"), "{err}");
    e.apply(&edit("set-region", r#"{"region": "Wedge 1", "forest": 0.6}"#)).unwrap();
    // Real implies locked; freeing takes both off.
    e.apply(&edit("set-lock", r#"{"region": "Wedge 2", "real": "Argolid"}"#)).unwrap();
    assert_eq!(e.document.to_serde()["regions"][2]["real"], "Argolid");
    e.apply(&edit("set-lock", r#"{"region": "Wedge 2", "locked": false}"#)).unwrap();
    let r = &e.document.to_serde()["regions"][2];
    assert!(r.get("locked").is_none() && r.get("real").is_none());
    e.apply(&edit("set-region", r#"{"region": "Wedge 2", "forest": 0.6}"#)).unwrap();
    // An area picks every coast point inside it.
    e.apply(&edit("set-lock", r#"{"area": [[5, -20], [20, -20], [20, 20], [5, 20]]}"#)).unwrap();
    let locked = coast(&e).iter().filter(|p| p.as_array().unwrap().len() == 4).count();
    let east = coast(&e).iter().filter(|p| p[0].as_f64().unwrap() > 5.0).count();
    assert!(locked > 0 && locked == east);
}

#[test]
fn set_lock_needs_a_target_and_undoes() {
    assert!(Edit::new("set-lock", &Json::parse(r#"{"locked": true}"#).unwrap()).is_err());
    assert!(Edit::new("set-lock", &Json::parse(r#"{"road": "R", "locked": false, "real": "X"}"#).unwrap()).is_err());
    let mut e = editor();
    let before = e.text();
    e.apply(&edit("set-lock", r#"{"coast": [0, 2]}"#)).unwrap();
    assert!(e.text().contains(r#"{"locked": true}"#), "{}", &e.text()[..400]);
    e.undo();
    assert_eq!(e.text(), before);
}
