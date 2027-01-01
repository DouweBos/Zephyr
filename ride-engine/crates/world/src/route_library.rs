//! Zephyr Ride's named routes: loops through Aeolia's junctions (some through Summit Isle's gates), the classic climbs
//! from their feet round through their gates, and imported routes (ZephyrKit `RouteLibrary`, `ClimbRoutes`,
//! `ImportedRoutes`).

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
    // Newland Polder, the west's one reclaimed piece: straight dykes and a boulevard for steady power, packs and points.
    Plan { id: "newland-ring", name: "Newland Ring", style: F, stops: &["sea-sluice", "newland", "westgate", "hook-sluice", "south-cross", "marsh-gate", "sea-sluice"] },
    Plan {
        id: "outer-dyke",
        name: "Outer Dyke",
        style: F,
        stops: &["sea-sluice", "newland", "south-cross", "hook-sluice", "west-hook", "westgate", "newland", "sea-sluice"],
    },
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
    Plan { id: "polder-classic", name: "Polder Classic", style: C, stops: &["polder-cross", "kalkhoven", "hawthorn", "bergrade", "market", "saltpans", "sea-sluice", "polder-cross"] },
    // The north-west: the Old Isle's cliff tops, out along North Hook's causeway and once round Tern Isle, home over Isle Hill past Isle Mere.
    Plan {
        id: "tern-isle",
        name: "Tern Isle",
        style: C,
        stops: &["dyke-gate", "north-dyke", "north-hook", "tern-isle", "tern-isle", "north-hook", "isleby", "dyke-gate"],
    },
    Plan { id: "beech-hills", name: "Hedgerow Hills", style: H, stops: &["hawthorn", "windmill-corner", "north-bay", "beacon", "hawthorn"] },
    Plan { id: "ridgeway", name: "Ridgeway", style: H, stops: &["market", "bergrade", "hawthorn", "beacon", "mere-end", "market"] },
    Plan { id: "valley-circuit", name: "Valley Circuit", style: H, stops: &["havenmouth", "market", "mere-end", "ridge-foot", "beacon", "hawthorn", "bergrade", "market", "havenmouth"] },
    // Heuvelland: out of Bergrade up its wall, down the Keienberg's cobbles, up the Mergelweg's slabs and down the Kalkberg home.
    Plan { id: "bergrade-loop", name: "Bergrade Loop", style: H, stops: &["bergrade", "mergelrode", "oversloot", "kalkhoven", "hawthorn", "bergrade"] },
    // Heuvelland's classic: the Kalkberg twice, the Dassenberg, the Keienberg and Cobbler's Wall, finishing up the Bergrade Wall.
    Plan {
        id: "heuvelland-classic",
        name: "Heuvelland Classic",
        style: H,
        stops: &[
            "mergelrode", "bergrade", "hawthorn", "kalkhoven", "polder-cross", "windmill-corner", "heuvelrade", "kalkhoven", "oversloot", "mergelrode",
            "bergrade", "hawthorn", "kalkhoven", "heuvelrade", "windmill-corner", "polder-cross", "kalkhoven", "hawthorn", "bergrade", "mergelrode",
        ],
    },
    Plan { id: "pinewood-gravel", name: "Pinewood Gravel", style: H, stops: &["mere-end", "ridge-foot", "east-cross", "market", "mere-end"] },
    Plan { id: "beacon-loop", name: "Beacon Loop", style: H, stops: &["mere-end", "beacon", "ridge-foot", "mere-end"] },
    Plan { id: "chapel-circuit", name: "Chapel Circuit", style: H, stops: &["market", "chapel-hill", "vintners-cross", "east-cross", "market"] },
    Plan { id: "vineyard-lanes", name: "Vineyard Lanes", style: H, stops: &["market", "chapel-hill", "vintners-cross", "lighthouse", "quay", "havenmouth", "market"] },
    Plan {
        id: "three-walls",
        name: "Three Walls",
        style: H,
        stops: &[
            "polder-cross", "kalkhoven", "hawthorn", "bergrade", "market", "chapel-hill", "fort-hill", "havenmouth", "quay", "fort-hill", "havenmouth", "saltpans", "sea-sluice",
            "polder-cross",
        ],
    },
    // The Old Isle: moraine hills above the polders, over Isle Hill to North Hook and home through the dunes and the heath.
    Plan { id: "old-isle", name: "Old Isle", style: H, stops: &["newland", "isleby", "north-hook", "seal-bay", "westholt", "westgate", "newland"] },
    Plan {
        id: "isle-circuit",
        name: "Isle Circuit",
        style: H,
        stops: &[
            "newland", "sea-sluice", "dyke-gate", "polder-cross", "windmill-corner", "north-dyke", "isleby", "north-hook", "seal-bay", "westholt",
            "westgate", "newland",
        ],
    },
    // Gull Head: round the Cove from West Hook's harbour up the headland's hairpins to the light, down to Seal Bay.
    Plan { id: "gull-head", name: "Gull Head", style: H, stops: &["westgate", "west-hook", "gull-head", "seal-bay", "westholt", "westgate"] },
    Plan { id: "col-du-vent", name: "Col du Vent", style: A, stops: &["mere-end", "ridge-foot", "col", "north-bay", "beacon", "mere-end"] },
    Plan { id: "high-passes", name: "High Passes", style: A, stops: &["ridge-foot", "col", "east-bay", "east-cross", "ridge-foot"] },
    Plan { id: "the-long-road", name: "The Long Road", style: A, stops: &["north-bay", "col", "ridge-foot", "beacon", "north-bay"] },
    Plan {
        id: "island-tour",
        name: "Island Tour",
        style: A,
        stops: &["havenmouth", "saltpans", "sea-sluice", "dyke-gate", "north-dyke", "north-bay", "col", "east-bay", "east-cross", "lighthouse", "quay", "havenmouth"],
    },
    // West and back: the marsh dykes, the Cove, Gull Head, the dunes, the Old Isle's cliffs, Beacon Hill, the Ridgeway and the Chapel Wall.
    Plan {
        id: "grand-tour",
        name: "Grand Tour",
        style: H,
        stops: &[
            "havenmouth", "saltpans", "marsh-gate", "south-cross", "hook-sluice", "west-hook", "gull-head", "seal-bay", "north-hook", "north-dyke",
            "north-bay", "beacon", "hawthorn", "bergrade", "market", "chapel-hill", "fort-hill", "havenmouth",
        ],
    },
    Plan {
        id: "tour-of-aeolia",
        name: "Tour of Aeolia",
        style: A,
        stops: &[
            "havenmouth", "saltpans", "sea-sluice", "dyke-gate", "north-dyke", "windmill-corner", "hawthorn", "bergrade", "market", "chapel-hill", "vintners-cross",
            "east-cross", "ridge-foot", "col", "north-bay", "beacon", "mere-end", "market", "havenmouth",
        ],
    },
    // Down the Vale to Havenmouth, over the Summit Bridge and through the Alpe's gate, up the hairpins and home.
    Plan {
        id: "market-to-the-alpe",
        name: "Market to the Alpe",
        style: A,
        stops: &[
            "market", "havenmouth", "quay", "summit-isle", "gate-plaza", "gate-alpe-dhuez", "alpe-dhuez-foot", "alpe-dhuez-top", "alpe-dhuez-summit-gate",
            "gate-alpe-dhuez", "gate-plaza", "summit-isle", "quay", "fort-hill", "havenmouth", "market",
        ],
    },
];

pub fn plans() -> impl Iterator<Item = &'static Plan> {
    PLANS.iter()
}

impl Plan {
    /// Whether it rides through Summit Isle's gates, so only a design with the hub has it.
    pub fn through_gates(&self) -> bool {
        self.stops.iter().any(|s| s.starts_with("gate-"))
    }
}

/// The plans a world has the roads for: those through the gates only with a hub.
pub fn plans_with(has_hub: bool) -> impl Iterator<Item = &'static Plan> {
    plans().filter(move |p| has_hub || !p.through_gates())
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

/// A route as the level's `routes.json` holds it: its stops through the road graph.
#[derive(Clone, Debug, PartialEq)]
pub struct Entry {
    pub id: String,
    pub name: String,
    pub style: RouteStyle,
    pub stops: Vec<String>,
}

/// The library as written: Aeolia's loops by their stops, then the classic climbs by their islands.
pub fn entries(world: &WorldMap) -> Vec<Entry> {
    let loops = plans_with(!world.portals.is_empty()).map(|p| Entry { id: p.id.into(), name: p.name.into(), style: p.style, stops: p.stops.iter().map(|s| s.to_string()).collect() });
    let climbs = world.islands.iter().filter(|i| !i.climb.is_imported).map(|i| Entry {
        id: i.id.clone(),
        name: i.climb.name.clone(),
        style: RouteStyle::Classic,
        stops: vec![i.id.clone()],
    });
    loops.chain(climbs).collect()
}

/// One route of a written library by id: a loop from the roads between its stops, a classic climb from its island.
pub fn from_entry(world: &WorldMap, entry: &Entry) -> Option<Route> {
    if entry.style == RouteStyle::Classic && entry.stops.len() == 1 && world.islands.iter().any(|i| i.id == entry.stops[0]) {
        return climb_by_id(world, &entry.stops[0]).map(|mut r| {
            r.id = entry.id.clone();
            r.name = entry.name.clone();
            r
        });
    }
    let stops: Vec<&str> = entry.stops.iter().map(String::as_str).collect();
    let traversals = world.traversals(&stops)?;
    let mut route = world.route(&entry.id, &entry.name, entry.style, &traversals, true);
    route.traversals = traversals;
    Some(route)
}

/// A route's id ridden the other way round: the world's riders ride some loops backwards, so you meet them head on.
pub const REVERSE: &str = ":reverse";

/// `route` the other way round, its roads in the opposite order and direction, as `<id>:reverse`.
pub fn reversed(world: &WorldMap, route: &Route) -> Route {
    let t: Vec<Traversal> = route.traversals.iter().rev().map(|t| Traversal { road: t.road, forward: !t.forward }).collect();
    let mut back = world.route(&format!("{}{REVERSE}", route.id), &route.name, route.style, &t, route.is_loop);
    back.traversals = t;
    back
}

/// One library route by id, built alone (`RouteLibrary.route(id:)` without the imported ones); `<id>:reverse` the
/// other way round.
pub fn by_id(world: &WorldMap, id: &str) -> Option<Route> {
    if let Some(forward) = id.strip_suffix(REVERSE) {
        return by_id(world, forward).map(|r| reversed(world, &r));
    }
    if let Some(plan) = plans().find(|p| p.id == id) {
        let traversals = world.traversals(plan.stops)?;
        let mut route = world.route(plan.id, plan.name, plan.style, &traversals, true);
        route.traversals = traversals;
        return Some(route);
    }
    climb_by_id(world, id)
}

/// Each classic climb, from its foot round through its gates, or from its bridgehead up and back.
pub fn climbs(world: &WorldMap) -> Vec<Route> {
    world.islands.iter().filter(|i| !i.climb.is_imported).filter_map(|island| climb(world, island)).collect()
}

/// One island's classic climb: from its foot up through the return gate, round its lane on Summit Isle's plaza and
/// back through its gate, a loop of hill repeats; bridged, from its bridgehead up and back.
fn climb(world: &WorldMap, island: &crate::climb_island::ClimbIsland) -> Option<Route> {
    let gate = crate::hub::gate(&island.id);
    if let Some(lane) = world.roads.iter().find(|r| r.to == gate) {
        let (foot, top, summit) = (island.foot_junction(), island.top_junction(), crate::hub::summit_gate(&island.id));
        let stops = [foot.as_str(), top.as_str(), summit.as_str(), gate.as_str(), lane.from.as_str(), gate.as_str(), foot.as_str()];
        let t = world.traversals(&stops)?;
        let mut route = world.route(&island.id, &island.climb.name, RouteStyle::Classic, &t, true);
        route.traversals = t;
        return Some(route);
    }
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
}

/// The classic climb whose route id is `id`, built alone.
fn climb_by_id(world: &WorldMap, id: &str) -> Option<Route> {
    world.islands.iter().filter(|i| i.id == id).find_map(|island| climb(world, island))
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
