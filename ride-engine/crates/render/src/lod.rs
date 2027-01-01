//! Levels of detail as Godot's importer makes them (bike_model.gd's generate_lods): meshoptimizer's simplifier
//! keeps the vertices and gives coarser index lists, shared by every rider drawing the same model.

use wgpu::util::DeviceExt;

#[derive(Clone)]
pub struct Lod {
    pub indices: wgpu::Buffer,
    pub count: u32,
    /// The distance in metres from which this level is drawn.
    pub from: f32,
    /// How far in metres this level strays from the whole mesh.
    pub error: f32,
}

/// A level before upload: its indices, the distance it's drawn from and its error in metres.
pub struct Level {
    pub indices: Vec<u32>,
    pub from: f32,
    pub error: f32,
}

/// Each level: the share of triangles to aim for, the error allowed relative to the mesh's size, and the distance it's
/// drawn from at the latest.
const LEVELS: [(f32, f32, f32); 4] = [(0.3, 0.004, 6.0), (0.1, 0.012, 14.0), (0.025, 0.04, 32.0), (0.008, 0.1, 60.0)];
/// Metres away per metre of a level's error where that error is half a pixel through the chase lens (46°) at a
/// 1600-pixel-high render: a level comes in there if that's sooner, so the dense bike and shoe meshes drop early.
const FROM_PER_ERROR: f32 = 3800.0;
/// Meshes smaller than this are drawn whole at any distance.
const MIN_TRIANGLES: usize = 1500;

/// The coarser index lists for a mesh; none when it's already light.
pub fn simplify(positions: &[[f32; 3]], indices: &[u32]) -> Vec<Level> {
    if indices.len() / 3 < MIN_TRIANGLES {
        return Vec::new();
    }
    let flat: &[f32] = bytemuck::cast_slice(positions);
    // The simplifier's errors are relative to the mesh's largest extent.
    let (lo, hi) = positions.iter().fold((glam::Vec3::MAX, glam::Vec3::MIN), |(lo, hi), p| (lo.min((*p).into()), hi.max((*p).into())));
    let extent = (hi - lo).max_element();
    let mut levels: Vec<Level> = Vec::new();
    let mut last = indices.len();
    for (share, error, latest) in LEVELS {
        let mut out = vec![0u32; indices.len()];
        let target = ((indices.len() as f32 * share) as usize / 3 * 3).max(3);
        let mut strays = 0.0;
        let Ok(n) =
            meshoptimizer::simplify(&mut out, indices, indices.len(), flat, positions.len(), 12, target, error, 0, Some(&mut strays))
        else {
            break;
        };
        // A level that hardly drops anything isn't worth a buffer.
        if n == 0 || n as f32 > last as f32 * 0.8 {
            continue;
        }
        out.truncate(n);
        last = n;
        let error = strays * extent;
        // Never sooner than the finer level before it.
        let floor = levels.last().map_or(0.0, |l| l.from);
        levels.push(Level { indices: out, from: (error * FROM_PER_ERROR).clamp(floor, latest.max(floor)), error });
    }
    levels
}

pub fn upload(device: &wgpu::Device, levels: &[Level]) -> Vec<Lod> {
    levels
        .iter()
        .map(|l| Lod {
            indices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("lod"),
                contents: bytemuck::cast_slice(&l.indices),
                usage: wgpu::BufferUsages::INDEX,
            }),
            count: l.indices.len() as u32,
            from: l.from,
            error: l.error,
        })
        .collect()
}

/// The indices to draw `distance` metres away: the coarsest level come in by then, or (casting into a shadow map
/// whose texels are `texel` metres) the coarsest whose error hides inside half a texel.
pub fn pick<'a>(lods: &'a [Lod], whole: (&'a wgpu::Buffer, u32), distance: f32, texel: f32) -> (&'a wgpu::Buffer, u32) {
    lods.iter().rev().find(|l| distance >= l.from || l.error <= texel * 0.5).map_or(whole, |l| (&l.indices, l.count))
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
        assert!(levels.windows(2).all(|w| w[1].indices.len() < w[0].indices.len() && w[1].from >= w[0].from && w[1].error >= w[0].error));
        assert!(levels[0].indices.len() < indices.len());
        assert!(levels.iter().zip(LEVELS).all(|(l, (_, _, latest))| l.from <= latest));
    }
}
