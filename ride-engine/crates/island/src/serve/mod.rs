//! `zephyr-island serve`: the island editor app (spec/composites/island-editor-app.md). A page on this Mac edits the
//! design through the same commands as the CLI and MCP, and draws the world and its models with the Ride engine.
pub mod api;
pub mod http;
mod model_stream;
mod models;
pub mod world;

use crate::json::Json;
use crate::tool::Tool;
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::net::TcpListener;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

pub const DEFAULT_PORT: u16 = 8790;

pub struct State {
    pub tool: Mutex<Tool>,
    pub editor_dir: PathBuf,
    pub pkg_dir: PathBuf,
    repository: Option<PathBuf>,
    /// The file's text as last read or written here, to notice another process changing it.
    disk: Mutex<String>,
    issues: Mutex<Option<(u64, serde_json::Value)>>,
}

impl State {
    /// The design open with undo and redo in memory, as the MCP server keeps them.
    pub fn new(design: &Path, autosave: bool) -> Result<State, String> {
        let tool = Tool::new(design, false, autosave)?;
        let repository = tool.assets.repository.clone();
        let engine = repository.as_ref().map(|r| r.join("ride-engine")).unwrap_or_else(|| PathBuf::from("ride-engine"));
        let disk = std::fs::read_to_string(&tool.design).unwrap_or_default();
        Ok(State {
            tool: Mutex::new(tool),
            editor_dir: engine.join("editor"),
            pkg_dir: engine.join("web/pkg"),
            repository,
            disk: Mutex::new(disk),
            issues: Mutex::new(None),
        })
    }

    /// The design's revision (a hash of its text) and the text.
    pub fn revision(&self) -> (u64, String) {
        let text = self.tool.lock().unwrap().editor.text();
        let mut h = DefaultHasher::new();
        text.hash(&mut h);
        (h.finish(), text)
    }

    pub fn world(&self) -> Result<Arc<meshes::World>, String> {
        self.tool.lock().unwrap().world()
    }

    /// The placed models' records as they stand, for the tiles to apply, re-read when another process changed them.
    pub fn records(&self) -> Arc<crate::instances::Records> {
        let mut tool = self.tool.lock().unwrap();
        tool.instances.store.reload();
        Arc::new(tool.instances.store.records().clone())
    }

    /// A hash of the records, so the page knows to rebuild when another process edited them.
    pub fn records_revision(&self) -> u64 {
        let files = crate::instances::store::files(&self.records());
        let mut h = DefaultHasher::new();
        files.hash(&mut h);
        h.finish()
    }

    pub fn world_folder(&self) -> PathBuf {
        self.repository.as_ref().map(|r| r.join("world")).unwrap_or_else(|| PathBuf::from("world"))
    }

    pub fn saved_text(&self) -> String {
        self.disk.lock().unwrap().clone()
    }

    /// After a command: the file as it now stands is ours.
    pub fn note_saved(&self) {
        let path = self.tool.lock().unwrap().design.clone();
        *self.disk.lock().unwrap() = std::fs::read_to_string(path).unwrap_or_default();
    }

    /// Reloads the design when another process (the CLI, an agent's MCP server) changed the file since we last saw it.
    pub fn reload_if_changed_on_disk(&self) -> bool {
        let mut tool = self.tool.lock().unwrap();
        let Ok(now) = std::fs::read_to_string(&tool.design) else { return false };
        let mut disk = self.disk.lock().unwrap();
        if now == *disk {
            return false;
        }
        *disk = now;
        !tool.run("reload", &Json::object(vec![]), false).is_error
    }

    /// The summary's issues at `revision`.
    pub fn issues(&self, revision: u64) -> serde_json::Value {
        if let Some((_, v)) = self.issues.lock().unwrap().as_ref().filter(|(r, _)| *r == revision) {
            return v.clone();
        }
        let summary = self.tool.lock().unwrap().run("summary", &Json::object(vec![]), false);
        let issues = summary.json.get("issues").map(|i| i.to_serde()).unwrap_or(serde_json::Value::Array(vec![]));
        *self.issues.lock().unwrap() = Some((revision, issues.clone()));
        issues
    }
}

/// Serves until killed. 0 when it stopped cleanly, 1 when it couldn't start.
pub fn main(design: &Path, port: u16, autosave: bool, open: bool) -> i32 {
    let state = match State::new(design, autosave) {
        Ok(s) => Arc::new(s),
        Err(e) => {
            eprintln!("couldn't open {}: {e}", design.display());
            return 1;
        }
    };
    let listener = match TcpListener::bind(("127.0.0.1", port)) {
        Ok(l) => l,
        Err(e) => {
            eprintln!("couldn't listen on 127.0.0.1:{port}: {e}");
            return 1;
        }
    };
    let url = format!("http://127.0.0.1:{}/", listener.local_addr().map(|a| a.port()).unwrap_or(port));
    eprintln!("island editor on {url} (design {})", design.display());
    if !state.pkg_dir.join("ride_web.js").exists() {
        eprintln!("the engine isn't built for the browser yet: run ride-engine/web/build.sh for the World and Models views");
    }
    if open {
        let _ = std::process::Command::new("/usr/bin/open").arg(&url).status();
    }
    for stream in listener.incoming() {
        let Ok(mut stream) = stream else { continue };
        let state = state.clone();
        std::thread::spawn(move || {
            if let Some(request) = http::read_request(&mut stream) {
                let response = api::handle(&state, &request);
                let _ = http::write_response(&mut stream, response);
            }
        });
    }
    0
}
