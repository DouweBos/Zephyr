#![recursion_limit = "256"]
//! The engine every front end drives the same way: feed it WorldLink bytes, tell it the view's size, render.
//! The web (`ride_web`), the Mac and iPhone (`ride_ffi`) and the offscreen viewer only differ in their surface.

pub mod dress;
pub mod gates;
mod hosted;
pub mod live;
mod quality;
mod resolution;
#[cfg(not(target_arch = "wasm32"))]
mod still;
#[cfg(all(test, not(target_arch = "wasm32")))]
mod ghost_render_tests;
pub mod route_json;
pub mod tunnels;
pub mod world_riders;
#[cfg(not(target_arch = "wasm32"))]
pub mod world_source;
#[cfg(not(target_arch = "wasm32"))]
pub mod world_stream;

pub use live::{LiveRide, RideOptions, RideState};
pub use quality::{DrawDistance, QualityTier};
pub use resolution::DynamicResolution;
use render::{Renderer, Scene};

pub use assets;
pub use render;
pub use sim;
pub use zwl;
pub use meshes;
pub use world;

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
    /// How far the world draws, as a share of full: the quality tier's `DrawDistance`.
    pub draw_distance: quality::DrawDistance,
    reader: zwl::Reader,
    surface: Option<(wgpu::Surface<'static>, wgpu::SurfaceConfiguration)>,
    /// The graphics backend in use: Metal, BrowserWebGpu, Gl (WebGL2 on the web), …
    pub backend: wgpu::Backend,
    /// Messages the stream sent that failed to decode, kept for the front end to report.
    pub errors: Vec<String>,
    /// Zephyr World's asset files handed in so far, until `dress` gives them to the scene.
    assets: assets::Library,
    /// The ride being ridden, which poses the riders and the camera each `advance` in place of the stream's frames.
    pub ride: Option<LiveRide>,
    /// Each rider's frame size as their Rider message gave it, you first.
    pub frame_scales: Vec<f32>,
    /// Poses a ride the app's host runs (`pose`), in place of `ride`.
    pub poser: Option<live::pose::Poser>,
    /// Poses your best's ghost through a segment, beside the riders.
    pub ghost: Option<live::ghost::GhostPoser>,
    /// The world the engine builds itself round the camera, once `build_world` has started it.
    #[cfg(not(target_arch = "wasm32"))]
    pub world: Option<world_stream::WorldStream>,
    /// Whether a frame has placed the camera yet: until then there's nowhere to build round.
    framed: bool,
    /// Gallery stills' own targets and history, so taking one leaves the window's frame as it was.
    still_view: render::View,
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
                // Clamped to the adapter: the iOS simulator's Metal falls short of wgpu's defaults (15 inter-stage variables).
                required_limits: limits.using_resolution(adapter.limits()).or_worse_values_from(&adapter.limits()),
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
        Ok(Self { device, queue, scene: Scene::default(), renderer, resolution: Some(DynamicResolution::default()), draw_distance: quality::DrawDistance::FULL, reader: zwl::Reader::new(), surface, backend, errors: vec![], assets: assets::Library::new(), ride: None, frame_scales: vec![], poser: None,
            ghost: None, #[cfg(not(target_arch = "wasm32"))] world: None, framed: false, still_view: render::View::default() })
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
                Ok(m) => {
                    self.framed |= matches!(m, zwl::Message::Frame(_));
                    if let zwl::Message::Rider(r) = &m {
                        let k = r.index as usize;
                        if self.frame_scales.len() <= k {
                            self.frame_scales.resize(k + 1, 1.0);
                        }
                        self.frame_scales[k] = r.frame_scale;
                    }
                    self.scene.apply(&self.device, &self.queue, m)
                }
                Err(e) => self.errors.push(e.to_string()),
            }
        }
    }

    /// Starts a ride on `route` with the riders the stream has sent (or you alone).
    pub fn start_ride(&mut self, route: sim::route::Route, options: RideOptions) {
        let scales = if self.frame_scales.is_empty() { vec![1.0] } else { self.frame_scales.clone() };
        self.ride = Some(LiveRide::new(route, options, &scales));
    }

    /// Runs the ride `dt` seconds on and writes its riders and camera into the scene, as a WorldLink frame would.
    pub fn advance(&mut self, dt: f32) {
        let Some(ride) = &mut self.ride else { return };
        ride.tick(dt as f64);
        let ground = &self.scene.ground;
        let height = |x: f32, z: f32| ground.sample(x, z).map_or(f32::NEG_INFINITY, |s| s.height);
        let frame = ride.frame(dt, &height);
        self.scene.apply(&self.device, &self.queue, zwl::Message::Frame(frame));
        self.framed = true;
    }

    /// Builds the world from `source` from now on, off this thread, tiles following the camera each render.
    #[cfg(not(target_arch = "wasm32"))]
    pub fn build_world(&mut self, source: world_source::WorldSource) {
        if let Ok(hello) = zwl::decode(1, &meshes::link::hello()[5..], zwl::VERSION) {
            self.scene.apply(&self.device, &self.queue, hello);
        }
        let mut world = world_stream::WorldStream::new(source);
        world.draw_distance = self.draw_distance.scale as f64;
        self.world = Some(world);
    }

    /// Applies the tiles built since the last frame and asks for those the camera now wants (`render` does it too).
    pub fn pump_world(&mut self) {
        #[cfg(not(target_arch = "wasm32"))]
        if let Some(stream) = &mut self.world {
            let t = self.scene.camera.transform.w_axis;
            let at = self.framed.then_some((t.x as f64, -t.z as f64));
            // A loading card covers the first build, so it may take more of each frame.
            let budget = std::time::Duration::from_millis(if stream.progress() < 1.0 { 12 } else { 4 });
            let (device, queue, scene) = (&self.device, &self.queue, &mut self.scene);
            // The app's hosted ride poses through `poser`, the engine's own ride through its `LiveRide`.
            let beyond = self.poser.as_ref().and_then(|p| p.beyond).or_else(|| self.ride.as_ref().and_then(|r| r.poser.beyond));
            scene.beyond = beyond.map(|(x, y)| glam::Vec2::new(x as f32, -y as f32));
            let z = scene.camera.transform.z_axis;
            stream.face((-z.x as f64, z.z as f64));
            stream.update_toward(at, beyond, budget, &mut |m| scene.apply(device, queue, m));
            scene.portal = at.and_then(|(x, y)| stream.portal(x, y));
            if let Some(bores) = stream.take_tunnels() {
                scene.tunnels = bores;
            }
        }
    }

    /// How far the world round the camera has got, 0 to 1; 1 when the engine isn't building one.
    pub fn world_progress(&self) -> f32 {
        #[cfg(not(target_arch = "wasm32"))]
        if let Some(stream) = &self.world {
            return stream.progress();
        }
        1.0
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
        self.pump_world();
        let Some((surface, config)) = &self.surface else { return Err("no surface".into()) };
        let frame = match surface.get_current_texture() {
            wgpu::CurrentSurfaceTexture::Success(f) | wgpu::CurrentSurfaceTexture::Suboptimal(f) => f,
            other => {
                if matches!(other, wgpu::CurrentSurfaceTexture::Outdated | wgpu::CurrentSurfaceTexture::Lost) {
                    surface.configure(&self.device, config);
                }
                // The frame's buffer writes are freed only by a submit: a hidden window's skipped frames would pile them up.
                self.queue.submit([]);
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
