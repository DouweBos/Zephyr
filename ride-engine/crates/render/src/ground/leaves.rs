//! The shrubs', hedges' and willows' leaf cards: Zephyr World's broadleaf picture's alpha (its two sprays), with
//! mipmaps so far clumps soften into masses rather than shimmer.

/// The leaf cards' pipeline: the scene's vertex stage, cut out by the broadleaf picture's alpha (its two sprays).
pub fn pipeline(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    world: &wgpu::BindGroupLayout,
    module: &wgpu::ShaderModule,
    targets: &[Option<wgpu::ColorTargetState>],
) -> (wgpu::RenderPipeline, wgpu::BindGroup) {
    let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
        label: Some("leaves"),
        entries: &[wgpu::BindGroupLayoutEntry {
            binding: 0,
            visibility: wgpu::ShaderStages::FRAGMENT,
            ty: wgpu::BindingType::Texture {
                sample_type: wgpu::TextureSampleType::Float { filterable: true },
                view_dimension: wgpu::TextureViewDimension::D2,
                multisampled: false,
            },
            count: None,
        }],
    });
    let (w, h) = (256u32, 128u32);
    let mut level = include_bytes!("leaf_alpha.r8").to_vec();
    let mips = 6;
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("leaf alpha"),
        size: wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
        mip_level_count: mips,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::R8Unorm,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    for mip in 0..mips {
        let (mw, mh) = (w >> mip, h >> mip);
        queue.write_texture(
            wgpu::TexelCopyTextureInfo { texture: &texture, mip_level: mip, origin: Default::default(), aspect: Default::default() },
            &level,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(mw), rows_per_image: Some(mh) },
            wgpu::Extent3d { width: mw, height: mh, depth_or_array_layers: 1 },
        );
        // A box filter down to the next level; alpha averages, so far sprays soften into masses.
        level = (0..(mh / 2) * (mw / 2))
            .map(|i| {
                let (x, y) = ((i % (mw / 2)) * 2, (i / (mw / 2)) * 2);
                let at = |x: u32, y: u32| level[(y * mw + x) as usize] as u32;
                ((at(x, y) + at(x + 1, y) + at(x, y + 1) + at(x + 1, y + 1) + 2) / 4) as u8
            })
            .collect();
    }
    let view = texture.create_view(&Default::default());
    let group = device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("leaves"),
        layout: &layout,
        entries: &[wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&view) }],
    });
    let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
        label: Some("leaves"),
        bind_group_layouts: &[Some(world), Some(&layout)],
        immediate_size: 0,
    });
    let buffers = [Some(crate::mesh::Vertex::layout()), Some(crate::mesh::Instance::layout())];
    let pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
        label: Some("leaves"),
        layout: Some(&pipeline_layout),
        vertex: wgpu::VertexState { module, entry_point: Some("vs_main"), compilation_options: Default::default(), buffers: &buffers },
        primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
        depth_stencil: Some(wgpu::DepthStencilState {
            format: crate::targets::DEPTH,
            depth_write_enabled: Some(true),
            depth_compare: Some(wgpu::CompareFunction::Greater),
            stencil: Default::default(),
            bias: Default::default(),
        }),
        multisample: Default::default(),
        fragment: Some(wgpu::FragmentState { module, entry_point: Some("fs_leaves"), compilation_options: Default::default(), targets }),
        multiview_mask: None,
        cache: None,
    });
    (pipeline, group)
}

