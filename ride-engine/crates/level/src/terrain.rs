//! `terrain/<x>_<y>.bin`: the ground's height on the 4 m grid, and at 2 m in the cells near roads where the engine
//! draws 2 m ground. Heights are whole `HEIGHT_UNITS_PER_M`ths of a metre, so they read back exactly.

use crate::codec::{self, Cursor};
use crate::N;
use std::collections::BTreeMap;

const MAGIC: &[u8; 4] = b"ZLVT";

/// One tile's heights. Grid point `(i, j)` stands `4i` m east and `4j` m north of the tile's south-west corner.
#[derive(Clone, Debug, PartialEq)]
pub struct TerrainTile {
    pub x: i64,
    pub y: i64,
    /// `N * N` heights in units, row by row from the south.
    pub heights: Vec<i32>,
    /// Refined cells by index `j * N + i`: the heights 2 m east, 2 m north and 2 m north-east of the cell's grid point.
    /// A cell that isn't refined reads those between its grid points (`between`).
    pub fine: BTreeMap<u32, [i32; 3]>,
}

/// The height halfway between two grid heights, as an unrefined 2 m point reads it.
pub fn between(a: i32, b: i32) -> i32 {
    ((a as i64 + b as i64).div_euclid(2)) as i32
}

impl TerrainTile {
    /// A tile at one height throughout.
    pub fn flat(x: i64, y: i64, units: i32) -> Self {
        Self { x, y, heights: vec![units; N * N], fine: BTreeMap::new() }
    }

    pub fn height(&self, i: usize, j: usize) -> i32 {
        self.heights[j * N + i]
    }

    pub fn set_height(&mut self, i: usize, j: usize, units: i32) {
        self.heights[j * N + i] = units;
    }

    /// The tile's 2 m heights for cell `(i, j)`: refined, or between its grid points (clamped at the tile's edge).
    pub fn cell_fine(&self, i: usize, j: usize) -> [i32; 3] {
        self.fine.get(&((j * N + i) as u32)).copied().unwrap_or_else(|| self.predicted(i, j))
    }

    fn predicted(&self, i: usize, j: usize) -> [i32; 3] {
        let (i1, j1) = ((i + 1).min(N - 1), (j + 1).min(N - 1));
        let a = self.height(i, j);
        [between(a, self.height(i1, j)), between(a, self.height(i, j1)), between(a, self.height(i1, j1))]
    }

    pub fn encode(&self) -> Vec<u8> {
        let mut body = Vec::with_capacity(N * N * 2);
        // Each height less the plane through its west, south and south-west neighbours.
        for j in 0..N {
            for i in 0..N {
                let h = self.height(i, j) as i64;
                let p = match (i, j) {
                    (0, 0) => 0,
                    (0, _) => self.height(0, j - 1) as i64,
                    (_, 0) => self.height(i - 1, 0) as i64,
                    _ => self.height(i - 1, j) as i64 + self.height(i, j - 1) as i64 - self.height(i - 1, j - 1) as i64,
                };
                codec::signed(&mut body, h - p);
            }
        }
        codec::varint(&mut body, self.fine.len() as u64);
        let mut last = 0u32;
        for (&cell, values) in &self.fine {
            codec::varint(&mut body, (cell - last) as u64);
            last = cell;
            let p = self.predicted(cell as usize % N, cell as usize / N);
            for k in 0..3 {
                codec::signed(&mut body, values[k] as i64 - p[k] as i64);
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
            return Err(format!("terrain tile of {n} points a side (this reads {N})"));
        }
        let mut c = Cursor::new(&body);
        let mut tile = Self::flat(x, y, 0);
        for j in 0..N {
            for i in 0..N {
                let p = match (i, j) {
                    (0, 0) => 0,
                    (0, _) => tile.height(0, j - 1) as i64,
                    (_, 0) => tile.height(i - 1, 0) as i64,
                    _ => tile.height(i - 1, j) as i64 + tile.height(i, j - 1) as i64 - tile.height(i - 1, j - 1) as i64,
                };
                tile.heights[j * N + i] = (p + c.signed()?) as i32;
            }
        }
        let count = c.varint()?;
        let mut cell = 0u32;
        for _ in 0..count {
            cell += c.varint()? as u32;
            let p = tile.predicted(cell as usize % N, cell as usize / N);
            let mut v = [0; 3];
            for k in 0..3 {
                v[k] = (p[k] as i64 + c.signed()?) as i32;
            }
            tile.fine.insert(cell, v);
        }
        Ok(tile)
    }
}
