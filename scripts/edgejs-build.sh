#!/bin/sh
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
KEY=$(sh "$ROOT/scripts/edgejs-key.sh")
CACHE=${EDGEJS_CACHE:-/workspace/tmp/edge}
WORK=${EDGEJS_WORK:-$CACHE/$KEY}
SRC="$WORK/src"
BUILD="$WORK/build"
LIBS=${EDGEJS_LIBS:-$WORK/lib}
mkdir -p "$ROOT/.edgejs"
if [ -f "$LIBS/.complete" ]; then
  echo "EDGEJS_REUSED $KEY $LIBS"
else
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
  touch "$LIBS/.complete"
  echo "EDGEJS_BUILT $KEY $LIBS"
fi
if [ "$LIBS" != "$ROOT/.edgejs/lib" ]; then
  rm -rf "$ROOT/.edgejs/lib"
  ln -sfn "$LIBS" "$ROOT/.edgejs/lib"
fi
echo "EDGEJS_READY $KEY $ROOT/.edgejs/lib"
