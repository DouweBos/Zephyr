//! Walls to 22% (spec/composites/aeolia-world-design.md, Decisions, 2027-01-01): a lane may reach 20%, steeper than
//! 16% off a lane or for more than 1.5 km warns, and past 22% is refused.
mod common;
use common::{preview, shipped};
use island::edit::{Edit, RoadSettings};
use island::editor::Editor;
use island::validation::{check, Issue};

/// Gull Head falls about 13% to the south-west: a wall dropping `drop` m over 800 m down it, of `class`.
fn wall(class: &str, max_grade: f64, drop: f64) -> Editor {
    let mut e = shipped();
    let foot = Edit::AddJunction { id: "wall-foot".into(), name: "Wall Foot".into(), x: -22.25, y: -3.2, elevation: Some(250.0 - drop) };
    e.apply(&foot).unwrap();
    let settings = RoadSettings { road_class: Some(class.into()), grade: Some("steady".into()), max_grade: Some(max_grade), ..Default::default() };
    e.apply(&Edit::AddRoad { name: "Steep Wall".into(), from: "gull-head".into(), to: "wall-foot".into(), path: vec![], settings }).unwrap();
    e
}

fn on_wall(e: &Editor) -> Vec<Issue> {
    check(e).into_iter().filter(|i| i.subject == "Steep Wall").collect()
}

fn steepest(e: &Editor) -> f64 {
    let p = preview(e);
    let s = &p.road("Steep Wall").unwrap().samples;
    s.windows(2).map(|w| (w[1].elevation_m - w[0].elevation_m).abs() / (w[1].x - w[0].x).hypot(w[1].y - w[0].y).max(1.0)).fold(0.0, f64::max)
}

#[test]
fn a_lane_may_reach_twenty_percent() {
    let e = wall("lane", 0.20, 120.0);
    let g = steepest(&e);
    assert!((0.18..=0.21).contains(&g), "the wall peaks near 20%, not {g}");
    assert_eq!(on_wall(&e), vec![], "a 20% lane of 800 m is allowed");
    let mut e = shipped();
    e.apply(&Edit::SetRoad { name: "Chapel Wall".into(), settings: RoadSettings { max_grade: Some(0.2), ..Default::default() } }).unwrap();
    assert!(!check(&e).iter().any(|i| i.subject == "Chapel Wall" && (i.code == "wall-too-steep" || i.code == "steep-wall")));
}

#[test]
fn steep_walls_off_lanes_or_too_long_warn() {
    let country = wall("country", 0.18, 100.0);
    let warned: Vec<Issue> = on_wall(&country).into_iter().filter(|i| i.code == "steep-wall").collect();
    assert_eq!(warned.len(), 1, "{warned:?}");
    assert!(!warned[0].error, "a warning, not an error");
    assert!(warned[0].message.contains("only lanes"));
    // Up 18% for 1.9 km east of Gull Head: a lane, but too long.
    let mut long = shipped();
    let top = Edit::AddJunction { id: "wall-top".into(), name: "Wall Top".into(), x: -20.35, y: -2.4, elevation: Some(592.0) };
    long.apply(&top).unwrap();
    let settings = RoadSettings { road_class: Some("lane".into()), grade: Some("steady".into()), max_grade: Some(0.2), ..Default::default() };
    long.apply(&Edit::AddRoad { name: "Steep Wall".into(), from: "gull-head".into(), to: "wall-top".into(), path: vec![], settings }).unwrap();
    let issues = on_wall(&long);
    assert!(issues.iter().any(|i| i.code == "steep-wall" && !i.error && i.message.contains("steeper than 16%")), "{issues:?}");
    assert!(!issues.iter().any(|i| i.error), "{issues:?}");
}

#[test]
fn past_twenty_two_percent_is_refused() {
    let mut e = shipped();
    let steeper = |v| Edit::SetRoad { name: "Chapel Wall".into(), settings: RoadSettings { max_grade: Some(v), ..Default::default() } };
    assert!(e.apply(&steeper(0.22)).is_ok());
    let err = e.apply(&steeper(0.23)).unwrap_err();
    assert_eq!(err, "walls stay at 22% at most: maxGrade is 0 to 0.22");
    let text = island::shipped::TEXT.replacen("\"maxGrade\": 0.14", "\"maxGrade\": 0.23", 1);
    let edited = Editor::new(&text, None).unwrap();
    assert!(check(&edited).iter().any(|i| i.code == "wall-too-steep" && i.error && i.subject == "Chapel Wall"));
}
