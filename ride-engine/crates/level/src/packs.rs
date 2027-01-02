//! World tiles' packs (spec/composites/world-tiles.md): the level-wide files in one, each 4 km block's tiles in
//! another, their bytes concatenated and gzipped, named by the SHA-256 of their members' hashes. The publish script
//! (`backend/src/worldTiles.ts`) packs the same way.

use crate::tiles::sha256_hex;
use flate2::read::GzDecoder;
use flate2::write::GzEncoder;
use std::collections::BTreeMap;
use std::io::{Read, Write};

/// Level tiles to a block's side.
pub const BLOCK_TILES: i64 = 4;

/// The pack a level path goes in: `level` for the level-wide files, `<bx>_<by>` for a tile's 4 km block.
pub fn pack_group(path: &str) -> String {
    let tile = path.split_once('/').and_then(|(_, name)| {
        let stem = name.split('.').next()?;
        let (x, y) = stem.split_once('_')?;
        Some((x.parse::<i64>().ok()?, y.parse::<i64>().ok()?))
    });
    match tile {
        Some((x, y)) => format!("{}_{}", x.div_euclid(BLOCK_TILES), y.div_euclid(BLOCK_TILES)),
        None => "level".into(),
    }
}

/// A pack's id: the SHA-256 of its members' hashes in order, so a block whose files didn't change keeps it.
pub fn pack_id<'a>(hashes: impl IntoIterator<Item = &'a str>) -> String {
    sha256_hex(hashes.into_iter().collect::<String>().as_bytes())
}

/// Packs for `files` (path to hash and length): each id to its members, in path order.
pub fn packs_of(files: &BTreeMap<String, (String, u64)>) -> BTreeMap<String, Vec<(String, u64)>> {
    let mut groups: BTreeMap<String, Vec<(&String, &String, u64)>> = BTreeMap::new();
    for (path, (hash, len)) in files {
        groups.entry(pack_group(path)).or_default().push((path, hash, *len));
    }
    groups
        .into_values()
        .map(|members| (pack_id(members.iter().map(|m| m.1.as_str())), members.into_iter().map(|(p, _, l)| (p.clone(), l)).collect()))
        .collect()
}

/// A pack's bytes from its members' bytes, in order.
pub fn pack_bytes<'a>(members: impl IntoIterator<Item = &'a [u8]>) -> Vec<u8> {
    let mut gz = GzEncoder::new(Vec::new(), flate2::Compression::new(6));
    for bytes in members {
        gz.write_all(bytes).expect("writing to memory");
    }
    gz.finish().expect("writing to memory")
}

/// A pack's members' bytes, split by their `lengths`; None when the body doesn't unpack to exactly that much.
pub fn unpack(body: &[u8], lengths: &[u64]) -> Option<Vec<Vec<u8>>> {
    let total: u64 = lengths.iter().sum();
    let mut all = Vec::with_capacity(total as usize);
    GzDecoder::new(body).take(total + 1).read_to_end(&mut all).ok()?;
    if all.len() as u64 != total {
        return None;
    }
    let mut at = 0usize;
    Some(
        lengths
            .iter()
            .map(|&l| {
                let part = all[at..at + l as usize].to_vec();
                at += l as usize;
                part
            })
            .collect(),
    )
}
