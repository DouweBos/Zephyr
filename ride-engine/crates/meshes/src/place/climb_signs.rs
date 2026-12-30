//! Glyph layout for the climbs' signs (app `ClimbSignModels.swift`'s glyphs and faces, `ClimbFeatureModels.swift`'s
//! pass sign face): each number is placed glyph by glyph, so every board shares the digit models.

use crate::scenery::{SceneryKind, TileScenery};
use crate::simd::{v3, M4, V3, V4};

pub const PERCENT_GLYPH: usize = 10;

/// Where a sign's text sits on its face, and how tall.
#[derive(Clone, Copy, Debug)]
pub struct Face {
    pub centre: V3,
    pub height: f32,
}

pub const KILOMETRE_KM: Face = Face { centre: v3(-0.142, 0.98, 0.0), height: 0.3 };
pub const KILOMETRE_GRADE: Face = Face { centre: v3(-0.142, 0.45, 0.0), height: 0.2 };
pub const HAIRPIN_FACE: Face = Face { centre: v3(-0.022, 2.1, 0.0), height: 0.85 };
pub const PASS_SIGN_FACE: Face = Face { centre: v3(-0.03, 2.5, 0.35), height: 0.62 };

/// Each glyph's model and its transform in the world for `text` centred on a face placed by `face`.
pub fn glyphs(text: &str, f: Face, face: &M4) -> Vec<(usize, M4)> {
    let characters: Vec<char> = text.chars().collect();
    let pitch = f.height * 0.72;
    let n = characters.len();
    characters
        .iter()
        .enumerate()
        .filter_map(|(k, &c)| {
            let index = if c == '%' { PERCENT_GLYPH } else { c.to_digit(10)? as usize };
            let mut local = M4::diagonal(V4::new(f.height, f.height, f.height, 1.0));
            local.cols[3] = (f.centre + v3(0.0, 0.0, (k as f32 - (n - 1) as f32 / 2.0) * pitch)).extend(1.0);
            Some((index, *face * local))
        })
        .collect()
}

pub fn place_glyphs(text: &str, f: Face, face: &M4, out: &mut TileScenery) {
    for (index, transform) in glyphs(text, f, face) {
        out.place(SceneryKind::Digit, index, transform);
    }
}
