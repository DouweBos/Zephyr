//! GPU time per pass from timestamp queries, where the device has them: what the frame budget is spent on.

use std::cell::{Cell, RefCell};

const CAPACITY: u32 = 32;
/// The label `read` gives the whole frame, first pass's start to last pass's end.
pub const FRAME: &str = "frame";

pub struct GpuTimer {
    set: wgpu::QuerySet,
    resolve: wgpu::Buffer,
    readback: wgpu::Buffer,
    period_ns: f32,
    next: Cell<u32>,
    labels: RefCell<Vec<(&'static str, u32, u32)>>,
}

impl GpuTimer {
    /// None when the device wasn't created with `Features::TIMESTAMP_QUERY`.
    pub fn new(device: &wgpu::Device, queue: &wgpu::Queue) -> Option<Self> {
        if !device.features().contains(wgpu::Features::TIMESTAMP_QUERY) {
            return None;
        }
        let buffer = |label, usage| {
            device.create_buffer(&wgpu::BufferDescriptor { label: Some(label), size: CAPACITY as u64 * 8, usage, mapped_at_creation: false })
        };
        Some(Self {
            set: device.create_query_set(&wgpu::QuerySetDescriptor { label: Some("timer"), ty: wgpu::QueryType::Timestamp, count: CAPACITY }),
            resolve: buffer("timer resolve", wgpu::BufferUsages::QUERY_RESOLVE | wgpu::BufferUsages::COPY_SRC),
            readback: buffer("timer readback", wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ),
            period_ns: queue.get_timestamp_period(),
            next: Cell::new(0),
            labels: RefCell::new(Vec::new()),
        })
    }

    fn slot(&self) -> u32 {
        let i = self.next.get();
        self.next.set(i + 1);
        i
    }

    /// Timestamps round a whole pass.
    pub fn pass(&self, label: &'static str) -> Option<wgpu::RenderPassTimestampWrites<'_>> {
        self.span(label, true, true)
    }

    /// Timestamps for a span of several passes: `start` on its first pass, `!start` on its last.
    pub fn span(&self, label: &'static str, start: bool, end: bool) -> Option<wgpu::RenderPassTimestampWrites<'_>> {
        // A pass in the middle of a span writes nothing.
        if self.next.get() + 2 > CAPACITY || !(start || end) {
            return None;
        }
        let (mut b, mut e) = (None, None);
        if start {
            b = Some(self.slot());
            self.labels.borrow_mut().push((label, b.unwrap(), u32::MAX));
        }
        if end {
            e = Some(self.slot());
            if let Some(entry) = self.labels.borrow_mut().iter_mut().rev().find(|l| l.0 == label) {
                entry.2 = e.unwrap();
            }
        }
        Some(wgpu::RenderPassTimestampWrites { query_set: &self.set, beginning_of_pass_write_index: b, end_of_pass_write_index: e })
    }

    pub fn resolve(&self, encoder: &mut wgpu::CommandEncoder) {
        let n = self.next.get();
        if n > 0 {
            encoder.resolve_query_set(&self.set, 0..n, &self.resolve, 0);
            encoder.copy_buffer_to_buffer(&self.resolve, 0, &self.readback, 0, n as u64 * 8);
        }
    }

    /// Waits for the last frame's timings: each label's milliseconds. For tools, not the frame loop.
    pub fn read(&self, device: &wgpu::Device) -> Vec<(&'static str, f32)> {
        let slice = self.readback.slice(..);
        slice.map_async(wgpu::MapMode::Read, |_| {});
        let _ = device.poll(wgpu::PollType::wait_indefinitely());
        let stamps: Vec<u64> = match slice.get_mapped_range() {
            Ok(range) => bytemuck::cast_slice(&range).to_vec(),
            Err(_) => return Vec::new(),
        };
        self.readback.unmap();
        let labels = self.labels.borrow();
        let done: Vec<_> = labels.iter().filter(|l| l.2 != u32::MAX).collect();
        let ms = |b: u64, e: u64| e.saturating_sub(b) as f32 * self.period_ns / 1e6;
        let mut out: Vec<_> = done.iter().map(|&&(label, b, e)| (label, ms(stamps[b as usize], stamps[e as usize]))).collect();
        // Passes overlap on the GPU, so their sum isn't the frame: the first start to the last end is.
        if let (Some(b), Some(e)) = (done.iter().map(|l| stamps[l.1 as usize]).min(), done.iter().map(|l| stamps[l.2 as usize]).max()) {
            out.push((FRAME, ms(b, e)));
        }
        drop(labels);
        self.reset();
        out
    }

    /// Starts a frame's numbering over.
    pub fn reset(&self) {
        self.next.set(0);
        self.labels.borrow_mut().clear();
    }
}
