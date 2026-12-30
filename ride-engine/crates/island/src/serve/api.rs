//! The page's API: commands through the CLI's own `Tool`, the design, the map, the world's and the models' streams,
//! and the page's files.
use super::http::{Request, Response, content_type, inside};
use super::{State, model_stream, models, world};
use crate::json::Json;
use meshes::TileKey;
use serde_json::{Value, json};

pub fn handle(state: &State, req: &Request) -> Response {
    let result = match (req.method.as_str(), req.path.as_str()) {
        ("GET", "/api/tools") => Ok(Response::json(Json::array(crate::mcp::tools()).compact())),
        ("GET", "/api/design") => Ok(design(state)),
        ("POST", "/api/run") => run(state, req),
        ("GET", "/api/map.png") => map(state, req),
        ("GET", "/api/world/base") => state.world().map(|w| Response::bytes("application/octet-stream", world::base(&w))),
        ("POST", "/api/world/tiles") => tiles(state, req),
        ("GET", "/api/world/ground") => state.world().map(|w| {
            let (x, y) = (number(req, "x"), number(req, "y"));
            Response::json(json!({ "x": x, "y": y, "height": world::ground(&w, x, y) }).to_string())
        }),
        ("GET", "/api/world/routes") => state.world().map(|w| Response::json(world::routes(&w).to_string())),
        ("GET", "/api/world/route") => state.world().and_then(|w| {
            let id = req.param("id").unwrap_or("");
            world::route(&w, id).map(|r| Response::json(r.to_string())).ok_or_else(|| format!("no route {id}"))
        }),
        ("GET", "/api/world/rider") => Ok(Response::bytes("application/octet-stream", world::rider())),
        ("GET", "/api/instances/models") => Ok(Response::json(models::placeable(&state.world_folder()).to_string())),
        ("GET", "/api/models") => Ok(Response::json(models::list(&state.world_folder()).to_string())),
        ("GET", "/api/models/info") => models::info(&state.world_folder(), req.param("id").unwrap_or("")).map(|v| Response::json(v.to_string())),
        ("GET", "/api/models/stream") => {
            let id = req.param("id").unwrap_or("");
            model_stream::stream(&state.world_folder(), id, req.param("level"), req.param("variant"))
                .map(|(bytes, layout)| Response::bytes("application/octet-stream", bytes).header("X-Layout", layout.to_string()))
        }
        ("GET", path) if !path.starts_with("/api/") => return file(state, path),
        _ => return Response::error(404, &format!("no {} {}", req.method, req.path)),
    };
    result.unwrap_or_else(|e| Response::error(400, &e))
}

fn number(req: &Request, key: &str) -> f64 {
    req.param(key).and_then(|v| v.parse().ok()).unwrap_or(0.0)
}

/// The document, where it is, what can be undone, and the summary's issues (worked out once per revision).
fn design(state: &State) -> Response {
    let reloaded = state.reload_if_changed_on_disk();
    let (revision, text) = state.revision();
    let issues = state.issues(revision);
    let instances = state.records_revision();
    let tool = state.tool.lock().unwrap();
    let editor = &tool.editor;
    let document: Value = serde_json::from_str(&text).unwrap_or(Value::Null);
    Response::json(
        json!({
            "design": tool.design.to_string_lossy(),
            "revision": revision.to_string(),
            "edited": editor.is_edited(),
            "saved": state.saved_text() == text,
            "canUndo": tool.next_step(true).is_some(),
            "canRedo": tool.next_step(false).is_some(),
            "undo": tool.next_step(true),
            "redo": tool.next_step(false),
            "instancesRevision": instances.to_string(),
            "instances": tool.instances.store.location(),
            "reloaded": reloaded,
            "issues": issues,
            "document": document,
        })
        .to_string(),
    )
}

/// `{command, args}`, answered as the CLI prints it.
fn run(state: &State, req: &Request) -> Result<Response, String> {
    let body = Json::parse(&String::from_utf8_lossy(&req.body)).map_err(|e| format!("not JSON: {e}"))?;
    let command = body.str_at("command").ok_or("no command")?.to_string();
    let args = body.get("args").cloned().unwrap_or_else(|| Json::object(vec![]));
    let output = state.tool.lock().unwrap().run(&command, &args, false);
    state.note_saved();
    Ok(Response::json(output.json.compact()).header("X-Error", output.is_error.to_string()))
}

/// The render command's picture, its view box (km: min x, min y, max x, max y) in `X-View`.
fn map(state: &State, req: &Request) -> Result<Response, String> {
    let mut args = Json::object(vec![]);
    if let Some(c) = req.param("center") {
        let n: Vec<f64> = c.split(',').filter_map(|v| v.parse().ok()).collect();
        if n.len() == 2 {
            args.put("center", Json::numbers(&n));
        }
    }
    for key in ["span", "size"] {
        if let Some(v) = req.param(key).and_then(|v| v.parse::<f64>().ok()) {
            args.put(key, Json::num(if key == "size" { v.round().clamp(64.0, 4096.0) } else { v }));
        }
    }
    if let Some(h) = req.param("highlight").filter(|h| !h.is_empty()) {
        args.put("highlight", Json::str(h));
    }
    let tool = state.tool.lock().unwrap();
    let (png, json) = crate::render::render(&tool.editor, &args)?;
    let view = json.get("view").map(|v| v.compact()).unwrap_or_default();
    Ok(Response::bytes("image/png", png).header("X-View", view))
}

/// `{x, y, have: [[level, x, y], …], rebuild}`: the tiles round a point, streamed level by level.
fn tiles(state: &State, req: &Request) -> Result<Response, String> {
    let body: Value = serde_json::from_slice(&req.body).map_err(|e| format!("not JSON: {e}"))?;
    let (x, y) = (body["x"].as_f64().ok_or("no x")?, body["y"].as_f64().ok_or("no y")?);
    let have: Vec<TileKey> = body["have"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(|k| {
                    let n: Vec<i64> = k.as_array()?.iter().filter_map(Value::as_i64).collect();
                    (n.len() == 3 && (0..4).contains(&n[0])).then(|| TileKey::new(n[0] as usize, n[1], n[2]))
                })
                .collect()
        })
        .unwrap_or_default();
    let w = state.world()?;
    let records = state.records();
    Ok(Response::stream("application/octet-stream", world::tiles(w, records, x, y, have, body["rebuild"].as_bool().unwrap_or(false))))
}

/// The page from `ride-engine/editor/`, the engine from `ride-engine/web/pkg/`, Zephyr World's assets from `world/assets/`.
fn file(state: &State, path: &str) -> Response {
    let found = if path == "/" {
        inside(&state.editor_dir, "index.html")
    } else if let Some(rest) = path.strip_prefix("/pkg/") {
        inside(&state.pkg_dir, rest)
    } else if let Some(rest) = path.strip_prefix("/assets/") {
        inside(&state.world_folder().join("assets"), rest)
    } else {
        inside(&state.editor_dir, path)
    };
    match found.and_then(|p| std::fs::read(&p).ok().map(|b| (content_type(&p), b))) {
        Some((kind, bytes)) => Response::bytes(kind, bytes),
        None => Response::error(404, &format!("no file {path}")),
    }
}
