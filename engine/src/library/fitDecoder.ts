// A FIT file's messages, ported from FITDecoder.swift: the header and both CRCs checked, definitions in either byte
// order, compressed timestamp headers and developer fields skipped, values raw as the profile stores them.
import { decodeUTF8 } from "./text";

export type FITDecodeError = "notFIT" | "truncated" | "badChecksum" | "undefinedMessage";

export class FITDecodeFailure extends Error {
  constructor(readonly kind: FITDecodeError) {
    super(`FIT ${kind}`);
  }
}

export type FITValue =
  | { integers: (number | null)[] }
  | { string: string }
  | { bytes: Uint8Array };

export interface FITMessage {
  global: number;
  fields: Map<number, FITValue>;
}

/** The field's first valid integer, or undefined when missing or holding its base type's invalid value. */
export function fitInt(message: FITMessage, field: number): number | undefined {
  const value = message.fields.get(field);
  if (!value || !("integers" in value)) return undefined;
  for (const v of value.integers) if (v !== null) return v;
  return undefined;
}

export function fitString(message: FITMessage, field: number): string | undefined {
  const value = message.fields.get(field);
  if (!value || !("string" in value) || value.string === "") return undefined;
  return value.string;
}

const CRC_TABLE = [
  0x0000, 0xcc01, 0xd801, 0x1400, 0xf001, 0x3c00, 0x2800, 0xe401, 0xa001, 0x6c00, 0x7800, 0xb401, 0x5000, 0x9c01, 0x8801,
  0x4400,
];

export function fitCRC(bytes: Uint8Array): number {
  let crc = 0;
  for (const byte of bytes) {
    let tmp = CRC_TABLE[crc & 0xf]!;
    crc = (crc >> 4) & 0x0fff;
    crc = crc ^ tmp ^ CRC_TABLE[byte & 0xf]!;
    tmp = CRC_TABLE[crc & 0xf]!;
    crc = (crc >> 4) & 0x0fff;
    crc = crc ^ tmp ^ CRC_TABLE[(byte >> 4) & 0xf]!;
  }
  return crc;
}

interface Definition {
  global: number;
  bigEndian: boolean;
  fields: { number: number; size: number; baseType: number }[];
  developerBytes: number;
}

type Invalid = "allOnes" | "signedMax" | "zero";
const INTEGER_TYPES: Record<number, { size: number; invalid: Invalid }> = {
  0x00: { size: 1, invalid: "allOnes" },
  0x02: { size: 1, invalid: "allOnes" },
  0x01: { size: 1, invalid: "signedMax" },
  0x0a: { size: 1, invalid: "zero" },
  0x03: { size: 2, invalid: "signedMax" },
  0x04: { size: 2, invalid: "allOnes" },
  0x0b: { size: 2, invalid: "zero" },
  0x05: { size: 4, invalid: "signedMax" },
  0x06: { size: 4, invalid: "allOnes" },
  0x0c: { size: 4, invalid: "zero" },
  0x0e: { size: 8, invalid: "signedMax" },
  0x0f: { size: 8, invalid: "allOnes" },
  0x10: { size: 8, invalid: "zero" },
};

/** Decodes one field by its base type: integers element by element, strings to their first null; floats and bytes raw. */
export function fitValue(raw: Uint8Array, baseType: number, bigEndian: boolean): FITValue {
  const type = baseType & 0x1f;
  if (type === 0x07) {
    let end = raw.indexOf(0);
    if (end < 0) end = raw.length;
    return { string: decodeUTF8(raw.subarray(0, end)) ?? "" };
  }
  const integer = INTEGER_TYPES[type];
  if (!integer || raw.length < integer.size) return { bytes: raw.slice() };
  const bits = BigInt(integer.size * 8);
  const allOnes = (1n << bits) - 1n;
  const values: (number | null)[] = [];
  for (let start = 0; start < raw.length - integer.size + 1; start += integer.size) {
    let unsigned = 0n;
    for (let k = 0; k < integer.size; k++) {
      const byte = bigEndian ? raw[start + k]! : raw[start + integer.size - 1 - k]!;
      unsigned = (unsigned << 8n) | BigInt(byte);
    }
    if (integer.invalid === "zero") values.push(unsigned === 0n ? null : Number(BigInt.asIntN(64, unsigned)));
    else if (integer.invalid === "allOnes") values.push(unsigned === allOnes ? null : Number(BigInt.asIntN(64, unsigned)));
    else values.push(unsigned === allOnes >> 1n ? null : Number(BigInt.asIntN(Number(bits), unsigned)));
  }
  return { integers: values };
}

export function decodeFIT(bytes: Uint8Array): FITMessage[] {
  const fit = [0x2e, 0x46, 0x49, 0x54];
  if (bytes.length < 12 || (bytes[0] !== 12 && bytes[0] !== 14) || fit.some((b, k) => bytes[8 + k] !== b)) {
    throw new FITDecodeFailure("notFIT");
  }
  const headerSize = bytes[0]!;
  const dataSize = (bytes[4]! | (bytes[5]! << 8) | (bytes[6]! << 16) | (bytes[7]! << 24)) >>> 0;
  if (bytes.length < headerSize + dataSize + 2) throw new FITDecodeFailure("truncated");
  if (headerSize === 14) {
    const stored = bytes[12]! | (bytes[13]! << 8);
    if (stored !== 0 && stored !== fitCRC(bytes.subarray(0, 12))) throw new FITDecodeFailure("badChecksum");
  }
  const end = headerSize + dataSize;
  const fileCRC = bytes[end]! | (bytes[end + 1]! << 8);
  if (fileCRC !== fitCRC(bytes.subarray(0, end))) throw new FITDecodeFailure("badChecksum");

  let offset = headerSize;
  const u8 = (): number => {
    if (offset >= end) throw new FITDecodeFailure("truncated");
    return bytes[offset++]!;
  };
  const take = (count: number): Uint8Array => {
    if (offset + count > end) throw new FITDecodeFailure("truncated");
    const out = bytes.subarray(offset, offset + count);
    offset += count;
    return out;
  };
  const definition = (developer: boolean): Definition => {
    u8();
    const bigEndian = u8() === 1;
    const pair = take(2);
    const global = bigEndian ? (pair[0]! << 8) | pair[1]! : (pair[1]! << 8) | pair[0]!;
    const count = u8();
    const fields: Definition["fields"] = [];
    for (let k = 0; k < count; k++) {
      const f = take(3);
      fields.push({ number: f[0]!, size: f[1]!, baseType: f[2]! });
    }
    let developerBytes = 0;
    if (developer) {
      const n = u8();
      for (let k = 0; k < n; k++) developerBytes += take(3)[1]!;
    }
    return { global, bigEndian, fields, developerBytes };
  };
  const message = (d: Definition): FITMessage => {
    const fields = new Map<number, FITValue>();
    for (const f of d.fields) fields.set(f.number, fitValue(take(f.size), f.baseType, d.bigEndian));
    take(d.developerBytes);
    return { global: d.global, fields };
  };

  const definitions = new Map<number, Definition>();
  const messages: FITMessage[] = [];
  while (offset < end) {
    const header = u8();
    if (header & 0x80) {
      const d = definitions.get((header >> 5) & 0x03);
      if (!d) throw new FITDecodeFailure("undefinedMessage");
      messages.push(message(d));
    } else if (header & 0x40) {
      definitions.set(header & 0x0f, definition((header & 0x20) !== 0));
    } else {
      const d = definitions.get(header & 0x0f);
      if (!d) throw new FITDecodeFailure("undefinedMessage");
      messages.push(message(d));
    }
  }
  return messages;
}
