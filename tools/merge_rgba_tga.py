from __future__ import annotations

import struct
import sys
from pathlib import Path


def read_tga(path: Path) -> tuple[bytearray, int, int, int]:
    data = bytearray(path.read_bytes())
    if len(data) < 18 or data[16] != 32 or data[2] not in (2, 10):
        raise ValueError(f"unsupported TGA: {path}")
    width, height = struct.unpack_from("<HH", data, 12)
    offset = 18 + data[0]
    if data[1]:
        entry_bytes = (data[5] + 7) // 8
        cmap_len = struct.unpack_from("<H", data, 3)[0]
        offset += entry_bytes * cmap_len
    expected = width * height * 4
    if data[2] == 2:
        if len(data) - offset < expected:
            raise ValueError(f"truncated TGA: {path}")
        return data, offset, width, height
    pixels = bytearray()
    cursor = offset
    while len(pixels) < expected and cursor < len(data):
        packet = data[cursor]
        cursor += 1
        count = (packet & 0x7F) + 1
        if packet & 0x80:
            if cursor + 4 > len(data):
                raise ValueError(f"truncated RLE TGA: {path}")
            pixel = data[cursor:cursor + 4]
            cursor += 4
            pixels.extend(pixel * count)
        else:
            size = count * 4
            if cursor + size > len(data):
                raise ValueError(f"truncated RLE TGA: {path}")
            pixels.extend(data[cursor:cursor + size])
            cursor += size
    if len(pixels) != expected:
        raise ValueError(f"truncated RLE TGA: {path}")
    header = bytearray(data[:offset])
    header[2] = 2
    return header + pixels, offset, width, height


def merge(rgb_path: Path, alpha_path: Path, output_path: Path) -> None:
    rgb, rgb_off, rw, rh = read_tga(rgb_path)
    alpha, alpha_off, aw, ah = read_tga(alpha_path)
    if (rw, rh) != (aw, ah):
        raise ValueError("RGB/Alpha TGA dimensions differ")
    pixels = rw * rh * 4
    out = bytearray(rgb)
    for i in range(0, pixels, 4):
        # TGA stores pixels as BGRA. Alpha RTT is an opaque grayscale map;
        # take its red byte and replace only the output alpha byte.
        out[rgb_off + i + 3] = alpha[alpha_off + i + 2]
    output_path.write_bytes(out)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit("usage: merge_rgba_tga.py RGB.tga ALPHA.tga OUT.tga")
    merge(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]))
