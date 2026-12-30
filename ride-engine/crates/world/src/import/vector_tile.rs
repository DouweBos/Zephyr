//! A Mapbox Vector Tile (protobuf) in the OpenMapTiles schema, as OpenFreeMap serves it: its layers' features with
//! their tags and geometry in the tile's own grid (0...extent, y down) (ZephyrKit `VectorTile`, `Protobuf`).

use super::terrain::{gunzip_if_needed, Corrupt};
use std::collections::{HashMap, HashSet};

#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    String(String),
    Number(f64),
    Bool(bool),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Unknown,
    Point,
    Line,
    Polygon,
}

#[derive(Clone, Debug)]
pub struct Feature {
    pub kind: Kind,
    pub tags: HashMap<String, Value>,
    /// Lines for a line, rings for a polygon (filled even-odd), one-point runs for points.
    pub geometry: Vec<Vec<(f64, f64)>>,
}

impl Feature {
    pub fn string(&self, key: &str) -> Option<&str> {
        match self.tags.get(key) {
            Some(Value::String(s)) => Some(s),
            _ => None,
        }
    }
}

#[derive(Clone, Debug)]
pub struct Layer {
    pub name: String,
    pub extent: f64,
    pub features: Vec<Feature>,
}

#[derive(Clone, Debug, Default)]
pub struct VectorTile {
    pub layers: HashMap<String, Layer>,
}

impl VectorTile {
    /// Decodes a tile, gzipped or not, keeping only the named layers (all when None).
    pub fn decode(data: &[u8], wanted: Option<&HashSet<&str>>) -> Result<Self, Corrupt> {
        let bytes = gunzip_if_needed(data)?;
        let mut reader = Protobuf::new(&bytes);
        let mut layers = HashMap::new();
        while let Some((field, wire)) = reader.key()? {
            if field != 3 || wire != 2 {
                reader.skip(wire)?;
                continue;
            }
            if let Some(layer) = Self::layer(Protobuf::new(reader.bytes()?), wanted)? {
                layers.insert(layer.name.clone(), layer);
            }
        }
        Ok(Self { layers })
    }

    pub fn layer_named(&self, name: &str) -> Option<&Layer> {
        self.layers.get(name)
    }

    fn layer(mut r: Protobuf, wanted: Option<&HashSet<&str>>) -> Result<Option<Layer>, Corrupt> {
        let (mut name, mut extent) = (String::new(), 4096.0);
        let (mut keys, mut values, mut raw) = (vec![], vec![], vec![]);
        while let Some((field, wire)) = r.key()? {
            match (field, wire) {
                (1, 2) => name = String::from_utf8_lossy(r.bytes()?).into_owned(),
                (2, 2) => raw.push(r.bytes()?),
                (3, 2) => keys.push(String::from_utf8_lossy(r.bytes()?).into_owned()),
                (4, 2) => values.push(Self::value(Protobuf::new(r.bytes()?))?),
                (5, 0) => extent = r.varint()? as f64,
                _ => r.skip(wire)?,
            }
        }
        if wanted.is_some_and(|w| !w.contains(name.as_str())) {
            return Ok(None);
        }
        let features = raw.into_iter().map(|f| Self::feature(Protobuf::new(f), &keys, &values)).collect::<Result<_, _>>()?;
        Ok(Some(Layer { name, extent, features }))
    }

    fn value(mut r: Protobuf) -> Result<Value, Corrupt> {
        let mut v = Value::String(String::new());
        while let Some((field, wire)) = r.key()? {
            v = match (field, wire) {
                (1, 2) => Value::String(String::from_utf8_lossy(r.bytes()?).into_owned()),
                (2, 5) => Value::Number(f32::from_bits(r.fixed32()?) as f64),
                (3, 1) => Value::Number(f64::from_bits(r.fixed64()?)),
                (4, 0) => Value::Number(r.varint()? as i64 as f64),
                (5, 0) => Value::Number(r.varint()? as f64),
                (6, 0) => Value::Number(zigzag(r.varint()?) as f64),
                (7, 0) => Value::Bool(r.varint()? != 0),
                _ => {
                    r.skip(wire)?;
                    continue;
                }
            };
        }
        Ok(v)
    }

    fn feature(mut r: Protobuf, keys: &[String], values: &[Value]) -> Result<Feature, Corrupt> {
        let (mut kind, mut tags, mut commands) = (Kind::Unknown, HashMap::new(), vec![]);
        while let Some((field, wire)) = r.key()? {
            match (field, wire) {
                (2, 2) => {
                    let packed = r.packed()?;
                    let mut i = 0;
                    while i + 1 < packed.len() {
                        let (k, v) = (packed[i] as usize, packed[i + 1] as usize);
                        if k < keys.len() && v < values.len() {
                            tags.insert(keys[k].clone(), values[v].clone());
                        }
                        i += 2;
                    }
                }
                (3, 0) => {
                    kind = match r.varint()? {
                        1 => Kind::Point,
                        2 => Kind::Line,
                        3 => Kind::Polygon,
                        _ => Kind::Unknown,
                    }
                }
                (4, 2) => commands = r.packed()?,
                _ => r.skip(wire)?,
            }
        }
        Ok(Feature { kind, tags, geometry: geometry(&commands) })
    }
}

/// MoveTo, LineTo and ClosePath commands with zigzag deltas, into runs of points.
pub fn geometry(commands: &[u32]) -> Vec<Vec<(f64, f64)>> {
    let (mut runs, mut run): (Vec<Vec<(f64, f64)>>, Vec<(f64, f64)>) = (vec![], vec![]);
    let (mut x, mut y, mut i) = (0i64, 0i64, 0usize);
    while i < commands.len() {
        let id = commands[i] & 7;
        let count = commands[i] >> 3;
        i += 1;
        match id {
            1 | 2 => {
                for _ in 0..count {
                    if i + 1 >= commands.len() {
                        continue;
                    }
                    if id == 1 && !run.is_empty() {
                        runs.push(std::mem::take(&mut run));
                    }
                    x += zigzag(commands[i] as u64);
                    y += zigzag(commands[i + 1] as u64);
                    run.push((x as f64, y as f64));
                    i += 2;
                }
            }
            7 => {
                if let Some(&first) = run.first() {
                    run.push(first);
                }
            }
            _ => i = commands.len(),
        }
    }
    if !run.is_empty() {
        runs.push(run);
    }
    runs
}

fn zigzag(v: u64) -> i64 {
    ((v >> 1) as i64) ^ -((v & 1) as i64)
}

/// Just enough protobuf to read vector tiles.
struct Protobuf<'a> {
    data: &'a [u8],
}

impl<'a> Protobuf<'a> {
    fn new(data: &'a [u8]) -> Self {
        Self { data }
    }

    fn key(&mut self) -> Result<Option<(u64, u64)>, Corrupt> {
        if self.data.is_empty() {
            return Ok(None);
        }
        let k = self.varint()?;
        Ok(Some((k >> 3, k & 7)))
    }

    fn varint(&mut self) -> Result<u64, Corrupt> {
        let (mut result, mut shift) = (0u64, 0u64);
        while let Some((&b, rest)) = self.data.split_first() {
            self.data = rest;
            result |= ((b & 0x7F) as u64) << shift;
            if b < 0x80 {
                return Ok(result);
            }
            shift += 7;
            if shift > 63 {
                break;
            }
        }
        Err(Corrupt)
    }

    fn bytes(&mut self) -> Result<&'a [u8], Corrupt> {
        let n = self.varint()? as usize;
        if n > self.data.len() {
            return Err(Corrupt);
        }
        let (head, rest) = self.data.split_at(n);
        self.data = rest;
        Ok(head)
    }

    fn take<const N: usize>(&mut self) -> Result<[u8; N], Corrupt> {
        if self.data.len() < N {
            return Err(Corrupt);
        }
        let (head, rest) = self.data.split_at(N);
        self.data = rest;
        Ok(head.try_into().unwrap())
    }

    fn fixed32(&mut self) -> Result<u32, Corrupt> {
        Ok(u32::from_le_bytes(self.take::<4>()?))
    }

    fn fixed64(&mut self) -> Result<u64, Corrupt> {
        Ok(u64::from_le_bytes(self.take::<8>()?))
    }

    fn packed(&mut self) -> Result<Vec<u32>, Corrupt> {
        let mut inner = Protobuf::new(self.bytes()?);
        let mut out = vec![];
        while !inner.data.is_empty() {
            out.push(inner.varint()? as u32);
        }
        Ok(out)
    }

    fn skip(&mut self, wire: u64) -> Result<(), Corrupt> {
        match wire {
            0 => self.varint().map(|_| ()),
            1 => self.fixed64().map(|_| ()),
            2 => self.bytes().map(|_| ()),
            5 => self.fixed32().map(|_| ()),
            _ => Err(Corrupt),
        }
    }
}
