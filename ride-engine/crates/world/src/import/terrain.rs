//! Terrarium elevation tiles and the PNG and deflate decoding they need, platform-free (ZephyrKit `TerrainTile`,
//! `PNGImage`, `Inflate`).

use super::geo::MapTile;
use std::io::Read;

/// A downloaded map tile that couldn't be decoded.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Corrupt;

impl Corrupt {
    pub fn message(self) -> &'static str {
        "A downloaded map tile was damaged."
    }
}

pub fn raw(data: &[u8]) -> Result<Vec<u8>, Corrupt> {
    let mut out = vec![];
    flate2::read::DeflateDecoder::new(data).read_to_end(&mut out).map_err(|_| Corrupt)?;
    Ok(out)
}

/// A zlib stream: a two-byte header, deflate, then a four-byte checksum.
pub fn zlib(data: &[u8]) -> Result<Vec<u8>, Corrupt> {
    if data.len() <= 6 {
        return Err(Corrupt);
    }
    raw(&data[2..data.len() - 4])
}

/// The data, gunzipped if it's gzip.
pub fn gunzip_if_needed(data: &[u8]) -> Result<Vec<u8>, Corrupt> {
    if data.len() < 10 || data[0] != 0x1F || data[1] != 0x8B {
        return Ok(data.to_vec());
    }
    let (b, flags) = (data, data[3]);
    let mut i = 10;
    if flags & 4 != 0 && b.len() > i + 2 {
        i += 2 + (b[i] as usize | (b[i + 1] as usize) << 8);
    }
    for bit in [8u8, 16] {
        if flags & bit != 0 {
            while i < b.len() && b[i] != 0 {
                i += 1;
            }
            i += 1;
        }
    }
    if flags & 2 != 0 {
        i += 2;
    }
    if b.len() < 8 || i >= b.len() - 8 {
        return Err(Corrupt);
    }
    raw(&b[i..b.len() - 8])
}

/// An elevation tile in the Terrarium encoding: `red × 256 + green + blue / 256 − 32768` metres.
#[derive(Clone, Debug)]
pub struct TerrainTile {
    pub tile: MapTile,
    pub size: usize,
    heights: Vec<f32>,
}

impl TerrainTile {
    pub fn new(tile: MapTile, png: &[u8]) -> Result<Self, Corrupt> {
        let image = PngImage::decode(png)?;
        if image.width != image.height || image.channels < 3 {
            return Err(Corrupt);
        }
        let size = image.width;
        let heights = (0..size * size)
            .map(|k| {
                let p = k * image.channels;
                image.pixels[p] as f32 * 256.0 + image.pixels[p + 1] as f32 + image.pixels[p + 2] as f32 / 256.0 - 32768.0
            })
            .collect();
        Ok(Self { tile, size, heights })
    }

    /// Height at a point inside the tile, bilinear between pixel centres; None off the tile.
    pub fn height(&self, lat: f64, lon: f64) -> Option<f64> {
        let (u, v) = self.tile.uv(lat, lon);
        if !(0.0..=1.0).contains(&u) || !(0.0..=1.0).contains(&v) {
            return None;
        }
        let s = self.size;
        let fx = (u * s as f64 - 0.5).max(0.0).min((s - 1) as f64);
        let fy = (v * s as f64 - 0.5).max(0.0).min((s - 1) as f64);
        let i = (fx as usize).min(s - 2);
        let j = (fy as usize).min(s - 2);
        let tx = (fx - i as f64) as f32;
        let ty = (fy - j as f64) as f32;
        let h = &self.heights;
        let (a, b) = (h[j * s + i], h[j * s + i + 1]);
        let (c, d) = (h[(j + 1) * s + i], h[(j + 1) * s + i + 1]);
        Some(((a + (b - a) * tx) * (1.0 - ty) + (c + (d - c) * tx) * ty) as f64)
    }
}

/// An 8-bit, non-interlaced greyscale, RGB or RGBA PNG.
pub struct PngImage {
    pub width: usize,
    pub height: usize,
    pub channels: usize,
    pub pixels: Vec<u8>,
}

impl PngImage {
    pub fn decode(bytes: &[u8]) -> Result<Self, Corrupt> {
        if bytes.len() <= 33 || !bytes.starts_with(&[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return Err(Corrupt);
        }
        let u32_at = |i: usize| (bytes[i] as usize) << 24 | (bytes[i + 1] as usize) << 16 | (bytes[i + 2] as usize) << 8 | bytes[i + 3] as usize;
        let (mut i, mut idat, mut w, mut h, mut colour) = (8, vec![], 0, 0, 0);
        while i + 8 <= bytes.len() {
            let length = u32_at(i);
            let kind = &bytes[i + 4..i + 8];
            let body = i + 8;
            if body + length > bytes.len() {
                return Err(Corrupt);
            }
            match kind {
                b"IHDR" => {
                    w = u32_at(body);
                    h = u32_at(body + 4);
                    colour = bytes[body + 9];
                    if bytes[body + 8] != 8 || bytes[body + 12] != 0 {
                        return Err(Corrupt);
                    }
                }
                b"IDAT" => idat.extend_from_slice(&bytes[body..body + length]),
                _ => {}
            }
            if kind == b"IEND" {
                break;
            }
            i = body + length + 4;
        }
        let channels = match colour {
            0 => 1,
            2 => 3,
            4 => 2,
            6 => 4,
            _ => 0,
        };
        if w == 0 || h == 0 || channels == 0 {
            return Err(Corrupt);
        }
        let raw = zlib(&idat)?;
        let stride = w * channels;
        if raw.len() < h * (stride + 1) {
            return Err(Corrupt);
        }
        let mut out = vec![0u8; h * stride];
        for row in 0..h {
            let filter = raw[row * (stride + 1)];
            let (src, dst) = (row * (stride + 1) + 1, row * stride);
            for k in 0..stride {
                let x = raw[src + k] as i64;
                let a = if k >= channels { out[dst + k - channels] as i64 } else { 0 };
                let b = if row > 0 { out[dst - stride + k] as i64 } else { 0 };
                let c = if row > 0 && k >= channels { out[dst - stride + k - channels] as i64 } else { 0 };
                let value = match filter {
                    1 => x + a,
                    2 => x + b,
                    3 => x + (a + b) / 2,
                    4 => x + paeth(a, b, c),
                    _ => x,
                };
                out[dst + k] = value as u8;
            }
        }
        Ok(Self { width: w, height: h, channels, pixels: out })
    }
}

fn paeth(a: i64, b: i64, c: i64) -> i64 {
    let p = a + b - c;
    let (pa, pb, pc) = ((p - a).abs(), (p - b).abs(), (p - c).abs());
    if pa <= pb && pa <= pc { a } else if pb <= pc { b } else { c }
}
