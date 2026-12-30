//! Writes every code-built model as one WorldLink message stream, for `zephyr-island assets snapshot <kind>-<variant>`
//! and Zephyr World's gallery: `cargo run -p meshes --example models [out.zwl.gz]` (default: the path they read).

use std::io::Write;

fn main() -> std::io::Result<()> {
    let out = std::env::args().nth(1).unwrap_or_else(|| {
        concat!(env!("CARGO_MANIFEST_DIR"), "/../../../app/Zephyr/build/snapshots/models/models.zwl.gz").into()
    });
    let mut data = meshes::link::hello();
    meshes::link::models().into_iter().for_each(|m| data.extend(m));
    if let Some(dir) = std::path::Path::new(&out).parent() {
        std::fs::create_dir_all(dir)?;
    }
    let mut gz = flate2::write::GzEncoder::new(std::fs::File::create(&out)?, flate2::Compression::fast());
    gz.write_all(&data)?;
    gz.finish()?;
    eprintln!("wrote {out}");
    Ok(())
}
