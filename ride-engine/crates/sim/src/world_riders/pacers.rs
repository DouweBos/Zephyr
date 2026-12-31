//! The pacers: six riders on a fixed W/kg ladder, each riding their own route all day with a group following them,
//! where they are at any hour worked out from their pace round it, so a ride finds them where the day has taken them.

use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

use serde::Serialize;

use crate::partner::{shape, KG};
use crate::physics::RidePhysics;
use crate::route::Route;

/// Pacers' ids: one each from here.
pub const PACER_IDS: i64 = 900;
/// How many riders follow a pacer at most and at least.
pub const FOLLOWERS: (usize, usize) = (8, 15);

#[derive(Debug, Clone, Copy, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Pacer {
    pub id: i64,
    pub name: &'static str,
    pub country: &'static str,
    pub watts_per_kg: f64,
    #[serde(rename = "routeID")]
    pub route_id: &'static str,
    /// Their kit's colour, 0 to 5, the app's palette for pacers.
    pub look: u8,
}

pub const PACERS: [Pacer; 6] = [
    Pacer { id: PACER_IDS, name: "Wren Calloway", country: "NL", watts_per_kg: 1.5, route_id: "polder-ring", look: 0 },
    Pacer { id: PACER_IDS + 1, name: "Ansel Hart", country: "GB", watts_per_kg: 2.2, route_id: "harbour-loop", look: 1 },
    Pacer { id: PACER_IDS + 2, name: "Marit Dahl", country: "NO", watts_per_kg: 2.8, route_id: "windmill-run", look: 2 },
    Pacer { id: PACER_IDS + 3, name: "Oren Vale", country: "US", watts_per_kg: 3.3, route_id: "ridgeway", look: 3 },
    Pacer { id: PACER_IDS + 4, name: "Juno Pell", country: "BE", watts_per_kg: 3.8, route_id: "lighthouse-loop", look: 4 },
    Pacer { id: PACER_IDS + 5, name: "Tavi Rook", country: "IT", watts_per_kg: 4.3, route_id: "col-du-vent", look: 5 },
];

pub fn pacer(id: i64) -> Option<&'static Pacer> {
    PACERS.iter().find(|p| p.id == id)
}

/// A power as a share of FTP named by Coggan's zone it falls in.
pub fn zone(share: f64) -> &'static str {
    match share {
        s if s < 0.56 => "Recovery",
        s if s < 0.76 => "Endurance",
        s if s < 0.91 => "Tempo",
        s if s < 1.06 => "Threshold",
        s if s < 1.21 => "VO2max",
        _ => "Anaerobic",
    }
}

/// What a pacer's pace is for a rider of `ftp` and `kg`.
pub fn zone_for(pacer: &Pacer, ftp: f64, kg: f64) -> &'static str {
    zone(pacer.watts_per_kg * kg / ftp.max(1.0))
}

/// The pacer nearest a steady session's target W/kg.
pub fn suggested(target_wkg: f64) -> &'static Pacer {
    PACERS.iter().min_by(|a, b| (a.watts_per_kg - target_wkg).abs().total_cmp(&(b.watts_per_kg - target_wkg).abs())).unwrap()
}

/// A pacer's ladder card as the apps list it: who, how hard, where, and what it is for you.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PacerCard {
    #[serde(flatten)]
    pub pacer: Pacer,
    pub zone: &'static str,
    pub suggested: bool,
}

/// The ladder for a rider, the pacer for a steady session's target marked.
pub fn ladder(ftp: f64, kg: f64, steady_target: Option<f64>) -> Vec<PacerCard> {
    let pick = steady_target.map(|t| suggested(t).id);
    PACERS.iter().map(|p| PacerCard { pacer: *p, zone: zone_for(p, ftp, kg), suggested: Some(p.id) == pick }).collect()
}

/// A pacer's lap ridden a second at a time from the line: the distance at each second, so the hour gives the place.
#[derive(Debug, Clone, PartialEq)]
pub struct Lap {
    pub at: Vec<f64>,
    pub length_m: f64,
}

impl Lap {
    pub fn ride(route: &Route, watts_per_kg: f64) -> Self {
        let physics = RidePhysics::new(KG);
        let length_m = route.length_m();
        let power = |grade: f64| watts_per_kg * KG * shape(grade);
        // From the line at the speed its road holds, as the lap starts all day.
        let (mut d, mut at) = (0.0, vec![0.0]);
        let mut speed = physics.steady_speed(power(route.smoothed_grade(0.0, 30.0)), route.smoothed_grade(0.0, 30.0), 0.0);
        while d < length_m && at.len() < 40_000 {
            let grade = route.smoothed_grade(d, 30.0);
            for _ in 0..4 {
                speed = physics.advance(speed, power(grade), grade, 0.0, 0.25);
            }
            d += speed;
            at.push(d.min(length_m));
        }
        Self { at, length_m }
    }

    /// `ride`, worked out once for every world on the same route: the lobby's riders are placed from these.
    pub fn shared(route: &Route, watts_per_kg: f64) -> Arc<Self> {
        static LAPS: Mutex<BTreeMap<(String, u64, i64), Arc<Lap>>> = Mutex::new(BTreeMap::new());
        let key = (route.id.clone(), route.length_m().to_bits(), (watts_per_kg * 100.0).round() as i64);
        if let Some(lap) = LAPS.lock().unwrap_or_else(|e| e.into_inner()).get(&key) {
            return lap.clone();
        }
        let lap = Arc::new(Self::ride(route, watts_per_kg));
        LAPS.lock().unwrap_or_else(|e| e.into_inner()).insert(key, lap.clone());
        lap
    }

    /// The second into the lap it reaches `d` metres.
    pub fn second_at(&self, d: f64) -> f64 {
        let k = self.at.partition_point(|&x| x < d);
        if k == 0 {
            return 0.0;
        }
        if k >= self.at.len() {
            return self.seconds();
        }
        let (a, b) = (self.at[k - 1], self.at[k]);
        (k - 1) as f64 + if b > a { (d - a) / (b - a) } else { 0.0 }
    }

    pub fn seconds(&self) -> f64 {
        (self.at.len() - 1) as f64
    }

    /// Where the pacer is `second` seconds into the day.
    pub fn distance(&self, second: f64) -> f64 {
        let t = second.rem_euclid(self.seconds().max(1.0));
        let k = t as usize;
        let f = t - k as f64;
        let a = self.at[k.min(self.at.len() - 1)];
        let b = self.at[(k + 1).min(self.at.len() - 1)];
        a + (b - a) * f
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_pacers_zone_for_you_comes_from_your_ftp_and_weight() {
        let ansel = &PACERS[1];
        assert_eq!(zone_for(ansel, 250.0, 72.0), "Endurance");
        assert_eq!(zone_for(ansel, 160.0, 72.0), "Threshold");
        assert_eq!(zone_for(ansel, 350.0, 72.0), "Recovery");
        assert_eq!(zone_for(&PACERS[5], 250.0, 72.0), "Anaerobic");
    }

    #[test]
    fn a_steady_session_suggests_the_pacer_nearest_its_target() {
        assert_eq!(suggested(2.4).name, "Ansel Hart");
        assert_eq!(suggested(1.6).name, "Wren Calloway");
        let cards = ladder(250.0, 72.0, Some(2.6));
        assert_eq!(cards.iter().filter(|c| c.suggested).map(|c| c.pacer.name).collect::<Vec<_>>(), vec!["Marit Dahl"]);
        assert!(ladder(250.0, 72.0, None).iter().all(|c| !c.suggested));
    }
}
