"""Render a synthetic RGB ramp and patch grid with FFmpeg and compare to cube interpolation."""
import argparse
from itertools import product
from pathlib import Path
import math
import subprocess


def read_cube(path):
    size, rows = None, []
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        parts = line.partition("#")[0].split()
        if not parts or parts[0] == "TITLE":
            continue
        if parts[0] == "LUT_3D_SIZE" and size is None and len(parts) == 2:
            size = int(parts[1])
            if not 2 <= size <= 129:
                raise ValueError("invalid cube size")
        elif parts[0] in ("DOMAIN_MIN", "DOMAIN_MAX"):
            if list(map(float, parts[1:])) != [float(parts[0] == "DOMAIN_MAX")] * 3:
                raise ValueError("expected normalized full range")
        else:
            rgb = tuple(map(float, parts))
            if not size or len(rgb) != 3 or not all(0 <= x <= 1 for x in rgb):
                raise ValueError("invalid normalized RGB sample")
            rows.append(rgb)
    if not size or len(rows) != size ** 3:
        raise ValueError("wrong sample count")
    return size, rows


def interpolate(rgb, size, rows):
    coords = [v * (size - 1) / 255 for v in rgb]
    base = [min(int(v), size - 2) for v in coords]
    out = [0.0] * 3
    for bits in product(range(2), repeat=3):
        r, g, b = [base[i] + bits[i] for i in range(3)]
        weight = math.prod(1 - abs(coords[i] - base[i] - bits[i]) for i in range(3))
        for i, v in enumerate(rows[r + size * (g + size * b)]):
            out[i] += 255 * weight * v
    return [round(v) for v in out]


def check(path):
    size, rows = read_cube(path)
    samples = [(v, v, v) for v in range(256)]
    samples += list(product([0, 17, 41, 88, 128, 182, 230, 255], repeat=3))
    source = bytes(v for rgb in samples for v in rgb)
    # Keep filter paths independent of shell escaping and restrict the test to Chart exports.
    if not all(c.isalnum() or c in "._-" for c in path.name):
        raise ValueError("use a simple filename without spaces for the test copy")
    result = subprocess.run([
        "ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
        "-s", "256x3", "-i", "pipe:0", "-vf", f"lut3d=file={path.name}:interp=trilinear",
        "-frames:v", "1", "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1"
    ], cwd=path.parent, input=source, stdout=subprocess.PIPE, check=True).stdout
    expected = bytes(v for rgb in samples for v in interpolate(rgb, size, rows))
    if len(result) != len(expected):
        raise ValueError("incomplete render")
    error = max(abs(a - b) for a, b in zip(expected, result))
    print(f"{path.name} size={size} samples={len(samples)} max_rgb8_error={error}")
    if error > 1:
        raise ValueError("FFmpeg differs by more than one code value")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="+", type=Path)
    for file in parser.parse_args().files:
        check(file)
