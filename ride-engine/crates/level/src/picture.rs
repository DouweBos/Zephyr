//! `land_cover.bin`: the picture the terrain shader paints Aeolia's regions from, and the lakeshore and sea cliffs as a
//! second one, a texel per cell of the island's 40 m grid, as the generator painted them.

use crate::codec::{self, Cursor};

const MAGIC: &[u8; 4] = b"ZLVP";

#[derive(Clone, Debug, PartialEq)]
pub struct LandCover {
    pub min_x: f64,
    pub min_y: f64,
    pub step: f64,
    pub width: usize,
    pub height: usize,
    /// Row by row from the south-west, four bytes a texel.
    pub texels: Vec<u8>,
    pub shore: Vec<u8>,
}

impl LandCover {
    pub fn encode(&self) -> Vec<u8> {
        let mut body = vec![];
        for v in [self.min_x, self.min_y, self.step] {
            body.extend_from_slice(&v.to_le_bytes());
        }
        codec::varint(&mut body, self.height as u64);
        // Each channel's rows as differences from the west.
        for plane in [&self.texels, &self.shore] {
            for c in 0..4 {
                for row in plane.chunks(self.width * 4) {
                    let mut last = 0u8;
                    for t in row.chunks(4) {
                        body.push(t[c].wrapping_sub(last));
                        last = t[c];
                    }
                }
            }
        }
        let mut out = vec![];
        codec::header(&mut out, MAGIC, 0, 0, self.width);
        out.extend(codec::deflate(&body));
        out
    }

    pub fn decode(bytes: &[u8]) -> Result<Self, String> {
        let (_, _, width, body) = codec::read_header(bytes, MAGIC)?;
        let mut c = Cursor::new(&body);
        let mut f = || -> Result<f64, String> { Ok(f64::from_le_bytes(c.take(8)?.try_into().unwrap())) };
        let (min_x, min_y, step) = (f()?, f()?, f()?);
        let height = c.varint()? as usize;
        let mut planes = [vec![0u8; width * height * 4], vec![0u8; width * height * 4]];
        for plane in planes.iter_mut() {
            for ch in 0..4 {
                for row in plane.chunks_mut(width * 4) {
                    let deltas = c.take(width)?;
                    let mut last = 0u8;
                    for (t, &d) in row.chunks_mut(4).zip(deltas) {
                        last = last.wrapping_add(d);
                        t[ch] = last;
                    }
                }
            }
        }
        let [texels, shore] = planes;
        Ok(Self { min_x, min_y, step, width, height, texels, shore })
    }
}
