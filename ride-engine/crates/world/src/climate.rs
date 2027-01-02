//! Climates (spec/composites/aeolia-climates.md): each region's palette, plants, air, grade and sound as data, from
//! the engine's library (`climates.json`) overridden or added to by the design's own `climates`, and blended across
//! region borders by distance as the ground is.

use std::sync::OnceLock;

use serde::{Deserialize, Serialize};

use crate::design::AeoliaDesign;
use crate::shapes::Polygon;
use crate::swift::smoothstep;

/// Today's look: drawn with no climate at all, so the temperate island never changes.
pub const TEMPERATE: &str = "temperate";
/// How far either side of a region's edge its climate blends, metres, unless the profile says: as the ground does.
pub const DEFAULT_BLEND: f64 = 700.0;
/// A snowline this high is none.
pub const NO_SNOW: f64 = 4000.0;

/// An sRGB colour, written `#rrggbb`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Colour(pub [f32; 3]);

impl Colour {
    pub fn parse(s: &str) -> Option<Self> {
        let hex = s.strip_prefix('#').filter(|h| h.len() == 6 && h.chars().all(|c| c.is_ascii_hexdigit()))?;
        let byte = |i: usize| u8::from_str_radix(&hex[i..i + 2], 16).ok().map(|b| b as f32 / 255.0);
        Some(Colour([byte(0)?, byte(2)?, byte(4)?]))
    }
    pub fn hex(&self) -> String {
        let b = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u8;
        format!("#{:02x}{:02x}{:02x}", b(self.0[0]), b(self.0[1]), b(self.0[2]))
    }
}

impl Serialize for Colour {
    fn serialize<S: serde::Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        s.serialize_str(&self.hex())
    }
}

impl<'de> Deserialize<'de> for Colour {
    fn deserialize<D: serde::Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let s = String::deserialize(d)?;
        Colour::parse(&s).ok_or_else(|| serde::de::Error::custom(format!("{s} isn't a colour like #6f8f3a")))
    }
}

fn default_blend() -> f64 {
    DEFAULT_BLEND
}

/// How a climate shifts the forecast's weather and light. All neutral is the forecast as it comes.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields, rename_all = "camelCase")]
pub struct Air {
    /// Fog added to the forecast's, 0 to 1.
    pub fog: f64,
    /// Cloud cover added to the forecast's, -1 to 1.
    pub clouds: f64,
    /// Rain added in proportion to the cloud cover, 0 to 1.
    pub drizzle: f64,
    /// The forecast's rain times this.
    pub rain: f64,
    /// The sun's strength times this.
    pub sun: f64,
    /// The haze's density times this.
    pub haze: f64,
    /// Heat shimmer over the far ground in clear daylight, 0 to 1.
    pub shimmer: f64,
    /// The wind's visible strength times this.
    pub gust: f64,
    /// Metres above the sea its fog lies below, thinning over 150 m either side and clear above (coastal fog banks);
    /// 0 is fog at every height.
    pub fog_top: f64,
}

impl Default for Air {
    fn default() -> Self {
        Air { fog: 0.0, clouds: 0.0, drizzle: 0.0, rain: 1.0, sun: 1.0, haze: 1.0, shimmer: 0.0, gust: 1.0, fog_top: 0.0 }
    }
}

/// The climate's grade over the picture, on top of the art direction's. All neutral changes nothing.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Grade {
    /// Toward amber (positive) or blue (negative), -1 to 1.
    pub warmth: f64,
    pub saturation: f64,
    pub contrast: f64,
}

impl Default for Grade {
    fn default() -> Self {
        Grade { warmth: 0.0, saturation: 1.0, contrast: 1.0 }
    }
}

/// The ambient bed the app's soundscape plays, each 0 to 1.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Ambience {
    pub birds: f64,
    /// Traffic and the street's hum.
    pub city: f64,
    pub insects: f64,
    pub frogs: f64,
    pub water: f64,
    pub wind: f64,
}

/// Tree models (`world/assets/generated/trees/<file>`) for each kind of tree spot: none keeps the temperate pick, an
/// empty list grows none of that kind.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Species {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub broadleaf: Option<Vec<String>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub conifer: Option<Vec<String>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub shrub: Option<Vec<String>>,
}

impl Species {
    /// The list for a tree kind (0 broadleaf, 1 shrub, 2 conifer, as the scenery numbers them).
    pub fn of_kind(&self, kind: u8) -> Option<&[String]> {
        match kind {
            0 => self.broadleaf.as_deref(),
            1 => self.shrub.as_deref(),
            2 => self.conifer.as_deref(),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Climate {
    pub name: String,
    #[serde(default)]
    pub label: String,
    pub grass: Colour,
    pub dry: Colour,
    pub soil: Colour,
    pub rock: Colour,
    pub sand: Colour,
    /// How much bare soil shows between the grass, 0 to 1.
    #[serde(default)]
    pub aridity: f64,
    /// How much open ground is bare rock in the climate's rock colour (limestone pavement, lava fields), 0 to 1.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub outcrops: f64,
    /// How far its woods close into stands with their crowns touching (a pineta), 0 to 1; open ground stays open.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub stand: f64,
    /// Metres above which snow lies, or none.
    #[serde(default)]
    pub snowline: Option<f64>,
    #[serde(default, skip_serializing_if = "is_default_species")]
    pub species: Species,
    #[serde(default)]
    pub air: Air,
    #[serde(default)]
    pub grade: Grade,
    #[serde(default)]
    pub ambience: Ambience,
    #[serde(default = "default_blend")]
    pub blend: f64,
}

fn is_zero(v: &f64) -> bool {
    *v == 0.0
}

fn is_default_species(s: &Species) -> bool {
    *s == Species::default()
}

impl Climate {
    pub fn is_temperate(&self) -> bool {
        self.name == TEMPERATE
    }

    pub fn snow(&self) -> f64 {
        self.snowline.unwrap_or(NO_SNOW)
    }

    /// What's wrong with it, each as `field: why`; empty when it's sound.
    pub fn problems(&self) -> Vec<String> {
        let mut out = vec![];
        let mut range = |field: &str, v: f64, lo: f64, hi: f64| {
            if !(v.is_finite() && (lo..=hi).contains(&v)) {
                out.push(format!("{field}: {v} is outside {lo} to {hi}"));
            }
        };
        range("aridity", self.aridity, 0.0, 1.0);
        range("outcrops", self.outcrops, 0.0, 1.0);
        range("stand", self.stand, 0.0, 1.0);
        if let Some(s) = self.snowline {
            range("snowline", s, 0.0, NO_SNOW);
        }
        range("blend", self.blend, 50.0, 5000.0);
        let a = &self.air;
        range("air.fog", a.fog, 0.0, 1.0);
        range("air.clouds", a.clouds, -1.0, 1.0);
        range("air.drizzle", a.drizzle, 0.0, 1.0);
        range("air.rain", a.rain, 0.0, 3.0);
        range("air.sun", a.sun, 0.3, 2.0);
        range("air.haze", a.haze, 0.0, 4.0);
        range("air.shimmer", a.shimmer, 0.0, 1.0);
        range("air.gust", a.gust, 0.0, 3.0);
        range("air.fogTop", a.fog_top, 0.0, 3000.0);
        let g = &self.grade;
        range("grade.warmth", g.warmth, -1.0, 1.0);
        range("grade.saturation", g.saturation, 0.0, 2.0);
        range("grade.contrast", g.contrast, 0.5, 1.5);
        let s = &self.ambience;
        for (k, v) in [("birds", s.birds), ("city", s.city), ("insects", s.insects), ("frogs", s.frogs), ("water", s.water), ("wind", s.wind)] {
            range(&format!("ambience.{k}"), v, 0.0, 1.0);
        }
        if self.name.is_empty() || !self.name.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-') {
            out.push(format!("name: {:?} must be lowercase letters, digits and dashes", self.name));
        }
        out
    }
}

#[derive(Deserialize)]
struct LibraryFile {
    climates: Vec<Climate>,
}

/// The engine's profiles, temperate first.
pub fn library() -> &'static [Climate] {
    static LIBRARY: OnceLock<Vec<Climate>> = OnceLock::new();
    LIBRARY.get_or_init(|| {
        let file: LibraryFile = serde_json::from_str(include_str!("climates.json")).expect("climates.json");
        file.climates
    })
}

/// The climates a design can use: the library's, each overridden by the design's of the same name, then the design's
/// new ones, in that order; temperate always first.
#[derive(Clone, Debug, PartialEq)]
pub struct Climates {
    pub list: Vec<Climate>,
}

impl Climates {
    pub fn of(design: &AeoliaDesign) -> Self {
        let mut list: Vec<Climate> = library().to_vec();
        for own in &design.climates {
            match list.iter_mut().find(|c| c.name == own.name) {
                Some(c) => *c = own.clone(),
                None => list.push(own.clone()),
            }
        }
        Climates { list }
    }

    pub fn index(&self, name: &str) -> Option<usize> {
        self.list.iter().position(|c| c.name == name)
    }

    pub fn named(&self, name: &str) -> Option<&Climate> {
        self.list.iter().find(|c| c.name == name)
    }
}

struct Zone {
    shape: Polygon,
    climate: usize,
    weight: f64,
    blend: f64,
}

/// Which climates hold where: each region's by distance from its edge, as the shaper blends the ground.
pub struct ClimateField {
    pub climates: Climates,
    zones: Vec<Zone>,
    fallback: usize,
}

impl ClimateField {
    /// Regions naming an unknown climate count as temperate here; validation names them.
    pub fn new(design: &AeoliaDesign) -> Self {
        let climates = Climates::of(design);
        let pick = |name: &Option<String>| name.as_deref().and_then(|n| climates.index(n)).unwrap_or(0);
        let zones = design
            .regions
            .iter()
            .map(|r| {
                let climate = pick(&r.climate);
                Zone { shape: Polygon::km(&r.polygon), climate, weight: r.weight, blend: climates.list[climate].blend }
            })
            .collect();
        let fallback = pick(&design.default.climate);
        ClimateField { climates, zones, fallback }
    }

    /// True when every region and the default are temperate: nothing to draw or bake.
    pub fn is_temperate(&self) -> bool {
        self.fallback == 0 && self.zones.iter().all(|z| z.climate == 0)
    }

    /// Each climate's share at a point, metres; the shares sum to one.
    pub fn weights(&self, x: f64, y: f64) -> Vec<(usize, f64)> {
        let mut out: Vec<(usize, f64)> = Vec::with_capacity(3);
        let mut total = 0.0;
        for z in &self.zones {
            let d = z.shape.distance(x, y, z.blend * 2.0);
            let w = smoothstep(-z.blend, z.blend, d) * z.weight;
            if w <= 0.0 {
                continue;
            }
            total += w;
            match out.iter_mut().find(|(c, _)| *c == z.climate) {
                Some(e) => e.1 += w,
                None => out.push((z.climate, w)),
            }
        }
        if total < 1.0 {
            let w = 1.0 - total;
            match out.iter_mut().find(|(c, _)| *c == self.fallback) {
                Some(e) => e.1 += w,
                None => out.push((self.fallback, w)),
            }
            total = 1.0;
        }
        for e in &mut out {
            e.1 /= total;
        }
        out.sort_by(|a, b| b.1.total_cmp(&a.1).then(a.0.cmp(&b.0)));
        out
    }
}

#[cfg(test)]
#[path = "climate_tests.rs"]
mod tests;
