//! The binary tiles' plumbing: a fixed header, then a deflated body of varints.

use flate2::read::DeflateDecoder;
use flate2::write::DeflateEncoder;
use flate2::Compression;
use std::io::{Read, Write};

pub fn header(out: &mut Vec<u8>, magic: &[u8; 4], x: i64, y: i64, n: usize) {
    out.extend_from_slice(magic);
    out.extend_from_slice(&crate::FORMAT.to_le_bytes());
    out.extend_from_slice(&(x as i32).to_le_bytes());
    out.extend_from_slice(&(y as i32).to_le_bytes());
    out.extend_from_slice(&(n as u32).to_le_bytes());
}

/// The tile's x, y and side, and its body inflated.
pub fn read_header(bytes: &[u8], magic: &[u8; 4]) -> Result<(i64, i64, usize, Vec<u8>), String> {
    if bytes.len() < 20 || &bytes[..4] != magic {
        return Err(format!("not a {} tile", String::from_utf8_lossy(magic)));
    }
    let word = |k: usize| u32::from_le_bytes(bytes[k..k + 4].try_into().unwrap());
    if word(4) != crate::FORMAT {
        return Err(format!("format {} (this reads {})", word(4), crate::FORMAT));
    }
    let (x, y, n) = (word(8) as i32 as i64, word(12) as i32 as i64, word(16) as usize);
    let mut body = vec![];
    DeflateDecoder::new(&bytes[20..]).read_to_end(&mut body).map_err(|e| e.to_string())?;
    Ok((x, y, n, body))
}

pub fn deflate(body: &[u8]) -> Vec<u8> {
    let mut e = DeflateEncoder::new(vec![], Compression::best());
    e.write_all(body).expect("in memory");
    e.finish().expect("in memory")
}

pub fn varint(out: &mut Vec<u8>, mut v: u64) {
    while v >= 0x80 {
        out.push((v as u8) | 0x80);
        v >>= 7;
    }
    out.push(v as u8);
}

pub fn signed(out: &mut Vec<u8>, v: i64) {
    varint(out, ((v << 1) ^ (v >> 63)) as u64);
}

pub struct Cursor<'a> {
    pub bytes: &'a [u8],
    pub at: usize,
}

impl<'a> Cursor<'a> {
    pub fn new(bytes: &'a [u8]) -> Self {
        Self { bytes, at: 0 }
    }
    pub fn varint(&mut self) -> Result<u64, String> {
        let (mut v, mut shift) = (0u64, 0);
        loop {
            let b = *self.bytes.get(self.at).ok_or("truncated tile")?;
            self.at += 1;
            v |= ((b & 0x7F) as u64) << shift;
            if b < 0x80 {
                return Ok(v);
            }
            shift += 7;
            if shift > 63 {
                return Err("bad varint".into());
            }
        }
    }
    pub fn signed(&mut self) -> Result<i64, String> {
        let v = self.varint()?;
        Ok(((v >> 1) as i64) ^ -((v & 1) as i64))
    }
    pub fn take(&mut self, n: usize) -> Result<&'a [u8], String> {
        let s = self.bytes.get(self.at..self.at + n).ok_or("truncated tile")?;
        self.at += n;
        Ok(s)
    }
}
