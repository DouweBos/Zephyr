//! Which ground-cover chunks to build, rebuild and drop as the camera moves. A chunk stays drawn until its rebuild
//! replaces it, so finer ground arriving or the camera coming near never blinks it out.

use std::collections::HashMap;

use glam::Vec2;

use super::{big, far, props, CARD_RADIUS, CHUNK};

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub(super) enum Layer {
    Cards,
    Big,
    Vines,
    Far,
    Farm,
}

impl Layer {
    pub const ALL: [Layer; 5] = [Layer::Cards, Layer::Big, Layer::Vines, Layer::Far, Layer::Farm];

    pub fn size(self) -> f32 {
        match self {
            Layer::Cards => CHUNK,
            Layer::Big => big::BIG_CHUNK,
            Layer::Vines => big::VINE_CHUNK,
            Layer::Far | Layer::Farm => far::FAR_CHUNK,
        }
    }

    pub fn radius(self) -> f32 {
        match self {
            Layer::Cards => CARD_RADIUS,
            Layer::Big => big::BIG_RADIUS,
            Layer::Vines => big::VINE_RADIUS,
            Layer::Far => far::FAR_RADIUS,
            Layer::Farm => props::FARM_RADIUS,
        }
    }

    /// Within this a chunk carries its near-only detail (hedges, tree lines).
    pub fn detail_radius(self) -> f32 {
        match self {
            Layer::Far => far::TREE_LINE_RADIUS,
            Layer::Cards | Layer::Big | Layer::Vines | Layer::Farm => f32::INFINITY,
        }
    }
}

pub(super) type ChunkId = (Layer, i32, i32);

pub(super) fn chunk_distance(at: Vec2, x: i32, z: i32, size: f32) -> f32 {
    Vec2::new((x as f32 + 0.5) * size, (z as f32 + 0.5) * size).distance(at)
}

#[derive(Clone, Copy, Debug)]
struct Built {
    /// The ground it was built on (`Ground::grade`): 0 on level 0's all over.
    grade: u8,
    /// Built with its near-only detail.
    detailed: bool,
    /// Finer ground has come in since: due a rebuild.
    stale: bool,
}

#[derive(Debug)]
pub(super) struct Schedule {
    built: HashMap<ChunkId, Built>,
    queue: Vec<ChunkId>,
    centre: Vec2,
    /// The far side of a gate the camera nears, whose chunks build after the camera's own, ready for the cut.
    also: Option<Vec2>,
    revision: u64,
    /// The draw distance's share of full (ride_core's `DrawDistance`): every layer but the grass reaches this far.
    scale: f32,
}

impl Default for Schedule {
    fn default() -> Self {
        Self { built: HashMap::new(), queue: Vec::new(), centre: Vec2::splat(f32::INFINITY), also: None, revision: 0, scale: 1.0 }
    }
}

impl Schedule {
    pub fn scale(&self) -> f32 {
        self.scale
    }

    /// A new draw distance: the next update follows at once, and chunks built for the old one are rebuilt (drawn as
    /// they were meanwhile) so their grow-in matches the new range.
    pub fn set_scale(&mut self, scale: f32) {
        if scale == self.scale {
            return;
        }
        self.scale = scale;
        self.centre = Vec2::splat(f32::INFINITY);
        self.built.values_mut().for_each(|b| b.stale = true);
    }

    /// Where `layer`'s placements have grown out at this draw distance: their grow-in band (the last fifth) scales
    /// with it, so they still grow in at a shorter range rather than pop.
    pub fn gone(&self, layer: Layer) -> f32 {
        self.scale
            * match layer {
                Layer::Big => big::BIG_GONE,
                Layer::Vines => big::VINE_GONE,
                Layer::Farm => props::FARM_RADIUS,
                Layer::Far | Layer::Cards => far::FAR_RADIUS,
            }
    }

    pub fn is_empty(&self) -> bool {
        self.built.is_empty()
    }

    /// Follows the camera at `at`, and `also` a gate's far side, over ground at `revision` whose `grade` a chunk's
    /// ground is at; returns the chunks out of reach of both, to drop. A chunk is built again only once finer ground
    /// than it was built on is in under it.
    pub fn update(&mut self, at: Vec2, also: Option<Vec2>, revision: u64, grade: impl Fn(ChunkId) -> u8) -> Vec<ChunkId> {
        let moved = |a: Option<Vec2>, b: Option<Vec2>| match (a, b) {
            (Some(a), Some(b)) => a.distance(b) >= CHUNK,
            (a, b) => a.is_some() != b.is_some(),
        };
        let mut follow = at.distance(self.centre) >= CHUNK || moved(also, self.also);
        if revision != self.revision {
            self.revision = revision;
            for (&id, b) in self.built.iter_mut().filter(|(_, b)| b.grade > 0) {
                b.stale |= grade(id) < b.grade;
            }
            follow = true;
        }
        if !follow {
            return Vec::new();
        }
        self.centre = at;
        self.also = also;
        let scale = self.scale;
        let radius = move |l: Layer| if l == Layer::Cards { l.radius() } else { l.radius() * scale };
        let near = |c: Vec2, (l, x, z): ChunkId| chunk_distance(c, x, z, l.size()) <= radius(l) + l.size();
        let wanted = |id: ChunkId| near(at, id) || also.is_some_and(|c| near(c, id));
        let gone: Vec<ChunkId> = self.built.keys().copied().filter(|&id| !wanted(id)).collect();
        for id in &gone {
            self.built.remove(id);
        }
        self.queue.clear();
        let mut seen = std::collections::HashSet::new();
        // The camera's own chunks nearest first, then the far side's.
        for centre in std::iter::once(at).chain(also) {
            let mut queued = vec![];
            for layer in Layer::ALL {
                let size = layer.size();
                let (hx, hz) = ((centre.x / size).floor() as i32, (centre.y / size).floor() as i32);
                let reach = (radius(layer) / size).ceil() as i32;
                for dz in -reach..=reach {
                    for dx in -reach..=reach {
                        let id = (layer, hx + dx, hz + dz);
                        if near(centre, id) && self.due(id) && seen.insert(id) {
                            queued.push(id);
                        }
                    }
                }
            }
            queued.sort_by(|a, b| chunk_distance(centre, a.1, a.2, a.0.size()).total_cmp(&chunk_distance(centre, b.1, b.2, b.0.size())));
            self.queue.extend(queued);
        }
        gone
    }

    fn due(&self, id: ChunkId) -> bool {
        match self.built.get(&id) {
            None => true,
            Some(b) => b.stale || (!b.detailed && self.detailed(id)),
        }
    }

    /// Whether `id` built now gets its near-only detail: a chunk's move further in before the next follow counted, so
    /// it's rebuilt with it before it comes inside the radius.
    pub fn detailed(&self, (l, x, z): ChunkId) -> bool {
        let near = |c: Vec2| chunk_distance(c, x, z, l.size()) < l.detail_radius() * self.scale + CHUNK;
        near(self.centre) || self.also.is_some_and(near)
    }

    /// The next chunk to build, nearest first.
    pub fn next(&mut self) -> Option<ChunkId> {
        (!self.queue.is_empty()).then(|| self.queue.remove(0))
    }

    /// `id` was built, on ground of `grade`, with its detail or not.
    pub fn built(&mut self, id: ChunkId, grade: u8, detailed: bool) {
        self.built.insert(id, Built { grade, detailed, stale: false });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn build_all(s: &mut Schedule, grade: impl Fn(ChunkId) -> u8) -> Vec<ChunkId> {
        let mut out = vec![];
        while let Some(id) = s.next() {
            let detailed = s.detailed(id);
            s.built(id, grade(id), detailed);
            out.push(id);
        }
        out
    }

    const FINE: fn(ChunkId) -> u8 = |_| 0;

    #[test]
    fn a_shorter_draw_distance_drops_the_far_chunks_and_rebuilds_the_rest() {
        let mut s = Schedule::default();
        s.update(Vec2::ZERO, None, 1, FINE);
        let full = build_all(&mut s, FINE);
        let far = |ids: &[ChunkId], l: Layer| ids.iter().filter(|id| id.0 == l).map(|&(l, x, z)| chunk_distance(Vec2::ZERO, x, z, l.size())).fold(0.0, f32::max);
        let full_gone = s.gone(Layer::Big);
        s.set_scale(0.6);
        assert!((s.gone(Layer::Big) - full_gone * 0.6).abs() < 1e-3, "the grow-in band shortens with the range");
        let gone = s.update(Vec2::ZERO, None, 1, FINE);
        assert!(!gone.is_empty() && gone.iter().all(|id| id.0 != Layer::Cards), "the grass keeps its own radius");
        let rebuilt = build_all(&mut s, FINE);
        for layer in [Layer::Big, Layer::Far, Layer::Farm] {
            assert!(far(&rebuilt, layer) <= layer.radius() * 0.6 + layer.size(), "{layer:?} out to {}", far(&rebuilt, layer));
            assert!(far(&rebuilt, layer) < far(&full, layer));
        }
        // What stays is rebuilt for the new grow-in and what's beyond goes, bar a few corner chunks outside the queue's grid.
        assert!(rebuilt.len() + gone.len() >= full.len() * 97 / 100, "{} + {} of {}", rebuilt.len(), gone.len(), full.len());
        s.set_scale(0.6);
        assert!(s.update(Vec2::ZERO, None, 1, FINE).is_empty() && s.next().is_none(), "the same scale changes nothing");
    }

    #[test]
    fn finer_ground_rebuilds_coarse_chunks_without_dropping_them() {
        let mut s = Schedule::default();
        let before = |(_, x, _): ChunkId| if x > 2 { 1 } else { 0 };
        assert!(s.update(Vec2::ZERO, None, 1, before).is_empty());
        let first = build_all(&mut s, before);
        assert!(first.iter().any(|&(_, x, _)| x > 2));
        // A tile comes in that refines nothing under them: nothing is built again.
        assert!(s.update(Vec2::ZERO, None, 2, before).is_empty());
        assert!(s.next().is_none(), "coarse chunks wait for finer ground under them");
        // A level 0 tile comes in under some: nothing goes, those are queued again, and only they.
        let after = |(_, x, _): ChunkId| if x > 4 { 1 } else { 0 };
        assert!(s.update(Vec2::ZERO, None, 3, after).is_empty(), "nothing is dropped for finer ground");
        let again = build_all(&mut s, after);
        assert!(!again.is_empty() && again.iter().all(|&(_, x, _)| x > 2 && x <= 4), "{again:?}");
        assert!(s.update(Vec2::ZERO, None, 4, after).is_empty());
        assert!(s.next().is_none(), "chunks on the finest ground there is aren't built again");
    }

    #[test]
    fn a_gates_far_side_is_built_before_the_cut_so_the_cut_builds_nothing() {
        let mut s = Schedule::default();
        let far = Vec2::new(30_000.0, -12_000.0);
        s.update(Vec2::ZERO, Some(far), 1, FINE);
        let built = build_all(&mut s, FINE);
        let first_far = built.iter().position(|&(l, x, z)| chunk_distance(far, x, z, l.size()) < 1000.0).expect("far chunks");
        assert!(built[..first_far].iter().all(|&(l, x, z)| chunk_distance(Vec2::ZERO, x, z, l.size()) < 5000.0), "the camera's own first");
        // Through the gate: the camera's old chunks go, and nothing is left to build.
        let gone = s.update(far, Some(far), 1, FINE);
        assert!(!gone.is_empty());
        assert!(s.next().is_none(), "the far side was built already");
    }

    #[test]
    fn tree_lines_come_in_before_the_chunk_is_near() {
        let mut s = Schedule::default();
        s.update(Vec2::ZERO, None, 1, FINE);
        build_all(&mut s, FINE);
        let ahead = (Layer::Far, 9, 0);
        let edge = chunk_distance(Vec2::ZERO, ahead.1, ahead.2, Layer::Far.size());
        assert!(edge > far::TREE_LINE_RADIUS + CHUNK && edge <= far::FAR_RADIUS + Layer::Far.size(), "{edge}");
        // Riding towards it, 16 m at a time: it's rebuilt with its tree lines once inside their radius.
        let mut rebuilt_at = None;
        for k in 1..40 {
            let at = Vec2::new(k as f32 * CHUNK, 0.0);
            s.update(at, None, 1, FINE);
            if build_all(&mut s, FINE).contains(&ahead) && rebuilt_at.is_none() {
                rebuilt_at = Some(chunk_distance(at, ahead.1, ahead.2, Layer::Far.size()));
            }
        }
        let d = rebuilt_at.expect("rebuilt with its tree lines");
        // Its nearest tree is 400 m off or more when they come in.
        assert!(d >= far::TREE_LINE_RADIUS && d - Layer::Far.size() * 0.71 >= 400.0, "rebuilt at {d} m");
    }
}
