#!/bin/sh
# Prepare the directory that zig build -Dedgejs=<dir> links: fx_edge.o and the edge.js static libraries.
# usage: EDGEJS_BUILD=<edge.js cmake build dir> scripts/edgejs-libs.sh <output dir>
set -e
cd "$(dirname "$0")/.."
BUILD=${EDGEJS_BUILD:?EDGEJS_BUILD names the edge.js cmake build directory}
OUT=${1:?the output directory}
mkdir -p "$OUT"
rm -f "$OUT"/*
cxx_flags=$(awk '/edge_cli.cc.o:/{f=1;next} f&&/^build/{exit} f' "$BUILD/build.ninja" | sed -n 's/^  DEFINES = //p;s/^  FLAGS = //p;s/^  INCLUDES = //p' | tr '\n' ' ')
[ -n "$cxx_flags" ] || { echo "no edge_cli compile flags in $BUILD/build.ninja" >&2; exit 1; }
eval "g++ -c $cxx_flags native/edgejs/fx_edge.cc -o $OUT/fx_edge.o"
find "$BUILD" -name '*.a' -exec ln -sf {} "$OUT/" \;
ln -sf "$(g++ -print-file-name=libstdc++.so)" "$OUT/libstdc++.so"
echo "edgejs libs ready in $OUT"
