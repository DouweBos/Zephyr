//! Gallery stills (WorldLink's snap, as Zephyr World answers it): the scene through another camera, offscreen at its
//! own size, a few frames so the temporal resolve settles, written as a JPEG.

use glam::Mat4;

use crate::Engine;

/// Frames rendered before the still is read: one cycle of the jitter, for the history to converge.
const SETTLE_FRAMES: u32 = 8;

impl Engine {
    /// Draws the scene from `transform` (column-major camera-to-world) with `field_of_view`, at `size`, to a JPEG.
    pub fn still(&mut self, transform: [f32; 16], field_of_view: f32, size: (u32, u32), quality: u8, path: &str) -> Result<(), String> {
        let (width, height) = (size.0.max(1), size.1.max(1));
        let format = self.renderer.format;
        let texture = self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("still"),
            size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
            texture_binding_view_dimension: None,
        });
        let view = texture.create_view(&Default::default());
        let (camera, scale, frame) = (self.scene.camera, self.renderer.render_scale, self.renderer.frame());
        self.scene.camera.transform = Mat4::from_cols_slice(&transform);
        self.scene.camera.field_of_view = field_of_view;
        self.renderer.render_scale = 1.0;
        // On its own targets and history: drawing into the window's resized them and dropped its history, a hitch
        // and a speckled frame mid-ride.
        self.renderer.swap_view(&mut self.still_view);
        self.renderer.cut();
        for _ in 0..SETTLE_FRAMES {
            self.renderer.render(&self.device, &self.queue, &self.scene, &view, (width, height));
        }
        self.renderer.swap_view(&mut self.still_view);
        self.scene.camera = camera;
        self.renderer.render_scale = scale;
        self.renderer.set_frame(frame);
        let mut pixels = read_back(&self.device, &self.queue, &texture, (width, height))?;
        if matches!(format, wgpu::TextureFormat::Bgra8Unorm | wgpu::TextureFormat::Bgra8UnormSrgb) {
            pixels.chunks_exact_mut(4).for_each(|p| p.swap(0, 2));
        }
        let rgb: Vec<u8> = pixels.chunks_exact(4).flat_map(|p| [p[0], p[1], p[2]]).collect();
        // The gallery names a folder per ride and leaves making it to the renderer, as Zephyr World does.
        if let Some(dir) = std::path::Path::new(path).parent() {
            std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
        }
        let file = std::fs::File::create(path).map_err(|e| format!("{path}: {e}"))?;
        let mut encoder = image::codecs::jpeg::JpegEncoder::new_with_quality(std::io::BufWriter::new(file), quality.clamp(1, 100));
        encoder.encode(&rgb, width, height, image::ExtendedColorType::Rgb8).map_err(|e| e.to_string())
    }
}

pub(crate) fn read_back(device: &wgpu::Device, queue: &wgpu::Queue, texture: &wgpu::Texture, (width, height): (u32, u32)) -> Result<Vec<u8>, String> {
    let row = (width * 4).next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
    let buffer = device.create_buffer(&wgpu::BufferDescriptor {
        label: Some("still read back"),
        size: (row * height) as u64,
        usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
        mapped_at_creation: false,
    });
    let mut encoder = device.create_command_encoder(&Default::default());
    encoder.copy_texture_to_buffer(
        texture.as_image_copy(),
        wgpu::TexelCopyBufferInfo {
            buffer: &buffer,
            layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(row), rows_per_image: Some(height) },
        },
        wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
    );
    queue.submit([encoder.finish()]);
    buffer.slice(..).map_async(wgpu::MapMode::Read, |_| {});
    device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| e.to_string())?;
    let mapped = buffer.slice(..).get_mapped_range().map_err(|e| e.to_string())?;
    let mut pixels = Vec::with_capacity((width * height * 4) as usize);
    for y in 0..height as usize {
        pixels.extend_from_slice(&mapped[y * row as usize..y * row as usize + width as usize * 4]);
    }
    Ok(pixels)
}

#[cfg(all(test, not(target_arch = "wasm32")))]
mod tests {
    use super::*;

    #[test]
    fn a_still_leaves_the_windows_targets_and_history_as_they_were() {
        let instance = wgpu::Instance::default();
        let Ok(mut engine) = pollster::block_on(Engine::new(&instance, None, (640, 360))) else { return };
        let window = engine.device.create_texture(&wgpu::TextureDescriptor {
            label: None,
            size: wgpu::Extent3d { width: 640, height: 360, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: engine.renderer.format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
            view_formats: &[],
            texture_binding_view_dimension: None,
        });
        let view = window.create_view(&Default::default());
        for _ in 0..2 {
            engine.renderer.render(&engine.device, &engine.queue, &engine.scene, &view, (640, 360));
        }
        let (before, frame) = (engine.renderer.view_state(), engine.renderer.frame());
        let path = std::env::temp_dir().join(format!("still-view-{}.jpg", std::process::id()));
        engine.still(Mat4::IDENTITY.to_cols_array(), 50.0, (320, 180), 80, path.to_str().unwrap()).unwrap();
        let _ = std::fs::remove_file(&path);
        assert_eq!(engine.renderer.view_state(), before);
        assert_eq!(before, (Some((640, 360)), true));
        assert_eq!(engine.renderer.frame(), frame);
    }
}
