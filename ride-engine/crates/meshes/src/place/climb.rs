//! The classic climbs' islands: planting by land cover, kilometre stones, hairpin signs, summit marks (app
//! `ClimbScenery.swift`).

use crate::place::common::Choice;
use crate::scenery::TileScenery;
use crate::simd::M4;
use crate::tiles::TileKey;
use crate::World;
use world::climb_island::ClimbIsland;
use world::landmarks::Landmark;

#[allow(clippy::too_many_arguments)]
pub fn choose_on_island(
    _island: &ClimbIsland,
    _x: f64,
    _y: f64,
    _h: f64,
    _roll: f64,
    _pick: f64,
    _slope: f64,
    _roadside: f64,
) -> Option<Choice> {
    None
}

pub fn climb_furniture(_key: TileKey, _w: &World, _out: &mut TileScenery) {}

pub fn kilometre_numbers(_mark: &Landmark, _face: &M4, _out: &mut TileScenery) {}

pub fn summit_stations(_key: TileKey, _w: &World, _out: &mut TileScenery) {}
