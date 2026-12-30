//! The island editor's JSON: key order and unedited text kept, edits laid out as `aeolia.json` is.
use island::json::{Json, Step, WIDTH};

#[test]
fn untouched_text_is_written_back_byte_for_byte() {
    let text = "{\n  \"b\": [1.0,  2],\n  \"a\": {\"x\": \"caf\\u00e9 \\\"q\\\"\"}\n}";
    let doc = Json::parse(text).unwrap();
    assert_eq!(doc.format(0, 0, true), text);
    assert_eq!(doc.get("a").unwrap().str_at("x"), Some("café \"q\""));
    let keys: Vec<&str> = doc.members().unwrap().iter().map(|(k, _)| k.as_str()).collect();
    assert_eq!(keys, ["b", "a"]);
}

#[test]
fn an_edit_rewrites_only_what_changed() {
    let mut doc = Json::parse("{\n  \"keep\": [1.0,  2],\n  \"edit\": [3, 4]\n}").unwrap();
    doc.modify(&[Step::Key("edit".into()), Step::Index(1)], |v| {
        *v = Json::num(4.25);
        Ok(())
    })
    .unwrap();
    // The short object now fits a line; its unedited member keeps its own spacing.
    assert_eq!(doc.format(0, 0, true), "{\"keep\": [1.0,  2], \"edit\": [3, 4.25]}");
}

#[test]
fn long_point_lists_wrap_and_objects_break_a_member_a_line() {
    let points = Json::array((0..20).map(|k| Json::numbers(&[k as f64 + 0.125, -(k as f64)])).collect());
    let doc = Json::object(vec![("name", Json::str("Long")), ("polygon", points)]);
    let text = doc.format(0, 0, true);
    assert!(text.starts_with("{\n  \"name\": \"Long\",\n  \"polygon\": [\n    [0.125, 0], [1.125, -1],"), "{text}");
    assert!(text.split('\n').all(|l| l.chars().count() <= WIDTH));
    assert_eq!(Json::parse(&text).unwrap(), doc);
    assert_eq!(Json::object(vec![("x", Json::num(1.0)), ("y", Json::num(-0.00004))]).format(0, 0, true), "{\"x\": 1, \"y\": 0}");
}

#[test]
fn broken_json_says_where() {
    assert!(Json::parse("{\"a\": [1, 2}").is_err());
    assert!(Json::parse("[1] x").is_err());
}
