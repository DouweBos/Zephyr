//! Draw calls, instances and triangles per part of the frame, for tools measuring where a frame goes (`RIDE_SPLIT`).

use std::cell::RefCell;

#[derive(Clone, Copy, Debug, Default)]
pub struct Counts {
    pub draws: u32,
    pub instances: u64,
    pub triangles: u64,
}

thread_local! {
    static PART: RefCell<&'static str> = const { RefCell::new("other") };
    static COUNTS: RefCell<Vec<(&'static str, Counts)>> = const { RefCell::new(Vec::new()) };
}

/// Draws counted from now on go to `part`, and the CPU's time (`lap`) too.
pub fn part(label: &'static str) {
    PART.with(|p| *p.borrow_mut() = label);
    lap(label);
}

/// One draw of `indices` indices, `instances` times.
pub fn count(indices: u32, instances: u32) {
    let label = PART.with(|p| *p.borrow());
    COUNTS.with(|c| {
        let mut c = c.borrow_mut();
        let at = match c.iter().position(|e| e.0 == label) {
            Some(i) => i,
            None => {
                c.push((label, Counts::default()));
                c.len() - 1
            }
        };
        let e = &mut c[at].1;
        e.draws += 1;
        e.instances += instances as u64;
        e.triangles += indices as u64 / 3 * instances as u64;
    });
}

/// The last frame's counts by part, taken.
pub fn take() -> Vec<(&'static str, Counts)> {
    COUNTS.with(|c| std::mem::take(&mut *c.borrow_mut()))
}

pub(crate) fn reset() {
    COUNTS.with(|c| c.borrow_mut().clear());
    part("other");
}

// CPU time per part of the last frame (`lap`), for tools hunting slow frames.
#[cfg(not(target_arch = "wasm32"))]
thread_local! {
    static LAPS: RefCell<(Option<(std::time::Instant, &'static str)>, Vec<(&'static str, f32)>)> = const { RefCell::new((None, Vec::new())) };
}

/// Ends the CPU part running (if any) and starts `label`'s; "" ends it without starting another.
pub fn lap(label: &'static str) {
    #[cfg(not(target_arch = "wasm32"))]
    LAPS.with(|l| {
        let mut l = l.borrow_mut();
        let now = std::time::Instant::now();
        if let Some((since, running)) = l.0.take() {
            let ms = (now - since).as_secs_f32() * 1000.0;
            match l.1.iter_mut().find(|e| e.0 == running) {
                Some(e) => e.1 += ms,
                None => l.1.push((running, ms)),
            }
        }
        if !label.is_empty() {
            l.0 = Some((now, label));
        }
    });
    #[cfg(target_arch = "wasm32")]
    let _ = label;
}

/// The CPU parts' milliseconds since the last take.
pub fn laps() -> Vec<(&'static str, f32)> {
    #[cfg(not(target_arch = "wasm32"))]
    return LAPS.with(|l| std::mem::take(&mut l.borrow_mut().1));
    #[cfg(target_arch = "wasm32")]
    Vec::new()
}
