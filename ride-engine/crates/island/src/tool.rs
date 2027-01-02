//! A design file open in the CLI or MCP server: runs any command and answers with JSON (and a PNG for `render`).
//! Edits are saved straight away unless asked not to.
use crate::assets::AssetTool;
use crate::commands::{self, Kind};
use crate::edit::{Edit, R};
use crate::editor::Editor;
use crate::instances::commands::Instances;
use crate::json::Json;
pub use crate::rebake::level_dir;
use std::path::{Component, Path, PathBuf};
use std::sync::Arc;

/// Which history an edit went into, so undo and redo walk one line through both.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Which {
    Design,
    Instances,
}

pub struct Output {
    pub json: Json,
    pub png: Option<Vec<u8>>,
    pub is_error: bool,
}

impl Output {
    pub fn new(json: Json) -> Self {
        Output { json, png: None, is_error: false }
    }
}

pub struct Tool {
    pub design: PathBuf,
    pub editor: Editor,
    /// The CLI keeps undo and redo here between runs; the MCP server keeps them in memory.
    journal: Option<PathBuf>,
    autosave: bool,
    pub assets: AssetTool,
    /// The placed models' edits over the generator (spec/composites/island-level.md, step 2).
    pub instances: Instances,
    /// Undo's order across the design and the instances, newest last; redo's likewise.
    order: Vec<Which>,
    redo_order: Vec<Which>,
    /// The world built from the design, for the instance commands, by the design's revision.
    pub(crate) world: Option<(u64, Arc<meshes::World>)>,
    pub(crate) climbs: Option<Vec<Vec<u8>>>,
    /// The baked level the world draws its ground and placements from, when there is one (`level_dir`).
    pub level: Option<PathBuf>,
    /// Edits skip the before-and-after validation (`--quick`): a map pass checks with validate and lint when it wants.
    pub quick: bool,
}

/// An absolute path with `.` and `..` folded away, as Foundation's `standardizedFileURL` makes it.
pub fn standardized(path: &Path) -> PathBuf {
    let absolute = if path.is_absolute() { path.to_path_buf() } else { std::env::current_dir().unwrap_or_default().join(path) };
    let mut out = PathBuf::new();
    for c in absolute.components() {
        match c {
            Component::CurDir => {}
            Component::ParentDir => {
                out.pop();
            }
            other => out.push(other),
        }
    }
    out
}

pub fn temp_dir() -> PathBuf {
    std::env::temp_dir()
}

fn unique() -> String {
    let nanos = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or(0);
    format!("{:08X}{:x}", (nanos as u64 ^ std::process::id() as u64 * 0x9E37_79B9) as u32, nanos & 0xffff)
}

pub fn temporary_png() -> String {
    temp_dir().join(format!("zephyr-island-{}.png", &unique()[..8])).to_string_lossy().into_owned()
}

fn edit_error(m: impl Into<String>) -> String {
    m.into()
}

impl Tool {
    pub fn new(design: &Path, journal: bool, autosave: bool) -> R<Tool> {
        let design = standardized(design);
        let start = design.parent().map(Path::to_path_buf).unwrap_or_default();
        let repo = crate::assets::repository(&start).or_else(|| crate::assets::repository(&std::env::current_dir().unwrap_or_default()));
        let journal = journal.then(|| journal_path(&design));
        let editor = open(&design, journal.as_deref())?;
        let dir = crate::instances::store::default_dir(&design, repo.as_deref());
        let mut instances = Instances::new(Box::new(crate::instances::store::Overlay::open(&dir)));
        let order = vec![Which::Design; editor.undo_stack.len()];
        let redo_order = vec![Which::Design; editor.redo_stack.len()];
        let level = level_dir(&design, repo.as_deref());
        instances.level = level.clone().map(level::LevelDir::new);
        let mut tool = Tool { design, editor, journal, autosave, assets: AssetTool::new(repo), instances, order, redo_order, world: None, climbs: None, level, quick: false };
        tool.restore_instance_journal();
        Ok(tool)
    }

    /// The instance edits' undo and redo the CLI's journal kept, when the design is still as the journal left it.
    fn restore_instance_journal(&mut self) {
        let Some(path) = &self.journal else { return };
        let Some(j) = std::fs::read_to_string(path).ok().and_then(|s| serde_json::from_str::<serde_json::Value>(&s).ok()) else { return };
        if j["head"].as_str() != Some(self.editor.text().as_str()) {
            return;
        }
        let steps = |key: &str| j["instances"][key].as_array().map(|a| a.iter().filter_map(crate::instances::commands::Step::from_json).collect()).unwrap_or_default();
        self.instances.undo = steps("undo");
        self.instances.redo = steps("redo");
        let order = |key: &str| -> Option<Vec<Which>> {
            j[key].as_array().map(|a| a.iter().map(|w| if w.as_str() == Some("instances") { Which::Instances } else { Which::Design }).collect())
        };
        if let Some(o) = order("order") {
            self.order = o;
        }
        if let Some(o) = order("redoOrder") {
            self.redo_order = o;
        }
    }

    /// Keeps the instance records in `store` instead (another folder, or memory), dropping their undo.
    pub fn set_instance_store(&mut self, store: Box<dyn crate::instances::store::InstanceStore>) {
        let level = self.instances.level.take();
        self.instances = Instances::new(store);
        self.instances.level = level;
        self.order.retain(|w| *w == Which::Design);
        self.redo_order.retain(|w| *w == Which::Design);
    }

    /// The design's revision: a hash of its text.
    pub fn revision(&self) -> u64 {
        use std::hash::{Hash, Hasher};
        let mut h = std::collections::hash_map::DefaultHasher::new();
        self.editor.text().hash(&mut h);
        h.finish()
    }

    /// The world the design builds, with the climbs beside it, built once per revision.
    pub fn world(&mut self) -> R<Arc<meshes::World>> {
        let revision = self.revision();
        if let Some((_, w)) = self.world.as_ref().filter(|(r, _)| *r == revision) {
            return Ok(w.clone());
        }
        let climbs = self.climbs.get_or_insert_with(|| crate::serve::world::climbs(&self.design));
        let mut w = meshes::World::from_design(&self.editor.text(), climbs)?;
        if let Some(dir) = &self.level {
            w = w.with_level(meshes::baked::Baked::open(dir)?);
        }
        let w = Arc::new(w);
        self.world = Some((revision, w.clone()));
        Ok(w)
    }

    fn instance_edit(&mut self, name: &str, args: &Json, dry_run: bool) -> R<Output> {
        let w = self.world()?;
        let out = self.instances.edit(name, &args.to_serde(), &w, dry_run, !dry_run && self.autosave)?;
        if !dry_run {
            self.order.push(Which::Instances);
            self.redo_order.clear();
            self.editor.redo_stack.clear();
            self.write_journal()?;
        }
        Ok(Output::new(Json::parse(&out.to_string())?))
    }

    pub fn run(&mut self, name: &str, args: &Json, dry_run: bool) -> Output {
        let before = self.editor.text();
        let done = self.perform(name, args, dry_run).and_then(|mut out| {
            if !dry_run && self.editor.text() != before {
                if let Some(n) = self.rebake(&before)? {
                    out.json.put("rebaked", Json::num(n as f64));
                }
            }
            Ok(out)
        });
        match done {
            Ok(o) => o,
            Err(e) => Output {
                json: Json::object(vec![("ok", Json::bool(false)), ("error", Json::str(e))]),
                png: None,
                is_error: true,
            },
        }
    }

    fn perform(&mut self, name: &str, args: &Json, dry_run: bool) -> R<Output> {
        let command = commands::named(name).ok_or_else(|| format!("no command {name}; run `zephyr-island help` for the list"))?;
        match command.kind {
            Kind::Edit => {
                let edit = Edit::new(&command.name, args)?;
                let entry = entry(&edit);
                let out = self.change(dry_run, |e| e.apply(&edit), |_| vec![("edit", entry.clone())])?;
                self.note_design_edit(dry_run);
                Ok(out)
            }
            Kind::Instance => self.instance_edit(&command.name, args, dry_run),
            Kind::Session => self.session(&command.name, args, dry_run),
            Kind::Asset => self.assets.run(&command.name, args),
            Kind::Query => match command.name.as_str() {
                "render" => {
                    let (png, mut json) = crate::render::render(&self.editor, args)?;
                    let out = args.str_at("out").map(String::from).unwrap_or_else(temporary_png);
                    std::fs::write(&out, &png).map_err(|e| e.to_string())?;
                    json.put("out", Json::str(out));
                    Ok(Output { json, png: Some(png), is_error: false })
                }
                "diff" => Ok(Output::new(Json::object(vec![("diff", Json::str(self.diff()?))]))),
                "instances" | "instance-at" | "show-instance" | "junction-piece" | "cover-at" => {
                    let w = self.world()?;
                    let out = self.instances.query(&command.name, &args.to_serde(), &w)?;
                    Ok(Output::new(Json::parse(&out.to_string())?))
                }
                // Aeolia's roads alone can't follow a route through Summit Isle's gates: the world with its climbs can.
                "profile" if args.str_at("road").is_none() => match crate::queries::run("profile", args, &self.editor) {
                    Ok(json) => Ok(Output::new(json)),
                    Err(e) => self.profile_through_gates(args).ok_or(e).map(Output::new),
                },
                _ => Ok(Output::new(crate::queries::run(&command.name, args, &self.editor)?)),
            },
        }
    }

    /// A route's profile as the world builds it, its gates level 10 m joins; the ground beside it the island's own.
    fn profile_through_gates(&mut self, args: &Json) -> Option<Json> {
        let (id, step) = (args.str_at("route")?, crate::queries::profile_step(args));
        let w = self.world().ok()?;
        let route = world::route_library::by_id(&w.map, id)?;
        let length = route.length_m();
        let at = (0..).map(|k| k as f64 * step).take_while(|d| *d < length).chain(std::iter::once(length));
        Some(crate::queries::profile_json(at.map(|d| {
            let p = route.position(d);
            [d, p.elevation_m, w.map.terrain(p.x, p.y)]
        })))
    }

    fn session(&mut self, name: &str, args: &Json, dry_run: bool) -> R<Output> {
        match name {
            "batch" => {
                let list = args
                    .get("edits")
                    .and_then(|e| e.as_array())
                    .ok_or_else(|| edit_error("batch needs edits: [{\"command\": …, \"args\": {…}}]"))?;
                let edits = list
                    .iter()
                    .enumerate()
                    .map(|(k, item)| {
                        let name = item.str_at("command").ok_or_else(|| format!("edit {} has no command", k + 1))?;
                        Edit::new(name, item.get("args").unwrap_or(&Json::object(vec![])))
                    })
                    .collect::<R<Vec<Edit>>>()?;
                let count = edits.len();
                let out = self.change(dry_run, |e| e.apply_all(&edits), |_| vec![("edits", Json::num(count as f64))])?;
                self.note_design_edit(dry_run);
                Ok(out)
            }
            "undo" | "redo" => {
                let undo = name == "undo";
                let which = if undo { self.order.last() } else { self.redo_order.last() }.copied().unwrap_or(Which::Design);
                if which == Which::Instances {
                    return self.instance_step(undo, dry_run);
                }
                if !(if undo { self.editor.can_undo() } else { self.editor.can_redo() }) {
                    return Err(format!("nothing to {name}"));
                }
                let out = self.change(
                    dry_run,
                    |e| {
                        if undo { e.undo() } else { e.redo() };
                        Ok(())
                    },
                    |e| {
                        let edit = if undo { e.redo_stack.last() } else { e.undo_stack.last() };
                        vec![(if undo { "undone" } else { "redone" }, Json::str(edit.map(|x| x.0.command()).unwrap_or("")))]
                    },
                )?;
                if !dry_run {
                    let (from, to) = if undo { (&mut self.order, &mut self.redo_order) } else { (&mut self.redo_order, &mut self.order) };
                    from.pop();
                    to.push(Which::Design);
                }
                Ok(out)
            }
            "history" => Ok(Output::new(Json::object(vec![("undo", self.history(true)), ("redo", self.history(false))]))),
            "save" => {
                let url = args.str_at("out").map(|o| standardized(Path::new(o))).unwrap_or_else(|| self.design.clone());
                write_atomic(&url, &self.editor.text())?;
                if url == self.design {
                    self.write_journal()?;
                }
                Ok(Output::new(Json::object(vec![("ok", Json::bool(true)), ("saved", Json::str(url.to_string_lossy()))])))
            }
            "reload" => {
                if let Some(j) = &self.journal {
                    let _ = std::fs::remove_file(j);
                }
                self.editor = Editor::new(&read(&self.design)?, None)?;
                self.order.retain(|w| *w == Which::Instances);
                self.redo_order.retain(|w| *w == Which::Instances);
                Ok(Output::new(Json::object(vec![
                    ("ok", Json::bool(true)),
                    ("reloaded", Json::str(self.design.to_string_lossy())),
                ])))
            }
            _ => Err(format!("no command {name}")),
        }
    }

    /// After a design edit: it's undo's newest, and nothing is left to redo in either history.
    fn note_design_edit(&mut self, dry_run: bool) {
        if dry_run {
            return;
        }
        self.order.push(Which::Design);
        self.redo_order.clear();
        self.instances.redo.clear();
    }

    fn instance_step(&mut self, undo: bool, dry_run: bool) -> R<Output> {
        let name = if undo { "undo" } else { "redo" };
        if dry_run {
            let stack = if undo { &self.instances.undo } else { &self.instances.redo };
            let command = stack.last().and_then(|s| s.entry["command"].as_str()).unwrap_or("");
            return Ok(Output::new(Json::object(vec![("ok", Json::bool(true)), (if undo { "undone" } else { "redone" }, Json::str(command)), ("saved", Json::null())])));
        }
        if (if undo { &self.instances.undo } else { &self.instances.redo }).is_empty() {
            return Err(format!("nothing to {name}"));
        }
        let w = self.world()?;
        let (command, tiles) = self.instances.step(undo, self.autosave, &w)?;
        let (from, to) = if undo { (&mut self.order, &mut self.redo_order) } else { (&mut self.redo_order, &mut self.order) };
        from.pop();
        to.push(Which::Instances);
        self.write_journal()?;
        let tiles = Json::array(tiles.iter().map(|t| Json::numbers(&[t.0 as f64, t.1 as f64])).collect());
        Ok(Output::new(Json::object(vec![
            ("ok", Json::bool(true)),
            (if undo { "undone" } else { "redone" }, Json::str(command)),
            ("tiles", tiles),
            ("saved", if self.autosave { Json::str(self.instances.store.location()) } else { Json::null() }),
        ])))
    }

    /// Undo's (or redo's) edits across both histories, oldest first.
    fn history(&self, undo: bool) -> Json {
        let order = if undo { &self.order } else { &self.redo_order };
        let (mut design, mut placed) = if undo {
            (self.editor.undo_stack.iter().map(|e| entry(&e.0)).collect::<Vec<_>>(), self.instances.undo.iter().map(|s| s.entry.clone()).collect::<Vec<_>>())
        } else {
            (self.editor.redo_stack.iter().map(|e| entry(&e.0)).collect(), self.instances.redo.iter().map(|s| s.entry.clone()).collect())
        };
        let mut out = Vec::new();
        for w in order.iter().rev() {
            let e = match w {
                Which::Design => design.pop(),
                Which::Instances => placed.pop().and_then(|v| Json::parse(&v.to_string()).ok()),
            };
            out.extend(e);
        }
        out.extend(design.into_iter().rev());
        out.reverse();
        Json::array(out)
    }

    /// Whether undo (or redo) has anything in either history, and the command it would step.
    pub fn next_step(&self, undo: bool) -> Option<String> {
        let which = if undo { self.order.last() } else { self.redo_order.last() }.copied().unwrap_or(Which::Design);
        match which {
            Which::Design => {
                let stack = if undo { &self.editor.undo_stack } else { &self.editor.redo_stack };
                stack.last().map(|(e, _)| e.command().to_string())
            }
            Which::Instances => {
                let stack = if undo { &self.instances.undo } else { &self.instances.redo };
                stack.last().map(|s| s.entry["command"].as_str().unwrap_or("").to_string())
            }
        }
    }

    /// Makes a change, saves it (unless a dry run or autosave is off) and answers with what it did to routes and problems.
    fn change(
        &mut self,
        dry_run: bool,
        body: impl FnOnce(&mut Editor) -> R<()>,
        describe: impl FnOnce(&Editor) -> Vec<(&'static str, Json)>,
    ) -> R<Output> {
        let before = self.editor.clone();
        let mut after = self.editor.clone();
        body(&mut after)?;
        let mut pairs = vec![("ok", Json::bool(true))];
        pairs.extend(describe(&after));
        let mut json = Json::object(pairs);
        let saves = !dry_run && self.autosave;
        if saves {
            write_atomic(&self.design, &after.text())?;
            json.put("saved", Json::str(self.design.to_string_lossy()));
        } else {
            json.put("saved", Json::null());
        }
        if !dry_run {
            self.editor = after.clone();
        }
        if saves {
            self.write_journal()?;
        }
        if self.quick {
            json.put("checked", Json::bool(false));
            return Ok(Output::new(json));
        }
        for (k, v) in crate::queries::changes(&before, &after).members().cloned().unwrap_or_default() {
            json.put(&k, v);
        }
        Ok(Output::new(json))
    }

    fn diff(&self) -> R<String> {
        let folder = temp_dir().join(format!("zephyr-island-diff-{}", unique()));
        std::fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
        let (a, b) = (folder.join("opened.json"), folder.join("edited.json"));
        let result = (|| {
            std::fs::write(&a, self.editor.baseline.file_text()).map_err(|e| e.to_string())?;
            std::fs::write(&b, self.editor.text()).map_err(|e| e.to_string())?;
            let out = std::process::Command::new("/usr/bin/diff").arg("-u").arg(&a).arg(&b).output().map_err(|e| e.to_string())?;
            Ok(String::from_utf8_lossy(&out.stdout).into_owned())
        })();
        let _ = std::fs::remove_dir_all(&folder);
        result
    }

    fn write_journal(&self) -> R<()> {
        let Some(path) = &self.journal else { return Ok(()) };
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        }
        let stack = &self.editor.undo_stack;
        let undo: Vec<Json> = stack[stack.len().saturating_sub(50)..]
            .iter()
            .map(|(edit, before)| {
                let mut e = entry(edit);
                e.put("before", Json::str(before.file_text()));
                e
            })
            .collect();
        let redo: Vec<Json> = self
            .editor
            .redo_stack
            .iter()
            .map(|(edit, after)| {
                let mut e = entry(edit);
                e.put("after", Json::str(after.file_text()));
                e
            })
            .collect();
        let names = |o: &Vec<Which>| Json::array(o.iter().map(|w| Json::str(if *w == Which::Instances { "instances" } else { "design" })).collect());
        let steps = |s: &Vec<crate::instances::commands::Step>| serde_json::Value::Array(s.iter().map(|s| s.to_json()).collect());
        let placed = serde_json::json!({ "undo": steps(&self.instances.undo), "redo": steps(&self.instances.redo) });
        let j = Json::object(vec![
            ("order", names(&self.order)),
            ("redoOrder", names(&self.redo_order)),
            ("instances", Json::parse(&placed.to_string())?),
            ("design", Json::str(self.design.to_string_lossy())),
            ("head", Json::str(self.editor.text())),
            ("opened", Json::str(self.editor.baseline.file_text())),
            ("undo", Json::array(undo)),
            ("redo", Json::array(redo)),
        ]);
        write_atomic(path, &j.compact())
    }
}

pub fn entry(edit: &Edit) -> Json {
    Json::object(vec![("command", Json::str(edit.command())), ("args", edit.args())])
}

fn read(path: &Path) -> R<String> {
    std::fs::read_to_string(path).map_err(|e| e.to_string())
}

pub fn write_atomic(path: &Path, text: &str) -> R<()> {
    let tmp = path.with_file_name(format!(".{}.{}", path.file_name().map(|n| n.to_string_lossy()).unwrap_or_default(), unique()));
    std::fs::write(&tmp, text).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, path).map_err(|e| e.to_string())
}

pub fn journal_path(design: &Path) -> PathBuf {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for b in design.to_string_lossy().bytes() {
        hash = (hash ^ b as u64).wrapping_mul(0x100_0000_01b3);
    }
    temp_dir().join("zephyr-island").join(format!("{hash:x}.json"))
}

/// The design with the undo and redo the journal holds, if the file is still as the journal last left it.
fn open(path: &Path, journal: Option<&Path>) -> R<Editor> {
    let text = read(path)?;
    let saved = journal.and_then(|j| std::fs::read_to_string(j).ok()).and_then(|s| Json::parse(&s).ok());
    let Some(j) = saved.filter(|j| j.str_at("head") == Some(text.as_str())) else { return Editor::new(&text, None) };
    let entries = |key: &str, field: &str| -> R<Vec<(Edit, Json)>> {
        crate::lookup::list(&j, key)
            .iter()
            .map(|e| {
                let edit = Edit::new(e.str_at("command").unwrap_or(""), e.get("args").unwrap_or(&Json::object(vec![])))?;
                Ok((edit, Json::parse(e.str_at(field).unwrap_or(""))?))
            })
            .collect()
    };
    let mut editor = Editor::new(&text, j.str_at("opened"))?;
    editor.restore(entries("undo", "before")?, entries("redo", "after")?);
    Ok(editor)
}
