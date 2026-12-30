//! Roads laid by the land rather than drawn point by point: along the coast a set distance inland, or beside a river.

use crate::design::Follow;
use crate::land::AeoliaLand;
use crate::road::Junction;
use crate::road_alignment::densify;
use crate::road_builder::{resample, Pt};
use crate::shapes::Polygon;
use crate::swift::smax;

/// Corners every few hundred metres along the coast or river between two junctions, metres.
pub fn followed(follow: &Follow, a: &Junction, b: &Junction, land: &AeoliaLand) -> Vec<Pt> {
    let line: Vec<Pt> = if let Some(inland) = follow.coast {
        let pts: Vec<Pt> = land.coast.shape.points.iter().map(|q| (q.x, q.y)).collect();
        offset(&pts, inland, true, Some(&land.coast.shape))
    } else if let Some(water) = follow.river.as_ref().and_then(|name| land.waters.iter().find(|w| &w.name == name)) {
        let pts: Vec<Pt> = water.line.points.iter().map(|q| (q.x, q.y)).collect();
        offset(&densify(&pts, 100.0), follow.offset.unwrap_or(100.0), false, None)
    } else {
        return vec![];
    };
    let closed = follow.coast.is_some();
    let nearest = |j: &Junction| {
        let mut best = 0;
        for i in 1..line.len() {
            if (line[i].0 - j.x).hypot(line[i].1 - j.y) < (line[best].0 - j.x).hypot(line[best].1 - j.y) {
                best = i;
            }
        }
        best
    };
    let (i, k, n) = (nearest(a), nearest(b), line.len());
    let run: Vec<Pt> = if closed {
        let ahead = (k + n - i) % n;
        if ahead <= n / 2 {
            (0..=ahead).map(|s| line[(i + s) % n]).collect()
        } else {
            (0..=(n - ahead)).map(|s| line[(i + n - s) % n]).collect()
        }
    } else if i <= k {
        line[i..=k].to_vec()
    } else {
        line[k..=i].iter().rev().copied().collect()
    };
    let thinned = resample(&run, 250.0);
    if thinned.len() <= 3 {
        return vec![];
    }
    thinned[1..thinned.len() - 1].to_vec()
}

/// The line moved `distance` metres to its right (inland for the coast, whichever way the polygon winds).
pub fn offset(points: &[Pt], distance: f64, closed: bool, inward: Option<&Polygon>) -> Vec<Pt> {
    let n = points.len();
    let mut sign = 1.0;
    if let Some(inward) = inward {
        let (a, b) = (points[0], points[1 % n]);
        let (mx, my) = ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0);
        let l = smax(1e-9, (b.0 - a.0).hypot(b.1 - a.1));
        let (rx, ry) = ((b.1 - a.1) / l, -(b.0 - a.0) / l);
        sign = if inward.signed_distance(mx + rx * 50.0, my + ry * 50.0).0 > inward.signed_distance(mx - rx * 50.0, my - ry * 50.0).0 {
            1.0
        } else {
            -1.0
        };
    }
    (0..n)
        .map(|i| {
            let pp = points[if closed { (i + n - 1) % n } else { i.saturating_sub(1) }];
            let q = points[if closed { (i + 1) % n } else { (n - 1).min(i + 1) }];
            let l = smax(1e-9, (q.0 - pp.0).hypot(q.1 - pp.1));
            (points[i].0 + (q.1 - pp.1) / l * distance * sign, points[i].1 - (q.0 - pp.0) / l * distance * sign)
        })
        .collect()
}
