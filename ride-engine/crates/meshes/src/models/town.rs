//! Each house type for towns seen from afar: the detached ones' far levels are modelled, the town houses blocks (app
//! `TownScenery.swift`'s `farHouses`).

use crate::models::modelled;
use crate::models::scenery_models::house_styles;
use crate::models::town_house::far_town_houses;

crate::models!(far_houses, house_styles().iter().map(|_| modelled().clone()).chain(far_town_houses().iter().cloned()).collect());
