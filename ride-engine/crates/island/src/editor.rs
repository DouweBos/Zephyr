//! Aeolia's design open for editing: the document as `aeolia.json` holds it, the edits made with undo and redo, and
//! what they do to the island (previews, validation). The CLI and its MCP server drive one of these.
use crate::edit::{Edit, R};
use crate::json::Json;
use world::AeoliaDesign;

/// Landmarks the design places itself; banners, boards and lines follow the segments.
pub const PLACEABLE_LANDMARKS: [&str; 16] = [
    "windmill", "lighthouse", "belfry", "chapel", "beacon", "fort", "refuge", "marketHall", "boat", "farmCourt", "villageChurch",
    "waysideCross", "fieldChapel", "castleRuin", "marlCave", "orchard",
];

#[derive(Clone)]
pub struct Editor {
    pub document: Json,
    /// The design as it was opened: the routes it resolved are the ones an edit can break.
    pub baseline: Json,
    pub undo_stack: Vec<(Edit, Json)>,
    /// Undone edits, each with the design they made.
    pub redo_stack: Vec<(Edit, Json)>,
}

impl Editor {
    pub fn new(text: &str, baseline: Option<&str>) -> R<Editor> {
        let document = Json::parse(text)?;
        decode(&document)?;
        let baseline = match baseline {
            Some(b) => Json::parse(b)?,
            None => document.clone(),
        };
        Ok(Editor { document, baseline, undo_stack: vec![], redo_stack: vec![] })
    }

    /// The file to save: unedited parts exactly as they were written.
    pub fn text(&self) -> String {
        self.document.file_text()
    }
    pub fn can_undo(&self) -> bool {
        !self.undo_stack.is_empty()
    }
    pub fn can_redo(&self) -> bool {
        !self.redo_stack.is_empty()
    }
    pub fn is_edited(&self) -> bool {
        self.document != self.baseline
    }

    /// Makes the edit, or leaves the design as it was when it can't be made or the design wouldn't read.
    pub fn apply(&mut self, edit: &Edit) -> R<()> {
        let mut next = self.document.clone();
        crate::apply::apply(edit, &mut next)?;
        if let Err(e) = decode(&next) {
            return Err(format!("the design wouldn't load after {}: {e}", edit.command()));
        }
        if edit.command() != "set-lock" {
            let locked = crate::locks::violations(&self.document.to_serde(), &next.to_serde());
            if !locked.is_empty() {
                let more = if locked.len() > 4 { format!(" and {} more", locked.len() - 4) } else { String::new() };
                return Err(format!(
                    "{} would change {}{more}; free them with set-lock locked=false first",
                    edit.command(),
                    locked[..locked.len().min(4)].join(", ")
                ));
            }
        }
        let before = std::mem::replace(&mut self.document, next);
        self.undo_stack.push((edit.clone(), before));
        self.redo_stack.clear();
        Ok(())
    }

    /// Several edits as one: all made, or none.
    pub fn apply_all(&mut self, edits: &[Edit]) -> R<()> {
        let mut copy = self.clone();
        for (k, edit) in edits.iter().enumerate() {
            copy.apply(edit).map_err(|e| format!("edit {} ({}): {e}", k + 1, edit.command()))?;
        }
        *self = copy;
        Ok(())
    }

    pub fn undo(&mut self) -> Option<Edit> {
        let (edit, before) = self.undo_stack.pop()?;
        let after = std::mem::replace(&mut self.document, before);
        self.redo_stack.push((edit.clone(), after));
        Some(edit)
    }

    pub fn redo(&mut self) -> Option<Edit> {
        let (edit, after) = self.redo_stack.pop()?;
        let before = std::mem::replace(&mut self.document, after);
        self.undo_stack.push((edit.clone(), before));
        Some(edit)
    }

    /// Carries undo and redo over from a journal: each edit with the design before it, each undone one with what it made.
    pub fn restore(&mut self, undo: Vec<(Edit, Json)>, redo: Vec<(Edit, Json)>) {
        self.undo_stack = undo;
        self.redo_stack = redo;
    }
}

/// The design the document spells, read as ZephyrKit reads it: from its text laid out afresh (numbers to 0.1 mm).
pub fn decode(document: &Json) -> R<AeoliaDesign> {
    AeoliaDesign::from_value(&document.to_serde())
}
