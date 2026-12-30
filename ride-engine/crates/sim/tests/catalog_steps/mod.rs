//! A few catalog workouts expanded by hand as the backend's `stepsFor(template, "indoor")` sends them, so the trainer
//! rules can be played without the TypeScript engine. Kinds follow its expansion: under 60% recovery, under 80% steady.
#![allow(dead_code)]

use sim::workout::{StepKind, WorkoutStep};

pub fn step(kind: StepKind, seconds: i64, low: f64, high: f64) -> WorkoutStep {
    WorkoutStep {
        kind,
        duration_sec: seconds,
        power_low: low,
        power_high: high,
        cadence: None,
        all_out: false,
        free_ride: false,
        max_sustainable: false,
        cues: vec![],
    }
}

fn warmup(minutes: i64) -> WorkoutStep {
    step(StepKind::Warmup, minutes * 60, 0.45, 0.7)
}

fn cooldown() -> WorkoutStep {
    step(StepKind::Cooldown, 600, 0.65, 0.4)
}

/// `wu15 5x(4@114-118, 4@50) cd10`
pub fn vo2_5x4() -> Vec<WorkoutStep> {
    let mut steps = vec![warmup(15)];
    for _ in 0..5 {
        steps.push(step(StepKind::Interval, 240, 1.14, 1.18));
        steps.push(step(StepKind::Recovery, 240, 0.5, 0.5));
    }
    steps.push(cooldown());
    steps
}

/// `wu20 3x(10s@140, 1@60) 5@60 20@!100 cd10`
pub fn test_ftp20() -> Vec<WorkoutStep> {
    let mut steps = vec![warmup(20)];
    for _ in 0..3 {
        steps.push(step(StepKind::Interval, 10, 1.4, 1.4));
        steps.push(step(StepKind::Steady, 60, 0.6, 0.6));
    }
    steps.push(step(StepKind::Steady, 300, 0.6, 0.6));
    steps.push(WorkoutStep { all_out: true, ..step(StepKind::Interval, 1200, 1.0, 1.0) });
    steps.push(cooldown());
    steps
}

/// `wu15 3x(1@95r60, 3@65r90) cd10`
pub fn torque_3x1() -> Vec<WorkoutStep> {
    let mut steps = vec![warmup(15)];
    for _ in 0..3 {
        steps.push(WorkoutStep { cadence: Some(60), ..step(StepKind::Interval, 60, 0.95, 0.95) });
        steps.push(WorkoutStep { cadence: Some(90), ..step(StepKind::Steady, 180, 0.65, 0.65) });
    }
    steps.push(cooldown());
    steps
}

/// `wu5 1@50 1@56 … 1@146 cd10`, the ramp test.
pub fn test_ramp() -> Vec<WorkoutStep> {
    let mut steps = vec![warmup(5)];
    for k in 0..17 {
        let share = (50 + 6 * k) as f64 / 100.0;
        let kind = if share < 0.6 { StepKind::Recovery } else if share < 0.8 { StepKind::Steady } else { StepKind::Interval };
        steps.push(step(kind, 60, share, share));
    }
    steps.push(cooldown());
    steps
}

/// `wu15 3x(13x(30s@118, 15s@50), 5@50) cd10`
pub fn vo2_3015_3x13() -> Vec<WorkoutStep> {
    let mut steps = vec![warmup(15)];
    for _ in 0..3 {
        for _ in 0..13 {
            steps.push(step(StepKind::Interval, 30, 1.18, 1.18));
            steps.push(step(StepKind::Recovery, 15, 0.5, 0.5));
        }
        steps.push(step(StepKind::Recovery, 300, 0.5, 0.5));
    }
    steps.push(cooldown());
    steps
}
