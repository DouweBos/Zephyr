// A tiny FIT writer for tests: messages of whole-number fields, little-endian, each with its own definition.
import { FIT_EPOCH_OFFSET_S, fitCRC } from "../../src/index";

/** [field number, base type, value]; undefined writes the base type's invalid value. */
export type FITField = [number: number, type: "u8" | "u16" | "u32" | "s32" | "enum", value: number | undefined];

const TYPES = {
  enum: { code: 0x00, size: 1, invalid: 0xff },
  u8: { code: 0x02, size: 1, invalid: 0xff },
  u16: { code: 0x84, size: 2, invalid: 0xffff },
  u32: { code: 0x86, size: 4, invalid: 0xffffffff },
  s32: { code: 0x85, size: 4, invalid: 0x7fffffff },
};

export const fitTime = (isoDate: string, plusSec = 0) => Math.floor(Date.parse(isoDate) / 1000) - FIT_EPOCH_OFFSET_S + plusSec;

export function writeFIT(messages: { global: number; fields: FITField[] }[]): Uint8Array {
  const body: number[] = [];
  for (const m of messages) {
    body.push(0x40, 0, 0, m.global & 0xff, m.global >> 8, m.fields.length);
    for (const [n, t] of m.fields) body.push(n, TYPES[t].size, TYPES[t].code);
    body.push(0);
    for (const [, t, v] of m.fields) {
      let raw = (v === undefined ? TYPES[t].invalid : v) >>> 0;
      for (let k = 0; k < TYPES[t].size; k++) {
        body.push(raw & 0xff);
        raw >>>= 8;
      }
    }
  }
  const header = [14, 0x20, 0x54, 0x08, ...u32(body.length), 0x2e, 0x46, 0x49, 0x54];
  const headerCRC = fitCRC(new Uint8Array(header));
  const file = [...header, headerCRC & 0xff, headerCRC >> 8, ...body];
  const crc = fitCRC(new Uint8Array(file));
  return new Uint8Array([...file, crc & 0xff, crc >> 8]);
}

function u32(v: number): number[] {
  return [v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >>> 24) & 0xff];
}

/** Degrees as FIT's semicircles. */
export const semicircles = (deg: number) => Math.round((deg / 180) * 2 ** 31);
