//! The world's own textures: the land cover and lakeshore pictures from the stream, and a tiling detail noise.

pub fn rgba8(device: &wgpu::Device, queue: &wgpu::Queue, label: &str, size: (u32, u32), texels: &[u8]) -> wgpu::TextureView {
    let extent = wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 };
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some(label),
        size: extent,
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    queue.write_texture(
        texture.as_image_copy(),
        texels,
        wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(size.0 * 4), rows_per_image: None },
        extent,
    );
    texture.create_view(&Default::default())
}

/// `count` planes of sRGB colour (alpha linear) stacked as an array, for the climates' palette.
pub fn layers(device: &wgpu::Device, queue: &wgpu::Queue, label: &str, size: (u32, u32), texels: &[u8], count: u32) -> wgpu::TextureView {
    let extent = wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: count };
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some(label),
        size: extent,
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8UnormSrgb,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    queue.write_texture(
        texture.as_image_copy(),
        texels,
        wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(size.0 * 4), rows_per_image: Some(size.1) },
        extent,
    );
    texture.create_view(&wgpu::TextureViewDescriptor { dimension: Some(wgpu::TextureViewDimension::D2Array), ..Default::default() })
}

/// Opaque, as Godot's hint_default_black: before the land cover arrives its alpha reads as vineyard there too.
pub fn black(device: &wgpu::Device, queue: &wgpu::Queue) -> wgpu::TextureView {
    rgba8(device, queue, "black", (1, 1), &[0, 0, 0, 255])
}

/// Four octaves of value noise, one per channel, each tiling over 256 texels.
pub fn detail(device: &wgpu::Device, queue: &wgpu::Queue) -> wgpu::TextureView {
    const N: u32 = 256;
    let lattice = |seed: u32, x: u32, y: u32| {
        let mut h = x.wrapping_mul(374_761_393) ^ y.wrapping_mul(668_265_263) ^ seed.wrapping_mul(2_246_822_519);
        h = (h ^ (h >> 13)).wrapping_mul(1_274_126_177);
        ((h ^ (h >> 16)) & 0xffff) as f32 / 65535.0
    };
    let value = |seed: u32, cells: u32, x: u32, y: u32| {
        let (fx, fy) = (x as f32 * cells as f32 / N as f32, y as f32 * cells as f32 / N as f32);
        let (ix, iy) = (fx.floor() as u32, fy.floor() as u32);
        let (tx, ty) = (fx.fract(), fy.fract());
        let (sx, sy) = (tx * tx * (3.0 - 2.0 * tx), ty * ty * (3.0 - 2.0 * ty));
        let at = |dx: u32, dy: u32| lattice(seed, (ix + dx) % cells, (iy + dy) % cells);
        let top = at(0, 0) + (at(1, 0) - at(0, 0)) * sx;
        let bottom = at(0, 1) + (at(1, 1) - at(0, 1)) * sx;
        top + (bottom - top) * sy
    };
    let mut texels = Vec::with_capacity((N * N * 4) as usize);
    for y in 0..N {
        for x in 0..N {
            for (channel, cells) in [8, 16, 32, 64].into_iter().enumerate() {
                texels.push((value(channel as u32 + 1, cells, x, y) * 255.0) as u8);
            }
        }
    }
    mipmapped(device, queue, "detail", N, texels)
}

/// A square power-of-two RGBA texture with its box-filtered mip chain, so ground far off samples it without shimmer.
fn mipmapped(device: &wgpu::Device, queue: &wgpu::Queue, label: &str, size: u32, mut texels: Vec<u8>) -> wgpu::TextureView {
    let levels = size.ilog2() + 1;
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some(label),
        size: wgpu::Extent3d { width: size, height: size, depth_or_array_layers: 1 },
        mip_level_count: levels,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let mut n = size;
    for level in 0..levels {
        let extent = wgpu::Extent3d { width: n, height: n, depth_or_array_layers: 1 };
        queue.write_texture(
            wgpu::TexelCopyTextureInfo { texture: &texture, mip_level: level, origin: wgpu::Origin3d::ZERO, aspect: wgpu::TextureAspect::All },
            &texels,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(n * 4), rows_per_image: None },
            extent,
        );
        if n == 1 {
            break;
        }
        let half = n / 2;
        let at = |x: u32, y: u32, c: u32| texels[((y * n + x) * 4 + c) as usize] as u32;
        texels = (0..half * half * 4)
            .map(|i| {
                let (c, p) = (i % 4, i / 4);
                let (x, y) = (p % half * 2, p / half * 2);
                ((at(x, y, c) + at(x + 1, y, c) + at(x, y + 1, c) + at(x + 1, y + 1, c) + 2) / 4) as u8
            })
            .collect();
        n = half;
    }
    texture.create_view(&Default::default())
}
