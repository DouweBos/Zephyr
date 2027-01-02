use crate::common::*;
use world::design::Biome;
use world::noise;
use world::swift::SeededRandom;

#[test]
fn noise_and_random() {
    let g = golden("noise");
    let mut d = Diffs::default();
    for (i, p) in g["points"].as_array().unwrap().iter().enumerate() {
        let (x, y) = (f(&p["x"]), f(&p["y"]));
        let at = || format!("point {i}");
        d.num("value", 0.0, noise::value(x / 50.0, y / 50.0, (i % 4) as u64), f(&p["value"]), at);
        d.num("fbm", 0.0, noise::fbm(x / 400.0, y / 400.0, 1 + (i % 6) as u32, 7), f(&p["fbm"]), at);
        d.num("ridged", 0.0, noise::ridged(x / 900.0, y / 900.0, 4, 0xAE011B), f(&p["ridged"]), at);
    }
    let mut rng = SeededRandom::new(0xC0FFEE);
    for (i, r) in g["random"].as_array().unwrap().iter().enumerate() {
        let at = || format!("draw {i}");
        d.eq("u64", rng.next_u64().to_string(), r["u64"].as_str().unwrap().to_string(), at);
        d.num("half", 0.0, rng.range(-3.0, 5.0), f(&r["half"]), at);
        d.num("closed", 0.0, rng.closed(0.0, 1.0), f(&r["closed"]), at);
        d.eq("int", rng.int(-4, 9 + i as i64), r["int"].as_i64().unwrap(), at);
        d.eq("intClosed", rng.int_closed(0, i as i64), r["intClosed"].as_i64().unwrap(), at);
        d.eq("bool", rng.bool(), r["bool"].as_bool().unwrap(), at);
    }
    d.finish();
}

#[test]
fn land_fields() {
    let land = land();
    let g = golden("land");
    let mut d = Diffs::default();
    for p in g["points"].as_array().unwrap() {
        let (x, y) = (f(&p["x"]), f(&p["y"]));
        let at = || format!("({x}, {y})");
        let ground = land.ground(x, y);
        d.num("ground", 0.0, water_table(ground, f(&p["ground"])), f(&p["ground"]), at);
        d.num("height", 0.0, water_table(land.height(x, y), f(&p["height"])), f(&p["height"]), at);
        d.num("inland", 0.0, land.inland(x, y), f(&p["inland"]), at);
        d.num("seaCliff", 0.0, land.sea_cliff(x, y), f(&p["seaCliff"]), at);
        d.num("forest", 0.0, land.forest(x, y, ground), f(&p["forest"]), at);
        let water = land.water_level(x, y);
        d.eq("water present", water.is_some(), opt(&p["water"]).is_some(), at);
        if let (Some(a), Some(b)) = (water, opt(&p["water"])) {
            d.num("water", 0.0, a, b, at);
        }
        for (k, b) in Biome::ALL.iter().enumerate() {
            d.num("biome", 0.0, land.biome(*b, x, y), f(&p["biomes"][k]), at);
        }
    }
    d.finish();
}
