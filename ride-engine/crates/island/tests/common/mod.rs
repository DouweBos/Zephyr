//! The shipped island open in an editor, for the model's tests (spec/composites/island-editor.md).
#![allow(dead_code)]
use island::editor::Editor;
use island::json::Json;
use island::preview::{Preview, make};
use std::sync::Arc;

pub fn shipped() -> Editor {
    Editor::new(island::shipped::TEXT, None).unwrap()
}

pub fn preview(e: &Editor) -> Arc<Preview> {
    make(&e.document).unwrap()
}

/// The lines of the file that differ, before and after.
pub fn changed_lines(a: &str, b: &str) -> usize {
    let x: Vec<&str> = a.split('\n').collect();
    let y: Vec<&str> = b.split('\n').collect();
    let prefix = x.iter().zip(&y).take_while(|(p, q)| p == q).count();
    let suffix = x.iter().rev().zip(y.iter().rev()).take_while(|(p, q)| p == q).count();
    x.len().max(y.len()) - (prefix + suffix).min(x.len().min(y.len()))
}

pub fn list<'a>(e: &'a Editor, key: &str) -> &'a [Json] {
    e.document.get(key).and_then(|v| v.as_array()).map(|v| v.as_slice()).unwrap_or(&[])
}
