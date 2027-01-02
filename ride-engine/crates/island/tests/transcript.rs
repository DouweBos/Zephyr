//! Parity with ZephyrKit's retired `zephyr-island`: replays `tests/golden/island/script.json` through this binary on a
//! scratch checkout and compares every reply, exit code and the saved file with the transcript Swift wrote (frozen).
use serde_json::Value;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

fn golden() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../tests/golden/island")
}

fn checkout() -> PathBuf {
    let root = std::env::temp_dir().join(format!("island-golden-rust-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    let models = root.join("world/assets/models");
    for f in ["animals", "props"] {
        std::fs::create_dir_all(models.join(f)).unwrap();
    }
    std::fs::copy(golden().join("goat.glb"), models.join("animals/goat.glb")).unwrap();
    std::fs::copy(golden().join("crate.glb"), models.join("props/crate.glb")).unwrap();
    std::fs::copy(golden().join("aeolia.json"), root.join("aeolia.json")).unwrap();
    root
}

/// The diff's hunks, without the temporary files' names and times.
fn hunks(out: &str) -> String {
    let Ok(json) = island::json::Json::parse(out.trim_end()) else { return out.into() };
    let Some(text) = json.str_at("diff") else { return out.into() };
    let lines: Vec<&str> = text.split('\n').skip_while(|l| !l.starts_with("@@")).collect();
    island::json::Json::object(vec![("diff", island::json::Json::str(lines.join("\n")))]).compact() + "\n"
}

fn run(args: &[String], stdin: Option<&str>) -> (i64, String, String) {
    let mut child = Command::new(env!("CARGO_BIN_EXE_zephyr-island"))
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let mut input = child.stdin.take().unwrap();
    if let Some(s) = stdin {
        input.write_all(s.as_bytes()).unwrap();
    }
    drop(input);
    let out = child.wait_with_output().unwrap();
    (out.status.code().unwrap_or(-1) as i64, String::from_utf8_lossy(&out.stdout).into(), String::from_utf8_lossy(&out.stderr).into())
}

/// Where the two builds can't agree word for word: decoding errors carry each language's own wording.
#[test]
fn the_tool_answers_as_swift_did() {
    let script: Value = serde_json::from_slice(&std::fs::read(golden().join("script.json")).unwrap()).unwrap();
    let transcript: Value = serde_json::from_slice(&std::fs::read(golden().join("transcript.json")).unwrap()).unwrap();
    let root = checkout();
    let design = root.join("aeolia.json");
    let scrub = |s: &str| s.replace(&*root.to_string_lossy(), "<root>");
    let mut failures = vec![];
    // `ISLAND_REWRITE_TRANSCRIPT=1` records today's replies, pruned of what's newer, for a deliberate change to the
    // design or the route library the script runs against.
    let rewrite = std::env::var_os("ISLAND_REWRITE_TRANSCRIPT").is_some();
    let mut written = transcript.clone();
    for (k, (step, want)) in script["steps"].as_array().unwrap().iter().zip(transcript["steps"].as_array().unwrap()).enumerate() {
        let mut args: Vec<String> =
            step["args"].as_array().unwrap().iter().map(|a| a.as_str().unwrap().replace("<root>", &root.to_string_lossy())).collect();
        if step["noDesign"].as_bool() != Some(true) {
            args.extend(["--design".into(), design.to_string_lossy().into()]);
        }
        let (status, out, err) = run(&args, step["stdin"].as_str());
        let out = if step["args"][0].as_str() == Some("diff") { hunks(&out) } else { out };
        let (out, err) = (scrub(&out), scrub(&err));
        let label = format!("step {k} {:?}", step["args"]);
        if rewrite {
            written["steps"][k] = serde_json::json!({"args": want["args"], "status": status, "out": normalized(&out), "err": normalized(&err)});
            continue;
        }
        if status != want["status"].as_i64().unwrap() {
            failures.push(format!("{label}: exit {status}, swift {}", want["status"]));
        }
        if !same_but_newer(&out, want["out"].as_str().unwrap()) {
            failures.push(format!("{label}: out\n  ours:  {}\n  swift: {}", short(&out), short(want["out"].as_str().unwrap())));
        }
        if !same_but_newer(&err, want["err"].as_str().unwrap()) {
            failures.push(format!("{label}: err\n  ours:  {}\n  swift: {}", short(&err), short(want["err"].as_str().unwrap())));
        }
    }
    let saved = std::fs::read_to_string(&design).unwrap();
    if rewrite {
        written["final"] = Value::String(saved.clone());
        std::fs::write(golden().join("transcript.json"), serde_json::to_string_pretty(&written).unwrap() + "\n").unwrap();
    } else if saved != transcript["final"].as_str().unwrap() {
        failures.push("the saved design differs".into());
    }
    let _ = std::fs::remove_dir_all(&root);
    let _ = std::fs::remove_file(island::tool::journal_path(&island::tool::standardized(Path::new(&design))));
    assert!(failures.is_empty(), "{} of {} steps differ:\n{}", failures.len(), script["steps"].as_array().unwrap().len(), failures.join("\n"));
}

/// Commands added since Swift's tool (Summit Isle's hub, road decks, the extent and surfaces, rivers, climates, tunnels), left out of listings
/// before comparing.
const NEWER: [&str; 49] = [
    "remove-bridge",
    "set-hub",
    "remove_bridge",
    "set_hub",
    "set-extent",
    "set_extent",
    "add-sector",
    "add_sector",
    "remove-sector",
    "remove_sector",
    "add-river",
    "set-river",
    "remove-river",
    "move-river-point",
    "insert-river-point",
    "remove-river-point",
    "set-river-point",
    "add-structure",
    "remove-structure",
    "set-road-bridge",
    "set-lake-outflow",
    "set-lake-shore",
    "show-river",
    "add_river",
    "set_river",
    "remove_river",
    "move_river_point",
    "insert_river_point",
    "remove_river_point",
    "set_river_point",
    "add_structure",
    "remove_structure",
    "set_road_bridge",
    "set_lake_outflow",
    "set_lake_shore",
    "show_river",
    "set-climate",
    "remove-climate",
    "show-climate",
    "set_climate",
    "remove_climate",
    "show_climate",
    "add-tunnel",
    "add_tunnel",
    "set-tunnel",
    "set_tunnel",
    "remove-tunnel",
    "remove_tunnel",
    "lint",
];

/// Newer, or a map edit (`map_edit.rs`), in either spelling.
fn newer(name: &str) -> bool {
    NEWER.contains(&name) || island::map_edit::NAMES.iter().any(|n| *n == name || n.replace('-', "_") == name)
}

/// Arguments and summary keys added since, taken out of ours.
const NEWER_KEYS: [&str; 11] = ["deck", "sectors", "extent", "river", "labels", "climate", "sunken", "style", "contours", "tunnels", "fast"];

/// Wording re-decided since: walls went from 14% to 22% (aeolia-world-design.md, 2027-01-01); lint exits as validate
/// does. Ours, then Swift's.
const REDECIDED: [(&str, &str); 6] = [
    ("3 validate or lint found errors.", "3 validate found errors."),
    ("[--design <file>] [--dry-run] [--quick] [--compact]", "[--design <file>] [--dry-run] [--compact]"),
    ("zephyr-island mcp [--design <file>] [--no-autosave] [--quick]", "zephyr-island mcp [--design <file>] [--no-autosave]"),
    ("walls 22% at most, past 16% only on lanes", "walls 14% at most"),
    ("walls stay at 22% at most: maxGrade is 0 to 0.22", "walls stay at 14% at most: maxGrade is 0 to 0.14"),
    ("walls stay at 0.22 at most (past 0.16 only on lanes, for 1.5 km at most).", "walls stay at 0.14 at most."),
];

/// Equal once the commands and arguments added since the transcript are taken out of ours.
fn same_but_newer(ours: &str, swift: &str) -> bool {
    let ours = &REDECIDED.iter().fold(ours.to_string(), |s, (now, was)| s.replace(now, was));
    if ours == swift {
        return true;
    }
    let lines: Vec<&str> = ours.split('\n').collect();
    let text: Vec<&str> = lines.iter().copied().filter(|l| !l.trim_start().split(' ').next().is_some_and(|w| !w.is_empty() && newer(w))).collect();
    if text.join("\n") == swift {
        return true;
    }
    // JSON, a document or one a line (MCP): pruned and compared as values.
    let parse = |s: &str| -> Option<Vec<Value>> { s.lines().map(|l| l.trim()).filter(|l| !l.is_empty()).map(serde_json::from_str).collect::<Result<_, _>>().ok() };
    let whole = |s: &str| serde_json::from_str::<Value>(s).ok().map(|v| vec![v]);
    match (whole(ours).or_else(|| parse(ours)), whole(swift).or_else(|| parse(swift))) {
        (Some(mut a), Some(b)) => {
            a.iter_mut().for_each(prune);
            a == b
        }
        _ => false,
    }
}

fn prune(v: &mut Value) {
    match v {
        Value::Array(items) => {
            items.retain(|i| !i.get("name").and_then(Value::as_str).is_some_and(newer) && i.as_str() != Some("climates"));
            items.iter_mut().for_each(prune);
        }
        Value::Object(map) => {
            if let Some(Value::Object(props)) = map.get_mut("properties") {
                NEWER_KEYS.iter().for_each(|k| {
                    props.remove(*k);
                });
            }
            if map.contains_key("roadKm") {
                map.remove("extent");
            }
            // A render's label counts came later.
            if map.contains_key("metresPerPixel") {
                map.remove("labels");
                map.remove("labelsDropped");
            }
            map.values_mut().for_each(prune);
        }
        Value::String(text) => *text = text.replace(", islets or climates", " or islets"),
        _ => {}
    }
}

/// A reply as the transcript keeps it: re-decided wording as it was, newer commands and arguments taken out.
fn normalized(ours: &str) -> String {
    let ours = REDECIDED.iter().fold(ours.to_string(), |s, (now, was)| s.replace(now, was));
    let whole = serde_json::from_str::<Value>(&ours).ok();
    if let Some(mut v) = whole {
        prune(&mut v);
        return serde_json::to_string(&v).unwrap() + "\n";
    }
    let lines: Option<Vec<Value>> = ours.lines().map(str::trim).filter(|l| !l.is_empty()).map(serde_json::from_str).collect::<Result<_, _>>().ok();
    if let Some(mut vs) = lines.filter(|v| !v.is_empty()) {
        vs.iter_mut().for_each(prune);
        return vs.iter().map(|v| serde_json::to_string(v).unwrap() + "\n").collect();
    }
    ours.split('\n').filter(|l| !NEWER.iter().any(|n| l.trim_start().starts_with(&format!("{n} ")))).collect::<Vec<_>>().join("\n")
}

/// The first difference with some context, so long replies stay readable.
fn short(s: &str) -> String {
    if s.len() <= 600 { s.into() } else { format!("{}… ({} bytes)", &s[..s.char_indices().nth(600).map(|c| c.0).unwrap_or(s.len())], s.len()) }
}
