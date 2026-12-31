//! A rider's drawn distance from frame to frame. The sim moves at 20 Hz and corrects riders now and then (a bot
//! dropped back off a wheel, moved up onto one), so carrying its distance on by speed between ticks inched a rider
//! forward and snapped them back at the next tick. Drawn behind instead, on a quadratic B-spline through the sim's
//! last three distances, a rider moves as the sim did with no corner in their speed at a tick: a correction becomes a
//! short, even ease rather than a jolt. Their lane glides the same way, so a move across the road never steps.

/// A jump this big (a rejoin, a new rider in the slot) is taken at once.
pub const SNAP_M: f64 = 5.0;

#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Glide {
    /// The rider it follows, their distance at the sim's last three ticks (oldest first), and where it last drew them.
    last: Option<(i64, [f64; 3], f64)>,
}

impl Glide {
    /// Where it drew its rider last.
    pub fn shown(&self) -> Option<f64> {
        self.last.map(|l| l.2)
    }

    /// Where to draw rider `id`, at `distance` after the sim's last tick, `into` that tick's way to the next (0 to 1);
    /// `ticked` when the sim has ticked since the last frame. Never back down the road while `moving`.
    pub fn step(&mut self, id: i64, distance: f64, into: f64, ticked: bool, moving: bool) -> f64 {
        let (p, was) = match self.last {
            Some((who, p, was)) if who == id && (distance - p[2]).abs() < SNAP_M => {
                if ticked { ([p[1], p[2], distance], was) } else { (p, was) }
            }
            _ => ([distance; 3], f64::NEG_INFINITY),
        };
        // From the middle of the older pair to the middle of the newer: on through the ticks with a steady speed.
        let t = into.clamp(0.0, 1.0);
        let mut shown = p[0] * (1.0 - t).powi(2) / 2.0 + p[1] * (0.5 + t - t * t) + p[2] * t * t / 2.0;
        if moving {
            shown = shown.max(was);
        }
        self.last = Some((id, p, shown));
        shown
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_rider_drawn_between_ticks_glides_through_a_correction_back() {
        let mut g = Glide::default();
        let (step, dt) = (0.05, 1.0 / 144.0);
        let (mut sim, mut since, mut last) = (0.0, 0.0, f64::NEG_INFINITY);
        for k in 0..2000 {
            since += dt;
            let mut ticked = false;
            while since >= step {
                since -= step;
                sim += 10.0 * step;
                // Every two seconds the sim drops the rider back 10 cm off a wheel.
                if k % 288 == 287 {
                    sim -= 0.1;
                }
                ticked = true;
            }
            let shown = g.step(1, sim, since / step, ticked, true);
            assert!(shown >= last, "frame {k}: {shown} after {last}");
            assert!(sim - shown <= 1.5 * 10.0 * step + 0.1 + 1e-9 && shown <= sim + 1e-9, "frame {k}: {shown} vs {sim}");
            if k > 0 {
                // Steady: no frame moves more than a frame's riding and a share of the correction.
                assert!(shown - last <= 10.0 * dt * 1.5 + 1e-9, "frame {k} jumped {}", shown - last);
            }
            last = shown;
        }
        assert_eq!(g.step(2, 500.0, 0.5, false, true), 500.0, "another rider in the slot is drawn where they are");
    }
}
