//! Textures decoded to RGBA8 with their mip chain, shrunk to what a ride needs (the foliage atlas is 4096 wide).

use crate::Error;

#[derive(Clone, Debug)]
pub struct Image {
    pub width: u32,
    pub height: u32,
    /// RGBA8, row by row.
    pub pixels: Vec<u8>,
}

impl Image {
    pub fn decode(bytes: &[u8], max_side: u32) -> Result<Image, Error> {
        let decoded = image::load_from_memory(bytes).map_err(|e| Error(e.to_string()))?;
        let mut rgba = decoded.into_rgba8();
        while rgba.width().max(rgba.height()) > max_side.max(1) {
            let (w, h) = ((rgba.width() / 2).max(1), (rgba.height() / 2).max(1));
            rgba = image::imageops::resize(&rgba, w, h, image::imageops::FilterType::Triangle);
        }
        Ok(Image { width: rgba.width(), height: rgba.height(), pixels: rgba.into_raw() })
    }

    pub fn solid(rgba: [u8; 4]) -> Image {
        Image { width: 1, height: 1, pixels: rgba.to_vec() }
    }

    /// The next mip level: a 2x2 box filter, with colour weighted by alpha so cut-out edges don't bleed dark.
    pub fn half(&self) -> Image {
        let (w, h) = ((self.width / 2).max(1), (self.height / 2).max(1));
        let mut pixels = Vec::with_capacity((w * h * 4) as usize);
        for y in 0..h {
            for x in 0..w {
                let mut sum = [0.0f32; 4];
                let mut weight = 0.0f32;
                for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                    let sx = (x * 2 + dx).min(self.width - 1);
                    let sy = (y * 2 + dy).min(self.height - 1);
                    let i = ((sy * self.width + sx) * 4) as usize;
                    let a = self.pixels[i + 3] as f32 / 255.0 + 1e-3;
                    for c in 0..3 {
                        sum[c] += self.pixels[i + c] as f32 * a;
                    }
                    sum[3] += self.pixels[i + 3] as f32;
                    weight += a;
                }
                pixels.extend_from_slice(&[
                    (sum[0] / weight).round() as u8,
                    (sum[1] / weight).round() as u8,
                    (sum[2] / weight).round() as u8,
                    (sum[3] / 4.0).round() as u8,
                ]);
            }
        }
        Image { width: w, height: h, pixels }
    }

    /// Every mip level down to 1x1, this one first.
    pub fn mips(self) -> Vec<Image> {
        let mut out = vec![self];
        while out.last().is_some_and(|m| m.width > 1 || m.height > 1) {
            let next = out.last().unwrap().half();
            out.push(next);
        }
        out
    }
}
