//! Places where roads meet and people live (ZephyrKit `Town`).

use crate::design::{AeoliaDesign, TownKind, TownStyle};

#[derive(Clone, Debug, PartialEq)]
pub struct Town {
    pub junction: String,
    pub kind: TownKind,
    pub style: TownStyle,
}

impl Town {
    /// Out to here from the junction the houses stand shoulder to shoulder along the street, metres.
    pub fn core_m(&self) -> f64 {
        match self.kind {
            TownKind::Harbour => 200.0,
            TownKind::Market => 230.0,
            TownKind::Village => 130.0,
            TownKind::Hamlet => 0.0,
        }
    }

    /// Out to here houses stand here and there along the roads, metres.
    pub fn spread_m(&self) -> f64 {
        if self.kind == TownKind::Hamlet { 260.0 } else { 420.0 }
    }

    /// The design's towns; the col, the beacon and the lighthouse stand alone.
    pub fn all(design: &AeoliaDesign) -> Vec<Town> {
        design.town_list().into_iter().map(|(junction, kind)| Town { style: design.town_style(&junction), junction, kind }).collect()
    }
}
