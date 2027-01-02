//! The island editor (spec/composites/island-editor.md): Aeolia's design edited through commands, each a CLI command
//! and an MCP tool, validated and saved with only its own lines changed. Ported from ZephyrKit's retired Swift tool,
//! answering in the same JSON.
mod apply;
mod apply_more;
pub mod assets;
pub mod bake;
mod canvas;
pub mod climates;
pub mod cli;
mod command_table;
pub mod clearance;
pub mod commands;
pub mod edit;
mod edit_args;
pub mod editor;
pub mod ground;
pub mod instances;
pub mod json;
pub mod lint;
pub mod locks;
pub mod lookup;
pub mod mcp;
pub mod preview;
pub mod queries;
pub mod rebake;
pub mod sectors;
pub mod render;
mod river_apply;
mod river_checks;
pub mod river_edit;
mod river_queries;
pub mod serve;
pub mod shipped;
pub mod tool;
pub mod tunnels;
pub mod validation;
mod validation_more;
pub mod world_routes;
