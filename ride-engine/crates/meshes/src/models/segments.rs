//! Segment furniture: distance-to-go boards in the verge and the lines across the road at a segment's start (white)
//! and finish (chequered), along x with +z to the rider's right (app `SegmentModels.swift`).

use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{v2, v3, M4, V2, V3};

/// Half-widths the lines come in: a main road, a lane, a gravel track or the boardwalk.
pub const LINE_SPANS: [f32; 3] = [4.6, 3.0, 2.2];

crate::models!(start_lines, LINE_SPANS.iter().map(|&s| line(s, false)).collect());
crate::models!(finish_lines, LINE_SPANS.iter().map(|&s| line(s, true)).collect());
crate::models!(
    /// One per `Landmark.boardMetres`.
    segment_boards,
    world::landmarks::BOARD_METRES.iter().map(|&m| board(m)).collect()
);

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

/// A band across the road, just proud of it so it never flickers into the asphalt.
pub fn line(span: f32, chequered: bool) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (y, depth) = (0.05f32, if chequered { 0.8f32 } else { 0.5 });
    if !chequered {
        add(&mut out.paint, WorldMesh::cuboid(v3(0.0, y, 0.0), v3(depth, 0.03, span * 2.0), V2::ZERO));
        return out;
    }
    let squares = 2i64.max((span * 2.0 / 0.4) as i64);
    let side = span * 2.0 / squares as f32;
    for k in 0..squares {
        for row in 0..2i64 {
            let center = v3(row as f32 * depth / 2.0 - depth / 4.0, y, (k as f32 + 0.5) * side - span);
            let size = v3(depth / 2.0, 0.03, side);
            if (k + row) % 2 == 0 {
                add(&mut out.paint, WorldMesh::cuboid(center, size, V2::ZERO));
            } else {
                add(&mut out.iron, WorldMesh::cuboid(center, size, V2::ZERO));
            }
        }
    }
    out
}

/// A white board on two posts facing the riders coming up to it, its metres in dark seven-segment digits.
pub fn board(metres: i64) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (width, height, bottom) = (1.9f32, 1.0f32, 1.1f32);
    for z in [-width / 2.0 + 0.15, width / 2.0 - 0.15] {
        add(&mut out.iron, WorldMesh::tube(v3(0.05, -0.3, z), v3(0.05, bottom + height, z), 0.05, 6));
    }
    add(&mut out.paint, WorldMesh::cuboid(v3(0.0, bottom + height / 2.0, 0.0), v3(0.05, height, width), V2::ZERO));
    let digits: Vec<u8> = metres.to_string().bytes().collect();
    let pitch = 0.46f32;
    for (k, &digit) in digits.iter().enumerate() {
        let z = (k as f32 - (digits.len() - 1) as f32 / 2.0) * pitch;
        seven_segment(digit, &mut out.iron, v3(-0.04, bottom + height / 2.0, z));
    }
    out
}

/// Lit segments for each digit (ASCII): top, top right, bottom right, bottom, bottom left, top left, middle.
pub fn segments_lit(digit: u8) -> &'static [usize] {
    match digit {
        b'0' => &[0, 1, 2, 3, 4, 5],
        b'1' => &[1, 2],
        b'2' => &[0, 1, 6, 4, 3],
        b'3' => &[0, 1, 6, 2, 3],
        b'4' => &[5, 6, 1, 2],
        b'5' => &[0, 5, 6, 2, 3],
        b'6' => &[0, 5, 6, 4, 2, 3],
        b'7' => &[0, 1, 2],
        b'8' => &[0, 1, 2, 3, 4, 5, 6],
        b'9' => &[0, 1, 2, 3, 5, 6],
        _ => &[],
    }
}

/// Bar centres (y, z) of a seven-segment digit `w` wide and `2h` tall, +z the reader's right.
pub fn bars(w: f32, h: f32) -> [V2; 7] {
    [v2(h, 0.0), v2(h / 2.0, w / 2.0), v2(-h / 2.0, w / 2.0), v2(-h, 0.0), v2(-h / 2.0, -w / 2.0), v2(h / 2.0, -w / 2.0), v2(0.0, 0.0)]
}

/// A digit 0.6 m tall on the board's face at `center`, read from -x.
fn seven_segment(digit: u8, mesh: &mut WorldMesh, center: V3) {
    let (w, h, t) = (0.3f32, 0.3f32, 0.07f32);
    let bars = bars(w, h);
    for &index in segments_lit(digit) {
        let horizontal = [0, 3, 6].contains(&index);
        let size = if horizontal { v3(0.03, t, w) } else { v3(0.03, h, t) };
        add(mesh, WorldMesh::cuboid(center + v3(0.0, bars[index].x, bars[index].y), size, V2::ZERO));
    }
}
