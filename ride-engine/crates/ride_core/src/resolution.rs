//! Dynamic resolution: the scene's render scale follows the frame time, and the temporal resolve upsamples to the
//! screen, so a slow GPU keeps its frame rate and a fast one renders at full size. It stops at three quarters: below
//! that riders' helmets and wheels break up into blocks however the resolve upsamples.

pub struct DynamicResolution {
    /// The frame interval to hold, in milliseconds.
    pub budget_ms: f32,
    pub scale: f32,
    pub min: f32,
    pub max: f32,
    average: f32,
    calm: u32,
}

impl Default for DynamicResolution {
    fn default() -> Self {
        Self { budget_ms: 1000.0 / 60.0, scale: 1.0, min: 0.75, max: 1.0, average: 0.0, calm: 0 }
    }
}

impl DynamicResolution {
    /// Takes the last frame's interval and returns the scale for the next one. Drops fast when frames run long, and
    /// climbs back slowly once they've held the budget for a couple of seconds, so it doesn't hunt.
    pub fn update(&mut self, interval_ms: f32) -> f32 {
        if !(interval_ms.is_finite() && interval_ms > 0.0) || interval_ms > 250.0 {
            return self.scale;
        }
        self.average = if self.average == 0.0 { interval_ms } else { self.average * 0.9 + interval_ms * 0.1 };
        if self.average > self.budget_ms * 1.15 {
            self.scale = (self.scale * (self.budget_ms / self.average).sqrt()).max(self.min);
            self.average = self.budget_ms;
            self.calm = 0;
        } else if self.average < self.budget_ms * 1.05 {
            self.calm += 1;
            if self.calm as f32 * self.budget_ms > 2000.0 {
                self.scale = (self.scale + 0.05).min(self.max);
                self.calm = 0;
            }
        } else {
            self.calm = 0;
        }
        self.scale
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slow_frames_lower_the_scale_and_steady_ones_raise_it_back() {
        let mut r = DynamicResolution::default();
        for _ in 0..30 {
            r.update(30.0);
        }
        assert!(r.scale < 0.8, "{}", r.scale);
        assert!(r.scale >= r.min);
        let low = r.scale;
        for _ in 0..600 {
            r.update(16.0);
        }
        assert!(r.scale > low);
        assert!(r.scale <= r.max);
    }

    #[test]
    fn however_slow_the_frames_it_stops_at_three_quarters() {
        let mut r = DynamicResolution::default();
        for _ in 0..300 {
            r.update(100.0);
        }
        assert_eq!(r.scale, 0.75);
    }

    #[test]
    fn a_hitch_is_ignored() {
        let mut r = DynamicResolution::default();
        r.update(16.0);
        r.update(900.0);
        assert_eq!(r.scale, 1.0);
    }
}
