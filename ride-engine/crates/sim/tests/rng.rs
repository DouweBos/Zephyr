//! Swift's random draws from SplitMix64, bit for bit.

mod common;
use common::*;
use sim::rng::SeededRandom;

#[test]
fn draws_match_swift() {
    for (name, input, output) in golden("random") {
        let mut r = SeededRandom::new(input.as_str().unwrap().parse().unwrap());
        for (k, want) in output.as_array().unwrap().iter().enumerate() {
            let (key, value) = want.as_object().unwrap().iter().next().unwrap();
            let got = match key.as_str() {
                "closed" => serde_json::json!(r.double_closed(240.0, 720.0)),
                "halfOpen" => serde_json::json!(r.double_half_open(-3.0, 2.5)),
                "int" => serde_json::json!(r.int_closed(4, 9)),
                "intHalfOpen" => serde_json::json!(r.int_half_open(0, 24)),
                "bool" => serde_json::json!(r.bool()),
                "shuffled" => {
                    let mut v: Vec<i64> = (0..24).collect();
                    r.shuffle(&mut v);
                    serde_json::json!(v)
                }
                _ => serde_json::json!(r.next_u64().to_string()),
            };
            same(&name, &format!("draw {k} {key}"), &got, value, 0.0);
        }
    }
}
