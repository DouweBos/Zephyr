//! `cover/<x>_<y>.bin`: the ground cover on the terrain's grid, as the terrain's shader reads it today: the polder
//! share in 255ths and the far ground's woodland in ninths. The 2 m points between are refined where they differ from
//! the grid's.

use crate::codec::{self, Cursor};
use crate::N;
use std::collections::BTreeMap;

const MAGIC: &[u8; 4] = b"ZLVC";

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
}

/// The share halfway between two grid points', as an unrefined 2 m point reads it.
pub fn between(a: u8, b: u8) -> u8 {
    ((a as u16 + b as u16) / 2) as u8
}

impl CoverTile {
    pub fn empty(x: i64, y: i64) -> Self {
        Self { x, y, polder: vec![0; N * N], forest: vec![0; N * N], fine: BTreeMap::new() }
    }

    pub fn polder(&self, i: usize, j: usize) -> u8 {
        self.polder[j * N + i]
    }

    pub fn forest(&self, i: usize, j: usize) -> u8 {
        self.forest[j * N + i]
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

    pub fn is_empty(&self) -> bool {
        self.fine.is_empty() && self.polder.iter().all(|&v| v == 0) && self.forest.iter().all(|&v| v == 0)
    }

    pub fn encode(&self) -> Vec<u8> {
        let mut body = Vec::with_capacity(N * N * 2);
        // Each row as differences from the west, so plateaus are runs of zeros.
        for plane in [&self.polder, &self.forest] {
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
        for plane in [&mut tile.polder, &mut tile.forest] {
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
        Ok(tile)
    }
}
