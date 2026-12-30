//! The world's riders round a hosted ride: populated once their routes are in, a thumbs-up given back.

use sim::ride::Phase;

use super::{Announcement, RideHost};

impl RideHost {
    /// The world's riders, once their routes are built (`world_riders::routes`): before the start a pacer start
    /// places you in their group; later (the routes came late, or a ride resumed) everyone rides as they are and you
    /// as you are.
    pub fn populate(&mut self, routes: std::sync::Arc<Vec<sim::route::Route>>) {
        if self.session.world.is_some() || self.session.event.is_some() {
            return;
        }
        if self.session.phase != Phase::Ready || self.resumes {
            self.session.pacer = None;
        }
        self.session.populate(routes);
        self.changed();
    }

    /// Populates the ride once the world riders' routes are in, when it wants them.
    pub(super) fn find_world_riders(&mut self) {
        if self.setup.world_riders && self.session.world.is_none()
            && let Some(routes) = crate::world_riders::ready()
        {
            self.populate(routes);
        }
    }

    /// Gives the world's rider `id` a thumbs-up back.
    pub fn thumbs_up(&mut self, id: i64) {
        let Some(name) = self.session.world.as_ref().and_then(|w| w.find(id)).map(|r| r.name.clone()) else { return };
        // The line it answers makes way for the answer.
        if self.announcer.current.as_ref().is_some_and(|c| c.rider == Some(id)) {
            self.announcer.current = None;
        }
        self.post(Announcement::thumbs_given(&name));
    }
}
