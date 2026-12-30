//! Parity with ZephyrKit's `zephyr-island`: replays `tests/golden/island/script.json` through this binary on a
//! scratch checkout and compares every reply, exit code and the saved file with the transcript Swift wrote.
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
    std::fs::write(root.join("world/project.godot"), b"").unwrap();
    std::fs::copy(golden().join("goat.glb"), models.join("animals/goat.glb")).unwrap();
    std::fs::copy(golden().join("crate.glb"), models.join("props/crate.glb")).unwrap();
    let fixture = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Tests/ZephyrIslandTests/Fixtures/aeolia.json");
    std::fs::copy(fixture, root.join("aeolia.json")).unwrap();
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
        if status != want["status"].as_i64().unwrap() {
            failures.push(format!("{label}: exit {status}, swift {}", want["status"]));
        }
        if out != want["out"].as_str().unwrap() {
            failures.push(format!("{label}: out\n  ours:  {}\n  swift: {}", short(&out), short(want["out"].as_str().unwrap())));
        }
        if err != want["err"].as_str().unwrap() {
            failures.push(format!("{label}: err\n  ours:  {}\n  swift: {}", short(&err), short(want["err"].as_str().unwrap())));
        }
    }
    let saved = std::fs::read_to_string(&design).unwrap();
    if saved != transcript["final"].as_str().unwrap() {
        failures.push("the saved design differs".into());
    }
    let _ = std::fs::remove_dir_all(&root);
    let _ = std::fs::remove_file(island::tool::journal_path(&island::tool::standardized(Path::new(&design))));
    assert!(failures.is_empty(), "{} of {} steps differ:\n{}", failures.len(), script["steps"].as_array().unwrap().len(), failures.join("\n"));
}

/// The first difference with some context, so long replies stay readable.
fn short(s: &str) -> String {
    if s.len() <= 600 { s.into() } else { format!("{}… ({} bytes)", &s[..s.char_indices().nth(600).map(|c| c.0).unwrap_or(s.len())], s.len()) }
}
