//! Zephyr Ride's named routes: loops through Aeolia's junctions, the classic climbs out and back over their bridges,
//! and imported routes (ZephyrKit `RouteLibrary`, `ClimbRoutes`, `ImportedRoutes`).

use crate::road::{Road, Traversal};
use crate::route::{Route, RouteStyle};
use crate::swift::smax;
use crate::world_map::WorldMap;

pub struct Plan {
    pub id: &'static str,
    pub name: &'static str,
    pub style: RouteStyle,
    pub stops: &'static [&'static str],
}

use RouteStyle::{Alpine as A, Coast as C, Flats as F, Hills as H};

// spec/composites/aeolia-world-design.md, Route portfolio.
pub const PLANS: &[Plan] = &[
    Plan { id: "polder-ring", name: "Polder Ring", style: F, stops: &["dyke-gate", "polder-cross", "sea-sluice", "dyke-gate"] },
    Plan { id: "polder-loop", name: "Polder Loop", style: F, stops: &["dyke-gate", "north-dyke", "windmill-corner", "polder-cross", "dyke-gate"] },
    Plan { id: "windmill-run", name: "Windmill Run", style: F, stops: &["dyke-gate", "north-dyke", "windmill-corner", "polder-cross", "sea-sluice", "dyke-gate"] },
    Plan { id: "dyke-and-saltpans", name: "Dyke and Saltpans", style: F, stops: &["dyke-gate", "sea-sluice", "saltpans", "sea-sluice", "polder-cross", "dyke-gate"] },
    Plan { id: "saltpans-and-sluices", name: "Saltpans and Sluices", style: F, stops: &["saltpans", "sea-sluice", "dyke-gate", "polder-cross", "sea-sluice", "saltpans"] },
    Plan {
        id: "mills-and-marsh",
        name: "Mills and Marsh",
        style: F,
        stops: &["polder-cross", "windmill-corner", "north-dyke", "dyke-gate", "sea-sluice", "saltpans", "sea-sluice", "polder-cross"],
    },
    // The New Polder beyond the old sea dyke: long straight roads for steady power and racing.
    Plan { id: "newland-ring", name: "Newland Ring", style: F, stops: &["dyke-gate", "newland", "south-cross", "sea-sluice", "dyke-gate"] },
    Plan { id: "outer-dyke", name: "Outer Dyke", style: F, stops: &["newland", "westgate", "west-hook", "hook-sluice", "south-cross", "newland"] },
    Plan { id: "harbour-crit", name: "Harbour Crit", style: C, stops: &["havenmouth", "quay", "fort-hill", "havenmouth"] },
    Plan { id: "harbour-loop", name: "Harbour Loop", style: C, stops: &["havenmouth", "saltpans", "market", "havenmouth"] },
    Plan { id: "cliffs-and-vines", name: "Cliffs and Vines", style: C, stops: &["havenmouth", "quay", "lighthouse", "vintners-cross", "chapel-hill", "fort-hill", "havenmouth"] },
    Plan { id: "lighthouse-loop", name: "Lighthouse Loop", style: C, stops: &["havenmouth", "quay", "lighthouse", "east-cross", "market", "havenmouth"] },
    Plan { id: "north-coast", name: "North Coast", style: C, stops: &["windmill-corner", "north-dyke", "north-bay", "windmill-corner"] },
    Plan {
        id: "two-bays",
        name: "Two Bays",
        style: C,
        stops: &["havenmouth", "saltpans", "sea-sluice", "dyke-gate", "north-dyke", "north-bay", "beacon", "mere-end", "market", "havenmouth"],
    },
    Plan { id: "polder-classic", name: "Polder Classic", style: C, stops: &["polder-cross", "hawthorn", "market", "saltpans", "sea-sluice", "polder-cross"] },
    Plan { id: "beech-hills", name: "Hedgerow Hills", style: H, stops: &["hawthorn", "windmill-corner", "north-bay", "beacon", "hawthorn"] },
    Plan { id: "ridgeway", name: "Ridgeway", style: H, stops: &["market", "hawthorn", "beacon", "mere-end", "market"] },
    Plan { id: "valley-circuit", name: "Valley Circuit", style: H, stops: &["havenmouth", "market", "mere-end", "ridge-foot", "beacon", "hawthorn", "market", "havenmouth"] },
    Plan { id: "pinewood-gravel", name: "Pinewood Gravel", style: H, stops: &["mere-end", "ridge-foot", "east-cross", "market", "mere-end"] },
    Plan { id: "beacon-loop", name: "Beacon Loop", style: H, stops: &["mere-end", "beacon", "ridge-foot", "mere-end"] },
    Plan { id: "chapel-circuit", name: "Chapel Circuit", style: H, stops: &["market", "chapel-hill", "vintners-cross", "east-cross", "market"] },
    Plan { id: "vineyard-lanes", name: "Vineyard Lanes", style: H, stops: &["market", "chapel-hill", "vintners-cross", "lighthouse", "quay", "havenmouth", "market"] },
    Plan {
        id: "three-walls",
        name: "Three Walls",
        style: H,
        stops: &[
            "polder-cross", "hawthorn", "market", "chapel-hill", "fort-hill", "havenmouth", "quay", "fort-hill", "havenmouth", "saltpans", "sea-sluice",
            "polder-cross",
        ],
    },
    // The Old Isle: a former island in the New Polder, rolling, with the Isle Hill climb.
    Plan { id: "old-isle", name: "Old Isle", style: H, stops: &["newland", "isleby", "north-hook", "westgate", "newland"] },
    Plan {
        id: "isle-circuit",
        name: "Isle Circuit",
        style: H,
        stops: &["westgate", "newland", "dyke-gate", "polder-cross", "windmill-corner", "north-dyke", "isleby", "north-hook", "westgate"],
    },
    Plan { id: "col-du-vent", name: "Col du Vent", style: A, stops: &["mere-end", "ridge-foot", "col", "north-bay", "beacon", "mere-end"] },
    Plan { id: "high-passes", name: "High Passes", style: A, stops: &["ridge-foot", "col", "east-bay", "east-cross", "ridge-foot"] },
    Plan { id: "the-long-road", name: "The Long Road", style: A, stops: &["north-bay", "col", "ridge-foot", "beacon", "north-bay"] },
    Plan {
        id: "island-tour",
        name: "Island Tour",
        style: A,
        stops: &["havenmouth", "saltpans", "sea-sluice", "dyke-gate", "north-dyke", "north-bay", "col", "east-bay", "east-cross", "lighthouse", "quay", "havenmouth"],
    },
    // West and back: the marsh dykes, the Old Isle, the dunes, Beacon Hill, the Ridgeway and the Chapel Wall.
    Plan {
        id: "grand-tour",
        name: "Grand Tour",
        style: H,
        stops: &[
            "havenmouth", "saltpans", "hook-sluice", "west-hook", "westgate", "north-hook", "isleby", "north-dyke", "north-bay", "beacon", "hawthorn",
            "market", "chapel-hill", "fort-hill", "havenmouth",
        ],
    },
    Plan {
        id: "tour-of-aeolia",
        name: "Tour of Aeolia",
        style: A,
        stops: &[
            "havenmouth", "saltpans", "sea-sluice", "dyke-gate", "north-dyke", "windmill-corner", "hawthorn", "market", "chapel-hill", "vintners-cross",
            "east-cross", "ridge-foot", "col", "north-bay", "beacon", "mere-end", "market", "havenmouth",
        ],
    },
];

pub fn plans() -> impl Iterator<Item = &'static Plan> {
    PLANS.iter()
}

/// The loops round Aeolia itself.
pub fn aeolia(world: &WorldMap) -> Vec<Route> {
    plans()
        .filter_map(|plan| {
            let traversals = world.traversals(plan.stops)?;
            let mut route = world.route(plan.id, plan.name, plan.style, &traversals, true);
            route.traversals = traversals;
            Some(route)
        })
        .collect()
}

/// One library route by id, built alone (`RouteLibrary.route(id:)` without the imported ones).
pub fn by_id(world: &WorldMap, id: &str) -> Option<Route> {
    if let Some(plan) = plans().find(|p| p.id == id) {
        let traversals = world.traversals(plan.stops)?;
        let mut route = world.route(plan.id, plan.name, plan.style, &traversals, true);
        route.traversals = traversals;
        return Some(route);
    }
    climbs(world).into_iter().find(|r| r.id == id)
}

/// Each classic climb from its bridgehead, up and back.
pub fn climbs(world: &WorldMap) -> Vec<Route> {
    world
        .islands
        .iter()
        .filter_map(|island| {
            let bridge = world.roads.iter().find(|r| r.from == island.bridgehead && r.to == island.foot_junction())?;
            let climb = world.roads.iter().find(|r| r.from == island.foot_junction() && r.to == island.top_junction())?;
            let t = vec![
                Traversal { road: bridge.id, forward: true },
                Traversal { road: climb.id, forward: true },
                Traversal { road: climb.id, forward: false },
                Traversal { road: bridge.id, forward: false },
            ];
            let mut route = world.route(&island.id, &island.climb.name, RouteStyle::Classic, &t, true);
            route.traversals = t;
            Some(route)
        })
        .collect()
}

/// Imported routes: a loop round and round, anything else out to its end and back.
pub fn imported(world: &WorldMap) -> Vec<Route> {
    world
        .islands
        .iter()
        .filter(|i| i.climb.is_imported)
        .filter_map(|island| {
            let road = world.roads.iter().find(|r| r.from == island.foot_junction() && r.to == island.top_junction())?;
            let t = if island.climb.is_loop {
                vec![Traversal { road: road.id, forward: true }]
            } else {
                vec![Traversal { road: road.id, forward: true }, Traversal { road: road.id, forward: false }]
            };
            let mut route = world.route(&island.id, &island.climb.name, imported_style(road), &t, true);
            route.traversals = t;
            Some(route)
        })
        .collect()
}

/// By climbing per kilometre: flats under 5 m, hills under 15 m, alpine above.
pub fn imported_style(road: &Road) -> RouteStyle {
    let gain = road.samples.windows(2).fold(0.0, |s, w| s + smax(0.0, w[1].elevation_m - w[0].elevation_m));
    let per_km = gain / smax(0.1, road.length_m() / 1000.0);
    if per_km < 5.0 {
        RouteStyle::Flats
    } else if per_km < 15.0 {
        RouteStyle::Hills
    } else {
        RouteStyle::Alpine
    }
}
