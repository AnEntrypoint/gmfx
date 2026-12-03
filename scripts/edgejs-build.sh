#!/bin/sh
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=${EDGEJS_WORK:-$ROOT/.edgejs}
SRC="$WORK/src"
BUILD="$WORK/build"
LIBS=${EDGEJS_LIBS:-$WORK/lib}
python3 "$ROOT/tools/edgejs/fetch.py" "$WORK/store" "$SRC"
cmake -S "$SRC" -B "$BUILD" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DEDGE_BUILD_CLI=ON \
  -DEDGE_BUILD_NAPI_TESTS=OFF \
  -DEDGE_EMBED_BUILTIN_SOURCES=ON \
  -DEDGE_EMBED_ICU_DATA=ON \
  -DEDGE_NAPI_PROVIDER=quickjs \
  -DEDGE_QUICKJS_WEBASSEMBLY=OFF \
  -DEDGE_RELEASE_BUILD=OFF \
  -DEDGE_SHARED_OPENSSL=OFF
cmake --build "$BUILD" --parallel
EDGEJS_BUILD="$BUILD" sh "$ROOT/scripts/edgejs-libs.sh" "$LIBS"
echo "EDGEJS_READY $LIBS"
