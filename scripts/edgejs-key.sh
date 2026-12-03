#!/bin/sh
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
{
  for f in tools/edgejs/pins.json tools/edgejs/fetch.py scripts/edgejs-build.sh scripts/edgejs-libs.sh native/edgejs/fx_edge.cc; do
    printf '%s %s\n' "$f" "$(sha256sum "$f" | cut -d' ' -f1)"
  done
  for p in tools/edgejs/patches/*.patch; do
    printf '%s %s\n' "$p" "$(sha256sum "$p" | cut -d' ' -f1)"
  done
} | sha256sum | cut -c1-32
