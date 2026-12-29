//! A small software canvas for the map: anti-aliased strokes, discs, squares and text over an RGB image, with
//! CoreGraphics' bottom-left origin so the map's y runs up as the design's does.
use ab_glyph::{Font, FontVec, PxScale, ScaleFont, point};
use std::sync::OnceLock;

pub type Rgba = [f64; 4];

pub struct Canvas {
    pub width: usize,
    pub height: usize,
    pub pixels: Vec<[f64; 3]>,
}

/// Coverage per pixel over a box, so overlapping pieces of one stroke blend once.
struct Mask {
    x0: i64,
    y0: i64,
    w: usize,
    h: usize,
    cover: Vec<f32>,
}

impl Mask {
    fn new(x0: f64, y0: f64, x1: f64, y1: f64, canvas: &Canvas) -> Option<Mask> {
        let x0 = (x0.floor() as i64).max(0);
        let y0 = (y0.floor() as i64).max(0);
        let x1 = (x1.ceil() as i64).min(canvas.width as i64 - 1);
        let y1 = (y1.ceil() as i64).min(canvas.height as i64 - 1);
        if x1 < x0 || y1 < y0 {
            return None;
        }
        let (w, h) = ((x1 - x0 + 1) as usize, (y1 - y0 + 1) as usize);
        Some(Mask { x0, y0, w, h, cover: vec![0.0; w * h] })
    }
    fn add(&mut self, px: i64, py: i64, c: f32) {
        if px < self.x0 || py < self.y0 {
            return;
        }
        let (i, j) = ((px - self.x0) as usize, (py - self.y0) as usize);
        if i < self.w && j < self.h {
            let k = j * self.w + i;
            self.cover[k] = self.cover[k].max(c.clamp(0.0, 1.0));
        }
    }
}

fn segment_distance(px: f64, py: f64, a: (f64, f64), b: (f64, f64)) -> f64 {
    let (dx, dy) = (b.0 - a.0, b.1 - a.1);
    let len2 = dx * dx + dy * dy;
    let t = if len2 > 0.0 { (((px - a.0) * dx + (py - a.1) * dy) / len2).clamp(0.0, 1.0) } else { 0.0 };
    (px - a.0 - t * dx).hypot(py - a.1 - t * dy)
}

impl Canvas {
    pub fn new(width: usize, height: usize) -> Canvas {
        Canvas { width, height, pixels: vec![[0.0; 3]; width * height] }
    }

    /// Image rows from a map point with y up.
    fn row(&self, y: f64) -> f64 {
        self.height as f64 - y
    }

    fn blend(&mut self, mask: &Mask, color: Rgba) {
        for j in 0..mask.h {
            for i in 0..mask.w {
                let c = mask.cover[j * mask.w + i] as f64 * color[3];
                if c <= 0.0 {
                    continue;
                }
                let k = (mask.y0 as usize + j) * self.width + mask.x0 as usize + i;
                for ch in 0..3 {
                    self.pixels[k][ch] = self.pixels[k][ch] * (1.0 - c) + color[ch] * c;
                }
            }
        }
    }

    /// A polyline with round joins and caps, `dash` as on/off lengths in pixels.
    pub fn stroke(&mut self, points: &[(f64, f64)], width: f64, color: Rgba, dash: Option<(f64, f64)>, closed: bool) {
        let mut pts: Vec<(f64, f64)> = points.iter().map(|p| (p.0, self.row(p.1))).collect();
        if closed && !pts.is_empty() {
            pts.push(pts[0]);
        }
        if pts.len() < 2 {
            return;
        }
        let r = width / 2.0;
        let (mut x0, mut y0, mut x1, mut y1) = (f64::MAX, f64::MAX, f64::MIN, f64::MIN);
        for p in &pts {
            x0 = x0.min(p.0);
            y0 = y0.min(p.1);
            x1 = x1.max(p.0);
            y1 = y1.max(p.1);
        }
        let Some(mut mask) = Mask::new(x0 - r - 1.0, y0 - r - 1.0, x1 + r + 1.0, y1 + r + 1.0, self) else { return };
        let mut pieces: Vec<((f64, f64), (f64, f64))> = vec![];
        match dash {
            None => pieces.extend(pts.windows(2).map(|w| (w[0], w[1]))),
            Some((on, off)) => {
                let (mut along, period) = (0.0, on + off);
                for w in pts.windows(2) {
                    let len = (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1);
                    let mut t = 0.0;
                    while t < len {
                        let phase = (along + t) % period;
                        let step = if phase < on { on - phase } else { period - phase }.min(len - t);
                        if phase < on {
                            let lerp = |s: f64| (w[0].0 + (w[1].0 - w[0].0) * s / len, w[0].1 + (w[1].1 - w[0].1) * s / len);
                            pieces.push((lerp(t), lerp(t + step)));
                        }
                        t += step.max(1e-6);
                    }
                    along += len;
                }
            }
        }
        for (a, b) in pieces {
            let bx0 = (a.0.min(b.0) - r - 1.0).floor() as i64;
            let bx1 = (a.0.max(b.0) + r + 1.0).ceil() as i64;
            let by0 = (a.1.min(b.1) - r - 1.0).floor() as i64;
            let by1 = (a.1.max(b.1) + r + 1.0).ceil() as i64;
            for py in by0.max(mask.y0)..=by1.min(mask.y0 + mask.h as i64 - 1) {
                for px in bx0.max(mask.x0)..=bx1.min(mask.x0 + mask.w as i64 - 1) {
                    let d = segment_distance(px as f64 + 0.5, py as f64 + 0.5, a, b);
                    mask.add(px, py, (r + 0.5 - d) as f32);
                }
            }
        }
        self.blend(&mask, color);
    }

    pub fn disc(&mut self, cx: f64, cy: f64, radius: f64, color: Rgba) {
        let cy = self.row(cy);
        let Some(mut mask) = Mask::new(cx - radius - 1.0, cy - radius - 1.0, cx + radius + 1.0, cy + radius + 1.0, self) else { return };
        for py in mask.y0..mask.y0 + mask.h as i64 {
            for px in mask.x0..mask.x0 + mask.w as i64 {
                let d = (px as f64 + 0.5 - cx).hypot(py as f64 + 0.5 - cy);
                mask.add(px, py, (radius + 0.5 - d) as f32);
            }
        }
        self.blend(&mask, color);
    }

    pub fn square(&mut self, cx: f64, cy: f64, half: f64, color: Rgba) {
        let cy = self.row(cy);
        let Some(mut mask) = Mask::new(cx - half, cy - half, cx + half, cy + half, self) else { return };
        for py in mask.y0..mask.y0 + mask.h as i64 {
            for px in mask.x0..mask.x0 + mask.w as i64 {
                let cover = |p: f64, c: f64| (half + 0.5 - (p + 0.5 - c).abs()).clamp(0.0, 1.0);
                mask.add(px, py, (cover(px as f64, cx) * cover(py as f64, cy)) as f32);
            }
        }
        self.blend(&mask, color);
    }

    /// Text from its baseline's left end, with a pale halo so names read over relief.
    pub fn label(&mut self, text: &str, x: f64, y: f64, size: f64, color: Rgba) {
        let Some(font) = font() else { return };
        let scaled = font.as_scaled(PxScale::from(size as f32));
        let base = self.row(y);
        let mut glyphs = vec![];
        let mut caret = x as f32;
        let mut last = None;
        for c in text.chars() {
            let id = scaled.glyph_id(c);
            if let Some(prev) = last {
                caret += scaled.kern(prev, id);
            }
            glyphs.push(id.with_scale_and_position(PxScale::from(size as f32), point(caret, base as f32)));
            caret += scaled.h_advance(id);
            last = Some(id);
        }
        let halo = 2.5f32;
        let Some(mut glow) = Mask::new(x - 4.0, base - size * 1.2 - 4.0, caret as f64 + 4.0, base + size * 0.4 + 4.0, self) else { return };
        let Some(mut ink) = Mask::new(x - 4.0, base - size * 1.2 - 4.0, caret as f64 + 4.0, base + size * 0.4 + 4.0, self) else { return };
        for g in glyphs {
            let Some(outline) = font.outline_glyph(g) else { continue };
            let b = outline.px_bounds();
            outline.draw(|gx, gy, c| {
                let (px, py) = (b.min.x as i64 + gx as i64, b.min.y as i64 + gy as i64);
                ink.add(px, py, c);
                if c > 0.05 {
                    let reach = halo.ceil() as i64;
                    for dy in -reach..=reach {
                        for dx in -reach..=reach {
                            let d = ((dx * dx + dy * dy) as f32).sqrt();
                            glow.add(px + dx, py + dy, c * (1.0 - d / (halo + 1.0)).max(0.0));
                        }
                    }
                }
            });
        }
        self.blend(&glow, [1.0, 1.0, 1.0, 0.95]);
        self.blend(&ink, color);
    }
}

/// Helvetica Bold (the collection's second face), as ZephyrKit draws labels; none where the system font isn't there.
fn font() -> Option<&'static FontVec> {
    static FONT: OnceLock<Option<FontVec>> = OnceLock::new();
    FONT.get_or_init(|| FontVec::try_from_vec_and_index(std::fs::read("/System/Library/Fonts/Helvetica.ttc").ok()?, 1).ok()).as_ref()
}
