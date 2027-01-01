//! Zephyr's ride engine in the browser: WebGPU where the browser has it, WebGL2 otherwise.

#[cfg(test)]
mod editor;
mod host;
mod picking;
mod ride;
mod stream;
mod world;

use ride_core::meshes::TileKey;
use ride_core::Engine;
use stream::WebStream;
use wasm_bindgen::prelude::*;

/// Milliseconds on the main thread's clock (a monotonic one in native tests).
fn now_ms() -> f64 {
    #[cfg(target_arch = "wasm32")]
    return web_sys::window().and_then(|w| w.performance()).map_or_else(js_sys::Date::now, |p| p.now());
    #[cfg(not(target_arch = "wasm32"))]
    {
        static START: std::sync::OnceLock<std::time::Instant> = std::sync::OnceLock::new();
        START.get_or_init(std::time::Instant::now).elapsed().as_secs_f64() * 1000.0
    }
}

#[wasm_bindgen(start)]
pub fn start() {
    console_error_panic_hook::set_once();
    let _ = console_log::init_with_level(log::Level::Info);
}

#[wasm_bindgen]
pub struct RideEngine {
    engine: Engine,
    /// The world the page's workers build round the camera, once `world_begin` has started it.
    stream: Option<WebStream>,
    /// The ride Zephyr for web hosts (`host_start`), posed each frame in place of `engine.ride`.
    hosted: Option<host::Hosted>,
}

#[wasm_bindgen]
impl RideEngine {
    /// An engine drawing into `canvas`. `webgl` forces the WebGL2 fallback, to try it in a WebGPU browser.
    #[cfg(target_arch = "wasm32")]
    pub async fn create(canvas: web_sys::HtmlCanvasElement, webgl: bool) -> Result<RideEngine, JsValue> {
        let size = (canvas.width(), canvas.height());
        let mut desc = wgpu::InstanceDescriptor::new_without_display_handle();
        desc.backends = if webgl { wgpu::Backends::GL } else { wgpu::Backends::BROWSER_WEBGPU | wgpu::Backends::GL };
        let instance = wgpu::util::new_instance_with_webgpu_detection(desc).await;
        let surface = instance
            .create_surface(wgpu::SurfaceTarget::Canvas(canvas))
            .map_err(|e| JsValue::from_str(&e.to_string()))?;
        let engine = Engine::new(&instance, Some(surface), size).await.map_err(|e| JsValue::from_str(&e))?;
        Ok(RideEngine { engine, stream: None, hosted: None })
    }

    /// Natively there's no canvas: `ride_web` builds there only for its tests.
    #[cfg(not(target_arch = "wasm32"))]
    pub async fn create(_canvas: web_sys::HtmlCanvasElement, _webgl: bool) -> Result<RideEngine, JsValue> {
        Err(JsValue::from_str("the ride engine draws into a canvas only in the browser"))
    }

    /// "BrowserWebGpu" or "Gl" (WebGL2).
    pub fn backend(&self) -> String {
        format!("{:?}", self.engine.backend)
    }

    /// The asset files under Zephyr World's `world/assets` the engine dresses the world with, to fetch.
    pub fn asset_files() -> js_sys::Array {
        let modelled = ride_core::assets::modelled_files();
        ride_core::assets::FILES.iter().copied().chain(modelled.iter().map(String::as_str)).map(JsValue::from_str).collect()
    }

    /// One asset file's bytes, by its path from `asset_files`.
    pub fn load_asset(&mut self, name: &str, bytes: Vec<u8>) {
        self.engine.load_asset(name, bytes);
    }

    /// Dresses the world with the assets loaded so far; call before feeding the stream.
    pub fn dress(&mut self) {
        self.engine.dress();
    }

    /// WorldLink bytes, in whatever pieces they arrive.
    pub fn feed(&mut self, bytes: &[u8]) {
        self.engine.feed(bytes);
    }

    pub fn resize(&mut self, width: u32, height: u32) {
        self.engine.resize(width, height);
    }

    /// `interval_ms`: time since the last frame (requestAnimationFrame's delta), for dynamic resolution.
    pub fn render(&mut self, interval_ms: f32) -> Result<(), JsValue> {
        self.apply_world();
        self.engine.render(Some(interval_ms)).map_err(|e| JsValue::from_str(&e))
    }

    /// The share of the canvas the scene renders at this frame.
    pub fn render_scale(&self) -> f32 {
        self.engine.renderer.render_scale
    }

    pub fn tiles(&self) -> usize {
        self.engine.scene.tiles.len()
    }

    /// Moves the camera: yaw and pitch in radians, and a distance, round the first rider (for looking about).
    pub fn orbit(&mut self, yaw: f32, pitch: f32, distance: f32) {
        self.engine.scene.orbit(yaw, pitch, distance);
    }

    /// Starts the world the workers build: `sight` is the builder's `sight`. Tiles follow the ride's camera.
    pub fn world_begin(&mut self, sight: Vec<f64>) {
        if let Ok(hello) = ride_core::zwl::decode(1, &ride_core::meshes::link::hello()[5..], ride_core::zwl::VERSION) {
            self.engine.scene.apply(&self.engine.device, &self.engine.queue, hello);
        }
        self.stream = Some(WebStream::new(ride_core::meshes::tiles::Sight::from_numbers(&sight)));
    }

    /// A worker's built message (the land cover or a tile), applied within the next frames' budgets.
    pub fn world_arrived(&mut self, bytes: Vec<u8>) {
        if let Some(s) = &mut self.stream {
            s.arrived(bytes);
        }
    }

    /// A tile a worker couldn't build, asked for again.
    pub fn world_failed(&mut self, level: u32, x: i32, y: i32, error: String) {
        if let Some(s) = &mut self.stream {
            s.failed(TileKey::new(level as usize, x as i64, y as i64), error);
        }
    }

    /// Up to `free` tiles to build now, as level, x, y triples, nearest first round the ride's camera; tiles left
    /// behind go. Nothing until a ride has placed the camera.
    pub fn world_jobs(&mut self, free: u32) -> Vec<i32> {
        let (Some(stream), true) = (&mut self.stream, self.engine.ride.is_some() || self.hosted.is_some()) else { return vec![] };
        let t = self.engine.scene.camera.transform.w_axis;
        let (device, queue, scene) = (&self.engine.device, &self.engine.queue, &mut self.engine.scene);
        let beyond = self.engine.poser.as_ref().and_then(|p| p.beyond).or_else(|| self.engine.ride.as_ref().and_then(|r| r.poser.beyond));
        let jobs = stream.plan_toward((t.x as f64, -t.z as f64), beyond, now_ms() / 1000.0, free as usize, &mut |m| scene.apply(device, queue, m));
        jobs.iter().flat_map(|k| [k.level as i32, k.x as i32, k.y as i32]).collect()
    }

    /// How far the world round the camera has got, 0 to 1; 1 without a built world.
    pub fn world_progress(&self) -> f32 {
        self.stream.as_ref().map_or(1.0, WebStream::progress)
    }

    /// Why the world, or a tile of it, couldn't be built.
    pub fn world_error(&self) -> Option<String> {
        self.stream.as_ref().and_then(|s| s.error.clone())
    }

    /// Applies what the workers built for a few milliseconds of the frame, more while the loading card covers it.
    fn apply_world(&mut self) {
        let Some(stream) = &mut self.stream else { return };
        let started = now_ms();
        let budget = if stream.progress() < 1.0 { 12.0 } else { 4.0 };
        let (device, queue, scene) = (&self.engine.device, &self.engine.queue, &mut self.engine.scene);
        stream.apply(budget, &|| now_ms() - started, &mut |m| scene.apply(device, queue, m));
    }
}
