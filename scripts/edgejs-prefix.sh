#!/bin/sh
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
KEY=$(sh scripts/edgejs-key.sh)
COMMIT=$(git rev-parse HEAD)
OUT=${EDGEJS_PREFIX_ROOT:-/workspace/tmp/edge}/$KEY/prefix-$COMMIT
sh scripts/edgejs-build.sh
zig build install -Doptimize=ReleaseSafe -Dcpu=baseline --prefix "$OUT" --cache-dir "$OUT.cache"
(cd "$OUT" && sha256sum bin/fx > SHA256SUMS)
printf '%s\n' "$COMMIT" > "$OUT/COMMIT"
printf '%s\n' "$KEY" > "$OUT/EDGE_KEY"
echo "EDGEJS_PREFIX_READY $KEY $COMMIT $OUT"
