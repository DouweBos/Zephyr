//! Local metres round an origin and Web Mercator tiles (ZephyrKit `GeoFrame`, `MapTile`).

use crate::swift::{smax, smin};
use std::f64::consts::PI;

/// Local equirectangular metres round an origin, x east and y north, as `make_climbs.py` lays its climbs.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct GeoFrame {
    pub lat0: f64,
    pub lon0: f64,
    kx: f64,
    ky: f64,
}

impl GeoFrame {
    pub fn new(lat: f64, lon: f64) -> Self {
        Self { lat0: lat, lon0: lon, kx: 111_320.0 * (lat * PI / 180.0).cos(), ky: 110_540.0 }
    }

    pub fn xy(&self, lat: f64, lon: f64) -> (f64, f64) {
        ((lon - self.lon0) * self.kx, (lat - self.lat0) * self.ky)
    }

    pub fn lat_lon(&self, x: f64, y: f64) -> (f64, f64) {
        (self.lat0 + y / self.ky, self.lon0 + x / self.kx)
    }
}

/// A Web Mercator ("slippy map") tile, as OpenFreeMap and the terrain tiles are cut. Ordered by zoom, row, column.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct MapTile {
    pub z: i64,
    pub x: i64,
    pub y: i64,
}

impl Ord for MapTile {
    fn cmp(&self, o: &Self) -> std::cmp::Ordering {
        (self.z, self.y, self.x).cmp(&(o.z, o.y, o.x))
    }
}

impl PartialOrd for MapTile {
    fn partial_cmp(&self, o: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(o))
    }
}

impl MapTile {
    pub fn new(z: i64, x: i64, y: i64) -> Self {
        Self { z, x, y }
    }

    /// The tile a point falls in at `zoom`.
    pub fn at(lat: f64, lon: f64, zoom: i64) -> Self {
        let (ux, uy) = Self::unit(lat, lon);
        let n = (1i64 << zoom) as f64;
        let clamp = |v: f64| ((v * n) as i64).max(0).min(n as i64 - 1);
        Self::new(zoom, clamp(ux), clamp(uy))
    }

    /// Web Mercator in 0...1, y down from the north.
    pub fn unit(lat: f64, lon: f64) -> (f64, f64) {
        let c = smin(85.05, smax(-85.05, lat)) * PI / 180.0;
        ((lon + 180.0) / 360.0, (1.0 - (c.tan() + 1.0 / c.cos()).ln() / PI) / 2.0)
    }

    /// A point inside the tile, `u` and `v` in 0...1 from its north-west corner, as latitude and longitude.
    pub fn lat_lon(&self, u: f64, v: f64) -> (f64, f64) {
        let n = (1i64 << self.z) as f64;
        let wx = (self.x as f64 + u) / n;
        let wy = (self.y as f64 + v) / n;
        ((PI * (1.0 - 2.0 * wy)).sinh().atan() * 180.0 / PI, wx * 360.0 - 180.0)
    }

    /// Where a point falls inside the tile, 0...1 from its north-west corner (outside that range off the tile).
    pub fn uv(&self, lat: f64, lon: f64) -> (f64, f64) {
        let (ux, uy) = Self::unit(lat, lon);
        let n = (1i64 << self.z) as f64;
        (ux * n - self.x as f64, uy * n - self.y as f64)
    }

    /// Every tile at `zoom` over a latitude and longitude box, row by row.
    pub fn covering(south: f64, west: f64, north: f64, east: f64, zoom: i64) -> Vec<MapTile> {
        let a = Self::at(north, west, zoom);
        let b = Self::at(south, east, zoom);
        let mut out = vec![];
        for y in a.y..=b.y {
            for x in a.x..=b.x {
                out.push(Self::new(zoom, x, y));
            }
        }
        out
    }
}
