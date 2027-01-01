//! Heuvelland's edits in the island tool (spec/composites/island-editor.md): sunken stretches, a town's style and the
//! render's contour lines.
mod common;
use common::{list, preview, shipped};
use island::edit::{Edit, RoadSettings};
use island::editor::Editor;
use island::json::Json;
use island::validation::check;

fn sunken(road: &str, spans: Vec<(f64, f64)>) -> Edit {
    Edit::SetRoad { name: road.into(), settings: RoadSettings { sunken: Some(spans), ..Default::default() } }
}

fn codes(e: &Editor, subject: &str) -> Vec<String> {
    check(&Editor::new(&e.text(), None).unwrap()).into_iter().filter(|i| i.subject == subject).map(|i| i.code).collect()
}

#[test]
fn sunken_stretches_round_trip_and_warn_off_lanes() {
    let mut e = shipped();
    e.apply(&sunken("Polder Lane", vec![(0.2, 0.5)])).unwrap();
    assert!(e.text().contains(r#""sunken": [[0.2, 0.5]]"#));
    let p = preview(&e);
    let lane = p.road("Polder Lane").unwrap();
    let at = |share: f64| lane.stretch(lane.length_m() * share).is_some_and(|s| s.sunken);
    assert!(at(0.35) && !at(0.1) && !at(0.7), "the world sinks only the stretch");
    assert!(!codes(&e, "Polder Lane").contains(&"sunken-off-lane".to_string()));
    e.apply(&sunken("Polder Lane", vec![])).unwrap();
    let lane = list(&e, "roads").iter().find(|r| r.str_at("name") == Some("Polder Lane")).unwrap().clone();
    assert!(lane.get("sunken").is_none(), "none takes the key away");
    e.apply(&sunken("Long Dyke", vec![(0.1, 0.2)])).unwrap();
    assert!(codes(&e, "Long Dyke").contains(&"sunken-off-lane".to_string()));
}

#[test]
fn a_towns_style_round_trips() {
    let mut e = shipped();
    let row = |e: &Editor| {
        list(e, "towns").iter().find(|t| t.as_array().and_then(|a| a.first()).and_then(|v| v.as_str()) == Some("east-cross")).cloned().unwrap()
    };
    let style = |e: &Editor| row(e).as_array().unwrap().get(2).and_then(|v| v.as_str()).map(String::from);
    let set = |kind: &str, style: Option<&str>| Edit::SetTown { junction: "east-cross".into(), kind: kind.into(), style: style.map(String::from) };
    e.apply(&set("village", Some("limburg"))).unwrap();
    assert_eq!(style(&e).as_deref(), Some("limburg"));
    e.apply(&set("hamlet", None)).unwrap();
    assert_eq!(style(&e).as_deref(), Some("limburg"), "the kind alone keeps the style");
    e.apply(&set("hamlet", Some("plain"))).unwrap();
    assert_eq!(row(&e).as_array().unwrap().len(), 2, "plain is the default, left out");
    assert!(e.apply(&set("hamlet", Some("tudor"))).is_err());
}

#[test]
fn contours_draw_on_the_render() {
    let e = shipped();
    let args = |contours: Option<f64>| {
        let mut pairs = vec![("center", Json::numbers(&[-3.5, -1.0])), ("span", Json::num(2.0))];
        if let Some(c) = contours {
            pairs.push(("contours", Json::num(c)));
        }
        Json::object(pairs)
    };
    let decode = |png: Vec<u8>| image::load_from_memory(&png).unwrap().to_rgba8();
    let plain = decode(island::render::render(&e, &args(None)).unwrap().0);
    let lined = decode(island::render::render(&e, &args(Some(10.0))).unwrap().0);
    let darker = plain.pixels().zip(lined.pixels()).filter(|(a, b)| b.0[..3].iter().map(|&c| c as u32).sum::<u32>() < a.0[..3].iter().map(|&c| c as u32).sum::<u32>()).count();
    let share = darker as f64 / plain.pixels().len() as f64;
    assert!((0.01..0.5).contains(&share), "contours darken {:.1}% of the map", share * 100.0);
}
