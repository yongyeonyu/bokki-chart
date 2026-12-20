"""Compare Chart's interpolated Display P3 grids with CAM's direct 24-patch renders."""
from itertools import product
from pathlib import Path
import json
import plistlib
import statistics
import sys

resources = Path(__file__).resolve().parents[2] / "BOKKIColor/Resources"
cities = {"Seoul", "Otaru", "Jeonju", "Rome", "Tokyo"}


def rgb(value):
    return [(value >> shift) & 255 for shift in (16, 8, 0)]


def interpolate(grid, level, pixel):
    if level == 0:
        return rgb(pixel)
    side = round((len(grid) / 30) ** (1 / 3))
    assert len(grid) == side**3 * 30
    q = [v * (side - 1) / 255 for v in rgb(pixel)]
    base = [min(int(x), side - 2) for x in q]
    f = [x - b for x, b in zip(q, base)]
    result = [0.0] * 3
    for bits in product(range(2), repeat=3):
        r, g, b = [v + bit for v, bit in zip(base, bits)]
        offset = 3 * (r + side * (g + side * (b + side * (level - 1))))
        weight = 1.0
        for bit, x in zip(bits, f):
            weight *= x if bit else 1 - x
        for channel in range(3):
            result[channel] += weight * grid[offset + channel]
    return [round(x) for x in result]


def measure(label, grids, targets, source):
    errors = []
    for key, levels in targets.items():
        assert len(levels) == 11 and levels[0] == source
        for level, patches in enumerate(levels):
            assert len(patches) == 24
            for pixel, target in zip(source, patches):
                prediction = interpolate(grids[key], level, pixel)
                errors.extend(abs(x - y) for x, y in zip(prediction, rgb(target)))
    print(label, len(errors), "mean %.4f" % statistics.mean(errors),
          "p95", sorted(errors)[len(errors) * 95 // 100], "max", max(errors))
    return statistics.mean(errors)


def main():
    looks = json.loads((resources / "LookPalette.json").read_bytes())
    standard = {v["id"]: v["levels"] for v in looks if v["name"] in cities}
    source = looks[0]["levels"][0]
    targets = json.loads((resources / "LookSensors.json").read_bytes())
    with (resources / "LookSensorPreview.plist").open("rb") as stream:
        variants = plistlib.load(stream)
    assert len(standard) == 5
    assert set(variants) == set(targets) == {
        city + "@" + setting for city in standard
        for setting in ("3200-5500", "200-2800", "200-9000")
    }
    with (resources / "LookPreview.plist").open("rb") as stream:
        grids = plistlib.load(stream)
    assert set(grids) == {v["id"] for v in looks}
    current = measure("standard", grids, standard, source)
    assert current < 1.5
    assert measure("CAM sensor", variants, targets, source) < 1.5
    for city in standard:
        assert variants[city + "@3200-5500"] != grids[city]
    if len(sys.argv) == 2:
        with Path(sys.argv[1]).open("rb") as stream:
            previous = plistlib.load(stream)
        assert current < measure("previous", previous, standard, source)
        assert all(previous[k] == grids[k] for k in grids if k not in standard)


if __name__ == "__main__":
    main()
