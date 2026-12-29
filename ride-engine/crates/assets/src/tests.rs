use super::*;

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
