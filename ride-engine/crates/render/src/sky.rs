//! The sky pass (sky.wgsl): drawn after the scene's surfaces wherever nothing covered the far plane, with its own
//! uniform and the clouds' noise textures (atmosphere.gd's cloud_noise and cloud_detail) in a second bind group.

use crate::atmosphere::SkyUniform;
use crate::targets::{DEPTH, HDR, MOTION};

pub struct Sky {
    pub pipeline: wgpu::RenderPipeline,
    pub bind_group: wgpu::BindGroup,
    low_pipeline: wgpu::RenderPipeline,
    low_layout: wgpu::BindGroupLayout,
    low_sampler: wgpu::Sampler,
    /// The quarter-size march's target, its size, and the bind group the full-size sky reads it through.
    low: Option<((u32, u32), wgpu::TextureView, wgpu::BindGroup)>,
    pub uniform: wgpu::Buffer,
}

impl Sky {
    pub fn new(device: &wgpu::Device, queue: &wgpu::Queue, world: &wgpu::BindGroupLayout, common: &str) -> Self {
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("sky"),
            source: wgpu::ShaderSource::Wgsl(format!("{common}\n{}", include_str!("shaders/sky.wgsl")).into()),
        });
        let entry = |binding, ty| wgpu::BindGroupLayoutEntry { binding, visibility: wgpu::ShaderStages::FRAGMENT, ty, count: None };
        let texture = |view_dimension| wgpu::BindingType::Texture {
            sample_type: wgpu::TextureSampleType::Float { filterable: true },
            view_dimension,
            multisampled: false,
        };
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("sky"),
            entries: &[
                entry(
                    0,
                    wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                ),
                entry(1, texture(wgpu::TextureViewDimension::D2)),
                entry(2, texture(wgpu::TextureViewDimension::D3)),
                entry(3, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering)),
            ],
        });
        let low_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("sky low"),
            entries: &[entry(0, texture(wgpu::TextureViewDimension::D2)), entry(1, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering))],
        });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("sky"),
            bind_group_layouts: &[Some(world), Some(&layout), Some(&low_layout)],
            immediate_size: 0,
        });
        let low_pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("sky low"),
            bind_group_layouts: &[Some(world), Some(&layout)],
            immediate_size: 0,
        });
        let low_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("sky low"),
            layout: Some(&low_pipeline_layout),
            vertex: wgpu::VertexState { module: &module, entry_point: Some("vs_sky"), compilation_options: Default::default(), buffers: &[] },
            primitive: Default::default(),
            depth_stencil: None,
            multisample: Default::default(),
            fragment: Some(wgpu::FragmentState {
                module: &module,
                entry_point: Some("fs_sky_low"),
                compilation_options: Default::default(),
                targets: &[Some(wgpu::ColorTargetState { format: HDR, blend: None, write_mask: wgpu::ColorWrites::ALL })],
            }),
            multiview_mask: None,
            cache: None,
        });
        let low_sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            ..Default::default()
        });
        let targets = [
            Some(wgpu::ColorTargetState { format: HDR, blend: None, write_mask: wgpu::ColorWrites::ALL }),
            Some(wgpu::ColorTargetState { format: MOTION, blend: None, write_mask: wgpu::ColorWrites::ALL }),
        ];
        let pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("sky"),
            layout: Some(&pipeline_layout),
            vertex: wgpu::VertexState {
                module: &module,
                entry_point: Some("vs_sky"),
                compilation_options: Default::default(),
                buffers: &[],
            },
            primitive: Default::default(),
            // Only where the reversed depth is still clear (nothing nearer than its 0): the march never runs under the land.
            depth_stencil: Some(wgpu::DepthStencilState {
                format: DEPTH,
                depth_write_enabled: Some(false),
                depth_compare: Some(wgpu::CompareFunction::GreaterEqual),
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            fragment: Some(wgpu::FragmentState {
                module: &module,
                entry_point: Some("fs_sky"),
                compilation_options: Default::default(),
                targets: &targets,
            }),
            multiview_mask: None,
            cache: None,
        });
        let uniform = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("sky"),
            size: size_of::<SkyUniform>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            address_mode_u: wgpu::AddressMode::Repeat,
            address_mode_v: wgpu::AddressMode::Repeat,
            address_mode_w: wgpu::AddressMode::Repeat,
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            mipmap_filter: wgpu::MipmapFilterMode::Linear,
            ..Default::default()
        });
        let weather = upload(device, queue, "cloud noise", wgpu::TextureDimension::D2, 512, 1, &weather_noise(512));
        let detail = upload(device, queue, "cloud detail", wgpu::TextureDimension::D3, 64, 64, &billow_noise(64));
        let bind_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("sky"),
            layout: &layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: uniform.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(&weather) },
                wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(&detail) },
                wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::Sampler(&sampler) },
            ],
        });
        Self { pipeline, bind_group, uniform, low_pipeline, low_layout, low_sampler, low: None }
    }

    /// Marches the air and clouds into the quarter-size target, before the scene pass reads it: only under `rect`'s
    /// render pixels when given (a gate's window).
    #[allow(clippy::too_many_arguments)]
    pub fn march(
        &mut self,
        device: &wgpu::Device,
        encoder: &mut wgpu::CommandEncoder,
        world: &wgpu::BindGroup,
        render: (u32, u32),
        rect: Option<[u32; 4]>,
        timer: Option<&crate::timer::GpuTimer>,
        label: &'static str,
    ) {
        let size = ((render.0 / 4).max(1), (render.1 / 4).max(1));
        if self.low.as_ref().map(|l| l.0) != Some(size) {
            let view = crate::targets::target(device, "sky low", size, HDR).view;
            let group = device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("sky low"),
                layout: &self.low_layout,
                entries: &[
                    wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&view) },
                    wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.low_sampler) },
                ],
            });
            self.low = Some((size, view, group));
        }
        let (_, view, _) = self.low.as_ref().unwrap();
        let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: Some("sky low"),
            color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                view,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Store },
            })],
            depth_stencil_attachment: None,
            timestamp_writes: timer.and_then(|t| t.pass(label)),
            occlusion_query_set: None,
            multiview_mask: None,
        });
        if let Some([x, y, w, h]) = rect {
            // Its quarter-size texels under the rect, one over each side for the full-size sky's tent.
            let (x0, y0) = ((x / 4).saturating_sub(1), (y / 4).saturating_sub(1));
            let (x1, y1) = (((x + w).div_ceil(4) + 1).min(size.0), ((y + h).div_ceil(4) + 1).min(size.1));
            pass.set_scissor_rect(x0, y0, x1.saturating_sub(x0).max(1), y1.saturating_sub(y0).max(1));
        }
        pass.set_pipeline(&self.low_pipeline);
        pass.set_bind_group(0, world, &[]);
        pass.set_bind_group(1, &self.bind_group, &[]);
        pass.draw(0..3, 0..1);
    }

    /// Draws the full-size sky where nothing covers the far plane, from the march.
    pub fn draw(&self, pass: &mut wgpu::RenderPass<'_>) {
        let Some((_, _, low)) = &self.low else { return };
        pass.set_pipeline(&self.pipeline);
        pass.set_bind_group(1, &self.bind_group, &[]);
        pass.set_bind_group(2, low, &[]);
        pass.draw(0..3, 0..1);
    }
}

/// An R8 texture, square (and cubic for 3D) with every mip level, box-filtered down from `texels`.
fn upload(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    label: &str,
    dimension: wgpu::TextureDimension,
    n: u32,
    depth: u32,
    texels: &[f32],
) -> wgpu::TextureView {
    let levels = n.ilog2() + 1;
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some(label),
        size: wgpu::Extent3d { width: n, height: n, depth_or_array_layers: depth },
        mip_level_count: levels,
        sample_count: 1,
        dimension,
        format: wgpu::TextureFormat::R8Unorm,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let cubic = depth > 1;
    let mut level: Vec<f32> = texels.to_vec();
    let (mut size, mut layers) = (n, depth);
    for mip in 0..levels {
        let bytes: Vec<u8> = level.iter().map(|v| (v.clamp(0.0, 1.0) * 255.0).round() as u8).collect();
        queue.write_texture(
            wgpu::TexelCopyTextureInfo { texture: &texture, mip_level: mip, origin: wgpu::Origin3d::ZERO, aspect: Default::default() },
            &bytes,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(size), rows_per_image: Some(size) },
            wgpu::Extent3d { width: size, height: size, depth_or_array_layers: layers },
        );
        if size == 1 {
            break;
        }
        let (half, half_layers) = (size / 2, if cubic { (layers / 2).max(1) } else { 1 });
        let mut next = vec![0.0; (half * half * half_layers) as usize];
        for z in 0..half_layers {
            for y in 0..half {
                for x in 0..half {
                    let mut sum = 0.0;
                    let zs: &[u32] = if cubic && layers > 1 { &[0, 1] } else { &[0] };
                    for &dz in zs {
                        for dy in 0..2 {
                            for dx in 0..2 {
                                let (sx, sy, sz) = (x * 2 + dx, y * 2 + dy, if cubic { z * 2 + dz } else { 0 });
                                sum += level[((sz * size + sy) * size + sx) as usize];
                            }
                        }
                    }
                    next[((z * half + y) * half + x) as usize] = sum / (4 * zs.len()) as f32;
                }
            }
        }
        level = next;
        size = half;
        layers = half_layers;
    }
    texture.create_view(&Default::default())
}

fn hash(x: u32, y: u32, z: u32, seed: u32) -> u32 {
    let mut h = x.wrapping_mul(0x8da6_b343) ^ y.wrapping_mul(0xd816_3841) ^ z.wrapping_mul(0xcb1a_b31f) ^ seed.wrapping_mul(0x2c1b_3c6d);
    h = (h ^ (h >> 15)).wrapping_mul(0x297a_2d39);
    h ^ (h >> 16)
}

fn unit(h: u32) -> f32 {
    (h & 0xffff) as f32 / 65535.0
}

fn normalize(values: &mut [f32], invert: bool) {
    let (lo, hi) = values.iter().fold((f32::MAX, f32::MIN), |(lo, hi), &v| (lo.min(v), hi.max(v)));
    for v in values {
        let t = (*v - lo) / (hi - lo).max(1e-6);
        *v = if invert { 1.0 - t } else { t };
    }
}

/// The clouds' weather map: five octaves of tiling gradient noise, about six features across (FastNoiseLite's smooth
/// simplex at 0.012 over 512 texels in Godot), stretched to 0-1.
fn weather_noise(n: u32) -> Vec<f32> {
    let gradient = |cells: u32, seed: u32, ix: u32, iy: u32, fx: f32, fy: f32| {
        let a = unit(hash(ix % cells, iy % cells, 0, seed)) * std::f32::consts::TAU;
        a.cos() * fx + a.sin() * fy
    };
    let octave = |cells: u32, seed: u32, x: u32, y: u32| {
        let (px, py) = (x as f32 * cells as f32 / n as f32, y as f32 * cells as f32 / n as f32);
        let (ix, iy) = (px.floor() as u32, py.floor() as u32);
        let (tx, ty) = (px.fract(), py.fract());
        let fade = |t: f32| t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
        let (sx, sy) = (fade(tx), fade(ty));
        let g00 = gradient(cells, seed, ix, iy, tx, ty);
        let g10 = gradient(cells, seed, ix + 1, iy, tx - 1.0, ty);
        let g01 = gradient(cells, seed, ix, iy + 1, tx, ty - 1.0);
        let g11 = gradient(cells, seed, ix + 1, iy + 1, tx - 1.0, ty - 1.0);
        let top = g00 + (g10 - g00) * sx;
        let bottom = g01 + (g11 - g01) * sx;
        top + (bottom - top) * sy
    };
    let mut out = Vec::with_capacity((n * n) as usize);
    for y in 0..n {
        for x in 0..n {
            let (mut v, mut amp, mut cells) = (0.0, 1.0, 6);
            for o in 0..5 {
                v += octave(cells, 11 + o, x, y) * amp;
                amp *= 0.5;
                cells *= 2;
            }
            out.push(v);
        }
    }
    normalize(&mut out, false);
    out
}

/// The cumulus' billows: three octaves of tiling cellular distance noise, inverted so it's puffy where the cells'
/// centres are, stretched to 0-1.
fn billow_noise(n: u32) -> Vec<f32> {
    let octave = |cells: u32, seed: u32, x: u32, y: u32, z: u32| {
        let scale = cells as f32 / n as f32;
        let p = [x as f32 * scale, y as f32 * scale, z as f32 * scale];
        let base = p.map(|v| v.floor() as i32);
        let mut best = f32::MAX;
        for dz in -1..=1 {
            for dy in -1..=1 {
                for dx in -1..=1 {
                    let c = [base[0] + dx, base[1] + dy, base[2] + dz];
                    let w = c.map(|v| v.rem_euclid(cells as i32) as u32);
                    let h = hash(w[0], w[1], w[2], seed);
                    let jitter = [unit(h), unit(h.rotate_left(11)), unit(h.rotate_left(22))];
                    let d2: f32 = (0..3).map(|i| (c[i] as f32 + jitter[i] - p[i]).powi(2)).sum();
                    best = best.min(d2);
                }
            }
        }
        best.sqrt()
    };
    let mut out = Vec::with_capacity((n * n * n) as usize);
    for z in 0..n {
        for y in 0..n {
            for x in 0..n {
                let (mut v, mut amp, mut cells) = (0.0, 1.0, 4);
                for o in 0..3 {
                    v += octave(cells, 23 + o, x, y, z) * amp;
                    amp *= 0.5;
                    cells *= 2;
                }
                out.push(v);
            }
        }
    }
    normalize(&mut out, true);
    out
}
