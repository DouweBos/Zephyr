//! The routes the world's riders ride (`sim::world_riders::ROUTES`), built from the world once per world, off the
//! main thread as the world streams in, and kept for every ride on it.

use std::sync::{Arc, Mutex};

use meshes::World;
use sim::route::Route;

static BUILT: Mutex<Option<(usize, Arc<Vec<Route>>)>> = Mutex::new(None);

/// The world riders' routes on `world`, built here unless they were for this world already.
pub fn routes(world: &Arc<World>) -> Arc<Vec<Route>> {
    let key = Arc::as_ptr(world) as usize;
    let mut built = BUILT.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((k, r)) = built.as_ref()
        && *k == key
    {
        return r.clone();
    }
    let routes: Arc<Vec<Route>> = Arc::new(sim::world_riders::route_ids().iter().filter_map(|id| world.route(id)).collect());
    *built = Some((key, routes.clone()));
    routes
}

/// The routes last built, if they're in and nobody is building them right now.
pub fn ready() -> Option<Arc<Vec<Route>>> {
    BUILT.try_lock().ok()?.as_ref().map(|(_, r)| r.clone())
}
