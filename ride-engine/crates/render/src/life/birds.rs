//! The birds from their haunts in the tiles (meshes' `Birds`): each haunt becomes its birds, instanced on one model
//! and flown in life_sea.wgsl, so the GPU moves them. The atmosphere says whether they're about.

use glam::{Mat4, Vec3};

use super::meshes::LifeInstance;

/// life_sea.wgsl's paths for birds in flight and on the water.
pub const BIRD: f32 = 32.0;
pub const WATERFOWL: f32 = 34.0;

/// meshes' `Haunt` variants.
const HARBOUR_GULLS: u8 = 0;
const COAST_GULLS: u8 = 1;
const GANNETS: u8 = 2;
const FINCHES: u8 = 3;
const DUCKS: u8 = 4;
const SWANS: u8 = 5;
const GEESE: u8 = 6;
const BUZZARDS: u8 = 7;

/// How many of the birds in the air are about, 0 to 1: they roost at night and shelter from heavy rain.
pub fn presence(daylight: f32, rain: f32) -> f32 {
    let smooth = |a: f32, b: f32, x: f32| {
        let t = ((x - a) / (b - a)).clamp(0.0, 1.0);
        t * t * (3.0 - 2.0 * t)
    };
    smooth(0.18, 0.45, daylight) * (1.0 - smooth(0.45, 0.85, rain))
}

fn h(a: f32, b: f32) -> f32 {
    ((a * 12.9898 + b * 78.233).sin() * 43_758.547).fract().abs()
}

/// A haunt's model file, its birds and how far they range beyond its centre (for culling).
pub struct Flock {
    pub mesh: &'static str,
    pub birds: Vec<LifeInstance>,
    pub reach: f32,
}

/// The birds of one haunt.
pub fn flock(haunt: &zwl::Instance) -> Option<Flock> {
    let [params, _, _] = haunt.transform.basis;
    let o = haunt.transform.origin;
    let (range, count, seed) = (params[0], params[1] as usize, params[2]);
    let centre = Mat4::from_translation(Vec3::from(o));
    // Visual kind in life_sea.wgsl, and the metres from the centre down to the ground or sea.
    let (mesh, kind, below, path, reach) = match haunt.variant {
        HARBOUR_GULLS | COAST_GULLS => ("bird", 0.0, 10.0, BIRD, range * 1.4 + 20.0),
        GANNETS => ("bird", 1.0, o[1].max(5.0), BIRD, range * 1.4 + o[1]),
        FINCHES => ("bird", 2.0, 6.0, BIRD, range * 1.2 + 20.0),
        GEESE => ("bird", 3.0, 0.0, BIRD, range + 40.0),
        BUZZARDS => ("bird", 4.0, 70.0, BIRD, range * 1.4 + 60.0),
        DUCKS => ("duck", 0.0, 0.0, WATERFOWL, range + 4.0),
        SWANS => ("swan", 1.0, 0.0, WATERFOWL, range + 4.0),
        _ => return None,
    };
    let birds = (0..count)
        .map(|k| {
            let phase = h(seed * 97.0 + k as f32, 1.0);
            // Each bird leaves at its own darkness or rain, so a flock thins rather than vanishing at once.
            let threshold = 0.02 + 0.9 * h(seed * 53.0 + k as f32, 2.0);
            LifeInstance {
                model: centre.to_cols_array_2d(),
                custom: [kind / 8.0, phase, range, threshold],
                extra: [path, k as f32, seed, below],
            }
        })
        .collect();
    Some(Flock { mesh, birds, reach })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn birds_leave_at_night_and_in_heavy_rain() {
        assert_eq!(presence(1.0, 0.0), 1.0);
        assert_eq!(presence(0.0, 0.0), 0.0);
        assert_eq!(presence(1.0, 1.0), 0.0);
        assert!(presence(0.3, 0.0) > 0.0 && presence(0.3, 0.0) < 1.0, "they thin out at dusk");
        assert!(presence(1.0, 0.25) > 0.99, "a shower doesn't send them off");
        // A flock's birds each leave at their own threshold.
        let haunt = zwl::Instance {
            kind: 54,
            variant: HARBOUR_GULLS,
            transform: zwl::Transform { basis: [[80.0, 14.0, 0.3], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]], origin: [0.0, 12.0, 0.0] },
        };
        let f = flock(&haunt).unwrap();
        assert_eq!(f.birds.len(), 14);
        let about = |p: f32| f.birds.iter().filter(|b| b.custom[3] < p).count();
        assert_eq!(about(presence(0.0, 0.0)), 0);
        assert_eq!(about(presence(1.0, 0.0)), 14);
        assert!(about(presence(0.32, 0.0)) > 0 && about(presence(0.32, 0.0)) < 14);
        // Ducks and swans stay on the water whatever the light: their path ignores presence.
        let ducks = zwl::Instance { variant: DUCKS, ..haunt };
        assert!(flock(&ducks).unwrap().birds.iter().all(|b| b.extra[0] == WATERFOWL));
    }
}
