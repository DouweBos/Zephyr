//! The ride drawn frame by frame as the app drives it: what the camera's subject does between the sim's ticks.

use super::host::{RideHost, Setup};
use super::pose::Poser;
use super::trainer::{Role, TrainerLink};
use serde_json::json;
use sim::route::{RoadSample, Route, RouteStyle};

fn host() -> (RideHost, TrainerLink) {
    let samples: Vec<RoadSample> = (0..=100).map(|k| RoadSample { x: k as f64 * 50.0, y: 0.0, elevation_m: 2.0 }).collect();
    let route = Route::new("flat", "Flat", RouteStyle::default(), &samples, false);
    let route: serde_json::Value = serde_json::from_str(&crate::route_json::route_to_json(&route)).unwrap();
    let setup = json!({ "route": route, "ftp": 250.0, "kg": 72.0, "thresholdHR": 170.0, "day": 9000 });
    let mut link = TrainerLink::default();
    link.connected(Role::Trainer, "KICKR", &["2ad2".into(), "2ad9".into()]);
    link.notify(Role::Trainer, "2AD9", &[0x80, 0x00, 0x01], 0.0);
    (RideHost::new(serde_json::from_value::<Setup>(setup).unwrap()).unwrap(), link)
}

fn pedal(link: &mut TrainerLink, at: f64) {
    let flags: u16 = 0x0004 | 0x0040;
    link.notify(Role::Trainer, "2AD2", &[flags as u8, (flags >> 8) as u8, 0xC4, 0x09, 180, 0, 220, 0], at);
}

fn flat(_: f32, _: f32) -> f32 {
    f32::NEG_INFINITY
}

/// The subject's drawn x (the flat route runs east) over `frames` frames `dt` apart, the host advanced by `advance`.
fn drawn(frames: usize, dt: f64, mut advance: impl FnMut(usize, f64, &mut RideHost, &mut TrainerLink)) -> Vec<f32> {
    let (mut host, mut link) = host();
    let mut poser = Poser::new(&[1.0]);
    // Up to speed first, ticked as the app does.
    for k in 0..400 {
        pedal(&mut link, k as f64 * 0.05);
        host.advance(0.05, &mut link, k as f64 * 0.05, 1.7e9);
    }
    (0..frames)
        .map(|k| {
            let t = 20.0 + k as f64 * dt;
            pedal(&mut link, t);
            advance(k, t, &mut host, &mut link);
            poser.frame(&host.session, host.clock(), host.since_tick, None, dt as f32, &flat);
            poser.subject.unwrap().position.x
        })
        .collect()
}

#[test]
fn ticked_by_its_own_twenty_hertz_timer_the_ride_moves_in_steps() {
    // The app's ticker: 50 ms of ride every 50 ms (here every sixth 120 Hz frame), frames between it.
    let xs = drawn(240, 1.0 / 120.0, |k, t, host, link| {
        if k % 6 == 0 {
            host.advance(0.05, link, t, 1.7e9);
        }
    });
    let still = xs.windows(2).filter(|w| (w[1] - w[0]).abs() < 1e-4).count();
    assert!(still > 150, "{still} of 239 frames repeat the last");
}

#[test]
fn ticked_by_the_frame_the_subject_moves_every_frame_by_about_the_same() {
    let dt = 1.0 / 120.0;
    let xs = drawn(600, dt, |_, t, host, link| host.advance(dt, link, t, 1.7e9));
    // From the second tick on: the glide needs two of the sim's distances to draw between.
    let steps: Vec<f32> = xs[12..].windows(2).map(|w| w[1] - w[0]).collect();
    let mean = steps.iter().sum::<f32>() / steps.len() as f32;
    assert!(mean > 0.03, "riding: {mean} m a frame");
    for (k, s) in steps.iter().enumerate() {
        assert!((s - mean).abs() < mean * 0.25, "frame {k} moved {s} m, the mean {mean}");
    }
}

#[test]
fn uneven_frames_still_glide() {
    // A display link whose frames come 7 to 11 ms apart, as ProMotion's do under load.
    let gaps = [0.008, 0.011, 0.007, 0.0095, 0.0083, 0.0105];
    let (mut host, mut link) = host();
    let mut poser = Poser::new(&[1.0]);
    for k in 0..400 {
        pedal(&mut link, k as f64 * 0.05);
        host.advance(0.05, &mut link, k as f64 * 0.05, 1.7e9);
    }
    let (mut t, mut last) = (20.0, None::<f32>);
    for k in 0..600 {
        let dt = gaps[k % gaps.len()];
        t += dt;
        pedal(&mut link, t);
        host.advance(dt, &mut link, t, 1.7e9);
        poser.frame(&host.session, host.clock(), host.since_tick, None, dt as f32, &flat);
        let x = poser.subject.unwrap().position.x;
        if let Some(was) = last.filter(|_| k > 12) {
            let speed = (x - was) / dt as f32;
            assert!(speed > host.session.speed as f32 * 0.7 && speed < host.session.speed as f32 * 1.3, "frame {k}: {speed} m/s at {}", host.session.speed);
        }
        last = Some(x);
    }
}
