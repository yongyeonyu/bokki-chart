#!/bin/bash
# Stage the current Chart sources against the SDK used for TestFlight 27.
# This generates a separate project and never uploads or changes the checkout.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
volume=${1:?Supply the mounted Chart work volume root}
pin=${2:-/Volumes/BYOAChartTest/Chart27Pin/Chart27.bundle}
revision=b9303c909818f1d1e718a336afd98b9ba2338c7c
[[ "$volume" == /Volumes/* && -d "$volume" && "$(stat -f %d "$volume")" != "$(stat -f %d /)" ]] || exit 2
[[ "$(shasum -a 256 "$pin" | cut -d' ' -f1)" == df21a749cea1ac41e8d80da176016fb80025c83671afecb3c9177f81ce0e369f ]] || exit 3
build=$(awk '/CURRENT_PROJECT_VERSION:/ {gsub(/"/,"",$2); print $2; exit}' "$root/project.yml")
[[ "$build" =~ ^[0-9]+$ ]] || exit 4
work=$(mktemp -d "$volume/Chart${build}.XXXXXX")
mkdir "$work/tmp" "$work/Chart" "$work/Chart/Tools"
export TMPDIR="$work/tmp"
git clone -q --no-checkout "$pin" "$work/BOKKIBYOA"
git -C "$work/BOKKIBYOA" checkout -q --detach "$revision"
cd "$root"
cp -R BOKKIColor BOKKIColorTests ChartLookUITests project.yml "$work/Chart/"
cp -R Tools/StoreKit "$work/Chart/Tools/"
cd "$work/Chart"
cat > project-local.yml <<'YAML'
include: [project.yml]
packages:
  BOKKIBYOA:
    path: ../BOKKIBYOA
settings:
  base:
    SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) CHART_RECONNECT CHART_SESSION_DEADLINE"
targets:
  BOKKIColor:
    dependencies:
      - package: BOKKIBYOA
    settings:
      base:
        CHART_BYOA_HOST: bokki-byoa.axony99.workers.dev
  BOKKIColorTests:
    dependencies:
      - package: BOKKIBYOA
YAML
xcodegen generate --spec project-local.yml
for flag in CHART_RECONNECT CHART_SESSION_DEADLINE "CURRENT_PROJECT_VERSION = $build;" 'CHART_BYOA_HOST = "bokki-byoa.axony99.workers.dev";'; do
    grep -Fq "$flag" BOKKIColor.xcodeproj/project.pbxproj
done
echo "$work"
