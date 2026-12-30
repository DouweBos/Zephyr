//! Zephyr's ride engine in the browser: WebGPU where the browser has it, WebGL2 otherwise.

mod editor;
mod ride;

use ride_core::Engine;
use wasm_bindgen::prelude::*;

#[wasm_bindgen(start)]
pub fn start() {
    console_error_panic_hook::set_once();
    let _ = console_log::init_with_level(log::Level::Info);
}

#[wasm_bindgen]
pub struct RideEngine {
    engine: Engine,
}

#[wasm_bindgen]
impl RideEngine {
    /// An engine drawing into `canvas`. `webgl` forces the WebGL2 fallback, to try it in a WebGPU browser.
    pub async fn create(canvas: web_sys::HtmlCanvasElement, webgl: bool) -> Result<RideEngine, JsValue> {
        let size = (canvas.width(), canvas.height());
        let mut desc = wgpu::InstanceDescriptor::new_without_display_handle();
        desc.backends = if webgl { wgpu::Backends::GL } else { wgpu::Backends::BROWSER_WEBGPU | wgpu::Backends::GL };
        let instance = wgpu::util::new_instance_with_webgpu_detection(desc).await;
        let surface = instance
            .create_surface(wgpu::SurfaceTarget::Canvas(canvas))
            .map_err(|e| JsValue::from_str(&e.to_string()))?;
        let engine = Engine::new(&instance, Some(surface), size).await.map_err(|e| JsValue::from_str(&e))?;
        Ok(RideEngine { engine })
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
}
