#!/bin/bash
# Run from the Chart checkout. Output must be a dedicated, private test folder.
set -euo pipefail
umask 077
w=/Volumes/TaptionEncoderWork2/Chart/Agent
test -d /Volumes/TaptionEncoderWork2/Chart
mkdir -p "$w"/{tmp,Charts}
export TMPDIR="$w/tmp" CLANG_MODULE_CACHE_PATH="$w/Modules" SWIFT_MODULECACHE_PATH="$w/Modules"
lockf -k /tmp/bokki-build.lock xcrun swiftc -j 1 -O -swift-version 5 -target arm64-apple-macos26.0 \
  BOKKIColor/Charts/{ChartAdaptiveLook,ChartFormula,ChartPhotoPipeline,LookHandoff}.swift Tools/Pickle/main.swift -o "$w/engine"
cp BOKKIColor/Resources/{AdaptiveFormula.plist,LookPalette.json,LookPreview.plist,LookSensorPreview.plist,LookSensors.json} "$w/"
cp BOKKIColor/Resources/Charts/*.json "$w/Charts/"
cp Tools/Pickle/{agent,room,gateway}.py "$w/"
