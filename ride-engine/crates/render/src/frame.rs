//! One frame: shadows, the sky march, the scene, AO, then the temporal resolve and post.

use super::*;

impl Renderer {
    /// Draws the scene into `view`, a texture of `size` in this renderer's format.
    pub fn render(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, scene: &Scene, view: &wgpu::TextureView, size: (u32, u32)) {
        let scale = self.render_scale.clamp(0.75, 1.0);
        let render = (((size.0 as f32 * scale).round() as u32).max(1), ((size.1 as f32 * scale).round() as u32).max(1));
        if self.targets.as_ref().map(|t| (t.render, t.output)) != Some((render, size)) {
            self.targets = Some(Targets::new(device, render, size));
            self.previous = None;
            self.bind_group = None;
        }
        stats::lap("land");
        self.update_land(device, queue, scene);
        stats::lap("setup");
        if scene.portal.is_some() && !self.skips("window") && self.window.ensure(device, render) {
            self.bind_group = None;
        }
        let bind_group = self.bind_group(device);

        let aspect = size.0 as f32 / size.1.max(1) as f32;
        let fov = scene.camera.field_of_view.to_radians();
        let projection = glam::camera::rh::proj::directx::perspective_infinite_reverse(fov, aspect, NEAR);
        let eye = scene.camera.transform.w_axis.xyz();
        let clip_from_world = projection * scene.camera.transform.inverse();
        let jitter = halton(self.frame % 8 + 1);
        let offset = Vec3::new(jitter.0 * 2.0 / render.0 as f32, -jitter.1 * 2.0 / render.1 as f32, 0.0);
        let jittered = Mat4::from_translation(offset) * clip_from_world;
        let cut = self.previous.is_none_or(|(_, e)| e.distance(eye) > CUT_METRES);
        let previous = match self.previous {
            Some((m, _)) if !cut => m,
            _ => clip_from_world,
        };
        self.previous = Some((clip_from_world, eye));
        let window = self.window_plan(scene, scene.camera.transform, projection, clip_from_world, render, cut);

        // The hour and weather from the link, or the afternoon Zephyr World starts on.
        // Then shifted by the climates round the camera, eased so the light never jumps.
        let mut atmosphere = scene.atmosphere.clone().unwrap_or_else(|| atmosphere::afternoon(scene.sun));
        self.climate_air.update(scene.land_cover.as_ref(), eye, 1.0 / 60.0);
        self.climate_air.apply(&mut atmosphere);
        self.look = atmosphere::look(&atmosphere);
        self.look.haze_density *= self.air_scale * self.climate_air.haze();
        self.look.air_density *= self.air_scale * self.climate_air.haze();
        if self.climate_air.falloff() > 0.0 {
            // A fog bank lies low: denser on the water than the clear air, thinning to nothing up the hills.
            self.look.haze_falloff = self.climate_air.falloff();
            self.look.haze_density = self.look.haze_density.max(0.0042 * atmosphere.fog);
        }
        let shimmer = self.climate_air.shimmer(&atmosphere);
        let look = self.look;
        let sun = look.sun_direction.unwrap_or(scene.sun);
        let start = shadow_start(scene, eye);
        // The riders' cascade follows the rider nearest the camera, whichever camera it is.
        let focus = scene.riders.iter().flatten().filter_map(|r| r.pieces.first()).map(|p| p.place.w_axis.xyz()).min_by(|a, b| a.distance(eye).total_cmp(&b.distance(eye)));
        let mut cascades = shadow::cascades(scene.camera.transform, fov, aspect, sun, start, focus);
        let refresh_far = cut || self.frame % 2 == 0 || self.far_cascade.is_none();
        match self.far_cascade {
            Some(m) if !refresh_far => cascades[shadow::FAR] = m,
            _ => self.far_cascade = Some(cascades[shadow::FAR]),
        }
        let rider_lights = lights::gather(scene, eye, look.weather.x);
        // In a tunnel: the bores' light, the eye adapting to their dark, and the world outside cut to the portals.
        let near = tunnel_light::near(&scene.tunnels, eye);
        let bores = if near { tunnel_light::gather(&scene.tunnels, eye) } else { tunnel_light::Gathered::NONE };
        let dark = if near { tunnel_light::darkness(&scene.tunnels, eye) } else { 0.0 };
        self.adapted = tunnel_light::adapt(self.adapted, dark, 1.0 / 60.0, cut);
        let exposure = tunnel_light::exposure(look.exposure, self.adapted);
        let outside = if near { tunnel_light::outside_view(&scene.tunnels, eye, clip_from_world) } else { None };
        let sealed = outside.as_ref().is_some_and(|o| o.sealed);
        let globals = Globals {
            view_proj: jittered.to_cols_array_2d(),
            clip_from_world: clip_from_world.to_cols_array_2d(),
            prev_clip_from_world: previous.to_cols_array_2d(),
            world_from_clip: clip_from_world.inverse().to_cols_array_2d(),
            shadow_from_world: cascades.map(|m| m.to_cols_array_2d()),
            camera: eye.extend(scene.sea_level).to_array(),
            sun: sun.extend(look.sun_energy).to_array(),
            sun_color: look.sun_color.extend(self.frame as f32 / 60.0).to_array(),
            ambient: look.ambient.extend(exposure).to_array(),
            sky_zenith: look.sky_zenith.extend(1.0).to_array(),
            sky_horizon: look.sky_horizon.extend(look.reflection).to_array(),
            haze: [look.haze_density, look.haze_falloff, look.wetness, look.rain],
            shadow: [if focus.is_some() { shadow::RIDERS_RADIUS_M } else { start + shadow::SPLITS[0] }, start + shadow::SPLITS[1], 1.0 / shadow::SIZE as f32, look.shadow_strength],
            shadow_far: [start + shadow::SPLITS[shadow::FAR], shimmer, 0.0, 0.0],
            sight: if self.skips("sight") { [0.0; 4] } else { sight(scene, eye) },
            portal: window.as_ref().map_or([0.0; 4], |w| w.portal.into.0.extend(w.blend).to_array()),
            tunnel: bores.header,
            tunnels: bores.segments,
            wind: [look.wind.x, look.wind.y, look.wind.z, self.frame as f32 / 60.0],
            view: [render.0 as f32, render.1 as f32, jitter.0, jitter.1],
            sky_sunward: look.sky_sunward.extend(look.sun_bearing).to_array(),
            fog: look.fog_color.extend(look.aerial).to_array(),
            fog_params: [look.sun_scatter, look.air_density, look.air_length, look.air_anisotropy],
            air: look.air_color.extend(0.0).to_array(),
            weather: look.weather.to_array(),
            rider_light: rider_lights.header,
            lights: rider_lights.lights,
            sky_ring: look.sky_ring.map(|c| c.extend(0.0).to_array()),
            sky_blur: std::array::from_fn(|i| {
                let weight = |k: usize| ((i as f32 - k as f32) * std::f32::consts::FRAC_PI_4).cos() * 0.5 + 0.5;
                ((0..8).map(|k| look.sky_ring[k] * weight(k)).sum::<Vec3>() / 4.0).extend(0.0).to_array()
            }),
        };
        let mut sky = look.sky;
        let [dx, dy] = atmosphere::drift(&look, self.frame as f32 / 60.0);
        sky.drift[0] = dx;
        sky.drift[1] = dy;
        sky.drift[2] = fov / render.1 as f32;
        sky.moon_light[3] = (self.frame % 64) as f32;
        queue.write_buffer(&self.sky.uniform, 0, bytemuck::bytes_of(&sky));
        queue.write_buffer(&self.globals, 0, bytemuck::bytes_of(&globals));
        if let Some(w) = &window {
            self.window_globals(queue, w, &globals, Mat4::from_translation(offset));
        }
        for (buffer, m) in self.shadows.uniforms.iter().zip(&cascades) {
            queue.write_buffer(buffer, 0, bytemuck::bytes_of(&m.to_cols_array_2d()));
        }

        let mut encoder = device.create_command_encoder(&Default::default());
        stats::reset();
        if let Some(t) = self.targets.as_mut().filter(|t| t.fresh) {
            ao::Ao::clear(&mut encoder, &t.ao.view);
            t.fresh = false;
        }
        if let (None, Some(d)) = (&self.dressing, &scene.dressing) {
            let common = include_str!("shaders/common.wgsl");
            self.dressing = Some(dressing::Pass::new(device, &self.layout, &self.shadows.layout, &d.layouts, common));
        }
        if let (None, Some(d)) = (&self.life, &scene.dressing) {
            let targets = [HDR, MOTION].map(|format| Some(wgpu::ColorTargetState { format, blend: None, write_mask: wgpu::ColorWrites::ALL }));
            let common = include_str!("shaders/common.wgsl");
            self.life = Some(life::Life::new(device, &self.layout, &self.shadows.layout, common, &targets, &d.library));
        }
        stats::lap("life");
        if let Some(life) = &mut self.life {
            life.update(device, queue, scene, self.frame as f32 / 60.0);
        }
        if let (None, Some(d)) = (&self.impostors, &scene.dressing) {
            let targets = [HDR, MOTION].map(|format| Some(wgpu::ColorTargetState { format, blend: None, write_mask: wgpu::ColorWrites::ALL }));
            let common = include_str!("shaders/common.wgsl");
            self.impostors = Some(impostor::Impostors::new(device, queue, d, &self.layout, &self.shadows.layout, common, &targets));
        }
        stats::lap("horizon");
        if let Some(impostors) = &mut self.impostors {
            impostors.update(device, &scene.ground);
        }
        stats::lap("batches");
        self.batches.update(device, &mut encoder, scene);
        self.batches.turn(device, &mut encoder, self.frame as f32 / 60.0);
        if let Some(t) = &self.timer {
            t.reset();
        }
        let (mut ground_draws, mut ground_shadows) = (Vec::new(), Vec::new());
        stats::lap("cover");
        if self.ground_cover {
            self.ground.set_draw_distance(self.draw_distance);
            self.ground.update(device, &scene.ground, &ground::TreeModels::new(scene), eye, scene.beyond);
        }
        if let Some(w) = &window {
            self.window_pass(device, queue, &mut encoder, scene, w, &sky);
        }
        if self.ground_cover {
            self.ground.extend_draws(scene, eye, true, &mut ground_shadows);
            self.ground.extend_draws(scene, eye, false, &mut ground_draws);
        }
        ground_draws.sort_by_key(|d| d.order());
        ground_shadows.sort_by_key(|d| d.order());
        stats::lap("shadows");
        for (i, light) in cascades.iter().enumerate() {
            let far = i == shadow::FAR;
            if far && !refresh_far {
                continue;
            }
            let frustum = Frustum::new(*light);
            let texel = shadow::texel(*light);
            let layer = &self.shadows.layers[i];
            let timer = self.timer.as_ref();
            let stamps = |label: &'static str| match self.split {
                0 => timer.and_then(|t| t.span("shadows", i == 0, i == shadow::FAR || (!refresh_far && i + 1 == shadow::FAR))),
                1 => timer.and_then(|t| t.pass(["shadow riders", "shadow scene", "shadow far"][i])),
                _ => timer.and_then(|t| t.pass(label)),
            };
            let mut pass = depth_pass(&mut encoder, layer, true, stamps("sh riders"));
            stats::part(["shadow riders", "shadow scene", "shadow far"][i]);
            pass.set_pipeline(&self.shadow_pipeline);
            pass.set_bind_group(0, &self.shadows.bind_groups[i], &[]);
            // Split at 2: each caster in a pass of its own, timed apart.
            macro_rules! next {
                ($label:expr) => {
                    if self.split >= 2 {
                        drop(pass);
                        pass = depth_pass(&mut encoder, layer, false, stamps($label));
                        pass.set_pipeline(&self.shadow_pipeline);
                        pass.set_bind_group(0, &self.shadows.bind_groups[i], &[]);
                    }
                };
            }
            if self.skips("shadows") || sealed {
                continue;
            }
            let casts = |_: &mut wgpu::RenderPass<'_>, m: Material| m.casts();
            if !self.skips("riders") {
                // A rider the riders' cascade holds casts only there: the far cascade is reused every other frame.
                let held = (i != shadow::RIDERS && focus.is_some()).then_some(cascades[shadow::RIDERS]);
                draw::riders(&mut pass, scene, &frustum, eye, !self.skips("lod"), texel, held, casts);
            }
            if i == shadow::RIDERS {
                continue;
            }
            next!("sh scenery");
            draw::batches(&mut pass, scene, &self.batches, &self.identity, &frustum, eye, self.parts(), casts);
            // Grass and animals cast too small a shadow to see in the far cascade.
            if !far && !self.skips("cover") && !self.skips("cshadow") {
                next!("sh cover");
                let mut binds = crate::binds::Binds::default();
                for d in ground_shadows.iter().filter(|d| d.mesh.material.casts() && frustum.sees(d.min, d.max)) {
                    d.issue(&mut pass, &mut binds);
                }
            }
            if let Some(dressing) = self.dressing.as_ref().filter(|_| !self.skips("dressing") && !self.skips("dshadow")) {
                next!("sh trees");
                let woods = self.ground.trees(eye, true);
                let from = if far { dressing::trees::SHADOW_IMPOSTOR_FROM } else { dressing::trees::SCENE_SHADOW_IMPOSTOR_FROM };
                dressing.shadow(&mut pass, scene, &woods, &self.shadows.bind_groups[i], from, texel, &|a, b| frustum.sees(a, b));
                if let Some(impostors) = self.impostors.as_ref().filter(|_| !self.skips("impostors") && !self.skips("ishadow")) {
                    next!("sh impostors");
                    let groups = scene.tiles.values().flat_map(|t| &t.trees).chain(woods.into_iter());
                    impostors.shadow.draw(&mut pass, impostors, groups, &self.shadows.bind_groups[i], eye, from, &|a, b| frustum.sees(a, b));
                }
            }
            if let Some(life) = self.life.as_ref().filter(|_| !far && !self.skips("life")) {
                next!("sh life");
                life.shadow(&mut pass, &self.shadows.bind_groups[i], eye, texel, &|a, b| frustum.sees(a, b));
            }
        }

        stats::lap("scene");
        self.sky.march(device, &mut encoder, &bind_group, render, None, self.timer.as_ref(), "sky");
        let targets = self.targets.as_ref().unwrap();
        {
            let frustum = Frustum::new(clip_from_world);
            // What lies outside a tunnel the camera is in: only what shows through its portals.
            let outer = Frustum::new(outside.as_ref().map_or(clip_from_world, |o| o.clip));
            let timer = self.timer.as_ref();
            let split = self.split > 0;
            let mut pass = scene_pass(&mut encoder, targets, true, timer.and_then(|t| t.pass(if split { "scenery" } else { "scene" })));
            stats::part("scenery");
            // Split: each part of the scene in a pass of its own, timed apart.
            macro_rules! next {
                ($label:expr) => {
                    stats::part($label);
                    if split {
                        drop(pass);
                        pass = scene_pass(&mut encoder, targets, false, timer.and_then(|t| t.pass($label)));
                        pass.set_bind_group(0, &bind_group, &[]);
                    }
                };
            }
            pass.set_bind_group(0, &bind_group, &[]);
            let surfaces = &self.surfaces;
            let sighted = if scene.view == HIGH && !self.skips("sight") { self.sighted.as_slice() } else { &[] };
            let select = |pass: &mut wgpu::RenderPass<'_>, m: Material| {
                let (_, pipeline) = sighted.iter().chain(surfaces.iter()).find(|(s, _)| *s == m).unwrap();
                pass.set_pipeline(pipeline);
                true
            };
            let parts = self.parts();
            let scenery = draw::Parts { ground: false, scenery: parts.scenery, without_gate: None };
            draw::batches(&mut pass, scene, &self.batches, &self.identity, &frustum, eye, scenery, select);
            if !self.skips("riders") {
                next!("riders");
                draw::riders(&mut pass, scene, &frustum, eye, !self.skips("lod"), 0.0, None, select);
            }
            if let Some(dressing) = self.dressing.as_ref().filter(|_| !self.skips("dressing") && !self.skips("dscene")) {
                next!("trees");
                dressing.draw(&mut pass, scene, &self.ground.trees(eye, false), &|a, b| outer.sees(a, b));
            }
            if self.ground_cover && !self.skips("cover") && !self.skips("cscene") {
                next!("cover");
                let (mut bound, mut binds) = (None, crate::binds::Binds::default());
                for d in ground_draws.iter().filter(|d| outer.sees(d.min, d.max)) {
                    if bound != Some(d.mesh.material) {
                        bound = Some(d.mesh.material);
                        select(&mut pass, d.mesh.material);
                    }
                    d.issue(&mut pass, &mut binds);
                }
                self.ground.draw(&mut pass, scene, eye, &|min, max| outer.sees(min, max));
            }
            if let Some(impostors) = self.impostors.as_ref().filter(|_| !self.skips("impostors")) {
                next!("impostors");
                let woods = self.ground.trees(eye, false);
                let groups = scene.tiles.values().flat_map(|t| &t.trees).chain(woods.into_iter());
                impostors.draw(&mut pass, groups, eye, &|min, max| outer.sees(min, max));
            }
            if let Some(life) = self.life.as_ref().filter(|_| !self.skips("life")) {
                next!("life");
                pass.set_bind_group(0, &bind_group, &[]);
                life.draw(&mut pass, eye, &|min, max| outer.sees(min, max));
            }
            // The ground after the cut-out trees, grass and life, so depth rejects its costly shading wherever they
            // cover it: the GPU's hidden surface removal can't see through their discards.
            if parts.ground && !self.skips("gscene") {
                next!("ground");
                pass.set_bind_group(0, &bind_group, &[]);
                // Whole: the tiles' ground batches carry the road through the bore too.
                draw::batches(&mut pass, scene, &self.batches, &self.identity, &frustum, eye, draw::Parts { ground: true, scenery: false, without_gate: None }, select);
            }
            if !self.skips("riders") {
                pass.set_bind_group(0, &bind_group, &[]);
                self.tail_lights.draw(&mut pass, rider_lights.header[0] as u32);
            }
            // The sky last, only where nothing was drawn, so its cloud march runs on sky pixels alone.
            if !self.skips("sky") {
                next!("sky draw");
                self.sky.draw(&mut pass);
            }
        }

        stats::part("other");
        stats::lap("post");
        let view_projection = Mat4::from_translation(offset) * projection;
        if !self.skips("ao") {
            self.ao.run(
            device,
            queue,
            &mut encoder,
            view_projection,
            &targets.depth.view,
            targets.render,
            &targets.ao.view,
            targets.ao_size,
            [look.ao_radius, look.ao_intensity, look.ao_power, (self.frame % 64) as f32],
            self.timer.as_ref(),
            );
        }
        let wet = look.wetness > reflections::WET && !self.skips("ssr");
        if wet {
            let (color, depth, motion) = (&targets.color.view, &targets.depth.view, &targets.motion.view);
            self.reflections.run(device, &mut encoder, &bind_group, color, depth, motion, &targets.reflection.view, self.timer.as_ref());
        }
        let reflection = if wet { Some(&targets.reflection.view) } else { None };
        let uniform = post::PostUniform {
            sizes: [render.0 as f32, render.1 as f32, size.0 as f32, size.1 as f32],
            params: [if cut { 0.0 } else { 0.9 }, exposure, look.bloom, look.bloom_threshold * exposure / look.exposure.max(1e-3)],
            jitter: [jitter.0, jitter.1, look.weather.z, 0.0],
            weather: [look.rain, look.weather.y, self.frame as f32 / 60.0, look.wind.x * look.wind.w],
            grade: [self.climate_air.grade[0], self.climate_air.grade[1], self.climate_air.grade[2], 0.0],
        };
        self.post.run(device, queue, &mut encoder, targets, reflection, self.current, uniform, view, self.timer.as_ref());
        if let (Some(rider), Some(d), false) = (scene.shown_ghost(), &scene.dressing, self.skips("riders")) {
            let ghost = self.ghost.get_or_insert_with(|| ghost::Ghost::new(device, &self.layout, &d.layouts, self.format));
            let into = ghost::Into { world: &bind_group, view, scene_depth: &targets.depth.view, render: targets.render, output: size, eye };
            ghost.draw(device, queue, &mut encoder, rider, into);
        }
        if !scene.editor.lines.is_empty() {
            let overlay = self.overlay.get_or_insert_with(|| overlay::Overlay::new(device, self.format));
            overlay.draw(device, queue, &mut encoder, view, &scene.editor, clip_from_world);
        }
        if let Some(t) = &self.timer {
            t.resolve(&mut encoder);
        }
        stats::lap("finish");
        let commands = encoder.finish();
        stats::lap("submit");
        queue.submit([commands]);
        stats::lap("");
        self.current = 1 - self.current;
        self.frame += 1;
    }
}

/// Frame view 3, RideCamera's drone.
const DRONE: u8 = 3;
const HIGH: u8 = 4;

/// How far the shadow cascades start from the eye: the drone looks down through 30-odd metres of air, which would leave
/// the riders and the ground they stand on to the coarse far cascade, redrawn every other frame; 0 for other cameras.
fn shadow_start(scene: &Scene, eye: Vec3) -> f32 {
    if scene.view != DRONE {
        return 0.0;
    }
    // In whole 4 m steps, so the cascades' boxes keep their size, and their texels their place, frame to frame.
    ((scene.focus.distance(eye) - 10.0) / 4.0).floor().max(0.0) * 4.0
}

/// The camera's line to what it frames (`common.wgsl`'s `sight_keep`) and what dissolves in it: the drone's, to the
/// point down its view nearest you, through trees (w 1); the high camera's, to your middle, through trees and
/// buildings (w 2); off for every other camera.
fn sight(scene: &Scene, eye: Vec3) -> [f32; 4] {
    match scene.view {
        DRONE => {
            let forward = -scene.camera.transform.z_axis.xyz().normalize_or_zero();
            let reach = (scene.focus - eye).dot(forward).clamp(5.0, 200.0);
            (eye + forward * reach).extend(1.0).to_array()
        }
        HIGH => (scene.focus + Vec3::Y * 1.0).extend(2.0).to_array(),
        _ => [0.0; 4],
    }
}

/// The Halton (2, 3) sequence, centred on the pixel: the jitter the temporal resolve accumulates over.
fn halton(i: u64) -> (f32, f32) {
    let radical = |mut i: u64, base: u64| {
        let (mut f, mut r) = (1.0f32, 0.0f32);
        while i > 0 {
            f /= base as f32;
            r += f * (i % base) as f32;
            i /= base;
        }
        r
    };
    (radical(i, 2) - 0.5, radical(i, 3) - 0.5)
}

/// A pass into a shadow cascade's layer, cleared or carrying on from the last.
fn depth_pass<'e>(encoder: &'e mut wgpu::CommandEncoder, layer: &wgpu::TextureView, clear: bool, stamps: Option<wgpu::RenderPassTimestampWrites<'_>>) -> wgpu::RenderPass<'e> {
    encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
        label: Some("shadow"),
        color_attachments: &[],
        depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
            view: layer,
            depth_ops: Some(wgpu::Operations { load: if clear { wgpu::LoadOp::Clear(1.0) } else { wgpu::LoadOp::Load }, store: wgpu::StoreOp::Store }),
            stencil_ops: None,
        }),
        timestamp_writes: stamps,
        occlusion_query_set: None,
        multiview_mask: None,
    })
}

/// The scene pass into the colour, motion and depth targets, cleared or carrying on from the last.
fn scene_pass<'e>(encoder: &'e mut wgpu::CommandEncoder, targets: &Targets, clear: bool, stamps: Option<wgpu::RenderPassTimestampWrites<'_>>) -> wgpu::RenderPass<'e> {
    let attachment = |view| {
        let load = if clear { wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT) } else { wgpu::LoadOp::Load };
        Some(wgpu::RenderPassColorAttachment { view, depth_slice: None, resolve_target: None, ops: wgpu::Operations { load, store: wgpu::StoreOp::Store } })
    };
    encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
        label: Some("scene"),
        color_attachments: &[attachment(&targets.color.view), attachment(&targets.motion.view)],
        depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
            view: &targets.depth.view,
            depth_ops: Some(wgpu::Operations { load: if clear { wgpu::LoadOp::Clear(0.0) } else { wgpu::LoadOp::Load }, store: wgpu::StoreOp::Store }),
            stencil_ops: None,
        }),
        timestamp_writes: stamps,
        occlusion_query_set: None,
        multiview_mask: None,
    })
}
