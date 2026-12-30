//! `ditches/<x>_<y>.bin`: the water in the polder's ditches as the generator laid it, for each of the tile's sixteen
//! near tiles (256 m): whether each strip of the ditch grid holds water and the water's height at its two ends, and
//! the roadside ditches' strips as drawn. The heights are the design's own, finer than the terrain's grid holds.

use crate::codec::{self, Cursor};
use crate::N;

const MAGIC: &[u8; 4] = b"ZLVD";
/// Near tiles along a level tile's side.
pub const NEAR: usize = 4;

/// One near tile's ditches.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct NearDitches {
    /// Each strip of the grid, in the order the engine lays them: whether it holds water.
    pub wet: Vec<bool>,
    /// The water's height at each wet strip's two ends.
    pub heights: Vec<[f32; 2]>,
    /// The roadside ditches' strips: four corners each, and whether its triangles wind the other way.
    pub roadside: Vec<([[f32; 3]; 4], bool)>,
}

impl NearDitches {
    pub fn is_empty(&self) -> bool {
        self.heights.is_empty() && self.roadside.is_empty()
    }
}

/// A level tile's ditches, its near tiles by index `j * NEAR + i` from the south-west.
#[derive(Clone, Debug, PartialEq)]
pub struct DitchTile {
    pub x: i64,
    pub y: i64,
    pub near: Vec<NearDitches>,
}

fn bits(out: &mut Vec<u8>, v: &[bool]) {
    codec::varint(out, v.len() as u64);
    for chunk in v.chunks(8) {
        out.push(chunk.iter().enumerate().fold(0u8, |b, (k, &on)| b | ((on as u8) << k)));
    }
}

fn read_bits(c: &mut Cursor) -> Result<Vec<bool>, String> {
    let n = c.varint()? as usize;
    let bytes = c.take(n.div_ceil(8))?;
    Ok((0..n).map(|k| bytes[k / 8] >> (k % 8) & 1 == 1).collect())
}

/// Floats as differences of their bits from the one before, so a run along a ditch costs a byte or two each.
struct Floats(u32);

impl Floats {
    fn put(&mut self, out: &mut Vec<u8>, v: f32) {
        codec::signed(out, v.to_bits() as i64 - self.0 as i64);
        self.0 = v.to_bits();
    }
    fn get(&mut self, c: &mut Cursor) -> Result<f32, String> {
        self.0 = (self.0 as i64 + c.signed()?) as u32;
        Ok(f32::from_bits(self.0))
    }
}

impl DitchTile {
    pub fn new(x: i64, y: i64) -> Self {
        Self { x, y, near: vec![NearDitches::default(); NEAR * NEAR] }
    }

    pub fn is_empty(&self) -> bool {
        self.near.iter().all(NearDitches::is_empty)
    }

    pub fn encode(&self) -> Vec<u8> {
        let mut body = vec![];
        let mut f = Floats(0);
        for d in &self.near {
            bits(&mut body, &d.wet);
            for h in &d.heights {
                f.put(&mut body, h[0]);
                f.put(&mut body, h[1]);
            }
            codec::varint(&mut body, d.roadside.len() as u64);
            for (corners, _) in &d.roadside {
                for p in corners {
                    for &v in p {
                        f.put(&mut body, v);
                    }
                }
            }
            bits(&mut body, &d.roadside.iter().map(|r| r.1).collect::<Vec<_>>());
        }
        let mut out = vec![];
        codec::header(&mut out, MAGIC, self.x, self.y, N);
        out.extend(codec::deflate(&body));
        out
    }

    pub fn decode(bytes: &[u8]) -> Result<Self, String> {
        let (x, y, _, body) = codec::read_header(bytes, MAGIC)?;
        let mut c = Cursor::new(&body);
        let mut f = Floats(0);
        let mut tile = Self::new(x, y);
        for d in tile.near.iter_mut() {
            d.wet = read_bits(&mut c)?;
            for _ in 0..d.wet.iter().filter(|&&w| w).count() {
                d.heights.push([f.get(&mut c)?, f.get(&mut c)?]);
            }
            let quads = c.varint()? as usize;
            let mut corners = Vec::with_capacity(quads);
            for _ in 0..quads {
                let mut q = [[0f32; 3]; 4];
                for p in q.iter_mut() {
                    for v in p.iter_mut() {
                        *v = f.get(&mut c)?;
                    }
                }
                corners.push(q);
            }
            let flips = read_bits(&mut c)?;
            d.roadside = corners.into_iter().zip(flips).collect();
        }
        Ok(tile)
    }
}
