//! A design file open in the CLI or MCP server: runs any command and answers with JSON (and a PNG for `render`).
//! Edits are saved straight away unless asked not to.
use crate::assets::AssetTool;
use crate::commands::{self, Kind};
use crate::edit::{Edit, R};
use crate::editor::Editor;
use crate::json::Json;
use std::path::{Component, Path, PathBuf};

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
        Ok(Tool { design, editor, journal, autosave, assets: AssetTool::new(repo) })
    }

    pub fn run(&mut self, name: &str, args: &Json, dry_run: bool) -> Output {
        match self.perform(name, args, dry_run) {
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
                self.change(dry_run, |e| e.apply(&edit), |_| vec![("edit", entry.clone())])
            }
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
                _ => Ok(Output::new(crate::queries::run(&command.name, args, &self.editor)?)),
            },
        }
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
                self.change(dry_run, |e| e.apply_all(&edits), |_| vec![("edits", Json::num(count as f64))])
            }
            "undo" | "redo" => {
                let undo = name == "undo";
                if !(if undo { self.editor.can_undo() } else { self.editor.can_redo() }) {
                    return Err(format!("nothing to {name}"));
                }
                self.change(
                    dry_run,
                    |e| {
                        if undo { e.undo() } else { e.redo() };
                        Ok(())
                    },
                    |e| {
                        let edit = if undo { e.redo_stack.last() } else { e.undo_stack.last() };
                        vec![(if undo { "undone" } else { "redone" }, Json::str(edit.map(|x| x.0.command()).unwrap_or("")))]
                    },
                )
            }
            "history" => Ok(Output::new(Json::object(vec![
                ("undo", Json::array(self.editor.undo_stack.iter().map(|e| entry(&e.0)).collect())),
                ("redo", Json::array(self.editor.redo_stack.iter().map(|e| entry(&e.0)).collect())),
            ]))),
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
                Ok(Output::new(Json::object(vec![
                    ("ok", Json::bool(true)),
                    ("reloaded", Json::str(self.design.to_string_lossy())),
                ])))
            }
            _ => Err(format!("no command {name}")),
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
        let j = Json::object(vec![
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
