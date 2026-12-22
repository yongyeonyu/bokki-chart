"""Create a simulator-only fixture outside all three product checkouts."""
from hashlib import sha256
from pathlib import Path
import shutil
import sys
import tempfile

here = Path(__file__).resolve().parent
root = here.parents[2]
cam = root.parent / "BOKKI Cam"
volume = Path(sys.argv[1]).resolve()
if not volume.is_mount() or volume.parent != Path("/Volumes"):
    raise SystemExit("Pass a mounted external build volume")

def pinned(path, digest):
    data = path.read_bytes()
    if sha256(data).hexdigest() != digest:
        raise SystemExit(f"Review fixture source ranges before using changed {path.name}")
    lines = data.decode().splitlines(keepends=True)
    return lambda start, end: "".join(lines[start - 1:end])

core = pinned(cam / "Packages/CameraLUTKit/Sources/CameraLUTCore/CameraLUTCore.swift",
              "f5bc6e602c53f8c6f0660e6e00e8f7611815e3a1441b6fc02e9260df26f7e332")
analysis = pinned(cam / "Packages/CameraQualityKit/Sources/CameraMediaProcessing/CameraCalibrationAnalysis.swift",
                  "efb1119f5fa850e3a781ef1b313ef779c7cb9dff38863e0c56260a8df5eb717c")
ref = pinned(root.parent / "BOKKI Filter/BOKKIFilter/ChartReference.swift",
             "4a87cec275986e20b16349059367ff6b829b7f243aed25aebeb0230b24575f8f")
dest = Path(tempfile.mkdtemp(prefix="ChartPair.", dir=volume))
for name in ["BOKKIColor", "BOKKIColorTests", "ChartLookUITests", "Tools/StoreKit"]:
    shutil.copytree(root / name, dest / name)
shutil.copy(root / "project.yml", dest)
app = dest / "BOKKIColor"
tests = dest / "BOKKIColorTests"
shutil.copy(app / "Resources/ChartSunset.png", app / "reference.png")
for name in ["hanoi_90s", "istanbul_sepia", "tokyo_street", "sydney_print", "barcelona_kodachrome"]:
    shutil.copy(cam / "ShotGuide/LUTs" / (name + ".cubebin"), app)
(tests / "FilterParser.swift").write_text(core(1, 1) + core(3, 199) + core(396, 565))
(tests / "Pair.swift").write_text("""import XCTest
import UIKit
import simd
@testable import BOKKIColor
private enum CameraCalibrationAnalysis {
""" + analysis(356,356) + analysis(407,407) + analysis(411,426) + analysis(450,507) + """}
private enum Ref {
static let rowSumRange = 0.8...1.25
static let patches = ChartCatalog.cc24.patches.map { p in
    let c = p.spec.encoded(in: .displayP3)
    return (name:p.name, p3:c, isReliable:c.min() >= 0 && c.max() <= 1)
}
""" + ref(53,68) + ref(239,289) + """static func accepted(_ solution: Solution) -> Bool {
""" + ref(293,300) + """return false
}
return true
}
""" + ref(308,319) + (here / "PairTests.swift").read_text())
print(dest)
