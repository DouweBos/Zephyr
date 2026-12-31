//! The hour and the weather from the link's atmosphere message, as Zephyr World's atmosphere.gd and sky_light.gd turn
//! them into light: the sun or moon, the sky's fill, the fog and the camera's exposure. The air is sky.wgsl's
//! (atmosphere.gdshaderinc) on the CPU, so the light, the haze and the sky drawn all agree.

use glam::{Vec3, Vec4};

use crate::Look;

const EARTH: f32 = 6360e3;
const AIR_TOP: f32 = 6460e3;
const EYE_HEIGHT: f32 = 200.0;
pub const SUN_E: f32 = 20.0;
const MULTI: Vec3 = Vec3::new(0.45, 0.75, 1.12);
const RAYLEIGH: Vec3 = Vec3::new(5.802e-6, 13.558e-6, 33.1e-6);
const MIE_SCATTER: f32 = 3.996e-6;
const MIE_EXTINCT: f32 = 4.44e-6;
const OZONE: Vec3 = Vec3::new(0.650e-6, 1.881e-6, 0.085e-6);
const MOON: f32 = 0.0025;
/// The height the clouds take their light at, near their tops: they glow a while after sunset.
const CLOUD_LIGHT: f32 = 2600.0;
const ADAPT_MAX: f32 = 16.0;
const SHADE_PALE: f32 = 0.6;
/// The camera's exposure under a high sun and under a low one or the moon: a high sun is held mid-key, as Zwift's
/// noon is, while golden hour, dawn and dusk keep their light rather than going muddy.
const EXPOSURE: f32 = 0.31;
const EXPOSURE_LOW_SUN: f32 = 0.48;
/// stylized.gd's fill, and the warmth added to a high sun.
const AMBIENT: f32 = 0.88;
const SUN_WARMTH: Vec3 = Vec3::new(1.0, 0.985, 0.93);
/// Godot's own environment (look.gd): the aerial perspective and the thin air's glow toward the sun.
const AERIAL: f32 = 0.35;
const AIR_LENGTH: f32 = 160.0;
const AIR_ANISOTROPY: f32 = 0.45;
/// Clear air's haze per metre and thin air's density: light enough that a massif 15 km off keeps its greens and greys.
const CLEAR_HAZE: f32 = 0.000_014;
const CLEAR_AIR: f32 = 0.0012;
const CLEAR_FOG_TINT: Vec3 = Vec3::new(0.8, 0.88, 1.0);
/// Godot's shade is filled by SDFGI's bounce off the sunlit land as much as by the sky: the sky's share by day and by
/// night, and the bounce's against the key light, matched on its shots' shade (grey by day, dim violet at dusk).
const SKY_FILL_DAY: f32 = 1.2;
const SKY_FILL_NIGHT: f32 = 0.6;
const BOUNCE: f32 = 2.2;
/// Under a closed deck the sun's bounce fades and Godot's shade is SDFGI's sky light alone: it samples the sky at the
/// background's energy (1) times its own, fitted between Godot's overcast and rain shots.
const DECK_SKY: f32 = 1.15;
/// Sunlit pasture and earth, linear: what the bounce takes its colour from.
const GROUND: Vec3 = Vec3::new(0.18, 0.17, 0.15);
/// The moon against Godot's night shots, measured on the moonlit verges and road.
const MOON_KEY: f32 = 0.8;

fn far(o: Vec3, d: Vec3, r: f32) -> f32 {
    let b = o.dot(d);
    let c = o.dot(o) - r * r;
    -b + (b * b - c).max(0.0).sqrt()
}

fn density(h: f32) -> Vec3 {
    Vec3::new((-h / 8000.0).exp(), (-h / 1200.0).exp(), (1.0 - (h - 25000.0).abs() / 15000.0).max(0.0))
}

fn extinction(d: Vec3) -> Vec3 {
    RAYLEIGH * d.x + Vec3::splat(MIE_EXTINCT * d.y) + OZONE * d.z
}

fn exp_neg(v: Vec3) -> Vec3 {
    Vec3::new((-v.x).exp(), (-v.y).exp(), (-v.z).exp())
}

/// Godot's light, fog and fog albedo colours are sRGB colours, made linear for the renderer.
fn linear(c: Vec3) -> Vec3 {
    let f = |v: f32| if v <= 0.04045 { v / 12.92 } else { ((v.max(0.0) + 0.055) / 1.055).powf(2.4) };
    Vec3::new(f(c.x), f(c.y), f(c.z))
}

fn smoothstep(e0: f32, e1: f32, x: f32) -> f32 {
    let t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

fn depth_to_sun(p: Vec3, s: Vec3) -> Vec3 {
    let r = p.length();
    let horizon = -(1.0 - EARTH * EARTH / (r * r)).max(0.0).sqrt();
    let lit = smoothstep(horizon - 0.006, horizon + 0.006, (p / r).dot(s));
    if lit <= 0.0 {
        return Vec3::splat(1e3);
    }
    let dt = far(p, s, AIR_TOP) / 6.0;
    let sum: Vec3 = (0..6).map(|i| density((p + s * dt * (i as f32 + 0.5)).length() - EARTH)).sum();
    extinction(sum * dt) - Vec3::splat(lit.ln())
}

/// Sunlight left at height `h` from a sun at `s`, of unit illuminance.
pub fn transmittance(h: f32, s: Vec3) -> Vec3 {
    exp_neg(depth_to_sun(Vec3::new(0.0, EARTH + h, 0.0), s.normalize()))
}

/// The sky's radiance along `v` for a sun at `s`, in the world's light units.
pub fn radiance(v: Vec3, s: Vec3) -> Vec3 {
    let s = s.normalize();
    let o = Vec3::new(0.0, EARTH + EYE_HEIGHT, 0.0);
    let length = far(o, v, AIR_TOP).min(400e3);
    let c = v.dot(s);
    let phase_r = 0.059_683_1 * (1.0 + c * c);
    let g = 0.8f32;
    let phase_m = 0.119_366_2 * (1.0 - g * g) * (1.0 + c * c) / ((2.0 + g * g) * (1.0 + g * g - 2.0 * g * c).powf(1.5));
    let (mut optical, mut single, mut multi) = (Vec3::ZERO, Vec3::ZERO, Vec3::ZERO);
    for i in 0..16 {
        let f = (i as f32 + 0.5) / 16.0;
        let dt = length * 2.0 * f / 16.0;
        let p = o + v * length * f * f;
        let d = density(p.length() - EARTH);
        let ext = extinction(d) * dt;
        let light = exp_neg(depth_to_sun(p, s));
        let seen = exp_neg(optical + ext * 0.5) * dt;
        optical += ext;
        let scatter_r = RAYLEIGH * d.x;
        let scatter_m = MIE_SCATTER * d.y;
        single += seen * light * (scatter_r * phase_r + Vec3::splat(scatter_m * phase_m));
        multi += seen * light * (scatter_r + Vec3::splat(scatter_m)) * 0.0796;
    }
    (single + multi * MULTI) * SUN_E
}

/// The sun's colour at the ground by its direction: white overhead, amber low down, deep orange as it sets; most of the
/// air's reddening, as the eye's white balance follows the light.
pub fn sun_colour(s: Vec3) -> Vec3 {
    let t = transmittance(EYE_HEIGHT, Vec3::new(s.x, s.y.max(0.01), s.z).normalize());
    let top = t.x.max(1e-6);
    Vec3::new(1.0, (t.y / top).powf(0.8).max(0.5), (t.z / top).powf(0.8).max(0.25))
}

fn elevation_colour(y: f32) -> Vec3 {
    let e = y.clamp(-1.0, 1.0).asin();
    sun_colour(Vec3::new(e.cos(), e.sin(), 0.0))
}

/// The world's look until Zephyr sends the hour (atmosphere.gd's preset): a clear late afternoon.
pub fn afternoon(sun: Vec3) -> zwl::Atmosphere {
    zwl::Atmosphere {
        hour: 17.0,
        sun: sun.to_array(),
        moon: (-sun).to_array(),
        key_strength: 1.0,
        key_is_moon: false,
        daylight: 1.0,
        lights: 0.0,
        clouds: 0.12,
        fog: 0.0,
        rain: 0.0,
        wetness: 0.0,
        wind_speed: 2.5,
        wind_from: 4.36,
    }
}

/// What sky.wgsl takes from the CPU, as sky.gdshader's uniforms.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, bytemuck::Pod, bytemuck::Zeroable)]
pub struct SkyUniform {
    /// xyz toward the sun, w night (0 by day, 1 at night)
    pub sun: [f32; 4],
    /// xyz toward the moon, w cloud cover
    pub moon: [f32; 4],
    /// rgb the sky overhead, w the eye's adaptation
    pub zenith: [f32; 4],
    /// rgb sunlight at the clouds, w fog
    pub sun_light: [f32; 4],
    /// rgb moonlight at the clouds, w the frame index for the march's jitter
    pub moon_light: [f32; 4],
    /// xy cloud drift, z radians per pixel, w the exponential fog's sky affect
    pub drift: [f32; 4],
    /// rgb fog light colour (for the fog's sky affect), w unused
    pub fog: [f32; 4],
}

/// The sky's inputs, as sky.gdshader has them.
struct Air {
    s: Vec3,
    m: Vec3,
    night: f32,
    clouds: f32,
    fog: f32,
    adapt: f32,
    zenith: Vec3,
    sun_light: Vec3,
    moon_light: Vec3,
}

impl Air {
    fn new(a: &zwl::Atmosphere) -> Self {
        let s = Vec3::from(a.sun).normalize_or(Vec3::Y);
        let m = Vec3::from(a.moon).normalize_or(-s);
        let zenith = radiance(Vec3::Y, s);
        Self {
            s,
            m,
            night: 1.0 - a.daylight.clamp(0.0, 1.0),
            clouds: a.clouds.clamp(0.0, 1.0),
            fog: a.fog.clamp(0.0, 1.0),
            adapt: (0.15 / zenith.y.max(1e-6)).powf(0.65).clamp(1.0, ADAPT_MAX),
            zenith,
            sun_light: transmittance(CLOUD_LIGHT, s) * SUN_E,
            moon_light: transmittance(CLOUD_LIGHT, m) * SUN_E,
        }
    }

    /// The clear sky along `v` (y >= 0) as the light cubemap sees it (paled, so shade reads violet-grey), or as drawn.
    fn clear(&self, v: Vec3, cubemap: bool) -> Vec3 {
        let moon_up = smoothstep(-0.05, 0.1, self.m.y);
        let mut col = radiance(v, self.s) * self.adapt;
        if moon_up > 0.0 {
            col += radiance(v, self.m) * MOON * moon_up;
        }
        let twilight = smoothstep(0.1, -0.02, self.s.y) * smoothstep(-0.2, -0.06, self.s.y);
        col *= Vec3::ONE.lerp(Vec3::new(0.45, 0.72, 1.15), twilight * smoothstep(0.02, 0.45, v.y));
        col += Vec3::new(0.002, 0.004, 0.011) * self.night;
        let day_sky = smoothstep(0.02, 0.2, self.s.y);
        let luma = col.dot(Vec3::new(0.2126, 0.7152, 0.0722));
        if cubemap {
            col.lerp(Vec3::splat(luma) * Vec3::new(1.05, 0.96, 1.0), SHADE_PALE * day_sky)
        } else {
            let overhead = smoothstep(0.0, 0.35, v.y);
            col *= Vec3::ONE.lerp(Vec3::new(0.9, 0.96, 1.1), day_sky * overhead);
            Vec3::splat(luma).lerp(col, 1.0 + 0.45 * day_sky * (0.2 + 0.8 * overhead)).max(Vec3::ZERO)
        }
    }

    /// The sky with its clouds as cover rather than shapes: the light cubemap's view, for the fill and the haze.
    fn cloudy(&self, v: Vec3) -> Vec3 {
        let col = self.clear(v, true);
        let sun_l = self.sun_light * self.adapt;
        let sky_top = self.zenith * self.adapt + Vec3::new(0.003, 0.0035, 0.005) * self.night;
        let ambient = sky_top * 0.85 + sun_l * (self.s.y.max(0.0) * 0.012 + 0.006 * smoothstep(0.0, 0.05, self.s.y));
        let key = sun_l * 0.22 * (sun_l / sun_l.x.max(1e-6)).powf(0.6);
        // A cloud's lit and shaded sides averaged: the sky's share it hides, by the cover.
        let cloud = key * 0.45 + ambient * 0.7;
        let cover = smoothstep(0.05, 0.8, self.clouds) * 0.7;
        let mut sky = col.lerp(cloud, cover);
        let deck = smoothstep(0.8, 1.0, self.clouds);
        let lum = sun_l.dot(Vec3::new(0.3, 0.5, 0.2)) * self.s.y.max(0.0) * 0.05 + sky_top.dot(Vec3::new(0.3, 0.5, 0.2)) * 0.9;
        let grey = Vec3::new(0.92, 0.95, 1.0).lerp(Vec3::new(0.85, 0.87, 0.9), self.fog) * lum
            + Vec3::new(0.016, 0.013, 0.01) * self.night;
        sky = sky.lerp(grey, deck);
        let fog_col = (Vec3::new(0.55, 0.58, 0.62) * (sky_top.z * 2.5 + 0.004)).lerp(sky, 0.25);
        sky.lerp(fog_col, self.fog * (1.0 - smoothstep(0.0, 0.6, v.y) * 0.6))
    }

    fn uniform(&self) -> SkyUniform {
        SkyUniform {
            sun: self.s.extend(self.night).to_array(),
            moon: self.m.extend(self.clouds).to_array(),
            zenith: self.zenith.extend(self.adapt).to_array(),
            sun_light: self.sun_light.extend(self.fog).to_array(),
            moon_light: self.moon_light.extend(0.0).to_array(),
            drift: [0.0; 4],
            fog: [0.0; 4],
        }
    }
}

fn around(flat: Vec3, turn: f32, up: f32) -> Vec3 {
    let (s, c) = turn.sin_cos();
    Vec3::new(flat.x * c - flat.z * s, up, flat.x * s + flat.z * c).normalize()
}

/// The look for an atmosphere message, as atmosphere.gd's `step` sets Godot's light and environment.
pub fn look(a: &zwl::Atmosphere) -> Look {
    let air = Air::new(a);
    let daylight = a.daylight.clamp(0.0, 1.0);
    let night = 1.0 - daylight;
    let clouds = air.clouds;
    let key_dir = if a.key_is_moon { air.m } else { air.s };
    let sun_y = air.s.y;
    let sun_color = linear(if a.key_is_moon {
        Vec3::new(0.62, 0.72, 1.0)
    } else {
        elevation_colour(sun_y) * Vec3::ONE.lerp(SUN_WARMTH, smoothstep(0.05, 0.5, sun_y))
    });
    let high_sun = smoothstep(0.15, 0.6, sun_y) * daylight;
    let exposure = (2.6 + (1.0 - 2.6) * daylight) * (1.0 + 0.2 * clouds * daylight) * (EXPOSURE_LOW_SUN + (EXPOSURE - EXPOSURE_LOW_SUN) * high_sun);
    let ambient_energy = (2.6 + (0.8 - 2.6) * daylight) * (1.0 + (AMBIENT - 1.0) * daylight);
    // SDFGI's energy (atmosphere.gd): a low sun leaves the woods lit by bounce, so it fills harder then.
    let elevation = sun_y.clamp(-1.0, 1.0).asin().to_degrees();
    let gi = 1.0 + daylight * (1.0 + (0.35 - 1.0) * smoothstep(12.0, 45.0, elevation));
    let key = a.key_strength.max(0.0) * if a.key_is_moon { MOON_KEY } else { 1.0 };
    // The sunlit land's bounce, its warm albedo carrying into the shade from below.
    let bounce = sun_color * GROUND * 3.1 * key * key_dir.y.max(0.0) * gi * BOUNCE;
    // The sky's share of the fill, rising under an overcast deck to SDFGI's (the sky at full energy, times its own).
    let share = ambient_energy * (SKY_FILL_NIGHT + (SKY_FILL_DAY - SKY_FILL_NIGHT) * daylight);
    let deck = smoothstep(0.8, 1.0, clouds) * daylight;

    let flat = Vec3::new(air.s.x, 0.0, air.s.z).normalize_or(Vec3::NEG_Z);
    // The horizon all round, for distant land's fog (atmosphere.gd's `horizon`).
    let horizon: Vec3 = (0..4)
        .map(|i| radiance(around(flat, i as f32 * std::f32::consts::FRAC_PI_2, 0.06), air.s))
        .sum::<Vec3>()
        * air.adapt
        / 4.0;
    let luminance = horizon.dot(Vec3::new(0.2126, 0.7152, 0.0722));
    let grey = Vec3::new(0.82, 0.84, 0.88) * (luminance * 0.75 + 0.002);
    let fog_color =
        linear(horizon.lerp(grey, (clouds * 1.2 - 0.1).clamp(0.0, 1.0)) + Vec3::new(0.004, 0.006, 0.012) * night);
    // Godot draws its fixed fog into the light cubemap too, by the fog's sky affect: rain greys and brightens the fill.
    let affect = 0.3 * a.fog.max(a.rain).clamp(0.0, 1.0);
    let cubemap = |v: Vec3| v.lerp(fog_color.lerp(v, AERIAL), affect);

    // The fill: the light cubemap's sky, cosine-weighted over the upper hemisphere.
    let (mut fill, mut weight) = (Vec3::ZERO, 0.0);
    for elevation in [8.0f32, 25.0, 45.0, 65.0, 82.0] {
        let e = elevation.to_radians();
        // Cosine-weighted for an upward face: each band's solid angle times its slant.
        let w = (2.0 * e).sin();
        for i in 0..8 {
            fill += cubemap(air.cloudy(around(flat, i as f32 * std::f32::consts::FRAC_PI_4, e.tan()))) * w;
            weight += w;
        }
    }
    fill /= weight;
    let zenith = cubemap(air.cloudy(Vec3::Y));
    let ring: [Vec3; 8] = std::array::from_fn(|i| cubemap(air.cloudy(around(flat, i as f32 * std::f32::consts::FRAC_PI_4, 0.05))));

    let air_tint = elevation_colour(sun_y).lerp(Vec3::new(0.72, 0.78, 0.9), night);

    let blowing = Vec3::new(-a.wind_from.sin(), 0.0, a.wind_from.cos());
    let mut sky = air.uniform();
    sky.drift[3] = affect;
    sky.fog = fog_color.extend(0.0).to_array();
    Look {
        sun_color,
        // Godot scales a light's energy by π, which its BRDF then divides out.
        sun_energy: 3.1 * key * std::f32::consts::PI,
        sun_direction: if key_dir.y > 0.02 { Some(key_dir) } else { None },
        ambient: fill * (share + (gi * DECK_SKY - share).max(0.0) * deck) + bounce,
        sky_zenith: zenith,
        sky_horizon: ring[4],
        sky_sunward: ring[0],
        sky_ring: ring,
        sun_bearing: flat.z.atan2(flat.x),
        haze_density: CLEAR_HAZE + (0.0042 - CLEAR_HAZE) * air.fog + 0.0009 * a.rain,
        haze_falloff: 0.0,
        // Clear air hazes distant land toward a deeper blue than the milky horizon, so mountains keep colour.
        fog_color: fog_color * Vec3::ONE.lerp(CLEAR_FOG_TINT, daylight * (1.0 - clouds) * (1.0 - air.fog)),
        aerial: AERIAL,
        sun_scatter: 0.25 * (1.0 - clouds),
        air_color: linear(air_tint.lerp(Vec3::new(0.8, 0.82, 0.86), clouds)),
        air_density: (CLEAR_AIR + (0.01 - CLEAR_AIR) * air.fog) * (0.3 + 0.7 * daylight.max(air.fog)) + 0.002 * a.rain,
        air_length: AIR_LENGTH,
        air_anisotropy: AIR_ANISOTROPY,
        exposure,
        // Godot's glow intensity over its default 0.5, on this renderer's bloom.
        bloom: 0.06 * (0.25 + 0.25 * daylight) / 0.5,
        // Godot keys glow off the light before exposure; this renderer thresholds after it.
        bloom_threshold: 1.5 * exposure,
        shadow_strength: 1.0 + (0.4 - 1.0) * clouds * clouds,
        weather: Vec4::new(a.lights.clamp(0.0, 1.0), daylight, clouds, air.fog),
        wetness: a.wetness.clamp(0.0, 1.0),
        reflection: ambient_energy,
        rain: a.rain.clamp(0.0, 1.0),
        wind: Vec4::new(blowing.x, blowing.z, (0.35 + a.wind_speed / 5.0).clamp(0.3, 2.5), a.wind_speed),
        sky,
        ..Look::default()
    }
}

/// The cloud drift after `seconds` of the wind, as atmosphere.gd accumulates it.
pub fn drift(look: &Look, seconds: f32) -> [f32; 2] {
    let k = look.wind.w * seconds * 0.0012;
    [look.wind.x * k, look.wind.y * k]
}
