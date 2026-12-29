//! Zephyr's ride renderer on wgpu: WebGPU, Metal and Vulkan natively, WebGL2 in browsers without WebGPU.

pub mod mesh;
pub mod scene;

use bytemuck::{Pod, Zeroable};
use glam::{Mat4, Vec3, Vec4};
use wgpu::util::DeviceExt;

pub use scene::{Camera, Scene};

const DEPTH: wgpu::TextureFormat = wgpu::TextureFormat::Depth32Float;
const SAMPLES: u32 = 4;
const NEAR: f32 = 0.15;

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct Globals {
    view_proj: [[f32; 4]; 4],
    inverse_view_proj: [[f32; 4]; 4],
    camera: [f32; 4],
    sun: [f32; 4],
    sky_zenith: [f32; 4],
    sky_horizon: [f32; 4],
    haze: [f32; 4],
}

/// Lighting and haze, set from the hour and weather once the atmosphere message is read.
#[derive(Clone, Copy, Debug)]
pub struct Look {
    pub sky_zenith: Vec3,
    pub sky_horizon: Vec3,
    pub sun_strength: f32,
    pub haze_density: f32,
    pub haze_falloff: f32,
}

impl Default for Look {
    fn default() -> Self {
        Self {
            sky_zenith: Vec3::new(0.22, 0.42, 0.78),
            sky_horizon: Vec3::new(0.70, 0.80, 0.90),
            sun_strength: 1.25,
            haze_density: 0.000_09,
            haze_falloff: 0.0012,
        }
    }
}

struct Targets {
    size: (u32, u32),
    color: wgpu::TextureView,
    depth: wgpu::TextureView,
}

pub struct Renderer {
    pub format: wgpu::TextureFormat,
    world: wgpu::RenderPipeline,
    sky: wgpu::RenderPipeline,
    globals: wgpu::Buffer,
    bind_group: wgpu::BindGroup,
    identity: wgpu::Buffer,
    targets: Option<Targets>,
    pub look: Look,
}

impl Renderer {
    /// `format` is what it draws into: a surface's or an offscreen texture's, ideally sRGB.
    pub fn new(device: &wgpu::Device, format: wgpu::TextureFormat) -> Self {
        let shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("world"),
            source: wgpu::ShaderSource::Wgsl(include_str!("world.wgsl").into()),
        });
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("globals"),
            entries: &[wgpu::BindGroupLayoutEntry {
                binding: 0,
                visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
                ty: wgpu::BindingType::Buffer {
                    ty: wgpu::BufferBindingType::Uniform,
                    has_dynamic_offset: false,
                    min_binding_size: None,
                },
                count: None,
            }],
        });
        let globals = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("globals"),
            size: size_of::<Globals>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let bind_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("globals"),
            layout: &layout,
            entries: &[wgpu::BindGroupEntry { binding: 0, resource: globals.as_entire_binding() }],
        });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("world"),
            bind_group_layouts: &[Some(&layout)],
            immediate_size: 0,
        });
        let target = [Some(wgpu::ColorTargetState { format, blend: None, write_mask: wgpu::ColorWrites::ALL })];
        let multisample = wgpu::MultisampleState { count: SAMPLES, ..Default::default() };
        let buffers = [Some(mesh::Vertex::layout()), Some(mesh::Instance::layout())];
        let depth = |write: bool, compare| {
            Some(wgpu::DepthStencilState {
                format: DEPTH,
                depth_write_enabled: Some(write),
                depth_compare: Some(compare),
                stencil: Default::default(),
                bias: Default::default(),
            })
        };
        let pipeline = |label, vs, fs, buffers: &[Option<wgpu::VertexBufferLayout>], primitive, depth_stencil| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(&pipeline_layout),
                vertex: wgpu::VertexState {
                    module: &shader,
                    entry_point: Some(vs),
                    compilation_options: Default::default(),
                    buffers,
                },
                primitive,
                depth_stencil,
                multisample,
                fragment: Some(wgpu::FragmentState {
                    module: &shader,
                    entry_point: Some(fs),
                    compilation_options: Default::default(),
                    targets: &target,
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        // Scenery parts are often single-sided cards (leaves, flags), so both faces draw; reversed depth with an
        // infinite far plane keeps precision from the bars to the horizon.
        let world = pipeline(
            "world",
            "vs_main",
            "fs_main",
            &buffers,
            wgpu::PrimitiveState { front_face: wgpu::FrontFace::Ccw, cull_mode: None, ..Default::default() },
            depth(true, wgpu::CompareFunction::Greater),
        );
        let sky = pipeline("sky", "vs_sky", "fs_sky", &[], Default::default(), depth(false, wgpu::CompareFunction::Always));
        let identity = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("identity"),
            contents: bytemuck::bytes_of(&mesh::Instance::IDENTITY),
            usage: wgpu::BufferUsages::VERTEX,
        });
        Self { format, world, sky, globals, bind_group, identity, targets: None, look: Look::default() }
    }

    fn targets(&mut self, device: &wgpu::Device, size: (u32, u32)) -> (wgpu::TextureView, wgpu::TextureView) {
        if self.targets.as_ref().map(|t| t.size) != Some(size) {
            let texture = |format, label| {
                device
                    .create_texture(&wgpu::TextureDescriptor {
                        label: Some(label),
                        size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
                        mip_level_count: 1,
                        sample_count: SAMPLES,
                        dimension: wgpu::TextureDimension::D2,
                        format,
                        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
                        view_formats: &[],
                        texture_binding_view_dimension: None,
                    })
                    .create_view(&Default::default())
            };
            self.targets = Some(Targets { size, color: texture(self.format, "msaa"), depth: texture(DEPTH, "depth") });
        }
        let t = self.targets.as_ref().unwrap();
        (t.color.clone(), t.depth.clone())
    }

    /// Draws the scene into `view`, a texture of `size` in this renderer's format.
    pub fn render(
        &mut self,
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        scene: &Scene,
        view: &wgpu::TextureView,
        size: (u32, u32),
    ) {
        let aspect = size.0 as f32 / size.1.max(1) as f32;
        let projection = glam::camera::rh::proj::directx::perspective_infinite_reverse(scene.camera.field_of_view.to_radians(), aspect, NEAR);
        let view_proj = projection * scene.camera.transform.inverse();
        let eye = scene.camera.transform.w_axis.truncate();
        let look = self.look;
        let globals = Globals {
            view_proj: view_proj.to_cols_array_2d(),
            inverse_view_proj: view_proj.inverse().to_cols_array_2d(),
            camera: eye.extend(scene.sea_level).to_array(),
            sun: scene.sun.extend(look.sun_strength).to_array(),
            sky_zenith: look.sky_zenith.extend(1.0).to_array(),
            sky_horizon: look.sky_horizon.extend(1.0).to_array(),
            haze: Vec4::new(look.haze_density, look.haze_falloff, 0.0, 0.0).to_array(),
        };
        queue.write_buffer(&self.globals, 0, bytemuck::bytes_of(&globals));
        let frustum = Frustum::new(view_proj);

        let (color, depth) = self.targets(device, size);
        let mut encoder = device.create_command_encoder(&Default::default());
        {
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("world"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &color,
                    depth_slice: None,
                    resolve_target: Some(view),
                    ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Discard },
                })],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &depth,
                    depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(0.0), store: wgpu::StoreOp::Discard }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_bind_group(0, &self.bind_group, &[]);
            pass.set_pipeline(&self.sky);
            pass.draw(0..3, 0..1);
            pass.set_pipeline(&self.world);

            // Finer tiles first: they sit nearer the camera and hide what's behind them.
            let mut tiles: Vec<_> = scene.tiles.values().collect();
            tiles.sort_by_key(|t| t.key.level);
            pass.set_vertex_buffer(1, self.identity.slice(..));
            for tile in &tiles {
                for surface in tile.surfaces.iter().filter(|s| frustum.sees(s.min, s.max)) {
                    draw(&mut pass, surface, 1);
                }
            }
            for tile in &tiles {
                for group in &tile.groups {
                    let Some(model) = scene.models.get(&group.model) else { continue };
                    pass.set_vertex_buffer(1, group.instances.slice(..));
                    for part in &model.parts {
                        draw(&mut pass, part, group.count);
                    }
                }
            }
            for rider in scene.riders.iter().flatten() {
                for piece in &rider.pieces {
                    pass.set_vertex_buffer(1, piece.instance.slice(..));
                    for part in &piece.parts {
                        draw(&mut pass, part, 1);
                    }
                }
            }
        }
        queue.submit([encoder.finish()]);
    }
}

fn draw(pass: &mut wgpu::RenderPass<'_>, mesh: &mesh::GpuMesh, instances: u32) {
    pass.set_vertex_buffer(0, mesh.vertices.slice(..));
    pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
    pass.draw_indexed(0..mesh.count, 0, 0..instances);
}

/// The view's side planes, to skip tile surfaces wholly outside it.
struct Frustum([Vec4; 4]);

impl Frustum {
    fn new(m: Mat4) -> Self {
        let r = m.transpose();
        let (x, y, w) = (r.x_axis, r.y_axis, r.w_axis);
        Self([w + x, w - x, w + y, w - y])
    }

    fn sees(&self, min: [f32; 3], max: [f32; 3]) -> bool {
        self.0.iter().all(|p| {
            let corner = Vec3::new(
                if p.x >= 0.0 { max[0] } else { min[0] },
                if p.y >= 0.0 { max[1] } else { min[1] },
                if p.z >= 0.0 { max[2] } else { min[2] },
            );
            p.truncate().dot(corner) + p.w >= 0.0
        })
    }
}
