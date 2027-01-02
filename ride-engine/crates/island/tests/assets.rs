//! The asset commands' catalogue and checks (spec/composites/island-editor.md, Assets).
use island::assets::catalog::{Asset, Catalog, Level, Variant};
use island::assets::checks::{budget, check};
use island::assets::glb::{Glb, Texture};
use serde_json::json;
use std::collections::BTreeSet;
use std::path::{Path, PathBuf};

/// A box `size` metres with its base on the pivot, `triangles` triangles (as indices), textures and animations.
fn glb(size: [f64; 3], triangles: usize, textures: &[(u32, u32)], animations: &[&str], translation: Option<[f64; 3]>) -> Vec<u8> {
    let mut bin: Vec<u8> = vec![];
    let (mut images, mut views) = (vec![], vec![]);
    for (w, h) in textures {
        let mut png = vec![0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52];
        png.extend(w.to_be_bytes());
        png.extend(h.to_be_bytes());
        png.extend([8, 6, 0, 0, 0]);
        views.push(json!({"buffer": 0, "byteOffset": bin.len(), "byteLength": png.len()}));
        images.push(json!({"bufferView": views.len() - 1, "mimeType": "image/png", "name": format!("tex{}", images.len())}));
        bin.extend(png);
        while bin.len() % 4 != 0 {
            bin.push(0);
        }
    }
    let mut node = json!({"mesh": 0});
    if let Some(t) = translation {
        node["translation"] = json!(t);
    }
    let lo = [-size[0] / 2.0, 0.0, -size[2] / 2.0];
    let hi = [size[0] / 2.0, size[1], size[2] / 2.0];
    let mut doc = json!({
        "asset": {"version": "2.0"}, "scenes": [{"nodes": [0]}], "nodes": [node],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1}]}],
        "accessors": [{"count": 8, "type": "VEC3", "componentType": 5126, "min": lo, "max": hi},
                      {"count": triangles * 3, "type": "SCALAR", "componentType": 5125}],
        "materials": [{"name": "paint"}],
        "animations": animations.iter().map(|a| json!({"name": a, "channels": [], "samplers": []})).collect::<Vec<_>>(),
    });
    if !images.is_empty() {
        doc["images"] = json!(images);
        doc["bufferViews"] = json!(views);
        doc["buffers"] = json!([{"byteLength": bin.len()}]);
    }
    let mut text = serde_json::to_vec(&doc).unwrap();
    while text.len() % 4 != 0 {
        text.push(b' ');
    }
    let total = 12 + 8 + text.len() + if bin.is_empty() { 0 } else { 8 + bin.len() };
    let mut out = b"glTF".to_vec();
    for v in [2, total as u32, text.len() as u32, 0x4E4F_534A] {
        out.extend(v.to_le_bytes());
    }
    out.extend(text);
    if !bin.is_empty() {
        out.extend((bin.len() as u32).to_le_bytes());
        out.extend(0x004E_4942u32.to_le_bytes());
        out.extend(bin);
    }
    out
}

fn simple(size: [f64; 3], triangles: usize) -> Vec<u8> {
    glb(size, triangles, &[], &[], None)
}

fn folder(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("island-assets-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

fn write(dir: &Path, name: &str, data: &[u8]) {
    std::fs::create_dir_all(dir).unwrap();
    std::fs::write(dir.join(name), data).unwrap();
}

fn names(levels: &[Level]) -> Vec<&str> {
    levels.iter().map(|l| l.name.as_str()).collect()
}

fn variant_names(variants: &[Variant]) -> Vec<&str> {
    variants.iter().map(|v| v.name.as_str()).collect()
}

#[test]
fn a_model_file_is_read_for_counts_bounds_and_textures() {
    let model = Glb::parse(&glb([2.0, 3.0, 1.0], 40, &[(1024, 512)], &["wave"], Some([0.0, 1.0, 0.0])), None).unwrap();
    assert_eq!((model.triangles, model.vertices), (40, 8));
    assert_eq!(model.min[1], 1.0);
    assert_eq!([model.max[0] - model.min[0], model.max[1] - model.min[1], model.max[2] - model.min[2]], [2.0, 3.0, 1.0]);
    assert_eq!(model.textures, vec![Texture { name: "tex0".into(), width: 1024, height: 512 }]);
    assert_eq!(model.animations, vec!["wave".to_string()]);
    assert!(Glb::parse(b"not a model", None).is_err());
}

#[test]
fn files_gather_their_levels_variants_and_sidecar() {
    let world = folder("sidecar");
    let houses = world.join("assets/models/buildings");
    write(&houses, "house_2.glb", &simple([6.0, 7.0, 8.0], 900));
    write(&houses, "house_2_far.glb", &simple([6.0, 7.0, 8.0], 60));
    write(&houses, "house_2_snowy.glb", &simple([6.0, 7.0, 8.0], 900));
    write(&houses, "house_2.json", br#"{"name": "Modelled house", "replaces": "house-2", "foundation": 1}"#);
    let catalog = Catalog::new(&world);
    let file = catalog.asset("buildings/house_2").unwrap();
    assert_eq!((file.name.as_str(), file.replaces.as_deref(), file.foundation), ("Modelled house", Some("house-2"), 1.0));
    assert_eq!(names(&file.levels), ["near", "far"]);
    assert_eq!(variant_names(&file.variants), ["snowy"]);
    let found: Vec<&str> = catalog.filtered(Some("buildings"), "modelled").iter().map(|a| a.id.as_str()).collect();
    assert_eq!(found, ["buildings/house_2"]);
    let _ = std::fs::remove_dir_all(world);
}

#[test]
fn generated_files_fall_into_their_categories() {
    let world = folder("generated");
    let life = world.join("assets/generated/life");
    for name in ["person_0", "person_0_far", "person_0_crossed", "cow", "cow_lying", "fishing_boat"] {
        write(&life, &format!("{name}.glb"), &simple([0.6, 1.7, 0.4], 12));
    }
    let catalog = Catalog::new(&world);
    let person = catalog.asset("spectators/person_0").unwrap();
    assert_eq!(names(&person.levels), ["near", "far"]);
    assert_eq!(variant_names(&person.variants), ["clap", "wave", "cheer", "flag", "crossed"]);
    assert_eq!(variant_names(&catalog.asset("animals/cow").unwrap().variants), ["lying"]);
    assert!(catalog.asset("props/fishing_boat").unwrap().afloat);
    let _ = std::fs::remove_dir_all(world);
}

/// The world's generated models as they ship: water birds and hulls float, a flying bird hangs about its body, and the
/// runner, drawn only beside the rider, needs no far level.
#[test]
fn the_generated_files_pass_their_checks() {
    let world = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../world");
    let catalog = Catalog::new(&world);
    for id in ["props/ferry", "props/swan", "props/duck"] {
        assert!(catalog.asset(id).unwrap().afloat, "{id} floats");
    }
    assert!(codes(catalog.asset("spectators/person_runner").unwrap()).is_empty());
    let generated = catalog.assets.iter().filter(|a| a.levels.first().and_then(|l| l.file.as_deref()).is_some_and(|f| f.contains("/assets/generated/")));
    for a in generated {
        let errors: Vec<_> = check(a).into_iter().filter(|f| f.error).collect();
        assert!(errors.is_empty(), "{}: {errors:?}", a.id);
    }
}

fn asset(category: &'static str, levels: Vec<Level>) -> Asset {
    Asset {
        id: "test".into(),
        name: "test".into(),
        category,
        levels,
        variants: vec![],
        animations: vec![],
        replaces: None,
        afloat: false,
        foundation: 0.0,
        pivot: None,
        near_only: false,
    }
}

fn level(name: &str, tris: i64, min: [f64; 3], max: [f64; 3], textures: Vec<Texture>) -> Level {
    Level { name: name.into(), file: None, triangles: tris, vertices: tris, min, max, textures }
}

fn person(name: &str, tris: i64) -> Level {
    level(name, tris, [-0.5, 0.0, -0.5], [0.5, 1.7, 0.5], vec![])
}

fn codes(a: &Asset) -> Vec<String> {
    check(a).into_iter().map(|f| f.code).collect()
}

#[test]
fn checks_flag_budgets_textures_and_missing_levels() {
    let b = budget("spectators");
    let heavy = asset("spectators", vec![person("near", b.triangles + 1), person("far", (b.triangles as f64 * 0.2) as i64)]);
    let found: BTreeSet<String> = codes(&heavy).into_iter().collect();
    assert_eq!(found, BTreeSet::from(["over-triangles".to_string(), "over-vertices".to_string()]));
    let tex = |n: &str, w, h| Texture { name: n.into(), width: w, height: h };
    let textured = level("near", 100, [-0.5, 0.0, -0.5], [0.5, 1.7, 0.5], vec![tex("t", 8192, 8192), tex("u", 1000, 512)]);
    assert_eq!(codes(&asset("spectators", vec![textured, person("far", 10)])), ["texture-too-large", "texture-not-power-of-two"]);
    assert_eq!(codes(&asset("spectators", vec![person("near", 100)])), ["missing-lod"]);
    assert!(codes(&asset("animals", vec![person("near", 100)])).is_empty());
}

#[test]
fn checks_flag_scale_and_pivot() {
    let one = |category, min, max| asset(category, vec![level("near", 100, min, max, vec![])]);
    // Modelled in centimetres: 170 m tall.
    assert!(codes(&one("animals", [-0.5, 0.0, -0.5], [50.0, 170.0, 50.0])).contains(&"scale".to_string()));
    assert_eq!(codes(&one("animals", [-0.5, 0.4, -0.5], [0.5, 2.1, 0.5])), ["pivot-off-ground"]);
    assert_eq!(codes(&one("animals", [1.0, 0.0, 1.0], [2.0, 1.7, 2.0])), ["pivot-off-centre"]);
    // Trees may be planted up to a metre into the ground; a boat floats.
    let tree = asset("trees", vec![level("near", 100, [-1.0, -0.6, -1.0], [1.0, 9.0, 1.0], vec![]), person("mid", 100)]);
    assert!(codes(&tree).is_empty());
    let mut boat = one("props", [-1.0, -0.8, -3.0], [1.0, 1.5, 3.0]);
    boat.afloat = true;
    assert!(codes(&boat).is_empty());
    // A house's plinth reaches a metre down over a slope only when its sidecar says its foundations do.
    let mut house = asset("buildings", vec![level("near", 100, [-4.0, -1.0, -5.0], [4.0, 9.0, 5.0], vec![]), person("far", 100)]);
    assert_eq!(codes(&house), ["pivot-off-ground"]);
    house.foundation = 1.0;
    assert!(codes(&house).is_empty());
}

/// Decision 112's files as they ship: each names the code model it replaced, has its levels and passes its checks.
#[test]
fn the_modelled_files_pass_their_checks() {
    let world = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../world");
    let catalog = Catalog::new(&world);
    let modelled: Vec<&Asset> = catalog
        .assets
        .iter()
        .filter(|a| a.levels.first().and_then(|l| l.file.as_deref()).is_some_and(|f| f.contains("/assets/models/")))
        .collect();
    assert!(modelled.len() >= 14);
    assert!(catalog.unreadable.keys().all(|k| !k.starts_with("buildings/") && !k.starts_with("props/")));
    for a in modelled {
        assert!(a.replaces.as_deref().is_some_and(|r| r.contains('-')), "{} names no code model", a.id);
        assert!(names(&a.levels).contains(&"mid"), "{} has no mid level", a.id);
        let errors: Vec<_> = check(a).into_iter().filter(|f| f.error).collect();
        assert!(errors.is_empty(), "{}: {errors:?}", a.id);
    }
}

/// The tunnel's modelled portals, lining and lamps (spec/composites/tunnels.md): each has its near, mid and far
/// levels and passes its checks.
#[test]
fn the_tunnel_models_pass_their_checks() {
    let world = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../world");
    let catalog = Catalog::new(&world);
    let tunnel: Vec<_> = catalog.assets.iter().filter(|a| a.id.starts_with("props/tunnel_")).collect();
    assert_eq!(tunnel.len(), 10, "{:?}", tunnel.iter().map(|a| &a.id).collect::<Vec<_>>());
    for a in tunnel {
        assert_eq!(names(&a.levels), ["near", "mid", "far"], "{}", a.id);
        let errors: Vec<_> = check(a).into_iter().filter(|f| f.error).collect();
        assert!(errors.is_empty(), "{}: {errors:?}", a.id);
    }
}

/// The gravel tracks' modelled furniture (spec/composites/aeolia-world-design.md, Track scenery): the field gates,
/// cattle grid, ford, signposts, barrier and cairns each have their near, mid and far levels and pass their checks.
#[test]
fn the_track_models_pass_their_checks() {
    let world = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../world");
    let catalog = Catalog::new(&world);
    let kinds = ["fieldGate-", "cattleGrid-", "ford-", "trailSign-", "fireBarrier-", "cairn-"];
    let track: Vec<_> =
        catalog.assets.iter().filter(|a| a.replaces.as_deref().is_some_and(|r| kinds.iter().any(|k| r.starts_with(k)))).collect();
    assert_eq!(track.len(), 10, "{:?}", track.iter().map(|a| &a.id).collect::<Vec<_>>());
    for a in track {
        assert_eq!(names(&a.levels), ["near", "mid", "far"], "{}", a.id);
        let errors: Vec<_> = check(a).into_iter().filter(|f| f.error).collect();
        assert!(errors.is_empty(), "{}: {errors:?}", a.id);
    }
}
