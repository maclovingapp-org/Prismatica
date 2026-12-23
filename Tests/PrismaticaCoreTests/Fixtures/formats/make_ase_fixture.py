#!/usr/bin/env python3
"""Writes ASE fixtures for PrismaticaCoreTests, independently of the Swift writer.

Follows the publicly documented Adobe Swatch Exchange 1.0 layout
(selapa.net/swatches/colors/fileformats.php, nsfmc/swatch):

    b"ASEF", uint16 major=1, uint16 minor=0, uint32 block_count, blocks...
    block = uint16 type, uint32 length, body
      0xC001 group start: name        0xC002 group end: (empty)
      0x0001 color: name, 4-char model, float32 values, uint16 type (0 global, 1 spot, 2 normal)
    name  = uint16 length in UTF-16 units incl. terminator, UTF-16BE text, 0x0000
    LAB   = L in 0..1 (percent / 100), a and b in real units; D50

Outputs (next to this script):
    sample.ase             one ungrouped color, group "Coastal Dusk" (RGB, Gray, LAB, CMYK),
                           group "Accent" (one RGB)
    truncated.ase          sample.ase cut off in the middle of a color block
    unsupported-model.ase  one color using the unknown model "HSB "

Run: python3 make_ase_fixture.py
"""
import os
import struct

HERE = os.path.dirname(os.path.abspath(__file__))


def name_bytes(name):
    encoded = name.encode("utf-16-be")
    return struct.pack(">H", len(encoded) // 2 + 1) + encoded + b"\x00\x00"


def block(block_type, body):
    return struct.pack(">HI", block_type, len(body)) + body


def group_start(name):
    return block(0xC001, name_bytes(name))


def group_end():
    return block(0xC002, b"")


def color(name, model, values, color_type=2):
    assert len(model) == 4
    body = name_bytes(name) + model.encode("ascii")
    body += b"".join(struct.pack(">f", v) for v in values)
    body += struct.pack(">H", color_type)
    return block(0x0001, body)


def ase(blocks):
    return b"ASEF" + struct.pack(">HHI", 1, 0, len(blocks)) + b"".join(blocks)


def write(filename, data):
    with open(os.path.join(HERE, filename), "wb") as f:
        f.write(data)


sample_blocks = [
    color("Loose Leaf", "RGB ", [42 / 255, 157 / 255, 143 / 255]),
    group_start("Coastal Dusk"),
    color("Deep Sea", "RGB ", [38 / 255, 70 / 255, 83 / 255]),
    color("Mid Gray", "Gray", [0.5]),
    color("Lab Rose", "LAB ", [0.5, 20.0, -30.0]),
    color("Print Orange", "CMYK", [0.0, 0.5, 1.0, 0.0], color_type=1),
    group_end(),
    group_start("Accent"),
    color("Saffron", "RGB ", [233 / 255, 196 / 255, 106 / 255], color_type=0),
    group_end(),
]
sample = ase(sample_blocks)
write("sample.ase", sample)

# Cut inside the "Mid Gray" color block (after the header and first 3 blocks + 6 bytes).
header_len = 12
cut = header_len + sum(len(b) for b in sample_blocks[:3]) + 6
write("truncated.ase", sample[:cut])

write("unsupported-model.ase", ase([color("Odd", "HSB ", [0.1, 0.2, 0.3])]))
