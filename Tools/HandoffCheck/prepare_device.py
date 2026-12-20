"""Create a disposable, separate Xcode project. Never install or launch it here."""
from pathlib import Path
import argparse
import shutil

from check import CAM, ROOT, RESOURCES, filter_source, run


def prepare(work):
    template = Path(__file__).with_name("Device")
    project = work / "ChartProbe"
    expected = {f"{prefix}-{stage}.mov"
                for prefix in ("P3", "A6", "reordered")
                for stage in ("input", "editor", "encoder")}
    for camera in ("A6", "P3"):
        expected.add(f"{camera}-filter.mov")
        for log in ("true", "false"):
            for strength in (0, 8, 10):
                if log != "true" or strength != 8:
                    expected.add(f"{camera}-{log}-{strength}-shotguide-golden_years_film.mov")
    fixtures = work / "Fixtures"
    if {p.name for p in fixtures.iterdir()} != expected:
        raise ValueError("Expected the exact set of 21 synthetic MOVs from check.py")
    project.mkdir()
    (project / "Probe").mkdir()
    sources = project / "Probe"
    shutil.copyfile(template / "project.yml", project / "project.yml")
    for source in (template / "DeviceCheck.swift", ROOT / "BOKKIColor/Charts/LookHandoff.swift",
                   RESOURCES / "LookPalette.json", *(fixtures / n for n in sorted(expected))):
        if source.is_symlink() or not source.is_file():
            raise ValueError("Expected a regular source file")
        shutil.copyfile(source, sources / source.name)
    (sources / "FilterSlate.swift").write_text(filter_source())
    for package in [CAM / "Packages/CameraContracts", CAM / "Packages/CameraLUTKit", ROOT.parent / "bokki-encoder-kit"]:
        output = project / "Packages" / package.name
        output.mkdir(parents=True)
        shutil.copyfile(package / "Package.swift", output / "Package.swift")
        for folder in ("Sources", "Tests"):
            shutil.copytree(package / folder, output / folder)
    run("xcodegen", "generate", cwd=project)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path, help="Scratch directory containing Fixtures")
    prepare(parser.parse_args().work.resolve())
