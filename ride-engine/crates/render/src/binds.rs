//! What a render pass has bound, so a run of draws sharing buffers and bind groups sets each once: wgpu replays and
//! checks every command when the frame's encoder finishes, the CPU's largest cost in a busy frame.

/// The bindings set through it since the pass began (or `forget`).
#[derive(Default)]
pub struct Binds {
    groups: [Option<wgpu::BindGroup>; 4],
    vertices: [Option<(wgpu::Buffer, u64, Option<u64>)>; 2],
    indices: Option<wgpu::Buffer>,
    /// Whether draws may start at an instance (not on WebGL2), so one bound instance buffer serves every run in it.
    pub first_instance: bool,
}

impl Binds {
    pub fn new(device: &wgpu::Device) -> Binds {
        Binds::with(device.adapter_info().backend != wgpu::Backend::Gl)
    }

    pub fn with(first_instance: bool) -> Binds {
        Binds { first_instance, ..Default::default() }
    }

    pub fn group(&mut self, pass: &mut wgpu::RenderPass<'_>, slot: u32, group: &wgpu::BindGroup) {
        let bound = &mut self.groups[slot as usize];
        if bound.as_ref() != Some(group) {
            pass.set_bind_group(slot, group, &[]);
            *bound = Some(group.clone());
        }
    }

    /// Binds `buffer` from `offset` (`size` bytes, or to its end) to vertex slot `slot`.
    pub fn vertices(&mut self, pass: &mut wgpu::RenderPass<'_>, slot: u32, buffer: &wgpu::Buffer, offset: u64, size: Option<u64>) {
        let bound = &mut self.vertices[slot as usize];
        if !bound.as_ref().is_some_and(|(b, o, s)| b == buffer && *o == offset && *s == size) {
            pass.set_vertex_buffer(slot, match size {
                Some(size) => buffer.slice(offset..offset + size),
                None => buffer.slice(offset..),
            });
            *bound = Some((buffer.clone(), offset, size));
        }
    }

    pub fn indices(&mut self, pass: &mut wgpu::RenderPass<'_>, buffer: &wgpu::Buffer) {
        if self.indices.as_ref() != Some(buffer) {
            pass.set_index_buffer(buffer.slice(..), wgpu::IndexFormat::Uint32);
            self.indices = Some(buffer.clone());
        }
    }

    /// Draws `count` instances from `first` of `instances` (a stride of `stride` bytes) in slot 1: from the whole
    /// buffer where draws may start at an instance, from a slice of it otherwise.
    pub fn instanced(
        &mut self,
        pass: &mut wgpu::RenderPass<'_>,
        instances: &wgpu::Buffer,
        stride: u64,
        (first, count): (u32, u32),
        indices: std::ops::Range<u32>,
    ) {
        if self.first_instance {
            self.vertices(pass, 1, instances, 0, None);
            pass.draw_indexed(indices, 0, first..first + count);
        } else {
            self.vertices(pass, 1, instances, first as u64 * stride, Some(count as u64 * stride));
            pass.draw_indexed(indices, 0, 0..count);
        }
    }

}
