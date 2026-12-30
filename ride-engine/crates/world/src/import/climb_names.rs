//! Names for an imported route and its climbs from the map round them, as the classics name theirs: a climb after
//! the peak or pass at its top, else the place it climbs to, in the local language; a route after the town it
//! starts from (ZephyrKit `ClimbNames`, `ClimbNames.Language`).

/// A peak or pass this close to a climb's top names it; else a place this close.
pub const PEAK_M: f64 = 600.0;
pub const PLACE_M: f64 = 2500.0;
/// Named when no place is near the start of a route drawn without a name.
pub const UNNAMED: &str = "Drawn route";

/// A named place or summit on the map, in the island's metres.
#[derive(Clone, Debug, PartialEq)]
pub struct Feature {
    pub name: String,
    pub x: f64,
    pub y: f64,
}

/// The route's start town, a loop's with "loop" after it.
pub fn route(starting_from: Option<&str>, is_loop: bool) -> String {
    match starting_from {
        None => UNNAMED.to_string(),
        Some(p) if is_loop => format!("{p} loop"),
        Some(p) => p.to_string(),
    }
}

/// Each climb's name from its top, or None where nothing on the map is near; a name already taken gets a number.
pub fn climbs(tops: &[(f64, f64)], peaks: &[Feature], places: &[Feature], language: Language) -> Vec<Option<String>> {
    let mut taken: std::collections::HashMap<String, usize> = Default::default();
    tops.iter()
        .map(|&top| {
            let name = climb(top, peaks, places, language)?;
            let n = taken.entry(name.clone()).or_default();
            *n += 1;
            Some(if *n == 1 { name } else { format!("{name} {n}") })
        })
        .collect()
}

fn climb(top: (f64, f64), peaks: &[Feature], places: &[Feature], language: Language) -> Option<String> {
    let nearest = |features: &[Feature], within: f64| -> Option<Feature> {
        let mut best: Option<(&Feature, f64)> = None;
        for f in features {
            let d = (f.x - top.0).hypot(f.y - top.1);
            if d <= within && best.is_none_or(|b| d < b.1) {
                best = Some((f, d));
            }
        }
        best.map(|b| b.0.clone())
    };
    if let Some(peak) = nearest(peaks, PEAK_M) {
        return Some(peak.name);
    }
    nearest(places, PLACE_M).map(|p| language.climb_to(&p.name))
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Language {
    French,
    Dutch,
    Italian,
    Spanish,
    Catalan,
    German,
    English,
    Portuguese,
}

impl Language {
    pub fn code(self) -> &'static str {
        match self {
            Self::French => "fr",
            Self::Dutch => "nl",
            Self::Italian => "it",
            Self::Spanish => "es",
            Self::Catalan => "ca",
            Self::German => "de",
            Self::English => "en",
            Self::Portuguese => "pt",
        }
    }

    /// "Côte de Bellaire", "Kemmelberg", "Salita del Poggio", "Alto de la Cruz", "Alt de la Rabassa",
    /// "Anstieg nach Kirchberg", "Box Hill", "Subida a Graça".
    pub fn climb_to(self, place: &str) -> String {
        match self {
            Self::French => {
                let vowel = place.chars().next().is_some_and(|c| "AEIOUYÂÉÈÊÎÔÛaeiouy".contains(c));
                let articles = [("Le ", "du "), ("La ", "de la "), ("Les ", "des "), ("L'", "de l'"), ("L’", "de l’")];
                fold(place, &articles, "Côte ", if vowel { "d'" } else { "de " })
            }
            Self::Dutch => {
                let lower = place.to_lowercase();
                if ["berg", "bergen", "berge"].iter().any(|s| lower.ends_with(s)) { place.to_string() } else { format!("{place}berg") }
            }
            Self::Italian => {
                let articles = [("Il ", "del "), ("Lo ", "dello "), ("La ", "della "), ("L'", "dell'"), ("L’", "dell’"),
                                ("I ", "dei "), ("Gli ", "degli "), ("Le ", "delle ")];
                fold(place, &articles, "Salita ", "di ")
            }
            Self::Spanish => {
                fold(place, &[("El ", "del "), ("La ", "de la "), ("Los ", "de los "), ("Las ", "de las ")], "Alto ", "de ")
            }
            Self::Catalan => {
                let articles = [("El ", "del "), ("La ", "de la "), ("Els ", "dels "), ("Les ", "de les "), ("L'", "de l'"), ("L’", "de l’")];
                fold(place, &articles, "Alt ", "de ")
            }
            Self::German => format!("Anstieg nach {place}"),
            Self::English => format!("{place} Hill"),
            Self::Portuguese => {
                fold(place, &[("O ", "ao "), ("A ", "à "), ("Os ", "aos "), ("As ", "às ")], "Subida ", "a ")
            }
        }
    }

    /// The language spoken where a route starts, from `REGIONS`, French where none is drawn.
    pub fn at(lat: f64, lon: f64) -> Language {
        REGIONS.iter().find(|r| contains(r.1, lat, lon)).map_or(Language::French, |r| r.0)
    }
}

/// "Côte de Bellaire", the French article folded in: "Côte d'Ahin", "Côte du Tilleul", "Côte des Forges".
pub fn cote(place: &str) -> String {
    Language::French.climb_to(place)
}

fn fold(place: &str, articles: &[(&str, &str)], prefix: &str, plain: &str) -> String {
    for (article, folded) in articles {
        if let Some(rest) = place.strip_prefix(article) {
            return format!("{prefix}{folded}{rest}");
        }
    }
    format!("{prefix}{plain}{place}")
}

/// Even-odd ray casting over (lon, lat) corners; a region of two corners is a box.
fn contains(corners: &[(f64, f64)], lat: f64, lon: f64) -> bool {
    if corners.len() == 2 {
        return (corners[0].0..=corners[1].0).contains(&lon) && (corners[0].1..=corners[1].1).contains(&lat);
    }
    let mut inside = false;
    let mut j = corners.len() - 1;
    for i in 0..corners.len() {
        let (a, b) = (corners[i], corners[j]);
        if (a.1 > lat) != (b.1 > lat) && lon < (b.0 - a.0) * (lat - a.1) / (b.1 - a.1) + a.0 {
            inside = !inside;
        }
        j = i;
    }
    inside
}

/// First match wins, so a region drawn earlier cuts into the larger ones after it (Brussels before Flanders, the
/// Netherlands and Flanders before Wallonia and France, and so on).
#[rustfmt::skip]
static REGIONS: &[(Language, &[(f64, f64)])] = &[
    (Language::French, &[(4.25, 50.76), (4.48, 50.91)]),
    (Language::Dutch, &[(2.54, 51.09), (2.62, 50.95), (2.60, 50.81), (2.85, 50.72), (3.10, 50.78), (3.20, 50.76), (3.40, 50.74), (3.62, 50.73), (3.80, 50.75), (3.95, 50.71), (4.15, 50.71), (4.30, 50.72), (4.48, 50.75), (4.62, 50.78), (4.80, 50.78), (5.00, 50.75), (5.15, 50.75), (5.30, 50.74), (5.50, 50.73), (5.68, 50.76), (6.02, 50.75), (6.10, 50.90), (6.17, 51.20), (6.20, 51.37), (6.10, 51.85), (6.80, 52.00), (7.07, 52.40), (7.05, 52.65), (7.20, 53.20), (6.90, 53.45), (5.00, 53.40), (4.60, 52.90), (4.40, 52.20), (3.80, 51.80), (3.36, 51.37)]),
    (Language::French, &[(5.80, 46.00), (7.05, 45.88), (7.60, 45.95), (7.60, 46.33), (7.30, 46.45), (7.25, 46.55), (7.30, 46.75), (7.10, 46.95), (7.25, 47.15), (7.45, 47.40), (7.10, 47.55), (5.80, 47.20)]),
    (Language::Italian, &[(8.38, 46.25), (8.45, 46.45), (8.60, 46.62), (8.80, 46.55), (9.10, 46.60), (9.30, 46.50), (9.60, 46.30), (10.10, 46.50), (10.20, 46.20), (9.00, 45.80), (8.60, 45.90)]),
    (Language::German, &[(10.40, 46.65), (10.60, 46.90), (12.20, 47.10), (12.45, 46.70), (11.60, 46.30), (11.20, 46.25), (10.60, 46.45)]),
    (Language::Catalan, &[(0.65, 42.85), (0.90, 42.80), (1.40, 42.70), (1.75, 42.50), (2.00, 42.38), (2.50, 42.35), (3.17, 42.43), (3.35, 41.90), (2.20, 41.25), (0.95, 41.00), (0.87, 40.70), (0.20, 40.60), (0.35, 41.40), (0.35, 41.80), (0.65, 42.30)]),
    (Language::Catalan, &[(1.10, 38.60), (4.40, 40.20)]),
    (Language::French, &[(1.60, 50.95), (2.54, 51.09), (3.40, 51.40), (5.90, 50.76), (6.10, 50.60), (6.40, 50.32), (6.13, 50.18), (6.53, 49.81), (6.36, 49.47), (6.70, 49.15), (7.60, 49.05), (8.23, 48.97), (7.80, 48.58), (7.57, 48.10), (7.59, 47.59), (7.00, 47.45), (6.10, 46.55), (5.95, 46.15), (6.30, 46.40), (6.80, 46.45), (6.86, 45.83), (6.88, 45.68), (6.90, 45.25), (6.72, 44.93), (6.98, 44.68), (6.89, 44.42), (7.56, 44.15), (7.53, 43.79), (7.50, 43.60), (6.00, 42.95), (3.17, 42.43), (2.70, 42.40), (1.70, 42.50), (1.45, 42.60), (0.70, 42.85), (-0.50, 42.80), (-1.40, 43.05), (-1.78, 43.37), (-1.50, 44.50), (-1.30, 46.00), (-2.50, 47.30), (-4.80, 48.40), (-1.90, 48.80), (-1.30, 49.70), (0.20, 49.50)]),
    (Language::French, &[(8.50, 41.35), (9.60, 43.05)]),
    (Language::Italian, &[(6.80, 45.85), (7.90, 45.93), (8.15, 46.20), (8.45, 46.45), (9.30, 46.50), (9.50, 46.32), (10.00, 46.40), (10.45, 46.55), (11.00, 46.50), (12.20, 46.75), (12.40, 46.68), (13.00, 46.60), (13.70, 46.52), (13.60, 46.20), (13.62, 45.94), (13.90, 45.60), (12.30, 45.20), (12.60, 44.00), (13.60, 43.50), (14.40, 42.30), (16.20, 41.90), (18.50, 40.10), (17.00, 39.00), (16.60, 38.00), (15.60, 37.90), (15.60, 38.30), (15.30, 36.60), (12.40, 37.60), (12.50, 38.20), (15.60, 40.00), (13.00, 41.20), (11.00, 42.40), (10.00, 44.00), (8.00, 43.80), (7.53, 43.79), (6.60, 44.50)]),
    (Language::Italian, &[(8.10, 38.80), (9.90, 41.30)]),
    (Language::Portuguese, &[(-9.60, 42.15), (-8.20, 42.15), (-6.20, 41.60), (-6.90, 41.00), (-6.90, 40.25), (-7.00, 39.60), (-7.30, 39.40), (-7.00, 38.90), (-7.30, 38.20), (-7.50, 37.20), (-9.00, 36.90), (-9.60, 38.70)]),
    (Language::Portuguese, &[(-17.30, 32.60), (-16.60, 33.10)]),
    (Language::Spanish, &[(-9.60, 35.90), (4.40, 43.90)]),
    (Language::Spanish, &[(-18.20, 27.60), (-13.40, 29.50)]),
    (Language::German, &[(5.80, 45.80), (12.50, 45.80), (13.00, 46.45), (13.70, 46.52), (15.00, 46.60), (16.10, 46.85), (16.50, 47.50), (17.10, 48.00), (16.90, 48.60), (15.00, 49.00), (14.70, 48.60), (13.80, 48.77), (12.10, 50.30), (14.80, 50.85), (14.20, 52.80), (14.40, 53.30), (14.20, 53.90), (10.00, 54.60), (9.40, 54.85), (8.50, 54.90), (8.60, 53.80), (7.20, 53.30), (5.80, 50.70)]),
    (Language::English, &[(-11.00, 49.80), (1.90, 61.00)]),
    (Language::French, &[(-79.50, 47.00), (-79.50, 62.50), (-64.00, 60.50), (-57.10, 51.40), (-64.20, 48.50), (-66.00, 47.90), (-67.80, 47.10), (-69.20, 47.40), (-71.00, 45.00), (-74.70, 45.00), (-75.50, 45.60), (-76.90, 45.80)]),
    (Language::English, &[(-125.00, 24.00), (-66.00, 49.50)]),
    (Language::English, &[(-141.00, 41.60), (-52.00, 84.00)]),
    (Language::English, &[(113.00, -44.00), (154.00, -10.00)]),
    (Language::English, &[(166.00, -47.50), (179.00, -34.00)]),
];
