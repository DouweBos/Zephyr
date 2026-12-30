use crate::{Mesh, TileKey, Transform};

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    /// The payload ended before a field it should hold.
    Truncated { at: usize, wanted: usize },
    /// A mesh's index points past its vertices.
    BadIndex { index: u32, vertices: usize },
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Error::Truncated { at, wanted } => write!(f, "payload ends at {at}, wanted {wanted} more bytes"),
            Error::BadIndex { index, vertices } => write!(f, "index {index} past {vertices} vertices"),
        }
    }
}

impl std::error::Error for Error {}

/// A cursor over one payload, little-endian throughout.
pub struct Cursor<'a> {
    bytes: &'a [u8],
    at: usize,
}

impl<'a> Cursor<'a> {
    pub fn new(bytes: &'a [u8]) -> Self {
        Self { bytes, at: 0 }
    }

    pub fn remaining(&self) -> usize {
        self.bytes.len() - self.at
    }

    pub fn bytes(&mut self, n: usize) -> Result<&'a [u8], Error> {
        if self.remaining() < n {
            return Err(Error::Truncated { at: self.at, wanted: n });
        }
        self.at += n;
        Ok(&self.bytes[self.at - n..self.at])
    }

    fn array<const N: usize>(&mut self) -> Result<[u8; N], Error> {
        Ok(self.bytes(N)?.try_into().unwrap())
    }

    pub fn u8(&mut self) -> Result<u8, Error> {
        Ok(self.array::<1>()?[0])
    }

    pub fn u16(&mut self) -> Result<u16, Error> {
        Ok(u16::from_le_bytes(self.array()?))
    }

    pub fn u32(&mut self) -> Result<u32, Error> {
        Ok(u32::from_le_bytes(self.array()?))
    }

    pub fn i32(&mut self) -> Result<i32, Error> {
        Ok(i32::from_le_bytes(self.array()?))
    }

    pub fn f32(&mut self) -> Result<f32, Error> {
        Ok(f32::from_le_bytes(self.array()?))
    }

    pub fn vec3(&mut self) -> Result<[f32; 3], Error> {
        Ok([self.f32()?, self.f32()?, self.f32()?])
    }

    /// A u8 length, then UTF-8.
    pub fn text(&mut self) -> Result<String, Error> {
        let n = self.u8()? as usize;
        Ok(String::from_utf8_lossy(self.bytes(n)?).into_owned())
    }

    pub fn key(&mut self) -> Result<TileKey, Error> {
        Ok(TileKey { level: self.u8()?, x: self.i32()?, y: self.i32()? })
    }

    pub fn transform(&mut self) -> Result<Transform, Error> {
        let (x, y, z) = (self.vec3()?, self.vec3()?, self.vec3()?);
        Ok(Transform { basis: [x, y, z], origin: self.vec3()? })
    }

    fn floats<const N: usize>(&mut self, count: usize) -> Result<Vec<[f32; N]>, Error> {
        let raw = self.bytes(count * N * 4)?;
        Ok(raw
            .chunks_exact(N * 4)
            .map(|c| std::array::from_fn(|i| f32::from_le_bytes(c[i * 4..i * 4 + 4].try_into().unwrap())))
            .collect())
    }

    /// Vertex count, positions, normals and uvs packed tight, then the index count and indices.
    pub fn mesh(&mut self) -> Result<Mesh, Error> {
        let n = self.u32()? as usize;
        let positions = self.floats::<3>(n)?;
        let normals = self.floats::<3>(n)?;
        let uvs = self.floats::<2>(n)?;
        let count = self.u32()? as usize;
        let indices: Vec<u32> =
            self.bytes(count * 4)?.chunks_exact(4).map(|c| u32::from_le_bytes(c.try_into().unwrap())).collect();
        if let Some(&index) = indices.iter().find(|&&i| i as usize >= n) {
            return Err(Error::BadIndex { index, vertices: n });
        }
        Ok(Mesh { positions, normals, uvs, indices })
    }
}
