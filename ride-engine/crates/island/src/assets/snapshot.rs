//! Stills from Zephyr World's asset viewer and gallery, through Godot.
use super::{ANGLES, AssetTool, LEVEL_VIEWS, MODELS_PATH, TIMES, WEATHERS};
use crate::edit::R;
use crate::json::Json;
use crate::tool::{Output, standardized, temp_dir, temporary_png};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

/// Godot: $GODOT, else the app in /Applications.
fn godot() -> PathBuf {
    PathBuf::from(std::env::var("GODOT").unwrap_or_else(|_| "/Applications/Godot.app/Contents/MacOS/Godot".into()))
}

fn is_executable(p: &Path) -> bool {
    use std::os::unix::fs::PermissionsExt;
    std::fs::metadata(p).map(|m| m.is_file() && m.permissions().mode() & 0o111 != 0).unwrap_or(false)
}

fn size(args: &Json) -> R<[i64; 2]> {
    let text = args.str_at("size").unwrap_or("960x640");
    let parts: Vec<i64> = text.split('x').filter(|s| !s.is_empty()).filter_map(|s| crate::edit::swift_int(s)).collect();
    if parts.len() != 2 || !(64..=4096).contains(&parts[0]) || !(64..=4096).contains(&parts[1]) {
        return Err("size is WIDTHxHEIGHT".into());
    }
    Ok([parts[0], parts[1]])
}

/// Runs Godot to the end (or `timeout`), returning what it printed.
fn run_godot(args: &[String], timeout: Duration) -> R<String> {
    let mut child = Command::new(godot()).args(args).stdout(Stdio::piped()).stderr(Stdio::piped()).spawn().map_err(|e| e.to_string())?;
    let (mut out, mut err) = (child.stdout.take().unwrap(), child.stderr.take().unwrap());
    let reader = std::thread::spawn(move || {
        let mut s = String::new();
        let _ = out.read_to_string(&mut s);
        let mut e = String::new();
        let _ = err.read_to_string(&mut e);
        s + &e
    });
    let deadline = Instant::now() + timeout;
    while child.try_wait().map(|s| s.is_none()).unwrap_or(false) && Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(100));
    }
    let _ = child.kill();
    let _ = child.wait();
    Ok(reader.join().unwrap_or_default())
}

fn import_if_needed(world: &Path) -> R<()> {
    if !world.join(".godot").exists() {
        run_godot(&["--headless".into(), "--path".into(), world.to_string_lossy().into(), "--import".into()], Duration::from_secs(900))?;
    }
    Ok(())
}

impl AssetTool {
    pub(super) fn snapshot(&mut self, args: &Json) -> R<Output> {
        let world = self.repository.as_ref().map(|r| r.join("world")).ok_or("no world/ folder: run inside the repository")?;
        if !is_executable(&godot()) {
            return Err(format!("Godot isn't at {}: brew install --cask godot, or set GODOT", godot().display()));
        }
        if let Some(id) = args.str_at("id") {
            if self.catalog().asset(id).is_none() && args.get("compare").is_none() {
                return self.gallery_shot(id, args, &world);
            }
        }
        let asset = self.find(args, "id")?.clone();
        let mut assets = vec![asset.clone()];
        if args.str_at("compare").is_some() {
            assets.push(self.find(args, "compare")?.clone());
        }
        let mut variant = None;
        if let Some(v) = args.str_at("variant") {
            if !asset.variants.iter().any(|x| x.name == v) {
                let names: Vec<&str> = asset.variants.iter().map(|x| x.name.as_str()).collect();
                return Err(format!("{} has no variant {v}; it has {}", asset.id, names.join(", ")));
            }
            variant = Some(v.to_string());
        }
        let pick = |key: &str, allowed: &[&str], default: &str| -> R<String> {
            match args.str_at(key) {
                None => Ok(default.into()),
                Some(v) if allowed.contains(&v) => Ok(v.into()),
                Some(_) => Err(format!("{key} is one of {}", allowed.join(", "))),
            }
        };
        let angle = pick("angle", &ANGLES, "three-quarter")?;
        let levels = pick("levels", &LEVEL_VIEWS, "all")?;
        let time = pick("time", &TIMES, "midday")?;
        let weather = pick("weather", &WEATHERS, "clear")?;
        let backdrop = pick("backdrop", &["ground", "plain"], "ground")?;
        let wireframe = args.get("wireframe").and_then(|w| w.as_bool()).unwrap_or(false);
        let size = size(args)?;
        let shot = standardized(Path::new(&args.str_at("out").map(String::from).unwrap_or_else(temporary_png))).to_string_lossy().into_owned();
        let items: Vec<serde_json::Value> = assets
            .iter()
            .map(|a| {
                let mut item = serde_json::json!({"id": a.id, "label": a.name, "category": a.category});
                if let Some(name) = variant.as_ref().filter(|_| a.id == asset.id) {
                    item["variant"] = name.clone().into();
                    if let Some(file) = a.variants.iter().find(|x| &x.name == name).and_then(|x| x.file.clone()) {
                        item["variant_file"] = file.into();
                    }
                }
                item["levels"] = a
                    .levels
                    .iter()
                    .map(|l| {
                        let mut out = serde_json::json!({"name": l.name, "counts": format!("{} tris  {} verts", l.triangles, l.vertices)});
                        if let Some(f) = &l.file {
                            out["file"] = f.clone().into();
                        }
                        out
                    })
                    .collect();
                item
            })
            .collect();
        let spec = serde_json::json!({"angle": angle, "time": time, "weather": weather, "wireframe": wireframe, "backdrop": backdrop,
            "levels": levels, "turntable": false, "labels": true, "shot": shot, "items": items});
        let spec_path = temp_dir().join(format!("zephyr-asset-{}.json", std::process::id()));
        std::fs::write(&spec_path, serde_json::to_vec_pretty(&spec).unwrap_or_default()).map_err(|e| e.to_string())?;
        let _ = std::fs::remove_file(&shot);
        let result = (|| {
            import_if_needed(&world)?;
            run_godot(
                &[
                    "--path".into(),
                    world.to_string_lossy().into(),
                    "--resolution".into(),
                    format!("{}x{}", size[0], size[1]),
                    "res://scenes/asset_viewer.tscn".into(),
                    "--".into(),
                    format!("--spec={}", spec_path.display()),
                ],
                Duration::from_secs(180),
            )
        })();
        let _ = std::fs::remove_file(&spec_path);
        let log = result?;
        let Ok(png) = std::fs::read(&shot) else {
            let errors: Vec<&str> = log.lines().filter(|l| l.contains("ERROR")).take(5).collect();
            let tail = if errors.is_empty() { String::new() } else { format!(":\n{}", errors.join("\n")) };
            return Err(format!("Zephyr World saved no still{tail}"));
        };
        Ok(Output {
            json: Json::object(vec![
                ("ok", Json::bool(true)),
                ("out", Json::str(&shot)),
                ("assets", Json::array(assets.iter().map(|a| Json::str(&a.id)).collect())),
                ("width", Json::num(size[0] as f64)),
                ("height", Json::num(size[1] as f64)),
            ]),
            png: Some(png),
            is_error: false,
        })
    }

    /// A code model through Zephyr World's gallery (world/scenes/gallery.tscn), from the meshes crate's models message.
    fn gallery_shot(&mut self, id: &str, args: &Json, world: &Path) -> R<Output> {
        let models = self.repository.as_ref().map(|r| r.join(MODELS_PATH)).filter(|m| m.exists()).ok_or_else(|| {
            format!("no model file {id}, and no code models to look in: run `cargo run -p meshes --example models` for {MODELS_PATH}")
        })?;
        let size = size(args)?;
        let angle = args.str_at("angle").unwrap_or("three-quarter");
        if !["front", "three-quarter", "side", "top"].contains(&angle) {
            return Err("a code model's angle is front, three-quarter, side or top".into());
        }
        let out = standardized(Path::new(&args.str_at("out").map(String::from).unwrap_or_else(temporary_png))).to_string_lossy().into_owned();
        let _ = std::fs::remove_file(&out);
        import_if_needed(world)?;
        let log = run_godot(
            &[
                "--path".into(),
                world.to_string_lossy().into(),
                "--resolution".into(),
                format!("{}x{}", size[0], size[1]),
                "res://scenes/gallery.tscn".into(),
                "--".into(),
                format!("--models={}", models.display()),
                format!("--model={id}"),
                format!("--angle={angle}"),
                format!("--shot={out}"),
            ],
            Duration::from_secs(180),
        )?;
        let Ok(png) = std::fs::read(&out) else {
            let errors: Vec<&str> = log.lines().filter(|l| l.contains("ERROR") && !l.contains("zephyr_world_host")).take(3).collect();
            let tail = if errors.is_empty() { String::new() } else { format!(":\n{}", errors.join("\n")) };
            return Err(format!("no asset {id} among the files or code models{tail}"));
        };
        Ok(Output {
            json: Json::object(vec![
                ("ok", Json::bool(true)),
                ("out", Json::str(&out)),
                ("assets", Json::array(vec![Json::str(id)])),
                ("source", Json::str("code")),
                ("width", Json::num(size[0] as f64)),
                ("height", Json::num(size[1] as f64)),
            ]),
            png: Some(png),
            is_error: false,
        })
    }
}
