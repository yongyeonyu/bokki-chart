#!/bin/zsh
# Requires Tools/P6Delivery/run.sh and an isolated Adapters fixture with dependencies.
set -eu
cd "${0:A:h}/../.."
test -d /Volumes/ChartP1aHFS/P6Worker/node_modules
test -d /Volumes/ChartP1aHFS/P6Delivery/build/debug
mkdir -p /Volumes/ChartP1aHFS/P6Review
D=/Volumes/ChartP1aHFS/P6Review
SDK=/Volumes/ChartP1aHFS/P6Delivery/build/debug
export TMPDIR=$D
cp BOKKIColor/Resources/LookPalette.json "$D"
sed '/^struct ChartLogin/,$d' BOKKIColor/App/ChartAgentView.swift > "$D/Offer.swift"
echo '#endif' >> "$D/Offer.swift"
lockf -k -t 900 /tmp/bokki-build.lock swiftc -j 1 -target arm64-apple-macosx14.0 -module-cache-path "$D/modules" -I "$SDK" "$SDK/libBOKKIBYOA.a" BOKKIColor/Charts/LookHandoff.swift "$D/Offer.swift" Tools/P6RoundTrip/main.swift -o "$D/check"
cd "$D"
./check generate
python3 - <<'PY'
from pathlib import Path
import re
s=Path('../P6Worker/delivery.test.ts').read_text()
s,n=re.subn('data:"iVBOR[^"]+"','data:readFileSync(process.env.CHART_INPUT!).toString("base64")',s)
assert n==1
s='import {writeFileSync} from "node:fs"\n'+s.replace('    const original =','    writeFileSync(process.env.CHART_INPUT!+".returned",Buffer.from(await (await read(a.key,packet.ref)).arrayBuffer()))\n    const original =')
assert 'writeFileSync(process.env.CHART_INPUT!' in s
Path('../P6Worker/chart-roundtrip.test.ts').write_text(s)
PY
for f in "$D"/{P3,A6}-{true,false}.png; do CHART_INPUT=$f lockf -k -t 900 /tmp/bokki-build.lock node --test --test-concurrency=1 ../P6Worker/chart-roundtrip.test.ts; done
./check verify
