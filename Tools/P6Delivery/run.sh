#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")" && pwd)"
sdk="/Volumes/ChartP1aHFS/ChartRC7/packages/checkouts/bokki-byoa-swift"
work="/Volumes/ChartP1aHFS/P6Delivery"
pin="4229d659292ce392049a3f49a42573ce78a47891"

# The pinned checkout is existing verified external storage. Archive the exact tree,
# including the SDK tests, into our own path without altering the shared checkout.
[[ "$(git -C "$sdk" rev-parse HEAD)" == "$pin" ]]
df -h "$(dirname "$work")"
mkdir -p "$work/sdk" "$work/tmp" "$work/cache" "$work/config" "$work/security" "$work/clang"
git -C "$sdk" archive "$pin" | tar -xf - -C "$work/sdk"
cp "$repo/DeliveryTests.swift" "$work/sdk/Tests/BOKKIBYOATests/P6ChartDelivery.swift"

export TMPDIR="$work/tmp/"
export P6_DELIVERY_TMP="$work/tmp"
export CLANG_MODULE_CACHE_PATH="$work/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$work/clang"

printf 'SDK revision %s\n' "$pin"
lockf -k -t 900 /tmp/bokki-build.lock \
    swift test --package-path "$work/sdk" --scratch-path "$work/build" \
      --cache-path "$work/cache" --config-path "$work/config" --security-path "$work/security" \
      --jobs 1 --filter P6ChartDelivery
