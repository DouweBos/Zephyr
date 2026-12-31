use super::*;
use glam::Vec3;

fn world_assets() -> Option<Library> {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../world/assets");
    root.join("generated/rider/rider_0.glb").is_file().then(|| Library::from_dir(root))
}

#[test]
fn reads_a_skinned_rider() {
    let Some(lib) = world_assets() else { return };
    let rider = lib.model("generated/rider/rider_0.glb").unwrap();
    assert_eq!(rider.skins.len(), 1);
    assert_eq!(rider.skins[0].joints.len(), rider.skins[0].inverse_bind.len());
    let body = rider.merged();
    assert!(body.iter().any(|p| p.material == "kit_jersey" && !p.joints.is_empty() && !p.weights.is_empty()));
    // The pelvis sits at the saddle, about a metre up in the rider's space.
    let pelvis = rider.global(rider.find("pelvis").unwrap()).w_axis;
    assert!(pelvis.y > 0.8 && pelvis.y < 1.1, "{pelvis}");
}

#[test]
fn merges_a_bike_frame_by_material() {
    let Some(lib) = world_assets() else { return };
    let frame = lib.model("generated/bike/frame.glb").unwrap();
    let merged = frame.merged();
    assert!(merged.len() <= 8 && merged.iter().any(|p| p.material == "bike_paint"));
    for p in &merged {
        assert!(p.indices.iter().all(|&i| (i as usize) < p.positions.len()));
        assert_eq!(p.normals.len(), p.positions.len());
    }
}

#[test]
fn tree_textures_shrink_and_mip() {
    let Some(lib) = world_assets() else { return };
    let leaves = lib.image("generated/foliage/broadleaf_color.webp", 1024).unwrap();
    assert_eq!((leaves.width, leaves.height), (1024, 512));
    let mips = leaves.mips();
    assert_eq!(mips.len(), 11);
    assert_eq!(mips.last().unwrap().pixels.len(), 4);
}

#[test]
fn modelled_lists_every_sidecar() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../world/assets/models");
    let Ok(categories) = std::fs::read_dir(&root) else { return };
    let mut found: Vec<String> = categories
        .flatten()
        .flat_map(|c| std::fs::read_dir(c.path()).into_iter().flatten().flatten())
        .filter(|f| f.path().extension().is_some_and(|e| e == "json"))
        .map(|f| f.path().strip_prefix(root.parent().unwrap()).unwrap().with_extension("").to_string_lossy().into_owned())
        .collect();
    found.sort();
    assert_eq!(found, MODELLED, "assets::MODELLED is out of step with world/assets/models");
}

/// A pane's outside face sharing its plane with an opaque face z-fights (nothing is culled): the glass flickers to the
/// face behind it as the camera moves, as a shopfront's glass flush with its iron panel did.
#[test]
fn glass_never_shares_a_plane_with_an_opaque_face() {
    let Some(lib) = world_assets() else { return };
    let mut flush = Vec::new();
    for file in modelled_files().into_iter().filter(|f| f.ends_with(".glb")) {
        let Some(model) = lib.model(&file) else { continue };
        let merged = model.merged();
        let tris = |p: &Primitive| -> Vec<[Vec3; 3]> {
            p.indices.chunks_exact(3).map(|t| [0, 1, 2].map(|k| Vec3::from(p.positions[t[k] as usize]))).collect()
        };
        let all: Vec<[Vec3; 3]> = merged.iter().flat_map(tris).collect();
        let opaque: Vec<(&str, [Vec3; 3])> =
            merged.iter().filter(|p| p.material != "glass").flat_map(|p| tris(p).into_iter().map(move |t| (p.material.as_str(), t))).collect();
        for pane in merged.iter().filter(|p| p.material == "glass").flat_map(tris) {
            let n = (pane[1] - pane[0]).cross(pane[2] - pane[0]).normalize_or_zero();
            let flushed: Vec<_> = opaque.iter().filter(|(_, o)| coplanar(&pane, n, o)).map(|(m, o)| (*m, overlap_area(&pane, n, o))).collect();
            let overlap: f32 = flushed.iter().map(|(_, a)| a).sum();
            if overlap > 1e-3 && outside(&pane, n, &all) {
                let with = flushed.iter().filter(|(_, a)| *a > 0.0).map(|(m, _)| *m).next().unwrap_or("?");
                flush.push(format!("{file}: a pane at {} facing {n} has {overlap:.3} m² flush with {with}", pane[0]));
            }
        }
    }
    assert!(flush.is_empty(), "{}", flush.join("\n"));
}

/// Whether the face looks out of the model: a ray from some point of it along its normal leaves without hitting
/// anything (a pane's back face looks into the house and hits the far wall).
fn outside(pane: &[Vec3; 3], n: Vec3, all: &[[Vec3; 3]]) -> bool {
    let centre = (pane[0] + pane[1] + pane[2]) / 3.0;
    let starts = [centre, centre.lerp(pane[0], 0.8), centre.lerp(pane[1], 0.8), centre.lerp(pane[2], 0.8)];
    starts.iter().any(|&s| all.iter().all(|t| hit(s + n * 1e-3, n, t).is_none_or(|d| d > 50.0)))
}

/// Möller–Trumbore: how far along `dir` from `from` the ray meets `t`.
fn hit(from: Vec3, dir: Vec3, t: &[Vec3; 3]) -> Option<f32> {
    let (e1, e2) = (t[1] - t[0], t[2] - t[0]);
    let p = dir.cross(e2);
    let det = e1.dot(p);
    if det.abs() < 1e-9 {
        return None;
    }
    let s = from - t[0];
    let u = s.dot(p) / det;
    let q = s.cross(e1);
    let v = dir.dot(q) / det;
    let d = e2.dot(q) / det;
    (u >= 0.0 && v >= 0.0 && u + v <= 1.0 && d > 0.0).then_some(d)
}

fn coplanar(pane: &[Vec3; 3], n: Vec3, o: &[Vec3; 3]) -> bool {
    let m = (o[1] - o[0]).cross(o[2] - o[0]).normalize_or_zero();
    n.dot(m).abs() > 0.999 && o.iter().all(|p| (*p - pane[0]).dot(n).abs() < 2e-3)
}

/// The area two coplanar triangles share: `o` clipped to `pane`'s edges.
fn overlap_area(pane: &[Vec3; 3], n: Vec3, o: &[Vec3; 3]) -> f32 {
    let mut poly = o.to_vec();
    for k in 0..3 {
        let (a, b) = (pane[k], pane[(k + 1) % 3]);
        let inward = n.cross(b - a);
        let side = |p: Vec3| (p - a).dot(inward);
        let mut clipped = Vec::new();
        for i in 0..poly.len() {
            let (p, q) = (poly[i], poly[(i + 1) % poly.len()]);
            let (sp, sq) = (side(p), side(q));
            if sp >= 0.0 {
                clipped.push(p);
            }
            if (sp >= 0.0) != (sq >= 0.0) {
                clipped.push(p + (q - p) * (sp / (sp - sq)));
            }
        }
        poly = clipped;
        if poly.len() < 3 {
            return 0.0;
        }
    }
    (1..poly.len() - 1).map(|i| (poly[i] - poly[0]).cross(poly[i + 1] - poly[0]).dot(n) * 0.5).sum::<f32>().abs()
}

#[test]
fn a_picture_from_a_directory_is_decoded_once_for_every_library() {
    let Some(lib) = world_assets() else { return };
    let name = "generated/foliage/broadleaf_color.webp".to_string();
    lib.prefetch(std::slice::from_ref(&(name.clone(), 256)));
    let again = world_assets().unwrap();
    let (a, b) = (lib.mips(&name, 256).unwrap(), again.mips(&name, 256).unwrap());
    assert!(std::sync::Arc::ptr_eq(&a, &b), "a second engine's library finds the first's decode");
    assert_eq!((a[0].width, a.last().unwrap().width), (256, 1));
}
