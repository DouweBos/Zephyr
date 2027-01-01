//! GPU resources let go of a few at a time: dropping hundreds of tiles' buffers at once (a cut through a gate
//! leaving a whole island behind) would stall the frame by milliseconds.

/// What each frame may spend freeing them.
#[cfg(not(target_arch = "wasm32"))]
const BUDGET: std::time::Duration = std::time::Duration::from_micros(500);
/// The web has no clock here: a few each frame.
#[cfg(target_arch = "wasm32")]
const PER_FRAME: usize = 16;

pub struct Retired<T> {
    items: Vec<T>,
}

impl<T> Default for Retired<T> {
    fn default() -> Self {
        Self { items: Vec::new() }
    }
}

impl<T> Retired<T> {
    pub fn push(&mut self, item: T) {
        self.items.push(item);
    }

    pub fn len(&self) -> usize {
        self.items.len()
    }

    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    /// Frees what it holds for up to the frame's budget, at least one.
    pub fn tidy(&mut self) {
        #[cfg(not(target_arch = "wasm32"))]
        {
            let started = std::time::Instant::now();
            while let Some(item) = self.items.pop() {
                drop(item);
                if started.elapsed() > BUDGET {
                    break;
                }
            }
        }
        #[cfg(target_arch = "wasm32")]
        for _ in 0..PER_FRAME {
            if self.items.pop().is_none() {
                break;
            }
        }
    }
}
