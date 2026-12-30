//! Levels of detail as Godot's importer makes them (bike_model.gd's generate_lods): meshoptimizer's simplifier
//! keeps the vertices and gives coarser index lists, shared by every rider drawing the same model.

use wgpu::util::DeviceExt;

#[derive(Clone)]
pub struct Lod {
    pub indices: wgpu::Buffer,
    pub count: u32,
    /// The distance in metres from which this level is drawn.
    pub from: f32,
}

/// Each level: the share of triangles to aim for, the error allowed relative to the mesh's size, and its distance.
const LEVELS: [(f32, f32, f32); 3] = [(0.3, 0.004, 6.0), (0.1, 0.012, 14.0), (0.025, 0.04, 32.0)];
/// Meshes smaller than this are drawn whole at any distance.
const MIN_TRIANGLES: usize = 1500;

/// The coarser index lists for a mesh; none when it's already light.
pub fn simplify(positions: &[[f32; 3]], indices: &[u32]) -> Vec<(Vec<u32>, f32)> {
    if indices.len() / 3 < MIN_TRIANGLES {
        return Vec::new();
    }
    let flat: &[f32] = bytemuck::cast_slice(positions);
    let mut levels: Vec<(Vec<u32>, f32)> = Vec::new();
    let mut last = indices.len();
    for (share, error, from) in LEVELS {
        let mut out = vec![0u32; indices.len()];
        let target = ((indices.len() as f32 * share) as usize / 3 * 3).max(3);
        let Ok(n) = meshoptimizer::simplify(&mut out, indices, indices.len(), flat, positions.len(), 12, target, error, 0, None)
        else {
            break;
        };
        // A level that hardly drops anything isn't worth a buffer.
        if n == 0 || n as f32 > last as f32 * 0.8 {
            continue;
        }
        out.truncate(n);
        last = n;
        levels.push((out, from));
    }
    levels
}

pub fn upload(device: &wgpu::Device, levels: &[(Vec<u32>, f32)]) -> Vec<Lod> {
    levels
        .iter()
        .map(|(indices, from)| Lod {
            indices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("lod"),
                contents: bytemuck::cast_slice(indices),
                usage: wgpu::BufferUsages::INDEX,
            }),
            count: indices.len() as u32,
            from: *from,
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_dense_grid_gets_coarser_levels() {
        let n = 80;
        let positions: Vec<[f32; 3]> =
            (0..n * n).map(|i| [(i % n) as f32 / n as f32, ((i % n) as f32 * 0.3).sin() * 0.05, (i / n) as f32 / n as f32]).collect();
        let mut indices = Vec::new();
        for y in 0..n - 1 {
            for x in 0..n - 1 {
                let i = (y * n + x) as u32;
                indices.extend([i, i + n as u32, i + 1, i + 1, i + n as u32, i + n as u32 + 1]);
            }
        }
        let levels = simplify(&positions, &indices);
        assert!(!levels.is_empty());
        assert!(levels.windows(2).all(|w| w[1].0.len() < w[0].0.len() && w[1].1 > w[0].1));
        assert!(levels[0].0.len() < indices.len());
    }
}
