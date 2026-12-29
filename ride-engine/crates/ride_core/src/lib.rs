//! The engine every front end drives the same way: feed it WorldLink bytes, tell it the view's size, render.
//! The web (`ride_web`), the Mac and iPhone (`ride_ffi`) and the offscreen viewer only differ in their surface.

mod resolution;

pub use resolution::DynamicResolution;
use render::{Renderer, Scene};

pub use assets;
pub use render;
pub use zwl;

/// Picks the colour format to draw in: an sRGB one, or a plain format with an sRGB view of it (WebGPU canvases).
pub fn surface_format(caps: &wgpu::SurfaceCapabilities) -> (wgpu::TextureFormat, wgpu::TextureFormat) {
    if let Some(&srgb) = caps.formats.iter().find(|f| f.remove_srgb_suffix() != **f) {
        return (srgb, srgb);
    }
    let base = caps.formats[0];
    (base, base.add_srgb_suffix())
}

pub struct Engine {
    pub device: wgpu::Device,
    pub queue: wgpu::Queue,
    pub scene: Scene,
    pub renderer: Renderer,
    pub resolution: Option<DynamicResolution>,
    reader: zwl::Reader,
    surface: Option<(wgpu::Surface<'static>, wgpu::SurfaceConfiguration)>,
    /// The graphics backend in use: Metal, BrowserWebGpu, Gl (WebGL2 on the web), …
    pub backend: wgpu::Backend,
    /// Messages the stream sent that failed to decode, kept for the front end to report.
    pub errors: Vec<String>,
    /// Zephyr World's asset files handed in so far, until `dress` gives them to the scene.
    assets: assets::Library,
}

impl Engine {
    /// An engine drawing into `surface`, or offscreen when there is none.
    pub async fn new(
        instance: &wgpu::Instance,
        surface: Option<wgpu::Surface<'static>>,
        size: (u32, u32),
    ) -> Result<Self, String> {
        let adapter = instance
            .request_adapter(&wgpu::RequestAdapterOptions {
                power_preference: wgpu::PowerPreference::HighPerformance,
                compatible_surface: surface.as_ref(),
                force_fallback_adapter: false,
                apply_limit_buckets: false,
            })
            .await
            .map_err(|e| format!("no adapter: {e}"))?;
        let backend = adapter.get_info().backend;
        let webgl = backend == wgpu::Backend::Gl;
        let limits = if webgl { wgpu::Limits::downlevel_webgl2_defaults() } else { wgpu::Limits::default() };
        let (device, queue) = adapter
            .request_device(&wgpu::DeviceDescriptor {
                label: Some("ride"),
                required_limits: limits.using_resolution(adapter.limits()),
                ..Default::default()
            })
            .await
            .map_err(|e| format!("no device: {e}"))?;
        let (surface, format) = match surface {
            Some(surface) => {
                let (base, view) = surface_format(&surface.get_capabilities(&adapter));
                let config = wgpu::SurfaceConfiguration {
                    usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
                    format: base,
                    width: size.0.max(1),
                    height: size.1.max(1),
                    present_mode: wgpu::PresentMode::AutoVsync,
                    desired_maximum_frame_latency: 2,
                    alpha_mode: wgpu::CompositeAlphaMode::Auto,
                    view_formats: if view != base { vec![view] } else { vec![] },
                    color_space: Default::default(),
                };
                surface.configure(&device, &config);
                (Some((surface, config)), view)
            }
            None => (None, wgpu::TextureFormat::Rgba8UnormSrgb),
        };
        log::info!("ride engine on {:?} ({})", adapter.get_info().backend, adapter.get_info().name);
        let renderer = Renderer::new(&device, &queue, format);
        Ok(Self { device, queue, scene: Scene::default(), renderer, resolution: Some(DynamicResolution::default()), reader: zwl::Reader::new(), surface, backend, errors: vec![], assets: assets::Library::new() })
    }


    /// One of Zephyr World's asset files (a path from `assets::FILES`), as the front end fetched it.
    pub fn load_asset(&mut self, name: &str, bytes: Vec<u8>) {
        self.assets.insert(name, bytes);
    }

    /// Dresses what streams in from now on with the asset files loaded so far.
    pub fn dress(&mut self) {
        let library = std::mem::take(&mut self.assets);
        self.scene.set_assets(&self.device, &self.queue, library);
    }

    /// Feeds stream bytes as they arrive; whole messages apply at once.
    pub fn feed(&mut self, bytes: &[u8]) {
        self.reader.feed(bytes);
        while let Some(message) = self.reader.next() {
            match message {
                Ok(m) => self.scene.apply(&self.device, &self.queue, m),
                Err(e) => self.errors.push(e.to_string()),
            }
        }
    }

    pub fn resize(&mut self, width: u32, height: u32) {
        if let Some((surface, config)) = &mut self.surface {
            config.width = width.max(1);
            config.height = height.max(1);
            surface.configure(&self.device, config);
        }
    }

    /// Draws a frame into the surface. `interval_ms`, the time since the last frame began, steers dynamic resolution.
    pub fn render(&mut self, interval_ms: Option<f32>) -> Result<(), String> {
        if let (Some(r), Some(ms)) = (&mut self.resolution, interval_ms) {
            self.renderer.render_scale = r.update(ms);
        }
        let Some((surface, config)) = &self.surface else { return Err("no surface".into()) };
        let frame = match surface.get_current_texture() {
            wgpu::CurrentSurfaceTexture::Success(f) | wgpu::CurrentSurfaceTexture::Suboptimal(f) => f,
            other => {
                surface.configure(&self.device, config);
                return Err(format!("{other:?}"));
            }
        };
        let view = frame.texture.create_view(&wgpu::TextureViewDescriptor {
            format: Some(self.renderer.format),
            ..Default::default()
        });
        let size = (config.width, config.height);
        self.renderer.render(&self.device, &self.queue, &self.scene, &view, size);
        self.queue.present(frame);
        Ok(())
    }
}
