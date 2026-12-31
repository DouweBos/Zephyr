//! `cover/<x>_<y>.bin`: the ground cover on the terrain's grid: each point's painted class (`Class`), which the
//! ground clutter is scattered from, and the terrain shader's blend of it, the polder share in 255ths and the far
//! ground's woodland in ninths. The 2 m points between are refined where their polder share differs from the grid's.

use crate::codec::{self, Cursor};
use crate::N;
use std::collections::BTreeMap;

const MAGIC: &[u8; 4] = b"ZLVC";

/// A point's painted ground cover. Clutter grows from it: marram on dunes, reed and marsh grass in the marsh, heather
/// and gorse on heath, hedges round pasture, vine rows (along x or y), scree and boulders on the alpine band.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
#[repr(u8)]
pub enum Class {
    /// The open sea's floor.
    Sea,
    /// Lakes, ditches and the shallows.
    Water,
    Sand,
    /// Tidal flats and saltmarsh mud.
    Mud,
    Grass,
    /// Mown grass round a landmark, kept clear.
    Lawn,
    /// Village ground: paved yards and gardens.
    Yard,
    /// Polder crops, striped by the shader.
    Polder,
    /// Hedged fields.
    Pasture,
    Heath,
    Dunes,
    Marsh,
    /// Vine rows running east–west.
    VinesX,
    /// Vine rows running north–south.
    VinesY,
    /// Alpine meadow and scree.
    Alpine,
    Rock,
    Woodland,
    /// Built-up ground: a town's houses, gardens and back streets, mown and kept clear of the woods.
    Town,
}

impl Class {
    pub const ALL: [Class; 18] = [
        Class::Sea, Class::Water, Class::Sand, Class::Mud, Class::Grass, Class::Lawn, Class::Yard, Class::Polder, Class::Pasture,
        Class::Heath, Class::Dunes, Class::Marsh, Class::VinesX, Class::VinesY, Class::Alpine, Class::Rock, Class::Woodland,
        Class::Town,
    ];
    pub const NAMES: [&'static str; 18] = [
        "sea", "water", "sand", "mud", "grass", "lawn", "yard", "polder", "pasture", "heath", "dunes", "marsh", "vines-x", "vines-y",
        "alpine", "rock", "woodland", "town",
    ];

    /// The class a stored byte holds, its keep-clear and painted bits ignored.
    pub fn from_byte(b: u8) -> Class {
        Class::ALL.get((b & !(KEEP_CLEAR | PAINTED)) as usize).copied().unwrap_or(Class::Grass)
    }
    pub fn name(self) -> &'static str {
        Class::NAMES[self as usize]
    }
    pub fn named(name: &str) -> Option<Class> {
        Class::NAMES.iter().position(|n| *n == name).map(|k| Class::ALL[k])
    }
    /// The shader's blend for a point painted this class: its polder share in 255ths and woodland in ninths.
    pub fn blend(self) -> (u8, u8) {
        (if self == Class::Polder { 255 } else { 0 }, if self == Class::Woodland { 9 } else { 0 })
    }
}

/// A class byte's bit for "scatter nothing here", set where the author keeps the ground clear.
pub const KEEP_CLEAR: u8 = 0x80;
/// A class byte's bit for a class the author painted, which a bake keeps rather than the generator's.
pub const PAINTED: u8 = 0x40;

#[derive(Clone, Debug, PartialEq)]
pub struct CoverTile {
    pub x: i64,
    pub y: i64,
    /// `N * N` polder shares in 255ths (`polder_share`), row by row from the south.
    pub polder: Vec<u8>,
    /// `N * N` woodland shares in ninths (0 to 9), as the far tiles draw them.
    pub forest: Vec<u8>,
    /// Refined cells by index `j * N + i`: the polder share 2 m east, north and north-east of the grid point.
    pub fine: BTreeMap<u32, [u8; 3]>,
    /// `N * N` class bytes (`Class`, with `KEEP_CLEAR`).
    pub class: Vec<u8>,
    /// Where a classic climb's island is the ground: `N * N` bytes, 0 for Aeolia, else the island's place in the
    /// world's list plus one; empty in a tile with none. The 2 m points between take their south-west point's.
    pub island: Vec<u8>,
}

/// The share halfway between two grid points', as an unrefined 2 m point reads it.
pub fn between(a: u8, b: u8) -> u8 {
    ((a as u16 + b as u16) / 2) as u8
}

impl CoverTile {
    pub fn empty(x: i64, y: i64) -> Self {
        Self { x, y, polder: vec![0; N * N], forest: vec![0; N * N], fine: BTreeMap::new(), class: vec![0; N * N], island: vec![] }
    }

    pub fn polder(&self, i: usize, j: usize) -> u8 {
        self.polder[j * N + i]
    }

    pub fn forest(&self, i: usize, j: usize) -> u8 {
        self.forest[j * N + i]
    }

    pub fn class(&self, i: usize, j: usize) -> u8 {
        self.class[j * N + i]
    }

    /// Paints point `(i, j)`: its class, marked painted, and the shader's blend from it.
    pub fn paint(&mut self, i: usize, j: usize, class: Class) {
        let k = j * N + i;
        let (polder, forest) = class.blend();
        self.class[k] = class as u8 | PAINTED | (self.class[k] & KEEP_CLEAR);
        self.polder[k] = polder;
        self.forest[k] = forest;
        self.fine.remove(&(k as u32));
    }

    /// Keeps point `(i, j)` clear of scatter, or lets it grow again.
    pub fn keep_clear(&mut self, i: usize, j: usize, clear: bool) {
        let k = j * N + i;
        self.class[k] = if clear { self.class[k] | KEEP_CLEAR } else { self.class[k] & !KEEP_CLEAR };
    }

    /// This tile as baked again over `earlier`: the points the author painted keep their class and blend (and their
    /// cell's 2 m shares go back to the grid's), and every point kept clear stays so.
    pub fn keeping_authored(mut self, earlier: &CoverTile) -> Self {
        for k in 0..N * N {
            let old = earlier.class[k];
            if old & PAINTED != 0 {
                self.class[k] = old;
                self.polder[k] = earlier.polder[k];
                self.forest[k] = earlier.forest[k];
                self.fine.remove(&(k as u32));
            } else if old & KEEP_CLEAR != 0 {
                self.class[k] |= KEEP_CLEAR;
            }
        }
        self
    }

    /// The tile's 2 m polder shares for cell `(i, j)`, refined or between its grid points (clamped at the edge).
    pub fn cell_fine(&self, i: usize, j: usize) -> [u8; 3] {
        self.fine.get(&((j * N + i) as u32)).copied().unwrap_or_else(|| self.predicted(i, j))
    }

    fn predicted(&self, i: usize, j: usize) -> [u8; 3] {
        let (i1, j1) = ((i + 1).min(N - 1), (j + 1).min(N - 1));
        let a = self.polder(i, j);
        [between(a, self.polder(i1, j)), between(a, self.polder(i, j1)), between(a, self.polder(i1, j1))]
    }

    /// The climb island at point `(i, j)`: its place in the world's list, None on Aeolia.
    pub fn island(&self, i: usize, j: usize) -> Option<usize> {
        self.island.get(j * N + i).filter(|&&v| v > 0).map(|&v| v as usize - 1)
    }

    pub fn is_empty(&self) -> bool {
        self.island.iter().all(|&v| v == 0) && self.fine.is_empty() && [&self.polder, &self.forest, &self.class].iter().all(|p| p.iter().all(|&v| v == 0))
    }

    pub fn encode(&self) -> Vec<u8> {
        let mut body = Vec::with_capacity(N * N * 3);
        // Each row as differences from the west, so plateaus are runs of zeros.
        for plane in [&self.polder, &self.forest, &self.class] {
            for row in plane.chunks(N) {
                let mut last = 0u8;
                for &v in row {
                    body.push(v.wrapping_sub(last));
                    last = v;
                }
            }
        }
        codec::varint(&mut body, self.fine.len() as u64);
        let mut last = 0u32;
        for (&cell, values) in &self.fine {
            codec::varint(&mut body, (cell - last) as u64);
            last = cell;
            body.extend_from_slice(values);
        }
        // Only a tile with a climb island in it carries the island plane, after the rest.
        if self.island.iter().any(|&v| v > 0) {
            for row in self.island.chunks(N) {
                let mut last = 0u8;
                for &v in row {
                    body.push(v.wrapping_sub(last));
                    last = v;
                }
            }
        }
        let mut out = vec![];
        codec::header(&mut out, MAGIC, self.x, self.y, N);
        out.extend(codec::deflate(&body));
        out
    }

    pub fn decode(bytes: &[u8]) -> Result<Self, String> {
        let (x, y, n, body) = codec::read_header(bytes, MAGIC)?;
        if n != N {
            return Err(format!("cover tile of {n} points a side (this reads {N})"));
        }
        let mut c = Cursor::new(&body);
        let mut tile = Self::empty(x, y);
        for plane in [&mut tile.polder, &mut tile.forest, &mut tile.class] {
            let deltas = c.take(N * N)?;
            for (row, d) in plane.chunks_mut(N).zip(deltas.chunks(N)) {
                let mut last = 0u8;
                for (v, &dv) in row.iter_mut().zip(d) {
                    last = last.wrapping_add(dv);
                    *v = last;
                }
            }
        }
        let count = c.varint()?;
        let mut cell = 0u32;
        for _ in 0..count {
            cell += c.varint()? as u32;
            let v = c.take(3)?;
            tile.fine.insert(cell, [v[0], v[1], v[2]]);
        }
        if c.at < body.len() {
            let deltas = c.take(N * N)?;
            tile.island = vec![0; N * N];
            for (row, d) in tile.island.chunks_mut(N).zip(deltas.chunks(N)) {
                let mut last = 0u8;
                for (v, &dv) in row.iter_mut().zip(d) {
                    last = last.wrapping_add(dv);
                    *v = last;
                }
            }
        }
        Ok(tile)
    }
}
