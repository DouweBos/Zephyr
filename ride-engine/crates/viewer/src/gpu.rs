//! The device, an offscreen target and its read-back, and the GPU timer's frame time: what stills and timings share.

pub const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8UnormSrgb;

pub struct Gpu {
    pub device: wgpu::Device,
    pub queue: wgpu::Queue,
    pub backend: wgpu::Backend,
}

impl Gpu {
    /// The primary backend (Metal here), or GL, the one WebGL2 browsers get; timestamp queries where the GPU has them.
    pub fn new(gl: bool) -> Result<Gpu, String> {
        let backends = if gl { wgpu::Backends::GL } else { wgpu::Backends::PRIMARY };
        let instance = wgpu::Instance::new(wgpu::InstanceDescriptor { backends, ..wgpu::InstanceDescriptor::new_without_display_handle() });
        let adapter = pollster::block_on(instance.request_adapter(&Default::default())).map_err(|e| e.to_string())?;
        let limits = if gl { wgpu::Limits::downlevel_webgl2_defaults() } else { wgpu::Limits::default() };
        let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
            required_features: adapter.features() & wgpu::Features::TIMESTAMP_QUERY,
            required_limits: limits.using_resolution(adapter.limits()),
            ..Default::default()
        }))
        .map_err(|e| e.to_string())?;
        Ok(Gpu { device, queue, backend: adapter.get_info().backend })
    }

    /// A renderer with the GPU timer on where the device has it.
    pub fn renderer(&self) -> render::Renderer {
        let mut renderer = render::Renderer::new(&self.device, &self.queue, FORMAT);
        renderer.enable_gpu_timer(&self.device, &self.queue);
        renderer
    }

    /// A texture to render into and read back.
    pub fn target(&self, (width, height): (u32, u32)) -> wgpu::Texture {
        self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("shot"),
            size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: FORMAT,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
            texture_binding_view_dimension: None,
        })
    }

    pub fn wait(&self) {
        let _ = self.device.poll(wgpu::PollType::wait_indefinitely());
    }

    /// One frame rendered alone and timed by the GPU timer: its passes' milliseconds, summed (the whole frame's span
    /// left out of the sum but kept in the list), and the CPU's milliseconds encoding and submitting it; None without a timer.
    pub fn timed_frame(&self, renderer: &mut render::Renderer, scene: &render::Scene, view: &wgpu::TextureView, size: (u32, u32)) -> Option<(f32, Vec<(&'static str, f32)>, f32)> {
        let started = std::time::Instant::now();
        renderer.render(&self.device, &self.queue, scene, view, size);
        let cpu = started.elapsed().as_secs_f32() * 1000.0;
        let passes = renderer.timer.as_ref()?.read(&self.device);
        Some((passes.iter().filter(|p| p.0 != render::timer::FRAME).map(|p| p.1).sum(), passes, cpu))
    }

    pub fn read_back(&self, texture: &wgpu::Texture, (width, height): (u32, u32)) -> Result<image::RgbaImage, String> {
        let row = (width * 4).next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
        let buffer = self.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("read back"),
            size: (row * height) as u64,
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
            mapped_at_creation: false,
        });
        let mut encoder = self.device.create_command_encoder(&Default::default());
        encoder.copy_texture_to_buffer(
            texture.as_image_copy(),
            wgpu::TexelCopyBufferInfo {
                buffer: &buffer,
                layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(row), rows_per_image: Some(height) },
            },
            wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
        );
        self.queue.submit([encoder.finish()]);
        buffer.slice(..).map_async(wgpu::MapMode::Read, |_| {});
        self.wait();
        let mapped = buffer.slice(..).get_mapped_range().map_err(|e| e.to_string())?;
        let mut pixels = Vec::with_capacity((width * height * 4) as usize);
        for y in 0..height as usize {
            pixels.extend_from_slice(&mapped[y * row as usize..y * row as usize + width as usize * 4]);
        }
        image::RgbaImage::from_raw(width, height, pixels).ok_or_else(|| "bad image size".into())
    }
}

/// The median of `values` (sorted in place); 0 when empty.
pub fn median(values: &mut [f32]) -> f32 {
    if values.is_empty() {
        return 0.0;
    }
    values.sort_by(f32::total_cmp);
    let n = values.len();
    if n % 2 == 1 { values[n / 2] } else { (values[n / 2 - 1] + values[n / 2]) / 2.0 }
}
