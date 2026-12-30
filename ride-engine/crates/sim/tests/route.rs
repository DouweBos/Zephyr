//! `Route` against ZephyrKit's: climbs, steady stretches and every probe along the golden routes, exactly.

mod common;
use common::*;
use serde_json::{Value, json};
use sim::route::{RoadSample, Route, RouteStyle};

#[test]
fn routes_answer_as_swift() {
    for (name, input, output) in golden("routes") {
        let r = golden_route(&name);
        close(&name, "length", r.length_m(), f(&output["lengthM"]), 0.0);
        close(&name, "gain", r.gain_m(), f(&output["gainM"]), 1e-12);
        assert_eq!(r.summit_m(), output["summitM"].as_f64(), "{name}: summit");
        same(&name, "climbs", &climbs_json(&r.climbs), &output["climbs"], 0.0);
        same(&name, "steady", &climbs_json(&r.steady_sections), &output["steadySections"], 0.0);
        for probe in output["probes"].as_array().unwrap() {
            let d = f(&probe["d"]);
            let p = r.position(d);
            let mut got = json!({
                "d": d, "wrap": r.wrap(d), "position": [p.x, p.y, p.elevation_m, p.heading], "grade": r.grade(d),
                "grade200": r.smoothed_grade(d, 200.0), "halfWidth": r.half_width(d), "laneShift": r.lane_shift(d),
                "surface": serde_json::to_value(r.surface(d)).unwrap(),
            });
            if let Some((s, m)) = r.segment_ahead(d) {
                got["segmentAhead"] = json!([s.id(), m]);
            }
            if let Some(k) = r.climb_kilometre(d) {
                got["climbKilometre"] = json!([k.start_m, k.end_m, k.km_to_go as f64, k.grade]);
            }
            if let Some(c) = r.climb_near(d, 1000.0) {
                got["climbNear"] = json!(c.start_m);
            }
            same(&name, &format!("probe {d}"), &got, probe, 0.0);
        }
    }
}

#[test]
fn samples_resample_as_swift() {
    for (name, input, output) in golden("route-resampling") {
        let samples: Vec<RoadSample> = input["samples"]
            .as_array()
            .unwrap()
            .iter()
            .map(|s| {
                let s = fs(s);
                RoadSample { x: s[0], y: s[1], elevation_m: s[2] }
            })
            .collect();
        let r = Route::new(&name, &name, RouteStyle::default(), &samples, input["isLoop"].as_bool().unwrap());
        let points: Vec<Value> =
            r.points.iter().map(|p| json!([p.distance_m, p.x, p.y, p.elevation_m, p.grade, p.heading])).collect();
        same(&name, "points", &Value::Array(points), &output["points"], 0.0);
        same(&name, "climbs", &climbs_json(&r.climbs), &output["climbs"], 0.0);
        same(&name, "steady", &climbs_json(&r.steady_sections), &output["steadySections"], 0.0);
    }
}
