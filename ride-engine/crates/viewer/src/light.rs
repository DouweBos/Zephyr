//! The hours and weathers views are timed and shot under: the atmospheres the app sends for each (its
//! `WorldLinkTests` atmosphere recordings), by name.

/// hour, sun, key strength, key is the moon, daylight, lights, clouds, fog, rain, wetness, wind speed.
type Preset = (f32, [f32; 3], f32, bool, f32, f32, f32, f32, f32, f32, f32);

const AFTERNOON_SUN: [f32; 3] = [-0.866, 0.3548, 0.3524];

pub const PRESETS: [(&str, Preset); 11] = [
    ("dawn", (6.25, [0.9978, 0.0422, 0.0505], 0.9512, false, 0.7857, 0.2375, 0.12, 0.0, 0.0, 0.0, 2.5)),
    ("midday", (12.5, [-0.1305, 0.7083, 0.6938], 0.9885, false, 1.0, 0.0, 0.12, 0.0, 0.0, 0.0, 2.5)),
    ("afternoon", (16.0, AFTERNOON_SUN, 0.9885, false, 1.0, 0.0, 0.12, 0.0, 0.0, 0.0, 2.5)),
    ("golden", (17.2, [-0.9781, 0.1447, 0.1495], 0.9885, false, 1.0, 0.0, 0.12, 0.0, 0.0, 0.0, 2.5)),
    ("dusk", (18.35, [-0.9958, -0.0707, -0.0585], 0.0145, true, 0.0703, 1.0, 0.12, 0.0, 0.0, 0.0, 2.5)),
    ("night", (23.0, [-0.2588, -0.6997, -0.6659], 0.1483, true, 0.0, 1.0, 0.12, 0.0, 0.0, 0.0, 2.5)),
    ("cloudy", (16.0, AFTERNOON_SUN, 0.8, false, 1.0, 0.0, 0.5, 0.0, 0.0, 0.0, 4.0)),
    ("overcast", (16.0, AFTERNOON_SUN, 0.238, false, 1.0, 0.0, 0.95, 0.1, 0.0, 0.0, 5.0)),
    ("fog", (9.0, [0.7071, 0.5037, 0.4963], 0.15, false, 1.0, 0.0, 0.75, 1.0, 0.0, 0.0, 1.0)),
    ("rain", (16.0, AFTERNOON_SUN, 0.1, false, 1.0, 0.0, 1.0, 0.25, 1.0, 1.0, 7.0)),
    ("night-rain", (23.0, [-0.2588, -0.6997, -0.6659], 0.0525, true, 0.0, 1.0, 1.0, 0.25, 1.0, 1.0, 7.0)),
];

pub fn names() -> Vec<&'static str> {
    PRESETS.iter().map(|p| p.0).collect()
}

/// The named atmosphere, as the app would send it.
pub fn atmosphere(name: &str) -> Result<zwl::Atmosphere, String> {
    let (_, (hour, sun, key_strength, key_is_moon, daylight, lights, clouds, fog, rain, wetness, wind_speed)) =
        PRESETS.iter().find(|p| p.0 == name).copied().ok_or_else(|| format!("no light {name}: one of {}", names().join(", ")))?;
    // The full moon stands opposite the sun.
    let moon = sun.map(|v| -v);
    Ok(zwl::Atmosphere { hour, sun, moon, key_strength, key_is_moon, daylight, lights, clouds, fog, rain, wetness, wind_speed, wind_from: 4.3633 })
}

/// A weather laid over an hour's light: its cloud, fog, rain, wet roads, wind and the sun they dim.
pub fn with_weather(mut a: zwl::Atmosphere, weather: &str) -> Result<zwl::Atmosphere, String> {
    let w = match weather {
        "clear" => return Ok(a),
        "overcast" | "rain" | "fog" | "cloudy" => atmosphere(weather)?,
        _ => return Err(format!("no weather {weather}")),
    };
    if !a.key_is_moon {
        a.key_strength = a.key_strength.min(w.key_strength);
    }
    (a.clouds, a.fog, a.rain, a.wetness, a.wind_speed) = (w.clouds, w.fog, w.rain, w.wetness, w.wind_speed);
    Ok(a)
}
