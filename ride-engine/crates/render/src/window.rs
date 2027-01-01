//! The gate's window pass (`portal`): the scene again from the camera carried through the gate, scissored to the
//! opening, into textures the veil (veil.wgsl) shows in the scene pass. Then any rider already past the near veil,
//! drawn from the camera itself cut at that veil, so they ride on into the window rather than vanish.

use super::*;
use crate::portal::{self, Portal};
use crate::targets::Target;

pub(crate) struct Window {
    globals: wgpu::Buffer,
    riders_globals: wgpu::Buffer,
    /// Stands in for the AO in the window's bind groups, and for the window's own textures in them.
    white: wgpu::TextureView,
    pub blank: wgpu::TextureView,
    pub targets: Option<Targets>,
    groups: Option<(wgpu::BindGroup, wgpu::BindGroup)>,
    sky: Option<sky::Sky>,
    /// Last frame's window clip and the gate it looked into, for motion.
    previous: Option<(Mat4, Vec3)>,
    fade: f32,
}

pub(crate) struct Targets {
    size: (u32, u32),
    pub color: Target,
    pub motion: Target,
    depth: Target,
}

/// This frame's window: the gate, how open, the pixels it covers, and its two cameras.
pub(crate) struct Plan {
    pub portal: Portal,
    pub blend: f32,
    rect: [u32; 4],
    eye: Vec3,
    far_clip: Mat4,
    far_from_clip: Mat4,
    near_clip: Mat4,
    previous: Mat4,
    /// Turns the sun and moon for the far side (`portal::lit_as_near`).
    turn: glam::Mat3,
}

impl Window {
    pub fn new(device: &wgpu::Device, queue: &wgpu::Queue, sky: Option<sky::Sky>) -> Self {
        let uniform = |label| {
            device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(label),
                size: size_of::<Globals>() as u64,
                usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            })
        };
        Self {
            globals: uniform("window globals"),
            riders_globals: uniform("window riders globals"),
            white: textures::rgba8(device, queue, "white", (1, 1), &[255; 4]),
            blank: textures::black(device, queue),
            targets: None,
            groups: None,
            sky,
            previous: None,
            fade: 0.0,
        }
    }

    /// Makes the window's textures at the render size; true when they're new, so the world bind group must follow.
    pub fn ensure(&mut self, device: &wgpu::Device, size: (u32, u32)) -> bool {
        if self.targets.as_ref().is_some_and(|t| t.size == size) {
            return false;
        }
        self.targets = Some(Targets {
            size,
            color: targets::target(device, "window", size, HDR),
            motion: targets::target(device, "window motion", size, MOTION),
            depth: targets::target(device, "window depth", size, DEPTH),
        });
        self.groups = None;
        true
    }

    /// The world bind group changed (land, shadows, targets): the window's follow it.
    pub fn forget_groups(&mut self) {
        self.groups = None;
    }
}

impl Renderer {
    /// The window this frame, if the scene's gate faces the camera near enough, its far side has come in, and its
    /// opening is on screen. `fresh` after a cut or on a new view, when the window snaps open or shut.
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn window_plan(&mut self, scene: &Scene, camera: Mat4, projection: Mat4, clip: Mat4, render: (u32, u32), fresh: bool) -> Option<Plan> {
        let eye = camera.w_axis.xyz();
        let Some(portal) = scene.portal.filter(|p| p.faces(eye) && !self.skips("window")) else {
            (self.window.fade, self.window.previous) = (0.0, None);
            return None;
        };
        let switched = self.window.previous.is_none_or(|(_, at)| at != portal.into.0);
        self.window.fade = portal::ease(self.window.fade, portal.ready, fresh || switched);
        let blend = portal::reach(eye.distance(portal.into.0)) * self.window.fade;
        let rect = portal::scissor(clip, &portal.corners(), render).filter(|_| blend > 0.002);
        let Some(rect) = rect else {
            self.window.previous = None;
            return None;
        };
        let carried = portal.through() * camera;
        let cut = portal::oblique(projection, portal::in_view(carried, portal.far_plane()));
        let far_clip = cut * carried.inverse();
        let previous = match self.window.previous {
            Some((m, _)) if !fresh && !switched => m,
            _ => far_clip,
        };
        self.window.previous = Some((far_clip, portal.into.0));
        Some(Plan {
            portal,
            blend,
            rect,
            eye: carried.w_axis.xyz(),
            far_clip,
            // The sky's rays come from the plain projection: the oblique one has no point at infinity to unproject.
            far_from_clip: (projection * carried.inverse()).inverse(),
            near_clip: cut * camera.inverse(),
            previous,
            turn: glam::Mat3::from_rotation_y(portal.yaw() * portal::lit_as_near(eye.distance(portal.into.0))),
        })
    }

    /// Writes the window's two cameras' globals from the scene's own: no shadows, rider lights or window in the window.
    pub(crate) fn window_globals(&self, queue: &wgpu::Queue, plan: &Plan, main: &Globals, jitter: Mat4) {
        let mut far = *main;
        far.view_proj = (jitter * plan.far_clip).to_cols_array_2d();
        far.clip_from_world = plan.far_clip.to_cols_array_2d();
        far.prev_clip_from_world = plan.previous.to_cols_array_2d();
        far.world_from_clip = plan.far_from_clip.to_cols_array_2d();
        far.camera = plan.eye.extend(main.camera[3]).to_array();
        far.shadow[3] = 0.0;
        far.shadow_far = [0.0; 4];
        far.sight = [0.0; 4];
        far.rider_light[0] = 0.0;
        far.portal = [0.0; 4];
        let sun = plan.turn * Vec3::from_slice(&main.sun[..3]);
        far.sun = sun.extend(main.sun[3]).to_array();
        far.sky_sunward[3] = sun.z.atan2(sun.x);
        queue.write_buffer(&self.window.globals, 0, bytemuck::bytes_of(&far));
        // The riders past the near veil are on the near side, in its own light.
        let mut near = far;
        near.sun = main.sun;
        near.sky_sunward = main.sky_sunward;
        near.view_proj = (jitter * plan.near_clip).to_cols_array_2d();
        near.clip_from_world = plan.near_clip.to_cols_array_2d();
        near.prev_clip_from_world = main.prev_clip_from_world;
        near.world_from_clip = main.world_from_clip;
        near.camera = main.camera;
        queue.write_buffer(&self.window.riders_globals, 0, bytemuck::bytes_of(&near));
    }

    fn window_groups(&mut self, device: &wgpu::Device) -> (wgpu::BindGroup, wgpu::BindGroup) {
        if let Some(g) = &self.window.groups {
            return g.clone();
        }
        let view = wgpu::BindingResource::TextureView;
        let group = |globals: &wgpu::Buffer| {
            device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("window world"),
                layout: &self.layout,
                entries: &[
                    wgpu::BindGroupEntry { binding: 0, resource: globals.as_entire_binding() },
                    wgpu::BindGroupEntry { binding: 1, resource: view(&self.shadows.array) },
                    wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(&self.shadow_sampler) },
                    wgpu::BindGroupEntry { binding: 3, resource: view(&self.land.cover) },
                    wgpu::BindGroupEntry { binding: 4, resource: view(&self.land.shore) },
                    wgpu::BindGroupEntry { binding: 5, resource: wgpu::BindingResource::Sampler(&self.linear_clamp) },
                    wgpu::BindGroupEntry { binding: 6, resource: view(&self.detail) },
                    wgpu::BindGroupEntry { binding: 7, resource: wgpu::BindingResource::Sampler(&self.linear_repeat) },
                    wgpu::BindGroupEntry { binding: 8, resource: self.land.rect.as_entire_binding() },
                    wgpu::BindGroupEntry { binding: 9, resource: view(&self.window.white) },
                    wgpu::BindGroupEntry { binding: 10, resource: view(&self.window.blank) },
                    wgpu::BindGroupEntry { binding: 11, resource: view(&self.window.blank) },
                    wgpu::BindGroupEntry { binding: 12, resource: view(&self.land.climate) },
                ],
            })
        };
        let groups = (group(&self.window.globals), group(&self.window.riders_globals));
        self.window.groups = Some(groups.clone());
        groups
    }

    /// Draws the window: the far side's sky march, then its ground, scenery, trees and riders inside the opening's
    /// pixels, then any rider past the near veil.
    pub(crate) fn window_pass(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, encoder: &mut wgpu::CommandEncoder, scene: &Scene, plan: &Plan, sky: &atmosphere::SkyUniform) {
        let (far_group, near_group) = self.window_groups(device);
        let Some(render) = self.window.targets.as_ref().map(|t| t.size) else { return };
        let mut window_sky = self.window.sky.take().unwrap_or_else(|| sky::Sky::new(device, queue, &self.layout, include_str!("shaders/common.wgsl")));
        let mut sky = *sky;
        for v in [&mut sky.sun, &mut sky.moon] {
            let turned = plan.turn * Vec3::from_slice(&v[..3]);
            v[..3].copy_from_slice(&turned.to_array());
        }
        queue.write_buffer(&window_sky.uniform, 0, bytemuck::bytes_of(&sky));
        window_sky.march(device, encoder, &far_group, render, Some(plan.rect), self.timer.as_ref(), "window sky");
        self.draw_window(encoder, scene, plan, &far_group, &near_group, &window_sky);
        self.window.sky = Some(window_sky);
    }

    fn draw_window(&self, encoder: &mut wgpu::CommandEncoder, scene: &Scene, plan: &Plan, far_group: &wgpu::BindGroup, near_group: &wgpu::BindGroup, window_sky: &sky::Sky) {
        let Some(t) = &self.window.targets else { return };
        let render = t.size;
        let [x, y, w, h] = plan.rect;
        let attachment = |view| {
            Some(wgpu::RenderPassColorAttachment {
                view,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT), store: wgpu::StoreOp::Store },
            })
        };
        let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: Some("window"),
            color_attachments: &[attachment(&t.color.view), attachment(&t.motion.view)],
            depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                view: &t.depth.view,
                depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(0.0), store: wgpu::StoreOp::Store }),
                stencil_ops: None,
            }),
            timestamp_writes: self.timer.as_ref().and_then(|t| t.pass("window")),
            occlusion_query_set: None,
            multiview_mask: None,
        });
        pass.set_scissor_rect(x, y, w, h);
        pass.set_bind_group(0, far_group, &[]);
        let surfaces = &self.surfaces;
        let select = |pass: &mut wgpu::RenderPass<'_>, m: Material| {
            let (_, pipeline) = surfaces.iter().find(|(s, _)| *s == m).unwrap();
            pass.set_pipeline(pipeline);
            true
        };
        let frustum = Frustum::cut(portal::narrowed(plan.far_clip, plan.rect, render), plan.portal.far_plane());
        let sees = |a: [f32; 3], b: [f32; 3]| frustum.sees(a, b);
        let eye = plan.eye;
        let parts = self.parts();
        draw::batches(&mut pass, scene, &self.batches, &self.identity, &frustum, eye, draw::Parts { ground: false, scenery: parts.scenery, without_gate: Some(plan.portal.out.0) }, select);
        if !self.skips("riders") {
            draw::riders(&mut pass, scene, &frustum, eye, !self.skips("lod"), 0.0, None, select);
        }
        let woods = if self.ground_cover { self.ground.trees(eye, false) } else { Vec::new() };
        if let Some(dressing) = self.dressing.as_ref().filter(|_| !self.skips("dressing")) {
            dressing.draw_at(&mut pass, scene, &woods, &sees, eye);
        }
        // The cover's trees, shrubs and farms, but no grass or leaf cards: too fine to miss in a window.
        if self.ground_cover && !self.skips("cover") {
            let mut draws = Vec::new();
            self.ground.extend_draws(scene, eye, false, &mut draws);
            draws.sort_by_key(|d| d.order());
            let mut bound = None;
            pass.set_bind_group(0, far_group, &[]);
            let mut binds = crate::binds::Binds::default();
            for d in draws.iter().filter(|d| frustum.sees(d.min, d.max)) {
                if bound != Some(d.mesh.material) {
                    bound = Some(d.mesh.material);
                    select(&mut pass, d.mesh.material);
                }
                d.issue(&mut pass, &mut binds);
            }
        }
        if let Some(impostors) = self.impostors.as_ref().filter(|_| !self.skips("impostors")) {
            let groups = scene.tiles.values().flat_map(|t| &t.trees).chain(woods.iter().copied());
            impostors.draw(&mut pass, groups, eye, &sees);
        }
        if parts.ground {
            pass.set_bind_group(0, far_group, &[]);
            draw::batches(&mut pass, scene, &self.batches, &self.identity, &frustum, eye, draw::Parts { ground: true, scenery: false, without_gate: None }, select);
        }
        if !self.skips("sky") {
            pass.set_bind_group(0, far_group, &[]);
            window_sky.draw(&mut pass);
        }
        // Riders past the near veil, from the camera itself cut there: the same depth as the far side's.
        if !self.skips("riders") {
            let near = Frustum::cut(portal::narrowed(plan.near_clip, plan.rect, render), plan.portal.near_plane());
            let main_eye = scene.camera.transform.w_axis.xyz();
            pass.set_bind_group(0, near_group, &[]);
            draw::riders(&mut pass, scene, &near, main_eye, !self.skips("lod"), 0.0, None, select);
            if let Some(dressing) = &self.dressing {
                pass.set_bind_group(0, near_group, &[]);
                dressing.bodies_at(&mut pass, scene, &|a, b| near.sees(a, b), main_eye);
            }
        }
    }
}
