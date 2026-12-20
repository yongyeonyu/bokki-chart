#!/usr/bin/env python3
"""Probe real Editor and shared Encoder outputs on the external volume."""
import argparse
from fractions import Fraction
import hashlib
import json
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent
MOUNT = Path("/Volumes/ChartP1aHFS")

def run(*args):
    subprocess.run(args, check=True)

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def thumbnails(path):
    width, height = 48, 32
    data = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-map", "0:v:0",
        "-vf", f"scale={width}:{height},format=gray", "-threads", "1", "-f", "rawvideo", "-"])
    size = width * height
    return [data[i:i+size] for i in range(0, len(data), size)]

def distance(left, right):
    return sum(abs(a-b) for a,b in zip(left, right)) / len(left)

def check(work, matrix):
    baseline = digest(work / "marked.mov")
    errors = []
    reference = thumbnails(work / "marked.mov")
    for name in ["marked", "editor-copy", "encoder-copy", "editor-render", "encoder-render"]:
        path = work / (name + ".mov")
        info = json.loads(subprocess.check_output([
            "ffprobe", "-v", "error", "-show_streams", "-show_packets",
            "-show_data_hash", "sha256", "-of", "json", path]))
        (work / (name + ".json")).write_text(json.dumps(info, indent=2))
        video = next(s for s in info["streams"] if s["codec_type"] == "video")
        audio = next(s for s in info["streams"] if s["codec_type"] == "audio")
        times = sorted(int(p["pts"]) * Fraction(video["time_base"]) for p in info["packets"] if p["stream_index"] == video["index"])
        colors = tuple(video.get(k) for k in ("color_primaries", "color_transfer", "color_space"))
        audio_end = Fraction(audio["duration_ts"]) * Fraction(audio["time_base"])
        print(name, len(times), video["avg_frame_rate"], colors, audio["sample_rate"], audio["channels"], float(audio_end), flush=True)
        if Fraction(video["avg_frame_rate"]) != Fraction(30000, 1001) or len(times) != 60 or any(b-a != Fraction(1001, 30000) for a,b in zip(times,times[1:])):
            errors.append(name + " frame count/timing")
        if colors != ("bt709", "bt709", matrix):
            errors.append(name + " color tags")
        if audio["sample_rate"] != "48000" or audio["channels"] != 1 or abs(audio_end - Fraction(2002,1000)) > Fraction(1, 30):
            errors.append(name + " audio")
        if name.endswith("-render"):
            frames = thumbnails(path)
            if len(frames) == len(reference):
                deviations = [distance(a,b) for a,b in zip(reference, frames)]
                print(name, "decoded thumbnail max mean absolute luma difference", max(deviations), flush=True)
                # Detect substantial unintended pixel processing (these clips are already marked).
                if max(deviations) > 5:
                    errors.append(name + " unexpected luma change")
            else:
                errors.append(name + " decoded frame count")
        if name.endswith("-copy") and digest(path) != baseline:
            errors.append(name + " whole-file SHA256")
    if errors:
        raise SystemExit("; ".join(errors))

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--products", type=Path, required=True)
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--matrix", choices=("bt709", "smpte170m"), default="bt709")
    args = parser.parse_args()
    if not os.path.ismount(MOUNT) or not args.work.resolve().is_relative_to(MOUNT / "P5Media"):
        raise SystemExit("Mounted Chart external P5Media directory required")
    args.work.mkdir(parents=True, exist_ok=False)
    os.environ["TMPDIR"] = str(args.work)
    run("ffmpeg", "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i",
        "testsrc2=size=320x180:rate=30000/1001", "-f", "lavfi", "-i", "sine=frequency=997:sample_rate=48000",
        "-t", "2.002", "-c:v", "libx264", "-threads", "1", "-bf", "0",
        "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", args.matrix,
        "-vf", f"setparams=color_primaries=bt709:color_trc=bt709:colorspace={args.matrix}",
        "-movflags", "+write_colr", "-video_track_timescale", "30000", "-c:a", "pcm_s16le", args.work / "raw.mov")
    modules = ["BOKKICore", "BokkiEncoderCore", "FinalierPackageIO", "FinalierProjectFormatKit"]
    binaries = [args.products / (module + ".o") for module in modules]
    run("lockf", "-k", "-t", "900", "/tmp/bokki-build.lock", "swiftc",
        "-target", "arm64-apple-macos26.0", "-parse-as-library", "-j", "1",
        "-module-cache-path", args.work / "modules", "-I", args.products,
        *binaries, ROOT / "MediaCheck.swift", "-o", args.work / "media-check")
    run("lockf", "-k", "-t", "900", "/tmp/bokki-build.lock", args.work / "media-check", args.work)
    check(args.work, args.matrix)

if __name__ == "__main__":
    main()
