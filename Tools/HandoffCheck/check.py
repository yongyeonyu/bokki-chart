"""Local macOS integration test. Use only existing build products and synthetic media."""
from pathlib import Path
import argparse
import filecmp
import json
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from fractions import Fraction

ROOT = Path(__file__).resolve().parents[2]
CAM = ROOT.parent / "BOKKI Cam"
FILTER = ROOT.parent / "BOKKI Filter/BOKKIFilter"
RESOURCES = ROOT / "BOKKIColor/Resources"


def run(*args, cwd=None):
    subprocess.run(args, cwd=cwd, check=True)


def matching(source, pattern, description):
    hits = re.findall(pattern, source, re.M)
    if len(hits) != 1:
        raise ValueError(f"Expected one {description}, found {len(hits)}. Review the current source.")
    return hits[0]


def filter_source():
    # Compile Filter's production parser, marker handling and frame scanner directly.
    # Their only dependency on Filter's RAW editor is its capture metadata identifier.
    source = (FILTER / "ChartReference.swift").read_text()
    slate = matching(source, r"^struct OsmoSlate: Sendable \{[\s\S]*?^\}", "OsmoSlate")
    key = matching((FILTER / "RawHandover.swift").read_text(),
                   r"^[ \t]*static let key = VideoEncoding\.captureIdentifier$", "CAM capture tag")
    return ("import AVFoundation\nimport CameraLUTRender\nimport Vision\nimport CoreImage\nimport BokkiEncoderCore\n"
            "enum CaptureLook { " + key + " }\n" + slate + "\n")


def check_contract():
    run(sys.executable, "-B", CAM / "Scripts/check_bokki_looks.py")
    source = (CAM / "Packages/CameraLUTKit/Sources/CameraLUTRender/CameraLUTPresets.swift").read_text()
    chart = (ROOT / "BOKKIColor/Charts/LookHandoff.swift").read_text()
    def aliases(text, names):
        pairs = []
        for name in names:
            body = matching(text, rf"static let {name}\s*=\s*\[([^\]]*)\]", name)
            pairs.extend(re.findall(r'"(shotguide-[a-z0-9_]+)"\s*:\s*"(shotguide-[a-z0-9_]+)"', body))
        if not pairs or len(dict(pairs)) != len(pairs):
            raise ValueError("Missing or duplicate legacy look identifiers")
        return dict(pairs)
    if aliases(source, ("merged", "renamed")) != aliases(chart, ("previousIDs",)):
        raise ValueError("CAM and Chart no longer agree on previously stored look IDs")
    with (FILTER / "Info.plist").open("rb") as f:
        schemes = [s for row in plistlib.load(f)["CFBundleURLTypes"] for s in row["CFBundleURLSchemes"]]
    if "bokkifilter" not in schemes or '"bokkifilter://chart"' not in (FILTER / "EditorModel+Market.swift").read_text():
        raise ValueError("Filter no longer declares the Chart route")
    palette = json.loads((RESOURCES / "LookPalette.json").read_text())
    with (RESOURCES / "LookPreview.plist").open("rb") as f:
        grids = plistlib.load(f)
    if set(grids) != {row["id"] for row in palette}:
        raise ValueError("Photo preview IDs differ from the Chart palette")
    for city, table in grids.items():
        if not isinstance(table, bytes) or len(table) not in {30 * n**3 for n in (17, 33, 49)}:
            raise ValueError(f"Bad colour grid: {city}")
    print(f"Filter scheme, route and {len(grids)} colour grids OK", flush=True)


def copy_module(path, name, work):
    for suffix in (".o", ".swiftmodule"):
        src = path / (name + suffix)
        if src.is_dir():
            shutil.copytree(src, work / src.name)
        else:
            shutil.copyfile(src, work / src.name)


def check_video(work, model, matrix):
    def clip(stage):
        return work / f"{model}-{stage}.mov"

    reordered = model == "reordered"
    source = "input" if reordered else "filter"
    original_packets = None
    stages = ("input", "editor", "encoder") if reordered else ("input", "filter", "editor", "encoder")
    for name in stages:
        info = json.loads(subprocess.check_output([
            "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_data_hash", "sha256",
            "-show_entries", "stream=color_space,color_primaries,color_transfer,avg_frame_rate,time_base:packet=pts,dts,duration,data_hash",
            "-of", "json", clip(name)
        ]))
        stream = info["streams"][0]
        packets = info["packets"]
        if any(int(p["pts"]) < int(q["pts"]) for q, p in zip(packets, packets[1:])) != reordered:
            raise ValueError(f"{model} {name} unexpected frame reordering")
        tick = Fraction(stream["time_base"])
        signature = [(int(row["pts"]) * tick, int(row["dts"]) * tick,
                      int(row["duration"]) * tick, row["data_hash"]) for row in packets]
        if name == source:
            original_packets = signature
        elif original_packets is not None and signature != original_packets:
            if len(signature) != len(original_packets):
                raise ValueError(f"{model} {name} packet count changed to {len(signature)}")
            for field, label in enumerate(("PTS", "DTS", "duration", "hash")):
                changes = [i for i, (x, y) in enumerate(zip(original_packets, signature), 1)
                           if x[field] != y[field]]
                if changes:
                    print(f"{model} {name} changed {label} on packets {changes}", flush=True)
            raise ValueError(f"{model} {name} changed timing or compressed video data")
        if Fraction(stream["avg_frame_rate"]) != Fraction(30000, 1001):
            raise ValueError(f"{model} {name} unexpected average rate {stream['avg_frame_rate']}")
        times = sorted(row[0] for row in signature)
        if len(times) != 60 or any(b-a != Fraction(1001, 30000) for a, b in zip(times, times[1:])):
            raise ValueError(f"{name} did not keep all 60 frames at 30000/1001")
        actual = tuple(stream.get(field) for field in ("color_primaries", "color_transfer", "color_space"))
        if actual != ("bt709", "bt709", matrix):
            raise ValueError(f"{model} {name} colour tags changed: {actual}")
    for before, after in ((source, "editor"), ("editor", "encoder")):
        run(sys.executable, "-B", CAM / "Scripts/check_bokki_video.py", "--whole-copy",
            clip(before), clip(after))
        if not filecmp.cmp(clip(before), clip(after), shallow=False):
            raise ValueError(f"{model} {after} modified the untouched MOV")
    print(f"{model}: all {len(stages)} stages kept 60 frames, 1001/30000 s timing, BT.709 primaries/transfer and {matrix} matrix")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adaptive-only", action="store_true", help="Normal only, with adaptive v2 markers and a B-frame control")
    parser.add_argument("--fixtures", type=Path, help="Save only the verified synthetic MOVs to a new folder")
    for flag in ("cam", "editor", "encoder"):
        parser.add_argument("--" + flag, type=Path, required=True, help="macOS Debug products directory")
    paths = parser.parse_args()
    check_contract()
    with tempfile.TemporaryDirectory(prefix="bokki-five-") as directory:
        work = Path(directory)
        for path, names in [(paths.cam, ["CameraContracts", "CameraLUTCore", "CameraLUTRender"]),
                            (paths.editor, ["BOKKICore", "FinalierPackageIO", "FinalierProjectFormatKit"]),
                            (paths.encoder, ["BokkiEncoderCore"])]:
            for name in names:
                copy_module(path, name, work)
        (work / "FilterSlate.swift").write_text(filter_source())
        shutil.copyfile(RESOURCES / "LookPalette.json", work / "LookPalette.json")
        run("lockf", "-k", "-t", "900", "/tmp/bokki-build.lock", "swiftc", "-target", "arm64-apple-macos26.0", "-parse-as-library", "-j", "1",
            "-module-cache-path", work / "modules",
            "-I", work, *sorted(work.glob("*.o")), ROOT / "BOKKIColor/Charts/LookHandoff.swift",
            work / "FilterSlate.swift", Path(__file__).with_name("Check.swift"), "-o", work / "check")
        run(work / "check", *(["--adaptive-only"] if paths.adaptive_only else []), cwd=work)
        check_video(work, "P3", "bt709")
        check_video(work, "A6", "smpte170m")
        check_video(work, "reordered", "smpte170m")
        if paths.fixtures:
            paths.fixtures.mkdir()
            for movie in sorted(work.glob("*.mov")):
                shutil.copyfile(movie, paths.fixtures / movie.name)


if __name__ == "__main__":
    main()
