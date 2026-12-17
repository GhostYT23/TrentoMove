#!/usr/bin/env bash
# Run from any working directory. Optionally point SOURCE at another checkout.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="${SOURCE:-$(cd "$here/../.." && pwd)}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
export SWIFT_DETERMINISTIC_HASHING=1
export TRENTO_GTFS_DIR="$scratch/gtfs"
unzip -q "$root/App/Resources/urban-seed.zip" -d "$TRENTO_GTFS_DIR"
cd "$root/TransitCore"
if [[ "${1:-}" == compare || "${1:-}" == real ]]; then
    driver=Compare
    if [[ "$1" == real ]]; then driver=RealCheck; fi
    git show 5e5cbe9baf47fc6a7f95388c9abddf87747bc60e:TransitCore/Sources/TransitCore/Router.swift \
        | sed 's/TransitRouter/LegacyRouter/g' > "$scratch/Legacy.swift"
    swiftc -O -parse-as-library Sources/TransitCore/{Router,RoutingIndex,GTFS,Models}.swift \
        "$scratch/Legacy.swift" "$here/$driver.swift" -o "$scratch/check"
    "$scratch/check"
    exit
fi
swift build -c release -j 2 >&2
bin="$(swift build -c release --show-bin-path)"
swiftc -O -parse-as-library -I "$bin/Modules" -Xcc "-fmodule-map-file=$PWD/Sources/CSQLite/module.modulemap" \
    "$here/Benchmark.swift" "$bin"/TransitCore.build/*.swift.o -o "$scratch/benchmark"
"$scratch/benchmark"
