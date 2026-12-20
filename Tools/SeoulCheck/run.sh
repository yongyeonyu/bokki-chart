#!/bin/bash
# Run from Chart root. CAM_PRODUCTS is a matching macOS debug products directory.
set -euo pipefail
python3 -B Tools/SeoulCheck/sync.py --check
out=${CHART_CHECK_DIR:-build/five}
mkdir -p "$out"
for name in CameraContracts CameraLUTCore CameraLUTRender; do
    cp "$CAM_PRODUCTS/$name.o" "$out/"
    mkdir -p "$out/$name.swiftmodule"
    cp -R "$CAM_PRODUCTS/$name.swiftmodule/" "$out/$name.swiftmodule/"
done
lockf -k /tmp/bokki-build.lock xcrun swiftc -O -j 1 -swift-version 5 -target arm64-apple-macos26.0 \
    -I "$out" "$out/CameraContracts.o" "$out/CameraLUTCore.o" "$out/CameraLUTRender.o" \
    BOKKIColor/Charts/ChartAdaptiveLook.swift BOKKIColor/Charts/ChartFormula.swift BOKKIColor/Charts/ChartPhotoPipeline.swift Tools/SeoulCheck/main.swift -o "$out/compare"
"$out/compare" "$@" | tee "$out/output.log"
