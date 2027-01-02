//! The map render as a fast, trustworthy preview and quick edits (spec/composites/island-editor.md, Preview).
mod maps;
use island::json::Json;
use island::tool::Tool;
use serde_json::json;

/// The test island with a town and two junctions crowding its label, and one far off, in a scratch file.
fn tool(tag: &str, quick: bool) -> (Tool, std::path::PathBuf) {
    let mut d = maps::island();
    d["junctions"] = json!([
        {"id": "haven", "name": "Haven", "x": 0, "y": 0},
        {"id": "mill-end", "name": "Mill Lane End", "x": 0.05, "y": 0},
        {"id": "mill-corner", "name": "Mill Lane Corner", "x": 0.05, "y": 0.01},
        {"id": "far", "name": "Far Cross", "x": 5, "y": 5}
    ]);
    d["towns"] = json!([["haven", "village"]]);
    let dir = std::env::temp_dir().join(format!("zephyr-island-preview-{}-{tag}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join("design.json");
    std::fs::write(&path, serde_json::to_string_pretty(&d).unwrap()).unwrap();
    let mut t = Tool::new(&path, false, true).unwrap();
    t.quick = quick;
    (t, dir)
}

fn args(s: &str) -> Json {
    Json::parse(s).unwrap()
}

fn num(out: &island::tool::Output, k: &str) -> f64 {
    out.json.get(k).and_then(|v| v.as_num()).unwrap_or(f64::NAN)
}

#[test]
fn labels_go_by_priority_and_never_overlap() {
    let (mut t, dir) = tool("labels", false);
    let out = dir.join("a.png").to_string_lossy().into_owned();
    // The whole island: only the town is named.
    let whole = t.run("render", &args(&format!(r#"{{"out": "{out}"}}"#)), false);
    assert_eq!((num(&whole, "labels"), num(&whole, "labelsDropped")), (1.0, 0.0), "{}", whole.json.pretty());
    // Close in, junctions are named too, but not the two over the town's name.
    let close = t.run("render", &args(&format!(r#"{{"out": "{out}", "center": [0, 0], "span": 2}}"#)), false);
    assert_eq!((num(&close, "labels"), num(&close, "labelsDropped")), (2.0, 2.0), "{}", close.json.pretty());
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn a_fast_render_drafts_the_view_alike() {
    let (mut t, dir) = tool("fast", false);
    let (a, b) = (dir.join("full.png"), dir.join("fast.png"));
    let view = r#""center": [3, -2], "span": 8, "size": 400"#;
    let full = t.run("render", &args(&format!(r#"{{"out": "{}", {view}}}"#, a.display())), false);
    let fast = t.run("render", &args(&format!(r#"{{"out": "{}", {view}, "fast": true}}"#, b.display())), false);
    assert!(!full.is_error && !fast.is_error, "{} {}", full.json.pretty(), fast.json.pretty());
    assert!(full.json.get("draft").is_none());
    assert_eq!(num(&fast, "draft"), 40.0, "a 20 m pixel drafts at the grid's own 40 m");
    let (p, q) = (image::open(&a).unwrap().to_rgb8(), image::open(&b).unwrap().to_rgb8());
    let diff: f64 = p.pixels().zip(q.pixels()).map(|(x, y)| (0..3).map(|k| (x[k] as f64 - y[k] as f64).abs()).sum::<f64>()).sum::<f64>() / (p.len() as f64);
    assert!(diff < 6.0, "mean difference {diff:.1} of 255");
    // Zoomed out, the draft's grid coarsens with the pixel.
    let wide = t.run("render", &args(&format!(r#"{{"out": "{}", "size": 200, "fast": true}}"#, b.display())), false);
    assert!(num(&wide, "draft") > 200.0, "{}", wide.json.pretty());
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn quick_edits_skip_the_checks_but_still_keep_locks() {
    let (mut t, dir) = tool("quick", true);
    let out = t.run("move-junction", &args(r#"{"junction": "far", "x": 5.1, "y": 5}"#), false);
    assert!(!out.is_error, "{}", out.json.pretty());
    assert_eq!(out.json.get("checked").and_then(|v| v.as_bool()), Some(false));
    assert!(out.json.get("newIssues").is_none());
    t.run("set-lock", &args(r#"{"junction": "far"}"#), false);
    assert!(t.run("move-junction", &args(r#"{"junction": "far", "x": 5.2, "y": 5}"#), false).is_error);
    let (mut checked, dir2) = tool("checked", false);
    let out = checked.run("move-junction", &args(r#"{"junction": "far", "x": 5.1, "y": 5}"#), false);
    assert!(out.json.get("newIssues").is_some() && out.json.get("checked").is_none());
    let _ = (std::fs::remove_dir_all(dir), std::fs::remove_dir_all(dir2));
}
