//! FIT's record framing and CRC (the `Writer` of ZephyrKit's `FITEncoder`).

#[derive(Debug, Clone, Copy)]
pub enum Message {
    FileId = 0,
    Session = 18,
    Lap = 19,
    Record = 20,
    Event = 21,
    DeviceInfo = 23,
    Activity = 34,
}

impl Message {
    fn local(self) -> u8 {
        match self {
            Message::FileId => 0,
            Message::Event => 1,
            Message::Record => 2,
            Message::Lap => 3,
            Message::Session => 4,
            Message::Activity => 5,
            Message::DeviceInfo => 7,
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub enum BaseType {
    Enumeration = 0x00,
    Uint8 = 0x02,
    Uint16 = 0x84,
    Uint32 = 0x86,
    Uint32z = 0x8C,
    /// Strings are written in a fixed 20 bytes, null-padded.
    Str = 0x07,
}

impl BaseType {
    fn size(self) -> u8 {
        match self {
            BaseType::Str => 20,
            BaseType::Enumeration | BaseType::Uint8 => 1,
            BaseType::Uint16 => 2,
            BaseType::Uint32 | BaseType::Uint32z => 4,
        }
    }
}

pub enum Value<'a> {
    U8(u8),
    U16(u16),
    U32(u32),
    Text(&'a str),
}

/// The unsigned field widths, for `scaled`.
pub trait Unsigned: Copy {
    const MAX: Self;
    const MAX_F64: f64;
    fn from_f64(v: f64) -> Self;
}

macro_rules! unsigned {
    ($($t:ty),*) => {$(
        impl Unsigned for $t {
            const MAX: Self = <$t>::MAX;
            const MAX_F64: f64 = <$t>::MAX as f64;
            fn from_f64(v: f64) -> Self { v as $t }
        }
    )*};
}
unsigned!(u8, u16, u32);

#[derive(Default)]
pub struct Writer {
    body: Vec<u8>,
}

impl Writer {
    pub fn define(&mut self, message: Message, fields: &[(u8, BaseType)], local: Option<u8>) {
        self.body.push(0x40 | local.unwrap_or(message.local()));
        self.body.extend([0, 0]);
        self.body.extend((message as u16).to_le_bytes());
        self.body.push(fields.len() as u8);
        for &(number, kind) in fields {
            self.body.extend([number, kind.size(), kind as u8]);
        }
    }

    pub fn data(&mut self, message: Message, values: &[Value], local: Option<u8>) {
        self.body.push(local.unwrap_or(message.local()));
        for value in values {
            match value {
                Value::U8(v) => self.body.push(*v),
                Value::U16(v) => self.body.extend(v.to_le_bytes()),
                Value::U32(v) => self.body.extend(v.to_le_bytes()),
                Value::Text(text) => {
                    // Whole characters only, leaving room for the terminating null (Swift cuts at grapheme clusters).
                    let mut utf8 = vec![];
                    for c in text.chars() {
                        let mut buf = [0; 4];
                        let bytes = c.encode_utf8(&mut buf).as_bytes();
                        if utf8.len() + bytes.len() > 19 {
                            break;
                        }
                        utf8.extend_from_slice(bytes);
                    }
                    utf8.resize(20, 0);
                    self.body.extend(utf8);
                }
            }
        }
    }

    pub fn file(self) -> Vec<u8> {
        let mut header = vec![14, 0x20];
        header.extend(2132u16.to_le_bytes());
        header.extend((self.body.len() as u32).to_le_bytes());
        header.extend(b".FIT");
        header.extend(crc(&header).to_le_bytes());
        let mut file = header;
        file.extend(self.body);
        let check = crc(&file);
        file.extend(check.to_le_bytes());
        file
    }
}

const CRC_TABLE: [u16; 16] =
    [0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401, 0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400];

/// FIT's CRC-16, over the header's first 12 bytes and over the whole file.
pub fn crc(bytes: &[u8]) -> u16 {
    let mut crc: u16 = 0;
    for &byte in bytes {
        let mut tmp = CRC_TABLE[(crc & 0xF) as usize];
        crc = (crc >> 4) & 0x0FFF;
        crc = crc ^ tmp ^ CRC_TABLE[(byte & 0xF) as usize];
        tmp = CRC_TABLE[(crc & 0xF) as usize];
        crc = (crc >> 4) & 0x0FFF;
        crc = crc ^ tmp ^ CRC_TABLE[((byte >> 4) & 0xF) as usize];
    }
    crc
}
