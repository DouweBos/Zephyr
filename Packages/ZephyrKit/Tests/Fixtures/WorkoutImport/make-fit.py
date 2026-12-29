#!/usr/bin/env python3
"""Writes the FIT workout fixtures: python3 make-fit.py (from this folder). Plain FIT 2.0, no SDK."""
import struct

CRC = [0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
       0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400]


def crc(data):
    value = 0
    for byte in data:
        for nibble in (byte & 0xF, byte >> 4):
            tmp = CRC[value & 0xF]
            value = (value >> 4) & 0x0FFF
            value ^= tmp ^ CRC[nibble]
    return value


ENUM, UINT16, UINT32, UINT32Z, STRING = 0x00, 0x84, 0x86, 0x8C, 0x07
FORMATS = {ENUM: "B", UINT16: "H", UINT32: "I", UINT32Z: "I"}
INVALID = {ENUM: 0xFF, UINT16: 0xFFFF, UINT32: 0xFFFFFFFF, UINT32Z: 0}


class Writer:
    def __init__(self):
        self.body = b""
        self.defs = {}

    def define(self, local, glob, fields, big=False, developer=None):
        self.defs[local] = (fields, big)
        order = ">" if big else "<"
        head = 0x40 | local | (0x20 if developer else 0)
        self.body += bytes([head, 0, 1 if big else 0]) + struct.pack(order + "H", glob) + bytes([len(fields)])
        for number, size, kind in fields:
            self.body += bytes([number, size, kind])
        if developer:
            self.body += bytes([len(developer)])
            for number, size in developer:
                self.body += bytes([number, size, 0])
        self.developer = sum(size for _, size in developer or [])

    def data(self, local, values, developer=b""):
        fields, big = self.defs[local]
        order = ">" if big else "<"
        self.body += bytes([local])
        for (number, size, kind) in fields:
            value = values.get(number)
            if kind == STRING:
                raw = (value or "").encode("utf-8")[: size - 1]
                self.body += raw + b"\0" * (size - len(raw))
            else:
                self.body += struct.pack(order + FORMATS[kind], INVALID[kind] if value is None else value)
        self.body += developer

    def file(self):
        header = bytes([14, 0x20]) + struct.pack("<HI", 2132, len(self.body)) + b".FIT"
        header += struct.pack("<H", crc(header))
        out = header + self.body
        return out + struct.pack("<H", crc(out))


FILE_ID = [(0, 1, ENUM), (1, 2, UINT16), (2, 2, UINT16), (3, 4, UINT32Z), (4, 4, UINT32)]
WORKOUT = [(4, 1, ENUM), (6, 2, UINT16), (8, 32, STRING), (17, 64, STRING)]
STEP = [(254, 2, UINT16), (0, 16, STRING), (1, 1, ENUM), (2, 4, UINT32), (3, 1, ENUM), (4, 4, UINT32), (5, 4, UINT32),
        (6, 4, UINT32), (7, 1, ENUM), (8, 32, STRING), (19, 1, ENUM), (20, 4, UINT32), (21, 4, UINT32), (22, 4, UINT32)]

# duration_type: 0 time (ms), 1 distance (cm), 5 open, 6 repeat steps, 7 repeat until time (ms)
# target_type: 1 heart rate, 2 open, 3 cadence, 4 power; intensity: 0 active, 1 rest, 2 warmup, 3 cooldown, 4 recovery


def step(index, dtype, dvalue=None, ttype=2, tvalue=0, low=None, high=None, intensity=0, name=None, notes=None,
         secondary=None):
    values = {254: index, 0: name, 1: dtype, 2: dvalue, 3: ttype, 4: tvalue, 5: low, 6: high, 7: intensity, 8: notes}
    if secondary:
        values.update({19: secondary[0], 20: 0, 21: secondary[1], 22: secondary[2]})
    return values


def workout(path, sport, name, description, steps, big_steps=False, developer=False):
    w = Writer()
    w.define(0, 0, FILE_ID)
    w.data(0, {0: 5, 1: 255, 2: 1, 3: 1, 4: 1_000_000_000})
    w.define(1, 26, WORKOUT, developer=[(0, 2)] if developer else None)
    w.data(1, {4: sport, 6: len(steps), 8: name, 17: description}, developer=b"\x01\x02" if developer else b"")
    w.define(2, 27, STEP, big=big_steps)
    for values in steps:
        w.data(2, values)
    with open(path, "wb") as f:
        f.write(w.file())


workout("intervals.fit", 2, "FIT over-unders", "Tempo, over-unders, then riding by feel and heart rate.", [
    step(0, 0, 600_000, 4, 2, intensity=2),
    step(1, 0, 300_000, 4, 0, 88, 92, name="Tempo", notes="Smooth", secondary=(3, 85, 95)),
    step(2, 0, 240_000, 4, 0, 1300, 1310, intensity=5, name="Over"),
    step(3, 0, 180_000, 2, intensity=4),
    step(4, 6, 2, 2, 4),
    step(5, 5, None, 3, 0, 95, 105),
    step(6, 0, 600_000, 1, 2),
    step(7, 0, 300_000, 1, 0, 240, 250),
    step(8, 1, 200_000, 4, 3),
    step(9, 0, 300_000, 4, 0, 60, 40, intensity=3, notes="Easy spin"),
])

workout("nested.fit", 0, "Nested sets", "", [
    step(0, 0, 300_000, 4, 0, 50, 60, intensity=2),
    step(1, 0, 30_000, 4, 0, 120, 120),
    step(2, 0, 30_000, 4, 0, 50, 50, intensity=1),
    step(3, 6, 1, 2, 3),
    step(4, 0, 120_000, 4, 0, 60, 60),
    step(5, 6, 1, 2, 2),
    step(6, 0, 60_000, 4, 0, 90, 90),
    step(7, 0, 60_000, 4, 0, 60, 60),
    step(8, 7, 6, 2, 600_000),
    step(9, 0, 300_000, 2, intensity=3),
    step(10, 6, 99, 2, 2),
], big_steps=True, developer=True)

workout("running.fit", 1, "Track repeats", "", [step(0, 0, 600_000, 4, 3)])
