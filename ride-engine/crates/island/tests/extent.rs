//! The design's extent in the island tool (spec/composites/island-editor.md): set, refused where it would cut off the
//! island, and reported when something lies off it.
mod common;
use common::{changed_lines, shipped};
use island::edit::Edit;
use island::editor::Editor;
use island::validation::check;

const SHIPPED: &str = island::shipped::TEXT;

fn extent(e: &Editor) -> Option<Vec<f64>> {
    e.document.get("extent").and_then(|v| v.numbers_of())
}

#[test]
fn set_extent_round_trips() {
    let mut e = shipped();
    assert_eq!(island::lookup::extent(&e.document).min_x, -25_000.0, "unset, it's today's");
    let wider = Edit::SetExtent { min_x: -30.0, min_y: -15.0, max_x: 20.0, max_y: 26.0 };
    e.apply(&wider).unwrap();
    assert_eq!(extent(&e), Some(vec![-30.0, -15.0, 20.0, 26.0]));
    assert!(e.text().starts_with("{\n  \"extent\": [-30, -15, 20, 26],\n"), "the file opens with it");
    assert_eq!(changed_lines(SHIPPED, &e.text()), 1, "only its own line");
    let reopened = Editor::new(&e.text(), None).unwrap();
    assert_eq!(extent(&reopened), Some(vec![-30.0, -15.0, 20.0, 26.0]));
    assert_eq!(island::lookup::extent(&reopened.document).max_y, 26_000.0);
    // A junction far north is on the map now, and wasn't before.
    let north = Edit::AddJunction { id: "far-north".into(), name: "Far North".into(), x: 0.0, y: 20.0, elevation: None };
    e.apply(&north).unwrap();
    assert!(shipped().apply(&north).is_err());
    e.undo();
    e.undo();
    assert_eq!(e.text(), SHIPPED);
}

#[test]
fn set_extent_refuses_to_cut_off_the_coast() {
    let mut e = shipped();
    // The coast reaches past x −20 km in the west.
    let err = e.apply(&Edit::SetExtent { min_x: -20.0, min_y: -12.5, max_x: 13.5, max_y: 12.5 }).unwrap_err();
    assert!(err.contains("the coast"), "{err}");
    assert!(e.apply(&Edit::SetExtent { min_x: 5.0, min_y: 0.0, max_x: 1.0, max_y: 3.0 }).is_err(), "min past max");
    assert!(!e.is_edited());
}

#[test]
fn outside_extent_is_reported() {
    let clean = shipped();
    assert!(!check(&clean).iter().any(|i| i.code == "outside-extent"));
    let cut = SHIPPED.replacen("{\n", "{\n  \"extent\": [-25, -12.5, 10, 12.5],\n", 1);
    let e = Editor::new(&cut, None).unwrap();
    let found: Vec<String> = check(&e).into_iter().filter(|i| i.code == "outside-extent").map(|i| i.message).collect();
    assert!(found.iter().any(|m| m.starts_with("the coast")), "{found:?}");
}
