//! Quality tiers for an iPad or iPhone running hot or saving power: each sets the frame rate dynamic resolution holds
//! to, the render scale's range, whether the ground cover draws and how far the world draws. The Mac stays on Full.
//! The draw distance is one scale: the stream's lead ahead and the ground cover's reach and grow-in multiply by it.

use crate::{DynamicResolution, Engine};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
#[repr(u8)]
pub enum QualityTier {
    /// 60 Hz at up to full resolution.
    #[default]
    Full = 0,
    /// 60 Hz at a lower resolution: a warm device.
    Balanced = 1,
    /// 30 Hz at a lower resolution still, with no ground cover: a hot device or Low Power Mode.
    Saver = 2,
}

impl QualityTier {
    /// An unknown value is the highest it could mean, Saver, so a newer app never runs a hot device harder.
    pub fn from_u8(value: u8) -> Self {
        match value {
            0 => Self::Full,
            1 => Self::Balanced,
            _ => Self::Saver,
        }
    }

    /// The frame interval dynamic resolution holds, in milliseconds.
    pub fn frame_budget_ms(self) -> f32 {
        match self {
            Self::Full | Self::Balanced => 1000.0 / 60.0,
            Self::Saver => 1000.0 / 30.0,
        }
    }

    /// The render scale's floor and ceiling; the temporal resolve upsamples the rest.
    pub fn resolution(self) -> (f32, f32) {
        match self {
            Self::Full => (0.75, 1.0),
            Self::Balanced => (0.65, 0.9),
            Self::Saver => (0.5, 0.75),
        }
    }

    /// The share of full draw distance: Balanced somewhat shorter, Saver clearly.
    pub fn draw_distance(self) -> DrawDistance {
        DrawDistance {
            scale: match self {
                Self::Full => 1.0,
                Self::Balanced => 0.8,
                Self::Saver => 0.6,
            },
        }
    }

    pub fn ground_cover(self) -> bool {
        self != Self::Saver
    }

    /// Dynamic resolution for this tier, starting at its ceiling.
    pub fn dynamic_resolution(self) -> DynamicResolution {
        let (min, max) = self.resolution();
        let mut resolution = DynamicResolution::default();
        (resolution.budget_ms, resolution.scale, resolution.min, resolution.max) = (self.frame_budget_ms(), max, min, max);
        resolution
    }
}

/// One scale the stream's lead and the ground cover's ranges (shrubs, hedges, vines, far trees, farms) multiply by.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DrawDistance {
    pub scale: f32,
}

impl DrawDistance {
    pub const FULL: Self = Self { scale: 1.0 };

    /// A cut-off or radius at this draw distance.
    pub fn metres(self, full: f32) -> f32 {
        full * self.scale
    }
}

impl Default for DrawDistance {
    fn default() -> Self {
        Self::FULL
    }
}

impl Engine {
    /// Moves to `tier` from the next frame. An engine without dynamic resolution (a still) keeps its fixed scale.
    pub fn set_quality(&mut self, tier: QualityTier) {
        if let Some(resolution) = &mut self.resolution {
            let (min, max) = tier.resolution();
            resolution.budget_ms = tier.frame_budget_ms();
            resolution.min = min;
            resolution.max = max;
            resolution.scale = resolution.scale.clamp(min, max);
            self.renderer.render_scale = resolution.scale;
        }
        self.renderer.ground_cover = tier.ground_cover();
        self.draw_distance = tier.draw_distance();
        self.renderer.draw_distance = self.draw_distance.scale;
        #[cfg(not(target_arch = "wasm32"))]
        if let Some(world) = &mut self.world {
            world.draw_distance = self.draw_distance.scale as f64;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_tier_sets_its_frame_budget_and_resolution() {
        assert_eq!(QualityTier::Full.frame_budget_ms(), 1000.0 / 60.0);
        assert_eq!(QualityTier::Balanced.frame_budget_ms(), 1000.0 / 60.0);
        assert_eq!(QualityTier::Saver.frame_budget_ms(), 1000.0 / 30.0);
        let tiers = [QualityTier::Full, QualityTier::Balanced, QualityTier::Saver];
        for pair in tiers.windows(2) {
            let (a, b) = (pair[0].resolution(), pair[1].resolution());
            assert!(b.0 < a.0 && b.1 < a.1, "{:?} should render below {:?}", pair[1], pair[0]);
        }
        assert_eq!(QualityTier::Full.resolution(), (0.75, 1.0), "Full is the Mac's dynamic resolution");
        assert!(QualityTier::Full.ground_cover() && QualityTier::Balanced.ground_cover() && !QualityTier::Saver.ground_cover());
    }

    #[test]
    fn a_tiers_dynamic_resolution_holds_its_range_under_slow_frames() {
        let mut saver = QualityTier::Saver.dynamic_resolution();
        assert_eq!(saver.scale, 0.75);
        for _ in 0..300 {
            saver.update(100.0);
        }
        assert_eq!(saver.scale, 0.5);
        // 30 Hz frames hold Saver's budget, so it climbs back to its ceiling and no further.
        for _ in 0..600 {
            saver.update(33.0);
        }
        assert_eq!(saver.scale, 0.75);
    }

    #[test]
    fn warmer_tiers_draw_shorter() {
        assert_eq!(QualityTier::Full.draw_distance(), DrawDistance::FULL, "Full is the Mac's draw distance");
        let (full, balanced, saver) = (QualityTier::Full.draw_distance(), QualityTier::Balanced.draw_distance(), QualityTier::Saver.draw_distance());
        assert!(saver.scale < balanced.scale && balanced.scale < full.scale);
        assert!(balanced.scale >= 0.75, "Balanced is only somewhat shorter");
        assert!(saver.scale <= 0.65, "Saver is clearly shorter");
        assert_eq!(saver.metres(720.0), 720.0 * saver.scale);
        assert_eq!(full.metres(720.0), 720.0);
    }

    #[test]
    fn unknown_values_mean_saver() {
        assert_eq!(QualityTier::from_u8(0), QualityTier::Full);
        assert_eq!(QualityTier::from_u8(1), QualityTier::Balanced);
        assert_eq!(QualityTier::from_u8(2), QualityTier::Saver);
        assert_eq!(QualityTier::from_u8(9), QualityTier::Saver);
    }
}
