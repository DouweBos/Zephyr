//! Where an imported island's map and heights come from: OpenFreeMap's vector tiles and the Terrarium terrain
//! tiles, fetched through a `Transport` the caller supplies and kept in an optional `TileCache` (ZephyrKit
//! `MapTileSource`). Fetches run one at a time: the core has no threads, so callers wanting OpenFreeMap's four in
//! flight prefetch into the cache.

use super::geo::MapTile;
use super::gpx::GpxError;
use super::terrain::{Corrupt, TerrainTile};
use super::vector_tile::VectorTile;
use std::collections::{BTreeMap, HashSet};

pub const OPEN_FREE_MAP: &str = "https://tiles.openfreemap.org/planet";
pub const TERRARIUM: &str = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png";
/// A generic client name: OpenFreeMap asks native apps to identify themselves, and nothing personal goes with it.
pub const USER_AGENT: &str = "Zephyr/1 (cycling app; imported routes)";
pub const PARALLEL: usize = 4;
/// OpenFreeMap's limit for one user-started download.
pub const MAX_TILES: usize = 3000;

/// Required by OpenMapTiles' and OpenStreetMap's licences, and by the terrain tiles' sources.
pub const ATTRIBUTION: [&str; 2] = [
    "OpenFreeMap © OpenMapTiles Data from OpenStreetMap",
    "Elevation: Terrain Tiles (Mapzen, AWS Open Data): SRTM, GMTED2010 and 3DEP courtesy of the U.S. Geological Survey, EU-DEM © Copernicus, and national sources",
];

/// A GET with a User-Agent: the status and body, or Err when the request couldn't be made at all.
pub trait Transport: Send {
    fn send(&self, url: &str, user_agent: &str) -> Result<(u16, Vec<u8>), ()>;
}

impl<T: Transport + Sync + ?Sized> Transport for std::sync::Arc<T> {
    fn send(&self, url: &str, user_agent: &str) -> Result<(u16, Vec<u8>), ()> {
        (**self).send(url, user_agent)
    }
}

/// Tiles kept by path (`openfreemap/z/x/y.pbf`, `terrarium/z/x/y.png`); an empty file is a tile the server lacks.
pub trait TileCache: Send {
    fn read(&self, path: &str) -> Option<Vec<u8>>;
    fn write(&self, path: &str, data: &[u8]);
}

/// A cache in a folder on disk.
#[cfg(not(target_arch = "wasm32"))]
pub struct FolderCache(pub std::path::PathBuf);

#[cfg(not(target_arch = "wasm32"))]
impl TileCache for FolderCache {
    fn read(&self, path: &str) -> Option<Vec<u8>> {
        std::fs::read(self.0.join(path)).ok()
    }
    fn write(&self, path: &str, data: &[u8]) {
        let file = self.0.join(path);
        if let Some(parent) = file.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        let temporary = file.with_extension("partial");
        if std::fs::write(&temporary, data).is_ok() {
            let _ = std::fs::rename(&temporary, &file);
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BuildError {
    Offline,
    TooManyTiles(usize),
    NoTerrain,
    Corrupt,
    Gpx(GpxError),
}

impl BuildError {
    pub fn message(&self) -> &'static str {
        match self {
            Self::Offline => "Couldn't download the map for this route. Check your connection and try again.",
            Self::TooManyTiles(_) => "That route covers too much ground to build in one go. Split it into shorter routes.",
            Self::NoTerrain => "There's no elevation data for where this route goes.",
            Self::Corrupt => Corrupt.message(),
            Self::Gpx(e) => e.message(),
        }
    }
}

impl From<Corrupt> for BuildError {
    fn from(_: Corrupt) -> Self {
        Self::Corrupt
    }
}

impl From<GpxError> for BuildError {
    fn from(e: GpxError) -> Self {
        Self::Gpx(e)
    }
}

pub struct MapTileSource {
    pub transport: Box<dyn Transport>,
    pub cache: Option<Box<dyn TileCache>>,
}

impl MapTileSource {
    pub fn new(transport: Box<dyn Transport>, cache: Option<Box<dyn TileCache>>) -> Self {
        Self { transport, cache }
    }

    /// OpenFreeMap's current tile URL template, from its TileJSON (the planet is re-cut weekly under a new path).
    pub fn vector_template(&self) -> Result<String, BuildError> {
        let data = self.fetch(OPEN_FREE_MAP, None)?.ok_or(BuildError::Offline)?;
        let json: serde_json::Value = serde_json::from_slice(&data).map_err(|_| BuildError::Offline)?;
        json["tiles"].as_array().and_then(|t| t.first()).and_then(|t| t.as_str()).map(String::from).ok_or(BuildError::Offline)
    }

    /// Vector tiles decoded to the named layers; a tile the server doesn't have is left out.
    pub fn vector_tiles(&self, tiles: &[MapTile], template: &str, layers: &HashSet<&str>,
                        progress: &mut dyn FnMut()) -> Result<BTreeMap<MapTile, VectorTile>, BuildError> {
        let mut out = BTreeMap::new();
        for tile in tiles {
            if let Some(vt) = self.vector_tile(tile, template, Some(layers))? {
                out.insert(*tile, vt);
            }
            progress();
        }
        Ok(out)
    }

    /// One vector tile, from the cache or the server; None where the server has none.
    pub fn vector_tile(&self, tile: &MapTile, template: &str, layers: Option<&HashSet<&str>>) -> Result<Option<VectorTile>, BuildError> {
        let path = format!("openfreemap/{}/{}/{}.pbf", tile.z, tile.x, tile.y);
        let Some(data) = self.fetch(&fill(template, tile), Some(&path))? else { return Ok(None) };
        Ok(Some(VectorTile::decode(&data, layers)?))
    }

    pub fn terrain_tiles(&self, tiles: &[MapTile], progress: &mut dyn FnMut()) -> Result<BTreeMap<MapTile, TerrainTile>, BuildError> {
        let mut out = BTreeMap::new();
        for tile in tiles {
            if let Some(t) = self.terrain_tile(tile)? {
                out.insert(*tile, t);
            }
            progress();
        }
        Ok(out)
    }

    pub fn terrain_tile(&self, tile: &MapTile) -> Result<Option<TerrainTile>, BuildError> {
        let path = format!("terrarium/{}/{}/{}.png", tile.z, tile.x, tile.y);
        let Some(data) = self.fetch(&fill(TERRARIUM, tile), Some(&path))? else { return Ok(None) };
        Ok(Some(TerrainTile::new(*tile, &data)?))
    }

    /// The body, from the cache when it's there; None for a tile the server says doesn't exist.
    fn fetch(&self, url: &str, cache_as: Option<&str>) -> Result<Option<Vec<u8>>, BuildError> {
        let cache = cache_as.and_then(|p| self.cache.as_ref().map(|c| (c, p)));
        if let Some(data) = cache.and_then(|(c, p)| c.read(p)) {
            return Ok((!data.is_empty()).then_some(data));
        }
        let (status, data) = self.transport.send(url, USER_AGENT).map_err(|_| BuildError::Offline)?;
        match status {
            200..=299 => {
                if let Some((c, p)) = cache {
                    c.write(p, &data);
                }
                Ok(Some(data))
            }
            // Past the data's edge (open sea, beyond the poles): remembered as empty.
            403 | 404 => {
                if let Some((c, p)) = cache {
                    c.write(p, &[]);
                }
                Ok(None)
            }
            _ => Err(BuildError::Offline),
        }
    }
}

pub fn fill(template: &str, tile: &MapTile) -> String {
    template.replace("{z}", &tile.z.to_string()).replace("{x}", &tile.x.to_string()).replace("{y}", &tile.y.to_string())
}
