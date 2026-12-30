//! The scenery's models, sent once as WorldLink `model` messages (app `Ride/World/*Model*.swift` and the models in
//! the placement files). Each Swift `static let` is a function here returning the model, built once.

pub mod bridges;
pub mod climb_arch;
pub mod climb_features;
pub mod climb_houses;
pub mod climb_signs;
pub mod farm_animals;
pub mod glaciers;
pub mod house;
pub mod landmarks;
pub mod leaves;
pub mod life;
pub mod quays;
pub mod region;
pub mod road_edges;
pub mod scenery_models;
pub mod segments;
pub mod town;
pub mod town_house;
pub mod windmill;

use crate::scenery::{SceneryKind, SceneryMeshes};
use SceneryKind as K;

/// A `static let` model: built on first use, then shared.
#[macro_export]
macro_rules! model {
    ($(#[$m:meta])* $name:ident, $build:expr) => {
        $(#[$m])*
        pub fn $name() -> &'static $crate::scenery::SceneryMeshes {
            static M: std::sync::OnceLock<$crate::scenery::SceneryMeshes> = std::sync::OnceLock::new();
            M.get_or_init(|| $build)
        }
    };
}

/// A `static let` list of models.
#[macro_export]
macro_rules! models {
    ($(#[$m:meta])* $name:ident, $build:expr) => {
        $(#[$m])*
        pub fn $name() -> &'static [$crate::scenery::SceneryMeshes] {
            static M: std::sync::OnceLock<Vec<$crate::scenery::SceneryMeshes>> = std::sync::OnceLock::new();
            M.get_or_init(|| $build)
        }
    };
}

fn one(m: &'static SceneryMeshes) -> Vec<&'static SceneryMeshes> {
    vec![m]
}

fn all(m: &'static [SceneryMeshes]) -> Vec<&'static SceneryMeshes> {
    m.iter().collect()
}

/// The models `link::models` sends, by kind, each kind's variants in order (WorldLink.modelSets).
pub fn model_sets() -> Vec<(SceneryKind, Vec<&'static SceneryMeshes>)> {
    use bridges::*;
    use climb_features::*;
    use climb_houses::*;
    use climb_signs::*;
    use landmarks::*;
    use scenery_models::*;
    use segments::*;
    let mut sets = vec![
        (K::Broadleaf, all(broadleaf())), (K::Shrub, all(shrubs())), (K::Conifer, all(conifers())), (K::Poplar, one(poplar())),
        (K::Rock, all(rocks())), (K::House, all(houses())), (K::Windmill, one(windmill())), (K::Lighthouse, one(lighthouse())),
        (K::LampPost, one(lamp_post())), (K::StoneWall, one(stone_wall())),
        (K::Railing, one(railing())),
        (K::KmMarker, one(kilometre_stone())), (K::HairpinSign, one(hairpin_plate())), (K::SummitTower, one(summit_tower())),
        (K::Pier, vec![concrete_block(), stone_block()]), (K::Deck, vec![concrete_block(), stone_block()]),
        (K::Pylon, one(concrete_block())), (K::Cable, one(cable_block())),
        (K::Belfry, one(belfry())), (K::Chapel, one(chapel())), (K::Beacon, one(beacon())),
        (K::Fort, one(fort())), (K::Refuge, one(refuge())), (K::MarketHall, one(market_hall())),
        (K::SprintBanner, all(sprint_banners())), (K::ClimbBanner, all(climb_banners())), (K::Boat, one(boat())),
        (K::FarHouse, all(town::far_houses())),
        (K::SegmentBoard, all(segment_boards())), (K::StartLine, all(start_lines())), (K::FinishLine, all(finish_lines())),
        (K::Quay, all(quays::quays())), (K::Parapet, all(road_edges::parapets())), (K::SnowPole, one(road_edges::snow_pole())),
        (K::VineBlock, one(region::vine_block())), (K::Tussock, all(region::tussocks())), (K::Pool, all(region::pools())),
        (K::Digit, all(digits())),
        (K::ClimbHouse, all(climb_houses())), (K::FarClimbHouse, all(far_climb_houses())), (K::ClimbFeature, all(climb_features())),
        (K::SnowBank, all(snow_banks())), (K::Serac, all(glaciers::seracs())),
    ];
    sets.extend(life::life_models().into_iter().map(|(k, m)| (k, all(m))));
    sets
}
