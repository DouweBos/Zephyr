//! `climate.bin`: the climates' ground palette on the land cover's 40 m grid, which climates hold each texel, and the
//! profiles it was painted from (spec/composites/aeolia-climates.md). Baked only when the design uses a climate other
//! than temperate.

use crate::codec::{self, Cursor};

const MAGIC: &[u8; 4] = b"ZLVC";

#[derive(Clone, Debug, PartialEq)]
pub struct ClimateFile {
    pub width: usize,
    pub height: usize,
    /// Planes of four bytes a texel, row by row from the south-west, one after another.
    pub layers: Vec<u8>,
    /// The profiles in the order the texels number them, as JSON.
    pub climates: String,
}

impl ClimateFile {
    pub fn planes(&self) -> usize {
        self.layers.len() / (self.width * self.height * 4).max(1)
    }

    pub fn encode(&self) -> Vec<u8> {
        let mut body = vec![];
        codec::varint(&mut body, self.height as u64);
        codec::varint(&mut body, self.planes() as u64);
        codec::varint(&mut body, self.climates.len() as u64);
        body.extend_from_slice(self.climates.as_bytes());
        // Each channel's rows as differences from the west, which the smooth palette deflates well.
        for plane in self.layers.chunks(self.width * self.height * 4) {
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
        let height = c.varint()? as usize;
        let planes = c.varint()? as usize;
        let text = c.varint()? as usize;
        let climates = String::from_utf8(c.take(text)?.to_vec()).map_err(|e| e.to_string())?;
        let size = width * height * 4;
        let mut layers = vec![0u8; size * planes];
        for plane in layers.chunks_mut(size.max(1)) {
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
        Ok(Self { width, height, layers, climates })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_climate_picture_round_trips() {
        let (width, height) = (7, 5);
        let layers: Vec<u8> = (0..width * height * 4 * 3).map(|i| (i * 37 % 251) as u8).collect();
        let file = ClimateFile { width, height, layers, climates: r#"[{"name":"temperate"}]"#.into() };
        assert_eq!(file.planes(), 3);
        assert_eq!(ClimateFile::decode(&file.encode()).unwrap(), file);
        assert!(ClimateFile::decode(b"ZLVPxxxx").is_err(), "another picture isn't one");
    }
}
