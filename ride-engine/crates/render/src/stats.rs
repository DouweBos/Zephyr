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

/// Draws counted from now on go to `part`.
pub fn part(label: &'static str) {
    PART.with(|p| *p.borrow_mut() = label);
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
