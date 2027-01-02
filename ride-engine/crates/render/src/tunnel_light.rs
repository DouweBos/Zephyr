//! Tunnels' light and culling (spec/composites/tunnels.md): the bores near the camera handed to the shaders as
//! lamp-to-lamp segments, the camera's exposure eased as it rides in and out, and the world outside cut to the view
//! through the portals while the camera is inside.

use glam::{Mat4, Vec3, Vec4};

/// Segments handed to the shaders, three vec4s each (`common.wgsl`'s `tunnel_light`).
pub const SEGMENTS: usize = 32;
/// Lamps: every 12 m, twice as close over the first 40 m in from each portal (meshes' `place::tunnels::lamps`).
pub const LAMP_SPACING_M: f32 = 12.0;
pub const ENTRANCE_ZONE_M: f32 = 40.0;
/// How far from the camera a bore is lit from inside; past it the bore is dark enough to leave to the haze.
pub const REACH_M: f32 = 600.0;
/// Within this of the camera each lamp span is its own segment; farther ones merge up to `MERGED_M`.
const NEAR_M: f32 = 70.0;
const MERGED_M: f32 = 72.0;
/// The bore's roof over the road, and its lining (world's `tunnel::CROWN_M`, `LINING_M`).
pub const CROWN_M: f32 = 6.5;
pub const LINING_M: f32 = 0.6;
/// Exposure opens over about 1.5 s riding in and closes over about 0.6 s riding out, at 60 frames a second.
pub const OPEN_S: f32 = 1.5;
pub const CLOSE_S: f32 = 0.6;
/// How far the exposure opens up deep in a bore, over the day's own.
pub const DEEP_EXPOSURE: f32 = 3.2;
/// The lamps' light, and the depth over which the daylight's sky falls away from a portal.
pub const LAMP_ENERGY: f32 = 0.4;
pub const SKY_FALLOFF_M: f32 = 30.0;

/// One tunnel as the scene knows it: its centre line on the road, portal to portal.
#[derive(Clone, Debug, Default)]
pub struct Bore {
    /// World points along the road (y its height), with metres from the tunnel's start at each.
    pub line: Vec<(Vec3, f32)>,
    pub length_m: f32,
    pub clear_half_m: f32,
    /// 0 rock (white LED), 1 masonry (sodium).
    pub style: u8,
}

impl Bore {
    /// The road point `along` metres from the start.
    pub fn at(&self, along: f32) -> Vec3 {
        let k = self.line.partition_point(|p| p.1 < along).clamp(1, self.line.len().max(2) - 1);
        let (a, b) = (self.line[k - 1], self.line[k]);
        a.0.lerp(b.0, ((along - a.1) / (b.1 - a.1).max(1e-4)).clamp(0.0, 1.0))
    }

    /// Metres in from the nearer portal.
    pub fn depth(&self, along: f32) -> f32 {
        along.min(self.length_m - along)
    }

    /// Where the lamps hang, in metres from the start (meshes' `place::tunnels::lamps`).
    pub fn lamps(&self) -> Vec<f32> {
        let mut out = vec![];
        let mut m = 2.0;
        while m < self.length_m - 2.0 {
            out.push(m);
            m += if self.depth(m) < ENTRANCE_ZONE_M { LAMP_SPACING_M / 2.0 } else { LAMP_SPACING_M };
        }
        out
    }

    /// Where a world point falls in the bore: metres along and whether it's under the roof, between the walls.
    pub fn find(&self, p: Vec3, margin: f32) -> Option<f32> {
        let mut best: Option<(f32, f32)> = None;
        for w in self.line.windows(2) {
            let (a, b) = (w[0].0, w[1].0);
            let d = (b - a) * Vec3::new(1.0, 0.0, 1.0);
            let t = ((p - a) * Vec3::new(1.0, 0.0, 1.0)).dot(d) / d.length_squared().max(1e-6);
            if !(-0.01..=1.01).contains(&t) {
                continue;
            }
            let on = a.lerp(b, t.clamp(0.0, 1.0));
            let off = ((p - on) * Vec3::new(1.0, 0.0, 1.0)).length();
            let up = p.y - on.y;
            if off < self.clear_half_m + margin && up > -1.5 && up < CROWN_M + LINING_M + margin && best.is_none_or(|b| off < b.0) {
                best = Some((off, w[0].1 + (w[1].1 - w[0].1) * t.clamp(0.0, 1.0)));
            }
        }
        best.map(|b| b.1)
    }
}

/// What a frame hands the shaders: the segments' header (count, lamp energy) and the segments.
pub struct Gathered {
    pub header: [f32; 4],
    pub segments: [[f32; 4]; SEGMENTS * 3],
}

/// Whether any bore lies within `REACH_M` of `eye`: far from every tunnel a frame does no tunnel work at all.
pub fn near(bores: &[Bore], eye: Vec3) -> bool {
    bores.iter().any(|b| b.line.windows(2).any(|w| point_to_segment(eye, w[0].0, w[1].0) < REACH_M))
}

impl Gathered {
    /// No bore in reach: the shaders' tunnel light loops over nothing.
    pub const NONE: Gathered = Gathered { header: [0.0; 4], segments: [[0.0; 4]; SEGMENTS * 3] };
}

/// The bores' lamp-to-lamp spans nearest `eye`, merged farther off, at most `SEGMENTS`.
pub fn gather(bores: &[Bore], eye: Vec3) -> Gathered {
    let mut spans: Vec<(f32, [[f32; 4]; 3])> = vec![];
    for b in bores.iter().filter(|b| b.line.len() >= 2) {
        let mut stops = vec![0.0];
        stops.extend(b.lamps());
        stops.push(b.length_m);
        let mut k = 0;
        while k + 1 < stops.len() {
            let from = stops[k];
            let mut to = stops[k + 1];
            let mut lamps = 1.0;
            let near = |m: f32| b.at(m).distance(eye) < NEAR_M;
            // Far off, even spans merge; the first and last (a portal to its lamp) never do.
            while !near(from) && k + 2 < stops.len() - 1 && k > 0 && stops[k + 2] - from <= MERGED_M && !near(stops[k + 2])
                && ((stops[k + 2] - stops[k + 1]) - (stops[k + 1] - stops[k])).abs() < 0.01
            {
                k += 1;
                to = stops[k + 1];
                lamps += 1.0;
            }
            let (pa, pb) = (b.at(from), b.at(to));
            let distance = point_to_segment(eye, pa, pb);
            if distance < REACH_M {
                let seg = [
                    pa.extend(b.depth(from)).to_array(),
                    pb.extend(b.depth(to)).to_array(),
                    [b.clear_half_m, b.style as f32, lamps, if from == 0.0 { 1.0 } else if to >= b.length_m { 2.0 } else { 0.0 }],
                ];
                spans.push((distance, seg));
            }
            k += 1;
        }
    }
    spans.sort_by(|a, b| a.0.total_cmp(&b.0));
    let mut segments = [[0.0; 4]; SEGMENTS * 3];
    let count = spans.len().min(SEGMENTS);
    for (i, (_, s)) in spans.iter().take(count).enumerate() {
        segments[i * 3..i * 3 + 3].copy_from_slice(s);
    }
    Gathered { header: [count as f32, if count > 0 { LAMP_ENERGY } else { 0.0 }, 0.0, 0.0], segments }
}

fn point_to_segment(p: Vec3, a: Vec3, b: Vec3) -> f32 {
    let d = b - a;
    let t = ((p - a).dot(d) / d.length_squared().max(1e-6)).clamp(0.0, 1.0);
    p.distance(a + d * t)
}

/// How much of the day's light reaches `depth` metres into a bore: the sky's fill falls to nothing over about 30 m.
pub fn daylight(depth: f32) -> f32 {
    let t = (1.0 - depth.max(0.0) / SKY_FALLOFF_M).clamp(0.0, 1.0);
    t * t
}

/// How dark the camera's place is, 0 in the open to 1 deep in a bore, from where it is.
pub fn darkness(bores: &[Bore], eye: Vec3) -> f32 {
    bores.iter().filter_map(|b| b.find(eye, 0.5).map(|m| 1.0 - daylight(b.depth(m)))).fold(0.0, f32::max)
}

/// The eye's adaptation a frame on towards `target`: easing out, slower opening up going in than closing down coming
/// out, never past the target. A cut snaps it.
pub fn adapt(current: f32, target: f32, dt: f32, cut: bool) -> f32 {
    if cut {
        return target;
    }
    // Three time constants to within 5%.
    let tau = if target > current { OPEN_S } else { CLOSE_S } / 3.0;
    current + (target - current) * (1.0 - (-dt / tau).exp())
}

/// The exposure at an adaptation `adapted` (0 to 1) over the day's `exposure`.
pub fn exposure(exposure: f32, adapted: f32) -> f32 {
    exposure * (1.0 + (DEEP_EXPOSURE - 1.0) * adapted)
}

/// What the camera inside a bore sees of the world outside: the clip matrix cut to the portals' openings on screen, or
/// to a speck off the screen when neither is in view (`sealed`: only what holds the eye passes).
pub struct Outside {
    pub clip: Mat4,
    pub sealed: bool,
}

/// None when the camera isn't inside a bore, or is near enough a portal that the world outside fills the view.
pub fn outside_view(bores: &[Bore], eye: Vec3, clip_from_world: Mat4) -> Option<Outside> {
    let (bore, along) = bores.iter().find_map(|b| b.find(eye, 0.3).map(|m| (b, m)))?;
    // Near a portal the opening fills the view; the world outside is drawn whole.
    if bore.depth(along) < 6.0 {
        return None;
    }
    let mut rect: Option<(f32, f32, f32, f32)> = None;
    for m in [0.0, bore.length_m] {
        let p = bore.at(m);
        let ahead = bore.at(if m == 0.0 { 3.0 } else { bore.length_m - 3.0 });
        let dir = (p - ahead).normalize_or_zero();
        let right = Vec3::new(-dir.z, 0.0, dir.x) * (bore.clear_half_m + 0.5);
        let up = Vec3::Y * (CROWN_M + 0.5);
        // The opening's outline, clipped to what lies in front of the eye before it's projected.
        let quad: Vec<Vec4> = [p - right, p + right, p + right + up, p - right + up].iter().map(|c| clip_from_world * c.extend(1.0)).collect();
        let front = clip_near(&quad, 0.05);
        if front.is_empty() {
            continue;
        }
        let (mut x0, mut x1, mut y0, mut y1) = (f32::MAX, f32::MIN, f32::MAX, f32::MIN);
        for c in &front {
            let (x, y) = (c.x / c.w, c.y / c.w);
            (x0, x1, y0, y1) = (x0.min(x), x1.max(x), y0.min(y), y1.max(y));
        }
        let (x0, x1, y0, y1) = (x0.max(-1.0), x1.min(1.0), y0.max(-1.0), y1.min(1.0));
        if x0 >= x1 || y0 >= y1 {
            continue;
        }
        rect = Some(rect.map_or((x0, x1, y0, y1), |r| (r.0.min(x0), r.1.max(x1), r.2.min(y0), r.3.max(y1))));
    }
    let sealed = rect.is_none();
    // Sealed: a speck off the screen, so only what holds the eye passes, and nothing that passes shows.
    let (x0, x1, y0, y1) = rect.unwrap_or((4.0, 4.001, 4.0, 4.001));
    Some(Outside { clip: squeezed(clip_from_world, x0, x1, y0, y1), sealed })
}

/// A polygon in clip space cut to w >= `near` (Sutherland–Hodgman).
fn clip_near(poly: &[Vec4], near: f32) -> Vec<Vec4> {
    let mut out = vec![];
    for (k, &a) in poly.iter().enumerate() {
        let b = poly[(k + 1) % poly.len()];
        if a.w >= near {
            out.push(a);
        }
        if (a.w >= near) != (b.w >= near) {
            out.push(a.lerp(b, (near - a.w) / (b.w - a.w)));
        }
    }
    out
}

/// `clip_from_world` with the screen rect x0..x1, y0..y1 stretched onto the whole clip square.
fn squeezed(clip_from_world: Mat4, x0: f32, x1: f32, y0: f32, y1: f32) -> Mat4 {
    {
        // Maps the rect onto the whole clip square, so a frustum from it is the view through the openings.
        let (sx, sy) = (2.0 / (x1 - x0), 2.0 / (y1 - y0));
        let squeeze = Mat4::from_cols(
            Vec4::new(sx, 0.0, 0.0, 0.0),
            Vec4::new(0.0, sy, 0.0, 0.0),
            Vec4::new(0.0, 0.0, 1.0, 0.0),
            Vec4::new(-(x0 + x1) / (x1 - x0), -(y0 + y1) / (y1 - y0), 0.0, 1.0),
        );
        squeeze * clip_from_world
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A straight 400 m bore east along x at 100 m, 5 m clear half width.
    fn bore() -> Bore {
        let line = (0..=200).map(|k| (Vec3::new(k as f32 * 2.0, 100.0, 0.0), k as f32 * 2.0)).collect();
        Bore { line, length_m: 400.0, clear_half_m: 5.0, style: 0 }
    }

    #[test]
    fn daylight_falls_off_into_the_bore_and_the_lamps_take_over() {
        let b = bore();
        let g = gather(std::slice::from_ref(&b), Vec3::new(200.0, 102.0, 0.0));
        let count = g.header[0] as usize;
        assert!(count > 0 && count <= SEGMENTS && g.header[1] > 0.0);
        // The nearest segment first, a single lamp span under the camera.
        let (a, c, m) = (g.segments[0], g.segments[1], g.segments[2]);
        assert!(a[0] <= 200.0 && c[0] >= 200.0 && m[2] == 1.0, "{a:?} {c:?} {m:?}");
        assert!((a[3] - a[0]).abs() < 1.0 || (a[3] - (400.0 - a[0])).abs() < 1.0, "depth {a:?}");
        assert_eq!(daylight(0.0), 1.0);
        assert!(daylight(10.0) < 0.5 && daylight(10.0) > 0.3);
        assert_eq!(daylight(SKY_FALLOFF_M), 0.0);
        let lamps = b.lamps();
        assert!((lamps[1] - lamps[0] - 6.0).abs() < 1e-4);
        assert!(lamps.windows(2).any(|w| (w[1] - w[0] - 12.0).abs() < 1e-4));
        // Nothing for a camera far from any bore.
        assert_eq!(gather(std::slice::from_ref(&b), Vec3::new(5000.0, 100.0, 0.0)).header[0], 0.0);
        // The frame skips its tunnel work there, and does it near one.
        assert!(!near(std::slice::from_ref(&b), Vec3::new(5000.0, 100.0, 0.0)));
        assert!(near(std::slice::from_ref(&b), b.at(0.0) + Vec3::new(0.0, 0.0, REACH_M - 10.0)));
    }

    #[test]
    fn exposure_eases_in_slowly_and_out_quickly_without_pumping() {
        let b = [bore()];
        let dt = 1.0 / 60.0;
        let ride = |from: f32, to: f32| {
            let (mut adapted, mut trace) = (darkness(&b, Vec3::new(from, 101.5, 0.0)), vec![]);
            for f in 0..240 {
                let x = from + (to - from) * (f as f32 / 60.0).min(1.0);
                adapted = adapt(adapted, darkness(&b, Vec3::new(x, 101.5, 0.0)), dt, false);
                trace.push(adapted);
            }
            trace
        };
        let going_in = ride(-20.0, 60.0);
        let coming_out = ride(60.0, -20.0);
        // Monotonic both ways: no frame reverses the change, nothing overshoots.
        assert!(going_in.windows(2).all(|w| w[1] >= w[0] - 1e-6) && going_in.iter().all(|a| *a <= 1.0 + 1e-6));
        assert!(coming_out.windows(2).all(|w| w[1] <= w[0] + 1e-6) && coming_out.iter().all(|a| *a >= -1e-6));
        let settle = |t: &[f32], target: f32| t.iter().position(|a| (a - target).abs() < 0.05).unwrap();
        let (open, close) = (settle(&going_in, 1.0), settle(&coming_out, 0.0));
        assert!(open > close, "opens in {open} frames, closes in {close}");
        assert!(exposure(1.0, 1.0) > exposure(1.0, 0.0));
        assert_eq!(adapt(0.0, 1.0, dt, true), 1.0);
    }

    #[test]
    fn the_world_outside_is_culled_to_the_portals_in_view() {
        let b = [bore()];
        let projection = glam::camera::rh::proj::directx::perspective_infinite_reverse(60f32.to_radians(), 16.0 / 9.0, 0.15);
        let look = |eye: Vec3, at: Vec3| projection * glam::camera::rh::view::look_at_mat4(eye, at, Vec3::Y);
        // In the open, nothing is cut.
        assert!(outside_view(&b, Vec3::new(-30.0, 102.0, 0.0), look(Vec3::new(-30.0, 102.0, 0.0), Vec3::new(0.0, 102.0, 0.0))).is_none());
        // Deep in, looking down the bore at the far portal: the world outside cut to it.
        let eye = Vec3::new(200.0, 102.0, 0.0);
        let toward = outside_view(&b, eye, look(eye, Vec3::new(400.0, 102.0, 0.0))).unwrap();
        assert!(!toward.sealed);
        let cut = crate::draw::Frustum::new(toward.clip);
        assert!(cut.sees([420.0, 100.0, -2.0], [424.0, 104.0, 2.0]), "the road out of the portal");
        assert!(!cut.sees([380.0, 130.0, 60.0], [420.0, 160.0, 100.0]), "the hillside beside it");
        // Looking at the wall: sealed, only what holds the eye passes.
        let side = outside_view(&b, eye, look(eye, Vec3::new(200.0, 102.0, 10.0))).unwrap();
        assert!(side.sealed);
        let cut = crate::draw::Frustum::new(side.clip);
        assert!(cut.sees([190.0, 95.0, -10.0], [210.0, 110.0, 10.0]));
        assert!(!cut.sees([180.0, 100.0, 40.0], [220.0, 140.0, 80.0]));
    }
}
