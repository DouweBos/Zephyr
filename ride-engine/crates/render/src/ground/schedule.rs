//! Which ground-cover chunks to build, rebuild and drop as the camera moves. A chunk stays drawn until its rebuild
//! replaces it, so finer ground arriving or the camera coming near never blinks it out.

use std::collections::HashMap;

use glam::Vec2;

use super::{big, far, props, CARD_RADIUS, CHUNK};

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub(super) enum Layer {
    Cards,
    Big,
    Far,
    Farm,
}

impl Layer {
    pub const ALL: [Layer; 4] = [Layer::Cards, Layer::Big, Layer::Far, Layer::Farm];

    pub fn size(self) -> f32 {
        match self {
            Layer::Cards => CHUNK,
            Layer::Big => big::BIG_CHUNK,
            Layer::Far | Layer::Farm => far::FAR_CHUNK,
        }
    }

    pub fn radius(self) -> f32 {
        match self {
            Layer::Cards => CARD_RADIUS,
            Layer::Big => big::BIG_RADIUS,
            Layer::Far => far::FAR_RADIUS,
            Layer::Farm => props::FARM_RADIUS,
        }
    }

    /// Within this a chunk carries its near-only detail (hedges, tree lines).
    pub fn detail_radius(self) -> f32 {
        match self {
            Layer::Big => big::HEDGE_RADIUS,
            Layer::Far => far::TREE_LINE_RADIUS,
            Layer::Cards | Layer::Farm => f32::INFINITY,
        }
    }
}

pub(super) type ChunkId = (Layer, i32, i32);

pub(super) fn chunk_distance(at: Vec2, x: i32, z: i32, size: f32) -> f32 {
    Vec2::new((x as f32 + 0.5) * size, (z as f32 + 0.5) * size).distance(at)
}

#[derive(Clone, Copy, Debug)]
struct Built {
    /// Built before all its level 0 ground was in.
    coarse: bool,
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
}

impl Default for Schedule {
    fn default() -> Self {
        Self { built: HashMap::new(), queue: Vec::new(), centre: Vec2::splat(f32::INFINITY), also: None, revision: 0 }
    }
}

impl Schedule {
    pub fn is_empty(&self) -> bool {
        self.built.is_empty()
    }

    /// Follows the camera at `at`, and `also` a gate's far side, over ground at `revision`; returns the chunks out
    /// of reach of both, to drop.
    pub fn update(&mut self, at: Vec2, also: Option<Vec2>, revision: u64) -> Vec<ChunkId> {
        let moved = |a: Option<Vec2>, b: Option<Vec2>| match (a, b) {
            (Some(a), Some(b)) => a.distance(b) >= CHUNK,
            (a, b) => a.is_some() != b.is_some(),
        };
        let mut follow = at.distance(self.centre) >= CHUNK || moved(also, self.also);
        if revision != self.revision {
            self.revision = revision;
            for b in self.built.values_mut().filter(|b| b.coarse) {
                b.stale = true;
            }
            follow = true;
        }
        if !follow {
            return Vec::new();
        }
        self.centre = at;
        self.also = also;
        let near = |c: Vec2, (l, x, z): ChunkId| chunk_distance(c, x, z, l.size()) <= l.radius() + l.size();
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
                let reach = (layer.radius() / size).ceil() as i32;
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
        let near = |c: Vec2| chunk_distance(c, x, z, l.size()) < l.detail_radius() + CHUNK;
        near(self.centre) || self.also.is_some_and(near)
    }

    /// The next chunk to build, nearest first.
    pub fn next(&mut self) -> Option<ChunkId> {
        (!self.queue.is_empty()).then(|| self.queue.remove(0))
    }

    /// `id` was built, on coarse ground or not, with its detail or not.
    pub fn built(&mut self, id: ChunkId, coarse: bool, detailed: bool) {
        self.built.insert(id, Built { coarse, detailed, stale: false });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn build_all(s: &mut Schedule, coarse: impl Fn(ChunkId) -> bool) -> Vec<ChunkId> {
        let mut out = vec![];
        while let Some(id) = s.next() {
            let detailed = s.detailed(id);
            s.built(id, coarse(id), detailed);
            out.push(id);
        }
        out
    }

    #[test]
    fn finer_ground_rebuilds_coarse_chunks_without_dropping_them() {
        let mut s = Schedule::default();
        assert!(s.update(Vec2::ZERO, None, 1).is_empty());
        let first = build_all(&mut s, |(_, x, _)| x > 2);
        assert!(first.iter().any(|&(_, x, _)| x > 2));
        // A level 0 tile comes in: nothing goes, the coarse chunks are queued again, and only they.
        assert!(s.update(Vec2::ZERO, None, 2).is_empty(), "nothing is dropped for finer ground");
        let again = build_all(&mut s, |_| false);
        assert!(!again.is_empty() && again.iter().all(|&(_, x, _)| x > 2), "{again:?}");
        assert!(s.update(Vec2::ZERO, None, 3).is_empty());
        assert!(s.next().is_none(), "fine chunks aren't built again");
    }

    #[test]
    fn a_gates_far_side_is_built_before_the_cut_so_the_cut_builds_nothing() {
        let mut s = Schedule::default();
        let far = Vec2::new(30_000.0, -12_000.0);
        s.update(Vec2::ZERO, Some(far), 1);
        let built = build_all(&mut s, |_| false);
        let first_far = built.iter().position(|&(l, x, z)| chunk_distance(far, x, z, l.size()) < 1000.0).expect("far chunks");
        assert!(built[..first_far].iter().all(|&(l, x, z)| chunk_distance(Vec2::ZERO, x, z, l.size()) < 5000.0), "the camera's own first");
        // Through the gate: the camera's old chunks go, and nothing is left to build.
        let gone = s.update(far, Some(far), 1);
        assert!(!gone.is_empty());
        assert!(s.next().is_none(), "the far side was built already");
    }

    #[test]
    fn hedges_and_tree_lines_come_in_before_the_chunk_is_near() {
        let mut s = Schedule::default();
        s.update(Vec2::ZERO, None, 1);
        build_all(&mut s, |_| false);
        let ahead = (Layer::Big, 7, 0);
        let edge = chunk_distance(Vec2::ZERO, ahead.1, ahead.2, Layer::Big.size());
        assert!(edge > big::HEDGE_RADIUS && edge <= big::BIG_RADIUS + Layer::Big.size(), "{edge}");
        // Riding towards it, 16 m at a time: it's rebuilt with its hedges once inside their radius.
        let mut rebuilt_at = None;
        for k in 1..20 {
            let at = Vec2::new(k as f32 * CHUNK, 0.0);
            s.update(at, None, 1);
            if build_all(&mut s, |_| false).contains(&ahead) && rebuilt_at.is_none() {
                rebuilt_at = Some(chunk_distance(at, ahead.1, ahead.2, Layer::Big.size()));
            }
        }
        let d = rebuilt_at.expect("rebuilt with its hedges");
        // Big chunks are drawn from BIG_FADE + a chunk in: never without their hedges.
        assert!(d >= big::HEDGE_RADIUS && d > big::BIG_FADE + Layer::Big.size(), "rebuilt at {d} m");
    }
}
